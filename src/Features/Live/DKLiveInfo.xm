//
//  DKLiveInfo.xm
//  DYKiller / Dye
//
//  功能：直播间信息胶囊 —— 在直播间内显示当前在线人数与开播时长，可拖动、长按固定。
//  参考 DY778（MIT）的 DY778LiveInfo / DY778LiveClock 与 dyyytest 的直播时长胶囊实现。
//

#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DKColorScheme.h"
#import "DKColorHex.h"
#import "DKPrompt.h"
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <math.h>
#include <string.h>

static const void *kDKLiveInfoStateKey = &kDKLiveInfoStateKey;
static NSHashTable *gDKLiveInfoOwners;
static NSMutableSet *gDKLiveInfoHooks;
static BOOL gDKLiveInfoInstalling;

static NSString *const kDKLiveInfoPosPrefix = @"DYKillerLiveInfoPos.";
static NSString *const kDKLiveInfoPinnedPrefix = @"DYKillerLiveInfoPinned.";

#pragma mark - 偏好读取

static NSInteger DKLiveInfoInteger(NSString *key, NSInteger fallback) {
    id raw = [[NSUserDefaults standardUserDefaults] objectForKey:key];
    return raw ? DKPrefInteger(key) : fallback;
}

static BOOL DKLiveInfoAnyEnabled(void) {
    return DKPrefBool(DKKeyLiveInfoViewers) || DKPrefBool(DKKeyLiveInfoDuration);
}

static UIColor *DKLiveInfoColor(NSString *key, NSString *fallback) {
    NSString *raw = [[NSUserDefaults standardUserDefaults] stringForKey:key];
    NSString *hex = DKColorHexNormalizeAlpha(raw) ?: fallback;
    return DKColorSchemeRGB(hex);
}

#pragma mark - 房间对象读取

static id DKLiveInfoValue(id object, NSString *key) {
    if (!object || !key.length) return nil;
    if ([object isKindOfClass:NSDictionary.class]) return [(NSDictionary *)object objectForKey:key];
    if ([object isKindOfClass:NSArray.class] || [object isKindOfClass:NSString.class] ||
        [object isKindOfClass:NSNumber.class] || [object isKindOfClass:NSData.class]) return nil;
    SEL selector = NSSelectorFromString(key);
    if (![object respondsToSelector:selector]) return nil;
    @try {
        return [object valueForKey:key];
    } @catch (__unused NSException *exception) {
        return nil;
    }
}

static id DKLiveInfoParsed(id object) {
    if ([object isKindOfClass:NSString.class]) {
        NSData *data = [(NSString *)object dataUsingEncoding:NSUTF8StringEncoding];
        if (data.length < 2 || data.length > 1024 * 1024) return nil;
        id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        return [parsed isKindOfClass:NSDictionary.class] || [parsed isKindOfClass:NSArray.class] ? parsed : nil;
    }
    if ([object isKindOfClass:NSData.class]) {
        NSData *data = (NSData *)object;
        if (data.length < 2 || data.length > 1024 * 1024) return nil;
        id parsed = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        return [parsed isKindOfClass:NSDictionary.class] || [parsed isKindOfClass:NSArray.class] ? parsed : nil;
    }
    return nil;
}

static NSString *DKLiveInfoIdentifierString(id value) {
    if ([value isKindOfClass:NSNumber.class]) value = [(NSNumber *)value stringValue];
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *text = [(NSString *)value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text.length || [text isEqualToString:@"0"]) return nil;
    if ([text rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet.invertedSet].location != NSNotFound) return nil;
    return text;
}

static NSString *DKLiveInfoRoomIdentifier(id room) {
    for (NSString *key in @[@"roomID", @"roomId", @"room_id", @"liveRoomID", @"idStr", @"id_str", @"id"]) {
        NSString *identifier = DKLiveInfoIdentifierString(DKLiveInfoValue(room, key));
        if (identifier.length) return identifier;
    }
    return nil;
}

static id DKLiveInfoRoomFrom(id object, NSUInteger depth) {
    if (!object || depth > 5) return nil;
    if ([object isKindOfClass:NSString.class] || [object isKindOfClass:NSData.class]) {
        id parsed = DKLiveInfoParsed(object);
        return parsed ? DKLiveInfoRoomFrom(parsed, depth + 1) : nil;
    }
    if ([object isKindOfClass:NSArray.class]) {
        for (id item in (NSArray *)object) {
            id found = DKLiveInfoRoomFrom(item, depth + 1);
            if (found) return found;
        }
        return nil;
    }
    if (DKLiveInfoRoomIdentifier(object).length) return object;
    for (NSString *key in @[@"roomModel", @"room", @"currentRoom", @"rawRoom", @"rawHTSLiveRoomModel",
                            @"roomInfo", @"roomInfoModel", @"roomData", @"rawRoomData", @"liveRoom",
                            @"liveRoomModel", @"roomService", @"roomConfig", @"previewRoomService", @"pageContext"]) {
        id child = DKLiveInfoValue(object, key);
        if (!child || child == object) continue;
        id found = DKLiveInfoRoomFrom(child, depth + 1);
        if (found) return found;
    }
    return nil;
}

static double DKLiveInfoTimestamp(double value) {
    if (!isfinite(value) || value <= 0) return 0;
    if (value > 1e17) value /= 1e9;
    else if (value > 1e14) value /= 1e6;
    else if (value > 1e11) value /= 1e3;
    return value >= 1e9 && value < 1e11 ? value : 0;
}

