//
//  DKLiveInfo.xm
//  DYKiller / DYveil
//
//  功能：直播信息公共能力 —— 房间字段读取、液态玻璃胶囊、直播间浮层。
//  参考 DY778（MIT）的 DY778LiveInfo / DY778LiveClock 与 dyyytest 的直播信息胶囊实现。
//

#import "DKLiveInfo.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DKPrompt.h"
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

BOOL DKLiveInfoViewersEnabled(void) { return DKPrefBool(DKKeyLiveInfoViewers); }
BOOL DKLiveInfoCardDurationEnabled(void) { return DKPrefBool(DKKeyLiveInfoCardDuration); }
BOOL DKLiveInfoDurationEnabled(void) { return DKPrefBool(DKKeyLiveInfoDuration); }
BOOL DKLiveInfoAnyCardEnabled(void) { return DKLiveInfoViewersEnabled() || DKLiveInfoCardDurationEnabled(); }
BOOL DKLiveInfoAnyInRoomEnabled(void) { return DKLiveInfoDurationEnabled(); }

NSInteger DKLiveInfoInteger(NSString *key, NSInteger fallback) {
    id raw = [[NSUserDefaults standardUserDefaults] objectForKey:key];
    return raw ? DKPrefInteger(key) : fallback;
}

NSInteger DKLiveInfoCountFormat(void) { return DKLiveInfoInteger(DKKeyLiveInfoCountFormat, 1) == 0 ? 0 : 1; }
NSInteger DKLiveInfoGlassStyle(void) { return DKLiveInfoInteger(DKKeyLiveInfoGlassStyle, 0) == 1 ? 1 : 0; }
NSInteger DKLiveInfoRefreshInterval(void) {
    NSInteger value = DKLiveInfoInteger(DKKeyLiveInfoRefresh, 3);
    return MAX(2, MIN(10, value));
}

#pragma mark - 房间字段读取

id DKLiveInfoValue(id object, NSString *key) {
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

NSString *DKLiveInfoRoomIdentifier(id room) {
    for (NSString *key in @[@"roomID", @"roomId", @"room_id", @"liveRoomID", @"idStr", @"id_str", @"id"]) {
        NSString *identifier = DKLiveInfoIdentifierString(DKLiveInfoValue(room, key));
        if (identifier.length) return identifier;
    }
    return nil;
}

id DKLiveInfoRoomFrom(id object, NSUInteger depth) {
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
                            @"liveRoomModel", @"roomService", @"roomConfig", @"previewRoomService",
                            @"pageContext", @"model", @"viewModel", @"prestreamModel", @"cellRoom",
                            @"roomInfoModel", @"roomConfigModel", @"previewModel"]) {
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

double DKLiveInfoRoomStart(id room, NSString *roomID, NSUInteger depth) {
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
                            @"data", @"room_info", @"roomInfo", @"liveRoom", @"rooms", @"roomData", @"stats",
                            @"roomInfoModel", @"rawData"]) {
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

long long DKLiveInfoViewerCount(id room, NSUInteger depth) {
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
                            @"roomModel", @"rawRoom", @"rawHTSLiveRoomModel", @"room_info", @"info",
                            @"roomInfoModel"]) {
        id nested = DKLiveInfoValue(room, key);
        if (!nested || nested == room) continue;
        long long count = DKLiveInfoViewerCount(nested, depth + 1);
        if (count > 0) return count;
    }
    return -1;
}

NSString *DKLiveInfoCountLabel(long long count) {
    if (count <= 0) return nil;
    BOOL compact = DKLiveInfoCountFormat() == 0;
    if (!compact || count < 10000) {
        NSNumberFormatter *formatter = [[NSNumberFormatter alloc] init];
        formatter.numberStyle = NSNumberFormatterDecimalStyle;
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
        return [formatter stringFromNumber:@(count)] ?: [NSString stringWithFormat:@"%lld", count];
    }
    double value = (double)count / 10000.0;
    const char *units[] = {"万", "亿"};
    unsigned unit = 0;
    while (value >= 9999.95 && unit < 1) { value /= 10000.0; unit++; }
    value = round(value * 10.0) / 10.0;
    return value == floor(value) ? [NSString stringWithFormat:@"%.0f%s", value, units[unit]]
                                 : [NSString stringWithFormat:@"%.1f%s", value, units[unit]];
}