static double DKLiveInfoRoomStart(id room, NSString *roomID, NSUInteger depth) {
    if (!room || depth > 5) return 0;
    if ([room isKindOfClass:NSString.class] || [room isKindOfClass:NSData.class]) {
        id parsed = DKLiveInfoParsed(room);
        return parsed ? DKLiveInfoRoomStart(parsed, roomID, depth + 1) : 0;
    }
    NSString *identifier = DKLiveInfoRoomIdentifier(room);
    if (identifier.length && roomID.length && ![identifier isEqualToString:roomID]) return 0;
    for (NSString *key in @[@"startTime", @"start_time", @"liveStartTime", @"createTime", @"create_time", @"startTimeMs"]) {
        id raw = DKLiveInfoValue(room, key);
        if (![raw respondsToSelector:@selector(doubleValue)]) continue;
        double time = DKLiveInfoTimestamp([raw doubleValue]);
        double now = NSDate.date.timeIntervalSince1970;
        if (time > 0 && time <= now + 5 && now - time <= 366 * 86400) return time;
    }
    if ([room isKindOfClass:NSArray.class]) {
        for (id item in (NSArray *)room) {
            double time = DKLiveInfoRoomStart(item, roomID, depth + 1);
            if (time > 0) return time;
        }
    }
    for (NSString *key in @[@"rawRoom", @"room", @"roomModel", @"rawHTSLiveRoomModel", @"rawDataRoomModel",
                            @"data", @"room_info", @"roomInfo", @"liveRoom", @"rooms", @"roomData", @"stats"]) {
        id nested = DKLiveInfoValue(room, key);
        if (!nested || nested == room) continue;
        double time = DKLiveInfoRoomStart(nested, roomID, depth + 1);
        if (time > 0) return time;
    }
    return 0;
}

static long long DKLiveInfoParseCount(id value) {
    if ([value isKindOfClass:NSNumber.class]) {
        long long number = [(NSNumber *)value longLongValue];
        return number > 0 ? number : -1;
    }
    if (![value isKindOfClass:NSString.class]) return -1;
    NSString *text = [(NSString *)value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!text.length) return -1;
    text = [text stringByReplacingOccurrencesOfString:@"," withString:@""];
    text = [text stringByReplacingOccurrencesOfString:@"，" withString:@""];
    double multiplier = 1;
    if ([text hasSuffix:@"万"] || [text hasSuffix:@"w"] || [text hasSuffix:@"W"]) { multiplier = 10000; text = [text substringToIndex:text.length - 1]; }
    else if ([text hasSuffix:@"亿"]) { multiplier = 100000000; text = [text substringToIndex:text.length - 1]; }
    else if ([text hasSuffix:@"k"] || [text hasSuffix:@"K"]) { multiplier = 1000; text = [text substringToIndex:text.length - 1]; }
    NSScanner *scanner = [NSScanner scannerWithString:text];
    double number = 0;
    if (![scanner scanDouble:&number] || scanner.isAtEnd == NO) return -1;
    long long result = (long long)llround(number * multiplier);
    return result > 0 ? result : -1;
}

static long long DKLiveInfoViewerCount(id room, NSUInteger depth) {
    if (!room || depth > 4) return -1;
    if ([room isKindOfClass:NSString.class] || [room isKindOfClass:NSData.class]) {
        id parsed = DKLiveInfoParsed(room);
        return parsed ? DKLiveInfoViewerCount(parsed, depth + 1) : -1;
    }
    for (NSString *key in @[@"realUserCount", @"onlineUserCount", @"userCount", @"user_count", @"userCountNumber",
                            @"user_count_str", @"userCountStr", @"onlineUserCountStr", @"onlineCountByIM",
                            @"audienceCount", @"roomViewerCount", @"viewerCount", @"onlineCount"]) {
        id raw = DKLiveInfoValue(room, key);
        if (!raw) continue;
        long long count = DKLiveInfoParseCount(raw);
        if (count > 0) return count;
    }
    if ([room isKindOfClass:NSArray.class]) {
        for (id item in (NSArray *)room) {
            long long count = DKLiveInfoViewerCount(item, depth + 1);
            if (count > 0) return count;
        }
    }
    for (NSString *key in @[@"stats", @"roomStats", @"roomInfo", @"roomData", @"rawData", @"data", @"room",
                            @"roomModel", @"rawRoom", @"rawHTSLiveRoomModel", @"room_info", @"info"]) {
        id nested = DKLiveInfoValue(room, key);
        if (!nested || nested == room) continue;
        long long count = DKLiveInfoViewerCount(nested, depth + 1);
        if (count > 0) return count;
    }
    return -1;
}

static NSString *DKLiveInfoCountLabel(long long count, BOOL compact) {
    if (count < 0) return nil;
    if (!compact || count < 10000) return [NSString stringWithFormat:@"%lld", count];
    double value = (double)count / 10000.0;
    const char *units[] = {"万", "亿"};
    unsigned unit = 0;
    while (value >= 9999.95 && unit < 1) { value /= 10000.0; unit++; }
    value = round(value * 10.0) / 10.0;
    return value == floor(value) ? [NSString stringWithFormat:@"%.0f%s", value, units[unit]]
                                 : [NSString stringWithFormat:@"%.1f%s", value, units[unit]];
}

static NSString *DKLiveInfoElapsedLabel(double start) {
    if (!(start > 0)) return nil;
    double now = NSDate.date.timeIntervalSince1970;
    double elapsed = now - start;
    if (!isfinite(elapsed) || elapsed < 0 || elapsed > 366 * 86400) return nil;
    unsigned long long seconds = (unsigned long long)elapsed;
    return [NSString stringWithFormat:@"%02llu:%02llu:%02llu", seconds / 3600, (seconds / 60) % 60, seconds % 60];
}

#pragma mark - 胶囊视图

@interface DKLiveInfoCapsuleView : UIView
@property(nonatomic, strong) UIImageView *viewerIcon;
@property(nonatomic, strong) UIImageView *durationIcon;
@property(nonatomic, strong) UILabel *viewerLabel;
@property(nonatomic, strong) UILabel *durationLabel;
@property(nonatomic, copy) NSString *viewerText;
@property(nonatomic, copy) NSString *elapsedText;
@property(nonatomic) BOOL showViewer;
@property(nonatomic) BOOL showDuration;
@property(nonatomic) CGFloat fontSize;
@property(nonatomic, strong) UIColor *textColor;
@property(nonatomic, strong) UIColor *backgroundTint;
@property(nonatomic) CGFloat backgroundOpacity;
- (void)applyStyle;
- (void)updateTexts;
@end

@implementation DKLiveInfoCapsuleView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.userInteractionEnabled = YES;
        self.clipsToBounds = YES;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        _viewerIcon = [[UIImageView alloc] initWithFrame:CGRectZero];
        _viewerIcon.contentMode = UIViewContentModeScaleAspectFit;
        _durationIcon = [[UIImageView alloc] initWithFrame:CGRectZero];
        _durationIcon.contentMode = UIViewContentModeScaleAspectFit;
        _viewerLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _viewerLabel.textAlignment = NSTextAlignmentLeft;
        _viewerLabel.numberOfLines = 1;
        _viewerLabel.adjustsFontSizeToFitWidth = YES;
        _viewerLabel.minimumScaleFactor = 0.75;
        _durationLabel = [[UILabel alloc] initWithFrame:CGRectZero];
        _durationLabel.textAlignment = NSTextAlignmentLeft;
        _durationLabel.numberOfLines = 1;
        _durationLabel.adjustsFontSizeToFitWidth = YES;
        _durationLabel.minimumScaleFactor = 0.75;
        [self addSubview:_viewerIcon];
        [self addSubview:_viewerLabel];
        [self addSubview:_durationIcon];
        [self addSubview:_durationLabel];
        self.isAccessibilityElement = YES;
        [self applyStyle];
    }
    return self;
}

- (void)applyStyle {
    self.fontSize = MAX(8, MIN(22, DKLiveInfoInteger(DKKeyLiveInfoFontSize, 12)));
    self.backgroundOpacity = MAX(0, MIN(100, DKLiveInfoInteger(DKKeyLiveInfoOpacity, 64))) / 100.0;
    self.textColor = DKLiveInfoColor(DKKeyLiveInfoTextColor, @"#FFFFFF");
    self.backgroundTint = DKLiveInfoColor(DKKeyLiveInfoBackgroundColor, @"#000000");
    UIFont *font = [UIFont monospacedDigitSystemFontOfSize:self.fontSize weight:UIFontWeightSemibold];
    self.viewerLabel.font = font;
    self.durationLabel.font = font;
    self.viewerLabel.textColor = self.textColor;
    self.durationLabel.textColor = self.textColor;
    UIImageSymbolConfiguration *configuration = [UIImageSymbolConfiguration configurationWithPointSize:MAX(7, self.fontSize - 1)
                                                                                               weight:UIImageSymbolWeightSemibold];
    self.viewerIcon.image = [UIImage systemImageNamed:@"person.2.fill" withConfiguration:configuration];
    self.durationIcon.image = [UIImage systemImageNamed:@"clock" withConfiguration:configuration];
    self.viewerIcon.tintColor = self.textColor;
    self.durationIcon.tintColor = self.textColor;
    self.backgroundColor = [self.backgroundTint colorWithAlphaComponent:self.backgroundOpacity];
    [self updateTexts];
    [self invalidateIntrinsicContentSize];
    [self setNeedsLayout];
}

- (void)updateTexts {
    self.showViewer = self.viewerText.length > 0;
    self.showDuration = self.elapsedText.length > 0;
    self.viewerLabel.text = self.showViewer ? self.viewerText : nil;
    self.durationLabel.text = self.showDuration ? self.elapsedText : nil;
    self.viewerLabel.hidden = !self.showViewer;
    self.viewerIcon.hidden = !self.showViewer;
    self.durationLabel.hidden = !self.showDuration;
    self.durationIcon.hidden = !self.showDuration;
    NSMutableArray *parts = [NSMutableArray array];
    if (self.showViewer) [parts addObject:[@"在线人数 " stringByAppendingString:self.viewerText]];
    if (self.showDuration) [parts addObject:[@"开播时长 " stringByAppendingString:self.elapsedText]];
    self.accessibilityLabel = [parts componentsJoinedByString:@"，"];
    [self invalidateIntrinsicContentSize];
    [self setNeedsLayout];
}

- (CGFloat)iconSize { return MAX(10, MIN(18, self.fontSize + 1)); }