NSString *DKLiveInfoElapsedLabel(double start) {
    if (!(start > 0)) return nil;
    double now = NSDate.date.timeIntervalSince1970;
    double elapsed = now - start;
    if (!isfinite(elapsed) || elapsed < 0 || elapsed > 366 * 86400) return nil;
    unsigned long long seconds = (unsigned long long)elapsed;
    return [NSString stringWithFormat:@"%02llu:%02llu:%02llu", seconds / 3600, (seconds / 60) % 60, seconds % 60];
}

BOOL DKLiveInfoRoomAPIAvailable(Class cls) {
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

#pragma mark - 液态玻璃胶囊

@interface DKLiveGlassPillView ()
@property (nonatomic, strong) UIColor *dotColor;
@end

@implementation DKLiveGlassPillView

- (instancetype)initWithDotColor:(UIColor *)dotColor {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.backgroundColor = UIColor.clearColor;
        self.clipsToBounds = YES;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 0.8;
        self.userInteractionEnabled = NO;
        _dotColor = dotColor;
        _effectView = [[UIVisualEffectView alloc] initWithFrame:CGRectZero];
        _effectView.userInteractionEnabled = NO;
        [self addSubview:_effectView];
        _tintView = [[UIView alloc] initWithFrame:CGRectZero];
        _tintView.userInteractionEnabled = NO;
        [self addSubview:_tintView];
        _dotView = [[UIView alloc] initWithFrame:CGRectZero];
        _dotView.backgroundColor = dotColor;
        _dotView.layer.cornerRadius = 4.0;
        _dotView.userInteractionEnabled = NO;
        [self addSubview:_dotView];
        _label = [[UILabel alloc] initWithFrame:CGRectZero];
        _label.textColor = UIColor.whiteColor;
        _label.layer.shadowColor = UIColor.blackColor.CGColor;
        _label.layer.shadowOpacity = 0.55;
        _label.layer.shadowRadius = 2.0;
        _label.layer.shadowOffset = CGSizeMake(0.0, 0.5);
        _label.layer.masksToBounds = NO;
        _label.textAlignment = NSTextAlignmentLeft;
        _label.numberOfLines = 1;
        _label.adjustsFontSizeToFitWidth = YES;
        _label.minimumScaleFactor = 0.75;
        _label.userInteractionEnabled = NO;
        [self addSubview:_label];
        [self applyStyle];
    }
    return self;
}

- (void)applyStyle {
    CGFloat fontSize = MAX(11, MIN(22, DKLiveInfoInteger(DKKeyLiveInfoFontSize, 15)));
    CGFloat opacity = MAX(0, MIN(100, DKLiveInfoInteger(DKKeyLiveInfoOpacity, 100))) / 100.0;
    NSInteger style = DKLiveInfoGlassStyle();
    self.label.font = [UIFont monospacedDigitSystemFontOfSize:fontSize weight:UIFontWeightSemibold];
    self.label.textColor = UIColor.whiteColor;
    self.dotView.backgroundColor = self.dotColor;
    // 参考 Instagram 底栏的深色烟熏液态玻璃：统一深色外观 + 深色染色，保证白色文字在亮画面也清晰。
    self.effectView.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    if (@available(iOS 26.0, *)) {
        BOOL clear = style == 0;
        UIGlassEffect *effect = [UIGlassEffect effectWithStyle:clear ? UIGlassEffectStyleClear : UIGlassEffectStyleRegular];
        effect.interactive = NO;
        effect.tintColor = [UIColor colorWithRed:10.0 / 255.0 green:10.0 / 255.0 blue:14.0 / 255.0
                                           alpha:(clear ? 0.28 : 0.16) * opacity];
        self.effectView.effect = effect;
        self.tintView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:(clear ? 0.10 : 0.08) * opacity];
    } else {
        UIBlurEffect *effect = [UIBlurEffect effectWithStyle:style == 0
            ? UIBlurEffectStyleSystemUltraThinMaterialDark : UIBlurEffectStyleSystemMaterialDark];
        self.effectView.effect = effect;
        self.tintView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:(style == 0 ? 0.18 : 0.12) * opacity];
    }
    self.effectView.alpha = MAX(0.2, opacity);
    self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.26].CGColor;
    [self invalidateIntrinsicContentSize];
    [self setNeedsLayout];
}

- (void)setText:(NSString *)text {
    _text = [text copy];
    self.label.text = text;
    self.hidden = text.length == 0;
    self.accessibilityLabel = text;
    [self invalidateIntrinsicContentSize];
    [self setNeedsLayout];
}

- (CGFloat)fontSize { return self.label.font.pointSize > 0 ? self.label.font.pointSize : 15.0; }

- (CGSize)sizeThatFits:(CGSize)size {
    CGFloat fontSize = [self fontSize];
    CGFloat height = ceil(fontSize + 18.0);
    CGSize labelSize = [self.label sizeThatFits:CGSizeMake(320, height)];
    CGFloat width = 12.0 + 8.0 + 7.0 + ceil(labelSize.width) + 14.0;
    return CGSizeMake(MAX(72.0, width), height);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.effectView.frame = self.bounds;
    self.tintView.frame = self.bounds;
    CGFloat height = self.bounds.size.height;
    self.dotView.frame = CGRectMake(12.0, round((height - 8.0) * 0.5), 8.0, 8.0);
    self.label.frame = CGRectMake(27.0, 0, MAX(0, self.bounds.size.width - 27.0 - 14.0), height);
    self.layer.cornerRadius = height * 0.5;
}

@end

@implementation DKLiveInfoOverlayView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.clearColor;
        self.userInteractionEnabled = NO;
        UIColor *red = [UIColor colorWithRed:1.0 green:0.27 blue:0.23 alpha:1.0];
        UIColor *green = [UIColor colorWithRed:0.20 green:0.84 blue:0.29 alpha:1.0];
        _durationPill = [[DKLiveGlassPillView alloc] initWithDotColor:red];
        _viewerPill = [[DKLiveGlassPillView alloc] initWithDotColor:green];
        [self addSubview:_durationPill];
        [self addSubview:_viewerPill];
    }
    return self;
}

- (void)applyStyle {
    [self.durationPill applyStyle];
    [self.viewerPill applyStyle];
    [self invalidateIntrinsicContentSize];
    [self setNeedsLayout];
}

- (void)setDurationText:(NSString *)text {
    _durationText = [text copy];
    self.durationPill.text = text;
    [self invalidateIntrinsicContentSize];
    [self setNeedsLayout];
}

- (void)setViewerText:(NSString *)text {
    _viewerText = [text copy];
    self.viewerPill.text = text;
    [self invalidateIntrinsicContentSize];
    [self setNeedsLayout];
}

- (void)updateTexts {
    self.durationPill.text = self.durationText;
    self.viewerPill.text = self.viewerText;
    [self invalidateIntrinsicContentSize];
    [self setNeedsLayout];
}

- (CGSize)sizeThatFits:(CGSize)size {
    BOOL hasDuration = self.durationText.length > 0;
    BOOL hasViewer = self.viewerText.length > 0;
    if (!hasDuration && !hasViewer) return CGSizeZero;
    CGSize durationSize = hasDuration ? [self.durationPill sizeThatFits:size] : CGSizeZero;
    CGSize viewerSize = hasViewer ? [self.viewerPill sizeThatFits:size] : CGSizeZero;
    CGFloat width = MAX(durationSize.width, viewerSize.width);
    CGFloat height = durationSize.height + viewerSize.height + (hasDuration && hasViewer ? 8.0 : 0.0);
    return CGSizeMake(ceil(width), ceil(height));
}