- (CGSize)sizeThatFits:(CGSize)size {
    CGFloat height = MAX(26, ceil(self.fontSize + 12));
    CGFloat width = 9;
    CGSize maxLabel = CGSizeMake(260, height);
    if (self.showViewer) {
        width += [self iconSize] + 4;
        CGSize labelSize = [self.viewerLabel sizeThatFits:maxLabel];
        width += MIN(maxLabel.width, ceil(labelSize.width));
    }
    if (self.showViewer && self.showDuration) width += 8;
    if (self.showDuration) {
        width += [self iconSize] + 4;
        CGSize labelSize = [self.durationLabel sizeThatFits:maxLabel];
        width += MIN(maxLabel.width, ceil(labelSize.width));
    }
    width += 9;
    return CGSizeMake(MAX(36, ceil(width)), height);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat height = self.bounds.size.height;
    CGFloat icon = [self iconSize];
    CGFloat x = 9;
    CGFloat iconY = round((height - icon) * 0.5);
    if (self.showViewer) {
        self.viewerIcon.frame = CGRectMake(x, iconY, icon, icon);
        x += icon + 4;
        CGFloat available = MAX(0, self.bounds.size.width - x - 9 - (self.showDuration ? (8 + icon + 4) : 0));
        CGSize labelSize = [self.viewerLabel sizeThatFits:CGSizeMake(260, height)];
        CGFloat labelWidth = MIN(ceil(labelSize.width), MAX(0, available));
        self.viewerLabel.frame = CGRectMake(x, 0, labelWidth, height);
        x += labelWidth;
    }
    if (self.showViewer && self.showDuration) x += 8;
    if (self.showDuration) {
        self.durationIcon.frame = CGRectMake(x, iconY, icon, icon);
        x += icon + 4;
        CGFloat available = MAX(0, self.bounds.size.width - x - 9);
        CGSize labelSize = [self.durationLabel sizeThatFits:CGSizeMake(260, height)];
        CGFloat labelWidth = MIN(ceil(labelSize.width), available);
        self.durationLabel.frame = CGRectMake(x, 0, labelWidth, height);
    }
    self.layer.cornerRadius = height * 0.5;
}

@end
#pragma mark - 直播间状态与浮层

static BOOL DKLiveInfoRoomAPIAvailable(Class cls) {
    if (!cls) return NO;
    Method initialize = class_getInstanceMethod(cls, NSSelectorFromString(@"initWithRoomID:"));
    Method fetch = class_getInstanceMethod(cls, NSSelectorFromString(@"fetchRoomInfoWithRoomID:completion:"));
    if (!initialize || !fetch) return NO;
    NSMethodSignature *initSig = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(initialize)];
    NSMethodSignature *fetchSig = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(fetch)];
    if (initSig.numberOfArguments != 3 || strcmp(initSig.methodReturnType, "@") != 0) return NO;
    if (strcmp([initSig getArgumentTypeAtIndex:2], "@") != 0) return NO;
    if (fetchSig.numberOfArguments != 4 || strcmp(fetchSig.methodReturnType, "v") != 0) return NO;
    if (strcmp([fetchSig getArgumentTypeAtIndex:2], "@") != 0) return NO;
    return [fetchSig getArgumentTypeAtIndex:3][0] == '@';
}

static void DKLiveInfoToast(UIViewController *owner, NSString *title) {
    UIWindowScene *scene = owner.viewIfLoaded.window.windowScene;
    if (!scene || !title.length) return;
    DKPromptContent *content = [DKPromptContent new];
    content.icon = [UIImage systemImageNamed:@"checkmark"];
    content.title = title;
    content.capsule = YES;
    content.tone = DKPromptToneSuccess;
    DKPromptDismissOwner(@"live_info", scene);
    DKPromptPostResult(content, scene, @"live_info");
}

@interface DKLiveInfoState : NSObject <UIGestureRecognizerDelegate>
@property(nonatomic, weak) UIViewController *owner;
@property(nonatomic, strong) DKLiveInfoCapsuleView *capsule;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, strong) id request;
@property(nonatomic, copy) NSString *roomID;
@property(nonatomic) double start;
@property(nonatomic) long long viewerCount;
@property(nonatomic) double lastRequest;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) NSUInteger attempts;
@property(nonatomic) BOOL active;
@property(nonatomic) BOOL dragging;
@property(nonatomic) CGPoint dragOrigin;
@property(nonatomic) CGSize dragBounds;
@property(nonatomic, strong) UIPanGestureRecognizer *pan;
@property(nonatomic, strong) UILongPressGestureRecognizer *hold;
- (void)refresh;
- (void)stop;
- (void)applySettings;
@end

@implementation DKLiveInfoState

- (void)dealloc {
    [_timer invalidate];
    [_capsule removeFromSuperview];
}

- (NSString *)positionPrefix {
    UIView *root = self.owner.viewIfLoaded;
    return CGRectGetWidth(root.bounds) > CGRectGetHeight(root.bounds) ? @"landscape" : @"portrait";
}

- (BOOL)pinned {
    return [[NSUserDefaults standardUserDefaults] boolForKey:[kDKLiveInfoPinnedPrefix stringByAppendingString:self.positionPrefix]];
}

- (void)setPinned:(BOOL)pinned {
    [[NSUserDefaults standardUserDefaults] setBool:pinned forKey:[kDKLiveInfoPinnedPrefix stringByAppendingString:self.positionPrefix]];
}

- (CGRect)available {
    UIView *root = self.owner.viewIfLoaded;
    CGRect bounds = root.bounds;
    if (root.window) bounds = CGRectIntersection(bounds, [root convertRect:root.window.bounds fromView:root.window]);
    return CGRectIsNull(bounds) ? CGRectZero : CGRectInset(bounds, 6, 6);
}