- (void)layoutSubviews {
    [super layoutSubviews];
    BOOL hasDuration = self.durationText.length > 0;
    BOOL hasViewer = self.viewerText.length > 0;
    CGFloat y = 0;
    if (hasDuration) {
        CGSize size = [self.durationPill sizeThatFits:self.bounds.size];
        self.durationPill.frame = CGRectMake(round((self.bounds.size.width - size.width) * 0.5), y, size.width, size.height);
        y += size.height + (hasViewer ? 8.0 : 0.0);
    }
    if (hasViewer) {
        CGSize size = [self.viewerPill sizeThatFits:self.bounds.size];
        self.viewerPill.frame = CGRectMake(round((self.bounds.size.width - size.width) * 0.5), y, size.width, size.height);
    }
}

@end

#pragma mark - 直播间浮层

void DKLiveInfoShowToast(UIViewController *owner, NSString *title) {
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
@property(nonatomic, strong) DKLiveInfoOverlayView *overlay;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, strong) id request;
@property(nonatomic, copy) NSString *roomID;
@property(nonatomic) double start;
@property(nonatomic) double lastRequest;
@property(nonatomic) CFTimeInterval lastViewerRead;
@property(nonatomic) long long viewerCount;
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
    [_overlay removeFromSuperview];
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
    self.overlay.accessibilityHint = pinned ? @"位置已固定，长按取消固定" : @"拖动调整位置，长按固定";
}

- (void)savePosition {
    if (!self.overlay) return;
    CGRect available = [self available];
    CGSize size = self.overlay.bounds.size;
    if (available.size.width <= 0 || available.size.height <= 0) return;
    CGFloat x = (self.overlay.frame.origin.x - available.origin.x) / MAX(1, available.size.width - size.width);
    CGFloat y = (self.overlay.frame.origin.y - available.origin.y) / MAX(1, available.size.height - size.height);
    NSString *prefix = [kDKLiveInfoPosPrefix stringByAppendingString:self.positionPrefix];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setDouble:MAX(0, MIN(1, x)) forKey:[prefix stringByAppendingString:@".x"]];
    [defaults setDouble:MAX(0, MIN(1, y)) forKey:[prefix stringByAppendingString:@".y"]];
}

- (void)removeOverlay {
    self.dragging = NO;
    [self.overlay removeFromSuperview];
    self.overlay = nil;
    self.pan = nil;
    self.hold = nil;
}

- (void)stop {
    self.generation++;
    [self.timer invalidate];
    self.timer = nil;
    self.request = nil;
    [self removeOverlay];
}

- (void)place {
    UIView *root = self.owner.viewIfLoaded;
    if (!root || !self.overlay || self.dragging) return;
    CGRect available = [self available];
    if (CGRectIsNull(available) || available.size.width < 72 || available.size.height < 24) {
        self.overlay.hidden = YES;
        return;
    }
    CGSize size = [self.overlay sizeThatFits:CGSizeMake(available.size.width, available.size.height)];
    if (size.width < 32 || size.height < 24 || size.width > available.size.width || size.height > available.size.height) {
        self.overlay.hidden = YES;
        return;
    }
    self.overlay.hidden = NO;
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
    if (!CGRectEqualToRect(self.overlay.frame, frame)) self.overlay.frame = frame;
    if (self.overlay.superview != root) [root addSubview:self.overlay];
    if (root.subviews.lastObject != self.overlay) [root bringSubviewToFront:self.overlay];
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    UIView *root = self.owner.viewIfLoaded;
    if (self.pinned || !self.active || !self.overlay || !root.window) { self.dragging = NO; return; }
    CGRect available = [self available];
    if (pan.state == UIGestureRecognizerStateBegan) {
        self.dragging = YES;
        self.dragOrigin = self.overlay.frame.origin;
        self.dragBounds = root.bounds.size;
    }
    if (!CGSizeEqualToSize(self.dragBounds, root.bounds.size)) { self.dragging = NO; [self place]; return; }
    CGPoint translation = [pan translationInView:root];
    CGSize size = self.overlay.bounds.size;
    CGFloat x = MAX(CGRectGetMinX(available), MIN(self.dragOrigin.x + translation.x, CGRectGetMaxX(available) - size.width));
    CGFloat y = MAX(CGRectGetMinY(available), MIN(self.dragOrigin.y + translation.y, CGRectGetMaxY(available) - size.height));
    self.overlay.frame = CGRectMake(x, y, size.width, size.height);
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
    if (gesture != self.hold || gesture.state != UIGestureRecognizerStateBegan || !self.overlay || self.dragging) return;
    BOOL pinned = !self.pinned;
    if (pinned) [self savePosition];
    self.pinned = pinned;
    [self updateInteraction];
    UIImpactFeedbackGenerator *generator = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [generator impactOccurred];
    DKLiveInfoShowToast(self.owner, pinned ? @"位置已固定，长按可取消" : @"已取消固定，可拖动调整");
}

- (void)ensureOverlayInRoot:(UIView *)root {
    if (self.overlay) return;
    DKLiveInfoOverlayView *overlay = [[DKLiveInfoOverlayView alloc] initWithFrame:CGRectZero];
    overlay.userInteractionEnabled = YES;
    [overlay applyStyle];
    self.overlay = overlay;
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    pan.maximumNumberOfTouches = 1;
    pan.delegate = self;
    self.pan = pan;
    [overlay addGestureRecognizer:pan];
    UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
    hold.minimumPressDuration = 0.4;
    hold.allowableMovement = 12;
    hold.delegate = self;
    hold.cancelsTouchesInView = YES;
    self.hold = hold;
    [overlay addGestureRecognizer:hold];
    [self updateInteraction];
    [root addSubview:overlay];
}

- (void)applySettings {
    if (!self.overlay) return;
    [self.overlay applyStyle];
    [self place];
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
    if (!self.active || !DKLiveInfoAnyInRoomEnabled()) {
        if (self.timer || self.overlay || self.request) [self stop];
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
        self.lastViewerRead = 0;
    }
    if (identifier.length) {
        double start = DKLiveInfoRoomStart(room, identifier, 0);
        if (start > 0) self.start = start;
    }

    [self ensureOverlayInRoot:root];
    [self.overlay applyStyle];
    NSString *elapsed = DKLiveInfoElapsedLabel(self.start);
    self.overlay.durationText = elapsed.length ? [@"已开播 " stringByAppendingString:elapsed] : nil;
    self.overlay.viewerText = nil;
    [self.overlay updateTexts];
    if (self.overlay.durationText.length) {
        [self place];
    } else {
        self.overlay.hidden = YES;
        [self place];
        if (self.overlay) self.overlay.hidden = YES;
    }
    if (identifier.length && self.start <= 0) [self fetchStart];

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
    if (!owner || !DKLiveInfoAnyInRoomEnabled()) return;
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

void DKLiveInfoRefreshAll(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKLiveInfoRefreshAll(); }); return; }
    for (UIViewController *owner in gDKLiveInfoOwners.allObjects) {
        DKLiveInfoState *state = DKLiveInfoStateForOwner(owner, NO);
        if (!state) continue;
        if (!DKLiveInfoAnyInRoomEnabled()) {
            state.active = NO;
            [state stop];
        } else if (state.active || (owner.viewIfLoaded.window && [owner isKindOfClass:NSClassFromString(@"IESLiveAudienceViewController")])) {
            state.active = YES;
            [state applySettings];
            [state refresh];
        }
    }
    DKLivePreviewRefreshAll();
}

void DKLiveInfoResetPositions(void) {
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
    DKLivePreviewResetPositions();
}

#pragma mark - 直播间动态 Hook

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
                if (!state.overlay) [state refresh];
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
    if (class_addMethod(cls, selector, replacement, method_getTypeEncoding(method))) original = previous;
    else original = method_setImplementation(method, replacement);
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

void DKLiveInfoInstallHooks(void) {
    DKLiveInfoInstallKnown();
}

%ctor {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            DKLiveInfoInstallKnown();
        });
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:nil
                                                     usingBlock:^(__unused NSNotification *note) {
            dispatch_async(dispatch_get_main_queue(), ^{ DKLiveInfoRefreshAll(); });
        }];
    });
}