- (void)updateInteraction {
    BOOL pinned = self.pinned;
    if (pinned) self.dragging = NO;
    self.pan.enabled = !pinned;
    self.capsule.accessibilityHint = pinned ? @"位置已固定，长按取消固定" : @"拖动调整位置，长按固定";
}

- (void)savePosition {
    if (!self.capsule) return;
    CGRect available = [self available];
    CGSize size = self.capsule.bounds.size;
    if (available.size.width <= 0 || available.size.height <= 0) return;
    CGFloat x = (self.capsule.frame.origin.x - available.origin.x) / MAX(1, available.size.width - size.width);
    CGFloat y = (self.capsule.frame.origin.y - available.origin.y) / MAX(1, available.size.height - size.height);
    NSString *prefix = [kDKLiveInfoPosPrefix stringByAppendingString:self.positionPrefix];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setDouble:MAX(0, MIN(1, x)) forKey:[prefix stringByAppendingString:@".x"]];
    [defaults setDouble:MAX(0, MIN(1, y)) forKey:[prefix stringByAppendingString:@".y"]];
}

- (void)removeCapsule {
    self.dragging = NO;
    [self.capsule removeFromSuperview];
    self.capsule = nil;
    self.pan = nil;
    self.hold = nil;
}

- (void)stop {
    self.generation++;
    [self.timer invalidate];
    self.timer = nil;
    self.request = nil;
    [self removeCapsule];
}

- (void)place {
    UIView *root = self.owner.viewIfLoaded;
    if (!root || !self.capsule || self.dragging) return;
    CGRect available = [self available];
    if (CGRectIsNull(available) || available.size.width < 36 || available.size.height < 24) {
        self.capsule.hidden = YES;
        return;
    }
    CGSize size = [self.capsule sizeThatFits:CGSizeMake(available.size.width, available.size.height)];
    size.width = MIN(ceil(size.width), available.size.width);
    if (size.width < 32 || available.size.height < size.height) {
        self.capsule.hidden = YES;
        return;
    }
    self.capsule.hidden = NO;
    NSString *prefix = [kDKLiveInfoPosPrefix stringByAppendingString:self.positionPrefix];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSNumber *savedX = [defaults objectForKey:[prefix stringByAppendingString:@".x"]];
    NSNumber *savedY = [defaults objectForKey:[prefix stringByAppendingString:@".y"]];
    CGFloat px = CGRectGetMidX(available) - size.width / 2.0;
    CGFloat py = available.origin.y + (available.size.height - size.height) * ([self.positionPrefix isEqualToString:@"portrait"] ? 0.24 : 0.18);
    if ([savedX isKindOfClass:NSNumber.class] && [savedY isKindOfClass:NSNumber.class]) {
        px = available.origin.x + MAX(0, MIN(1, savedX.doubleValue)) * MAX(0, available.size.width - size.width);
        py = available.origin.y + MAX(0, MIN(1, savedY.doubleValue)) * MAX(0, available.size.height - size.height);
    }
    py = MAX(CGRectGetMinY(available), MIN(py, CGRectGetMaxY(available) - size.height));
    CGRect frame = CGRectMake(round(px), round(py), size.width, size.height);
    if (!CGRectEqualToRect(self.capsule.frame, frame)) self.capsule.frame = frame;
    if (self.capsule.superview != root) [root addSubview:self.capsule];
    if (root.subviews.lastObject != self.capsule) [root bringSubviewToFront:self.capsule];
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    UIView *root = self.owner.viewIfLoaded;
    if (self.pinned || !self.active || !self.capsule || !root.window) { self.dragging = NO; return; }
    CGRect available = [self available];
    if (pan.state == UIGestureRecognizerStateBegan) {
        self.dragging = YES;
        self.dragOrigin = self.capsule.frame.origin;
        self.dragBounds = root.bounds.size;
    }
    if (!CGSizeEqualToSize(self.dragBounds, root.bounds.size)) { self.dragging = NO; [self place]; return; }
    CGPoint translation = [pan translationInView:root];
    CGSize size = self.capsule.bounds.size;
    CGFloat x = MAX(CGRectGetMinX(available), MIN(self.dragOrigin.x + translation.x, CGRectGetMaxX(available) - size.width));
    CGFloat y = MAX(CGRectGetMinY(available), MIN(self.dragOrigin.y + translation.y, CGRectGetMaxY(available) - size.height));
    self.capsule.frame = CGRectMake(x, y, size.width, size.height);
    if (pan.state == UIGestureRecognizerStateEnded) {
        [self savePosition];
        self.dragging = NO;
        [self place];
    } else if (pan.state == UIGestureRecognizerStateCancelled || pan.state == UIGestureRecognizerStateFailed) {
        self.dragging = NO;
        [self place];
    }
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture != self.hold || gesture.state != UIGestureRecognizerStateBegan || !self.capsule || self.dragging) return;
    BOOL pinned = !self.pinned;
    if (pinned) [self savePosition];
    self.pinned = pinned;
    [self updateInteraction];
    UIImpactFeedbackGenerator *generator = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [generator impactOccurred];
    DKLiveInfoToast(self.owner, pinned ? @"位置已固定，长按可取消" : @"已取消固定，可拖动调整");
}

- (void)ensureCapsuleInRoot:(UIView *)root {
    if (self.capsule) return;
    DKLiveInfoCapsuleView *capsule = [[DKLiveInfoCapsuleView alloc] initWithFrame:CGRectZero];
    [capsule applyStyle];
    self.capsule = capsule;
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    pan.maximumNumberOfTouches = 1;
    pan.delegate = self;
    self.pan = pan;
    [capsule addGestureRecognizer:pan];
    UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
    hold.minimumPressDuration = 0.4;
    hold.allowableMovement = 12;
    hold.delegate = self;
    hold.cancelsTouchesInView = YES;
    self.hold = hold;
    [capsule addGestureRecognizer:hold];
    [self updateInteraction];
    [root addSubview:capsule];
}

- (void)applySettings {
    if (!self.capsule) return;
    [self.capsule applyStyle];
    [self place];
}

- (BOOL)needsFetch {
    BOOL viewers = DKPrefBool(DKKeyLiveInfoViewers);
    BOOL duration = DKPrefBool(DKKeyLiveInfoDuration);
    if (viewers && self.viewerCount <= 0) return YES;
    if (duration && self.start <= 0) return YES;
    return NO;
}

- (void)fetchStart {
    if (self.request || self.attempts >= 3 || !self.roomID.length) return;
    if (self.lastRequest > 0 && CACurrentMediaTime() - self.lastRequest < 10) return;
    Class cls = NSClassFromString(@"HTSLiveRoomAPI");
    if (!DKLiveInfoRoomAPIAvailable(cls)) return;
    long long roomValue = self.roomID.longLongValue;
    if (roomValue <= 0) return;
    NSNumber *room = @(roomValue);
    SEL initSelector = NSSelectorFromString(@"initWithRoomID:");
    SEL fetchSelector = NSSelectorFromString(@"fetchRoomInfoWithRoomID:completion:");
    id api = ((id (*)(id, SEL, NSNumber *))objc_msgSend)([cls alloc], initSelector, room);
    if (!api) return;
    self.request = api;
    self.attempts++;
    self.lastRequest = CACurrentMediaTime();
    NSUInteger generation = self.generation;
    NSString *identifier = self.roomID;
    __weak typeof(self) weakSelf = self;
    __weak id weakAPI = api;
    void (^completion)(id, id, id) = ^(id result, __unused id serverTime, id error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            DKLiveInfoState *state = weakSelf;
            if (!state || !weakAPI || state.request != weakAPI || state.generation != generation ||
                ![state.roomID isEqualToString:identifier] || !state.active) return;
            state.request = nil;
            if (!error) {
                id roomObject = DKLiveInfoRoomFrom(result, 0) ?: result;
                double start = DKLiveInfoRoomStart(roomObject, identifier, 0);
                if (start > 0) state.start = start;
                long long count = DKLiveInfoViewerCount(roomObject, 0);
                if (count > 0) state.viewerCount = count;
            }
            [state refresh];
        });
    };
    ((void (*)(id, SEL, NSNumber *, id))objc_msgSend)(api, fetchSelector, room, completion);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        DKLiveInfoState *state = weakSelf;
        if (state && state.generation == generation && weakAPI && state.request == weakAPI) {
            state.request = nil;
            [state refresh];
        }
    });
}

- (void)refresh {
    if (!self.active || !DKLiveInfoAnyEnabled()) {
        if (self.timer || self.capsule || self.request) [self stop];
        return;
    }
    UIView *root = self.owner.viewIfLoaded;
    BOOL visible = root.window && !root.hidden && root.alpha > 0.01 &&
                   UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    if (!visible) { [self stop]; return; }

    id room = DKLiveInfoRoomFrom(self.owner, 0);
    NSString *identifier = DKLiveInfoRoomIdentifier(room);
    if (![identifier isEqualToString:self.roomID]) {
        self.generation++;
        self.request = nil;
        self.roomID = identifier;
        self.start = 0;
        self.viewerCount = -1;
        self.attempts = 0;
        self.lastRequest = 0;
    }
    if (identifier.length) {
        double start = DKLiveInfoRoomStart(room, identifier, 0);
        if (start > 0) self.start = start;
        long long count = DKLiveInfoViewerCount(room, 0);
        if (count > 0) self.viewerCount = count;
    }

    [self ensureCapsuleInRoot:root];
    [self.capsule applyStyle];
    NSString *viewerText = nil;
    if (DKPrefBool(DKKeyLiveInfoViewers) && self.viewerCount > 0) {
        viewerText = DKLiveInfoCountLabel(self.viewerCount, DKPrefInteger(DKKeyLiveInfoCountFormat) == 0);
    }
    NSString *elapsedText = nil;
    if (DKPrefBool(DKKeyLiveInfoDuration) && self.start > 0) {
        elapsedText = DKLiveInfoElapsedLabel(self.start);
    }
    self.capsule.viewerText = viewerText;
    self.capsule.elapsedText = elapsedText;
    [self.capsule updateTexts];
    BOOL hasText = viewerText.length > 0 || elapsedText.length > 0;
    if (hasText) {
        [self place];
    } else {
        self.capsule.hidden = YES;
        [self place];
        if (self.capsule) self.capsule.hidden = YES;
    }
    if (identifier.length && [self needsFetch]) [self fetchStart];

    if (!self.timer) {
        __weak typeof(self) weakSelf = self;
        self.timer = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
            DKLiveInfoState *state = weakSelf;
            if (state) [state refresh];
            else [timer invalidate];
        }];
        self.timer.tolerance = 0.1;
        [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
    }
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    if (gestureRecognizer == self.pan) return !self.pinned && !self.dragging;
    if (gestureRecognizer == self.hold) return !self.dragging;
    return YES;
}

@end

#pragma mark - 激活与设置刷新

static DKLiveInfoState *DKLiveInfoStateForOwner(UIViewController *owner, BOOL create) {
    DKLiveInfoState *state = objc_getAssociatedObject(owner, kDKLiveInfoStateKey);
    if (!state && create) {
        state = [DKLiveInfoState new];
        state.owner = owner;
        objc_setAssociatedObject(owner, kDKLiveInfoStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!gDKLiveInfoOwners) gDKLiveInfoOwners = [NSHashTable weakObjectsHashTable];
        [gDKLiveInfoOwners addObject:owner];
    }
    return state;
}

static void DKLiveInfoActivate(UIViewController *owner) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKLiveInfoActivate(owner); }); return; }
    if (!owner || !DKLiveInfoAnyEnabled()) return;
    DKLiveInfoState *state = DKLiveInfoStateForOwner(owner, YES);
    state.active = YES;
    [state refresh];
}

static void DKLiveInfoDeactivate(UIViewController *owner) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKLiveInfoDeactivate(owner); }); return; }
    DKLiveInfoState *state = DKLiveInfoStateForOwner(owner, NO);
    if (!state) return;
    state.active = NO;
    [state stop];
}

static void DKLiveInfoRefreshAll(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKLiveInfoRefreshAll(); }); return; }
    for (UIViewController *owner in gDKLiveInfoOwners.allObjects) {
        DKLiveInfoState *state = DKLiveInfoStateForOwner(owner, NO);
        if (!state) continue;
        if (!DKLiveInfoAnyEnabled()) {
            state.active = NO;
            [state stop];
        } else if (state.active || (owner.viewIfLoaded.window && [owner isKindOfClass:NSClassFromString(@"IESLiveAudienceViewController")])) {
            state.active = YES;
            [state applySettings];
            [state refresh];
        }
    }
}

static void DKLiveInfoResetPosition(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    for (NSString *orientation in @[@"portrait", @"landscape"]) {
        for (NSString *axis in @[@"x", @"y"]) [defaults removeObjectForKey:[[kDKLiveInfoPosPrefix stringByAppendingString:orientation] stringByAppendingFormat:@".%@", axis]];
        [defaults removeObjectForKey:[kDKLiveInfoPinnedPrefix stringByAppendingString:orientation]];
    }
    for (UIViewController *owner in gDKLiveInfoOwners.allObjects) {
        DKLiveInfoState *state = DKLiveInfoStateForOwner(owner, NO);
        if (!state) continue;
        [state updateInteraction];
        [state place];
    }
}
#pragma mark - 动态 Hook

static void DKLiveInfoHookMethod(NSString *name, const char *arguments, NSInteger transition) {
    Class cls = NSClassFromString(@"IESLiveAudienceViewController");
    SEL selector = NSSelectorFromString(name);
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    if (!method || [gDKLiveInfoHooks containsObject:name]) return;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.methodReturnType[0] != 'v' || signature.numberOfArguments != strlen(arguments) + 2) return;
    for (NSUInteger i = 0; arguments[i]; i++) {
        const char *actual = [signature getArgumentTypeAtIndex:i + 2];
        if (arguments[i] == 'B') {
            if (actual[0] != 'B' && actual[0] != 'c' && actual[0] != 'C') return;
        } else if (actual[0] != arguments[i]) {
            return;
        }
    }
    __block IMP original = NULL;
    void (^perform)(UIViewController *, id, BOOL, unsigned long long) = ^(UIViewController *owner, id object, BOOL flag, unsigned long long type) {
        if (transition < 0) DKLiveInfoDeactivate(owner);
        else if (transition > 0) DKLiveInfoActivate(owner);
        if (!strcmp(arguments, "B")) ((void (*)(id, SEL, BOOL))original)(owner, selector, flag);
        else if (!strcmp(arguments, "@Q")) ((void (*)(id, SEL, id, unsigned long long))original)(owner, selector, object, type);
        else if (!strcmp(arguments, "@")) ((void (*)(id, SEL, id))original)(owner, selector, object);
        else ((void (*)(id, SEL))original)(owner, selector);
        if (transition == 0 && NSThread.isMainThread) {
            DKLiveInfoState *state = DKLiveInfoStateForOwner(owner, NO);
            if (state && state.active) {
                if (!state.capsule) [state refresh];
                else [state place];
            }
        } else if (transition > 0 && NSThread.isMainThread) {
            DKLiveInfoState *state = DKLiveInfoStateForOwner(owner, NO);
            if (state && state.active) [state refresh];
        }
    };
    IMP replacement;
    if (!strcmp(arguments, "B")) replacement = imp_implementationWithBlock(^(UIViewController *owner, BOOL flag) { perform(owner, nil, flag, 0); });
    else if (!strcmp(arguments, "@Q")) replacement = imp_implementationWithBlock(^(UIViewController *owner, id object, unsigned long long type) { perform(owner, object, NO, type); });
    else if (!strcmp(arguments, "@")) replacement = imp_implementationWithBlock(^(UIViewController *owner, id object) { perform(owner, object, NO, 0); });
    else replacement = imp_implementationWithBlock(^(UIViewController *owner) { perform(owner, nil, NO, 0); });
    IMP previous = method_getImplementation(method);
    if (class_addMethod(cls, selector, replacement, method_getTypeEncoding(method))) {
        original = previous;
    } else {
        original = method_setImplementation(method, replacement);
    }
    [gDKLiveInfoHooks addObject:name];
}

static void DKLiveInfoInstallKnown(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKLiveInfoInstallKnown(); }); return; }
    if (gDKLiveInfoInstalling) return;
    gDKLiveInfoInstalling = YES;
    if (!gDKLiveInfoHooks) gDKLiveInfoHooks = [NSMutableSet new];
    if (NSClassFromString(@"IESLiveAudienceViewController")) {
        DKLiveInfoHookMethod(@"viewWillAppear:", "B", 1);
        DKLiveInfoHookMethod(@"viewDidAppear:", "B", 1);
        DKLiveInfoHookMethod(@"viewDidLayoutSubviews", "", 0);
        DKLiveInfoHookMethod(@"roomDidBecomeActive:", "@", 1);
        DKLiveInfoHookMethod(@"roomWillEnterForeground:", "@", 1);
        DKLiveInfoHookMethod(@"didEnterRoom:", "@", 1);
        DKLiveInfoHookMethod(@"roomDidEnterBackground:", "@", -1);
        DKLiveInfoHookMethod(@"viewWillDisappear:", "B", -1);
        DKLiveInfoHookMethod(@"viewDidDisappear:", "B", -1);
        DKLiveInfoHookMethod(@"roomWillResignActive:", "@", -1);
        DKLiveInfoHookMethod(@"onStartLeaveRoomAnimation", "", -1);
        DKLiveInfoHookMethod(@"didCloseRoom:closeType:", "@Q", -1);
    }
    gDKLiveInfoInstalling = NO;
}

static void DKLiveInfoDeferredInstall(NSUInteger remaining) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKLiveInfoDeferredInstall(remaining); }); return; }
    if (NSClassFromString(@"IESLiveAudienceViewController")) {
        DKLiveInfoInstallKnown();
        return;
    }
    if (remaining == 0) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        DKLiveInfoDeferredInstall(remaining - 1);
    });
}

static void DKLiveInfoSettingsChanged(void) {
    DKLiveInfoInstallKnown();
    DKLiveInfoRefreshAll();
}

#pragma mark - 设置

%ctor {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            DKLiveInfoDeferredInstall(6);
        });
    });

    DKSettingsRegister(DKKeyLiveInfoViewers, ^AWESettingItemModel *{
        return DKSettingsOnChange(DKMakeSwitch(DKKeyLiveInfoViewers, @"显示在线人数",
            @"在直播间内显示当前在线人数胶囊；人数来自房间对象可读取的在线字段，读取不到时尝试请求房间信息。"), ^{
            DKLiveInfoSettingsChanged();
        });
    });
    DKSettingsRegister(DKKeyLiveInfoDuration, ^AWESettingItemModel *{
        return DKSettingsOnChange(DKMakeSwitch(DKKeyLiveInfoDuration, @"显示开播时长",
            @"在直播间内显示本场开播时长，每秒刷新；依据房间返回的开播时间计算，不影响直播卡片。"), ^{
            DKLiveInfoSettingsChanged();
        });
    });
    DKSettingsRegister(DKKeyLiveInfoCountFormat, ^AWESettingItemModel *{
        return DKSettingsOnChange(DKMakeChoice(DKKeyLiveInfoCountFormat, @"人数格式", @[ @"简洁 · 1.2万", @"完整 · 12345" ]), ^{
            DKLiveInfoSettingsChanged();
        });
    });
    DKSettingsRegister(DKKeyLiveInfoOpacity, ^AWESettingItemModel *{
        return DKSettingsOnChange(DKMakeRangeSlider(DKKeyLiveInfoOpacity, @"胶囊不透明度",
            @"0% 完全透明，100% 完全不透明。", 0, 100, 64, ^(__unused NSInteger value) {
                DKLiveInfoSettingsChanged();
            }), ^{
                DKLiveInfoSettingsChanged();
            });
    });
    DKSettingsRegister(DKKeyLiveInfoFontSize, ^AWESettingItemModel *{
        return DKSettingsOnChange(DKMakeRangeSlider(DKKeyLiveInfoFontSize, @"文字大小",
            @"8–22 pt。", 8, 22, 12, ^(__unused NSInteger value) {
                DKLiveInfoSettingsChanged();
            }), ^{
                DKLiveInfoSettingsChanged();
            });
    });
    DKSettingsRegister(DKKeyLiveInfoTextColor, ^AWESettingItemModel *{
        DKColorSample *sample = [DKColorSample new];
        sample.text = @"1.2万 · 00:12:34";
        return DKSettingsOnChange(DKMakeColorPicker(DKKeyLiveInfoTextColor, @"文字颜色", sample), ^{
            DKLiveInfoSettingsChanged();
        });
    });
    DKSettingsRegister(DKKeyLiveInfoBackgroundColor, ^AWESettingItemModel *{
        DKColorSample *sample = [DKColorSample new];
        sample.text = @"1.2万 · 00:12:34";
        return DKSettingsOnChange(DKMakeColorPicker(DKKeyLiveInfoBackgroundColor, @"胶囊底色", sample), ^{
            DKLiveInfoSettingsChanged();
        });
    });
    DKSettingsRegister(DKKeyLiveInfoReset, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeAction(DKKeyLiveInfoReset, @"恢复默认位置", @"重置横屏和竖屏的胶囊位置及固定状态",
            ^(__unused AWESettingItemModel *sender, __unused UIViewController *presenter) {
                DKLiveInfoResetPosition();
                DKSettingsReloadCurrentPage();
            });
        return DKSettingsWithoutBackup(DKSettingsMarkDestructive(item));
    });
}
