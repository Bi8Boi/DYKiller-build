//
//  DKMessageTime.xm
//  DYKiller / DYveil
//
//  聊天消息自定义时间标签（参考 DY778 DY778MessageUI.m 的时间标签部分，MIT）。
//  只在真实聊天消息上显示时间；支持随收发贴边 / 气泡下方 / 气泡上方，
//  长文本或卡片旁边空间不足时自动预留一行，不越出消息行边界。
//

#import "DKMessageTime.h"
#import "DKMessageTimeLayout.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <math.h>
#import <string.h>

static char kDKMTStateKey;
static char kDKMTHeaderStateKey;
static char kDKMTClockMetricKey;
static char kDKMTClockHeightPendingKey;
static char kDKMTClockDesiredKey;
static char kDKMTClockAppliedKey;

static NSUInteger gDKMTGeneration = 1;
static NSMutableSet<NSString *> *gDKMTInstalledHooks;
static NSMutableSet<NSString *> *gDKMTInstalledCells;
static BOOL gDKMTInstalling;
static BOOL gDKMTResolvedHooks;

static void DKMTQueueCellUpdate(UITableViewCell *cell);
static void DKMTUpdateOfficialHeader(id header);
static void DKMTRemeasureClockRows(UIViewController *controller);
static void DKMTInstallCellHooks(NSString *name);

#pragma mark - KVC / 偏好

static id DKMTRead(id object, NSString *key) {
    if (!object || !key.length) return nil;
    @try {
        if ([object respondsToSelector:@selector(valueForKey:)]) return [object valueForKey:key];
    } @catch (__unused NSException *exception) {}
    return nil;
}

static void DKMTWrite(id object, NSString *key, id value) {
    if (!object || !key.length) return;
    @try {
        if ([object respondsToSelector:@selector(setValue:forKey:)]) [object setValue:value forKey:key];
    } @catch (__unused NSException *exception) {}
}

static NSString *DKMTIdentifier(id value) {
    if ([value isKindOfClass:NSString.class]) return [(NSString *)value length] ? value : nil;
    if ([value isKindOfClass:NSNumber.class]) return [(NSNumber *)value stringValue];
    return nil;
}

static NSString *DKMTStringValue(NSString *key, NSString *fallback) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:key];
    return [value isKindOfClass:NSString.class] && [(NSString *)value length] ? value : fallback;
}

static NSInteger DKMTIntegerValue(NSString *key, NSInteger fallback) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:key];
    if ([value isKindOfClass:NSNumber.class]) return [(NSNumber *)value integerValue];
    if ([value isKindOfClass:NSString.class]) return [(NSString *)value integerValue];
    return fallback;
}

static CGFloat DKMTFractionValue(NSString *key, NSInteger fallbackPercent) {
    NSInteger percent = DKMTIntegerValue(key, fallbackPercent);
    percent = MAX(0, MIN(100, percent));
    return percent / 100.0;
}

static NSString *DKMTFormatPattern(void) {
    NSString *pattern = DKMTStringValue(DKKeyMessageTimeFormat, @"HH:mm");
    if (!pattern.length || pattern.length > 80) pattern = @"HH:mm";
    return pattern;
}

NSInteger DKMessageTimePosition(void) {
    NSInteger value = DKPrefInteger(DKKeyMessageTimePosition);
    return value >= 0 && value <= 2 ? value : 1;
}

static DKMTLayoutPosition DKMTPreferredPosition(void) {
    switch (DKMessageTimePosition()) {
        case 2: return DKMTLayoutAbove;
        case 1: return DKMTLayoutBelow;
        default: return DKMTLayoutRight;
    }
}

#pragma mark - 时间戳与文案

static NSTimeInterval DKMTNormalizedTimestamp(double value) {
    if (!isfinite(value) || value <= 0) return 0;
    for (unsigned i = 0; i < 3 && value > 100000000000.0; i++) value /= 1000.0;
    if (value > 4133980800.0) return 0;
    return value;
}

static NSTimeInterval DKMTTimestampForMessage(id message) {
    if (!message) return 0;
    for (NSString *key in @[@"serverCreatedAt", @"createdAt", @"createTime", @"clientCreatedAt", @"localCreatedAt", @"create_time", @"sendTime", @"timestamp"]) {
        id value = DKMTRead(message, key);
        double seconds = 0;
        if ([value isKindOfClass:NSDate.class]) seconds = [(NSDate *)value timeIntervalSince1970];
        else if ([value isKindOfClass:NSNumber.class] && [value class] != [@(YES) class]) seconds = [(NSNumber *)value doubleValue];
        else if ([value isKindOfClass:NSString.class]) {
            NSScanner *scanner = [NSScanner scannerWithString:value];
            if (![scanner scanDouble:&seconds] || !scanner.isAtEnd) continue;
        } else continue;
        NSTimeInterval stamp = DKMTNormalizedTimestamp(seconds);
        if (stamp > 0) return stamp;
    }
    return 0;
}

static id DKMTMessageForViewModel(id model) {
    return DKMTRead(model, @"iesMessage") ?: DKMTRead(model, @"message")
        ?: DKMTRead(DKMTRead(model, @"componentContext"), @"message");
}

static id DKMTViewModelForCell(UITableViewCell *cell) {
    return DKMTRead(DKMTRead(cell, @"currentContext"), @"messageViewModel")
        ?: DKMTRead(cell, @"viewModel") ?: DKMTRead(cell, @"messageViewModel");
}

static id DKMTMessageForCell(UITableViewCell *cell) {
    return DKMTMessageForViewModel(DKMTViewModelForCell(cell))
        ?: DKMTRead(DKMTRead(cell, @"currentContext"), @"message") ?: DKMTRead(cell, @"message");
}

static NSNumber *DKMTMessageDirection(id message) {
    if (!message) return nil;
    for (NSString *key in @[@"isOutgoing", @"isFromMe", @"isSelfSend"]) {
        id flag = DKMTRead(message, key);
        if ([flag isKindOfClass:NSNumber.class]) return @([flag boolValue]);
    }
    return nil;
}

static BOOL DKMTClockExcludedName(NSString *name) {
    if (![name isKindOfClass:NSString.class] || !name.length) return NO;
    static NSSet *types;
    if (!types) types = [NSSet setWithArray:@[@"AWEIMSystemMessageTableViewCell", @"AWEIMNoticeMessageViewModel",
        @"AWEIMNoticeMessage", @"AWEIMStrongNoticeMessage", @"AWEIMDividingLineMessage", @"AWEIMRecallMessage",
        @"AWEIMCustomerServiceNoticeTipMessageViewModel", @"AWEIMCustomerServiceNoticeTipMessage",
        @"AWEIMGroupNoticeMessage", @"AWEIMGroupNoticeModifyMessage", @"AWEIMFansGroupNoticeTipMessage",
        @"AWEIMFansGroupWelcomeMessage", @"AWEIMNonUserOneCardMessage", @"AWEIMLocalPromptCreateFansGroupCardMessage",
        @"AWEIMEnterpriseServiceEvaluateMessage", @"AWEIMEnterpriseContentEvaluateMessage",
        @"AWEECOMIMRatingMsgModel", @"AWEECOMIMRatingMsgCell", @"AWEECOMIMSystemMsgModel", @"AWEECOMIMSystemMsgCell",
        @"AWEECOMIMSystemNotifyMsgModel", @"AWEECOMIMSystemNotifyMsgCell", @"AWEECOMIMInteractiveSystemMsgModel",
        @"AWEECOMIMInteractiveSystemMsgCell", @"LSIMMessageEvaluateCellVM", @"LSIMMessageEvaluateCellView",
        @"LSIMMessageSystemCellVM", @"LSIMMessageSystemCellView"]];
    if ([types containsObject:name]) return YES;
    for (NSString *prefix in @[@"AWEIMEnterpriseServiceEvaluate", @"AWEIMEnterpriseContentEvaluate",
        @"AWEEnterpriseServiceEvaluate", @"AWEEnterpriseContentEvaluate", @"AWEECOMIMRating",
        @"AWEIMCustomerServiceNoticeTip", @"AWEIMMessageNotice", @"AWEIMMessageNewStyleNotice",
        @"AWEIMNonUserOneCard", @"AWEIMSystemMessage", @"IESIMDividingLine", @"IESIMThreadDividingLine"])
        if ([name hasPrefix:prefix]) return YES;
    return NO;
}

static BOOL DKMTClockExcludedType(id object) {
    if (!object) return NO;
    for (Class cls = [object class]; cls && cls != NSObject.class; cls = [cls superclass])
        if (DKMTClockExcludedName(NSStringFromClass(cls))) return YES;
    return DKMTClockExcludedName(DKMTRead(object, @"contentComponentName"));
}

static BOOL DKMTClockAllowsRow(id model, id message, UITableViewCell *cell) {
    id context = cell ? DKMTRead(cell, @"currentContext") : nil;
    id presentation = DKMTRead(model, @"message");
    id components = DKMTRead(model, @"componentContext");
    id candidates[] = {model, message, presentation, DKMTRead(model, @"iesMessage"),
        DKMTRead(components, @"message"), cell ? DKMTRead(cell, @"message") : nil,
        context ? DKMTRead(context, @"message") : nil,
        cell ? DKMTRead(cell, @"cellModel") : nil, cell ? DKMTRead(cell, @"cellVM") : nil, cell,
        cell ? DKMTRead(cell, @"visibleContentView") : nil, cell ? DKMTRead(cell, @"contentTargetView") : nil};
    Class nativeMessage = NSClassFromString(@"AWEIMMessage");
    BOOL generated = NO;
    BOOL sawNativeMessageClass = nativeMessage != Nil;
    for (NSUInteger i = 0; i < sizeof(candidates) / sizeof(candidates[0]); i++) {
        id object = candidates[i];
        if (!object) continue;
        BOOL duplicate = NO;
        for (NSUInteger j = 0; j < i; j++) if (candidates[j] == object) { duplicate = YES; break; }
        if (duplicate) continue;
        if (DKMTClockExcludedType(object)) return NO;
        for (NSString *key in @[@"isSystemType", @"isSystemMessage"]) {
            id flag = DKMTRead(object, key);
            if ([flag isKindOfClass:NSNumber.class] && [flag boolValue]) return NO;
        }
        if (nativeMessage && [object isKindOfClass:nativeMessage]) {
            id flag = DKMTRead(object, @"userGenerated");
            if ([flag isKindOfClass:NSNumber.class] && ![flag boolValue]) return NO;
            generated = YES;
        }
    }
    if (sawNativeMessageClass && generated) return YES;
    // 抖音版本里消息对象可能换成别的包装类；只要不是系统/提示类型且存在消息模型，就允许显示。
    return message != nil || (model != nil && DKMTTimestampForMessage(model) > 0);
}

UIFont *DKMessageTimeFont(void) {
    NSInteger size = DKPrefInteger(DKKeyMessageTimeFontSize);
    if (size <= 0) size = 11;
    size = MAX(9, MIN(17, size));
    return [[UIFontMetrics metricsForTextStyle:UIFontTextStyleCaption2]
        scaledFontForFont:[UIFont monospacedDigitSystemFontOfSize:(CGFloat)size weight:UIFontWeightMedium]
        maximumPointSize:22];
}

static UIColor *DKMTColorFromHex(NSString *hex) {
    NSString *raw = [hex isKindOfClass:NSString.class] ? [hex stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
    if ([raw hasPrefix:@"#"]) raw = [raw substringFromIndex:1];
    if (raw.length == 6) raw = [@"FF" stringByAppendingString:raw];
    if (raw.length != 8) raw = @"FF474747";
    unsigned int value = 0;
    [[NSScanner scannerWithString:raw] scanHexInt:&value];
    return [UIColor colorWithRed:((value >> 16) & 255) / 255.0 green:((value >> 8) & 255) / 255.0
                            blue:(value & 255) / 255.0 alpha:((value >> 24) & 255) / 255.0];
}

UIColor *DKMessageTimeReadableColor(void) {
    UIColor *chosen = DKMTColorFromHex(DKMTStringValue(DKKeyMessageTimeColor, @"#474747"));
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        UIColor *resolved = [chosen resolvedColorWithTraitCollection:traits];
        CGFloat red = 0, green = 0, blue = 0, alpha = 1;
        if (![resolved getRed:&red green:&green blue:&blue alpha:&alpha]) return resolved;
        CGFloat luminance = red * .2126 + green * .7152 + blue * .0722;
        if (traits.userInterfaceStyle != UIUserInterfaceStyleDark && luminance > .55) {
            CGFloat scale = .42 / luminance;
            return [UIColor colorWithRed:red * scale green:green * scale blue:blue * scale alpha:1];
        }
        if (traits.userInterfaceStyle == UIUserInterfaceStyleDark && luminance < .3)
            return [UIColor colorWithRed:.55 + red * .45 green:.55 + green * .45 blue:.55 + blue * .45 alpha:1];
        return [UIColor colorWithRed:red green:green blue:blue alpha:1];
    }];
}

void DKMessageTimeConfigureLabel(UILabel *label, NSString *text) {
    if (!label) return;
    label.text = text ?: @"";
    label.font = DKMessageTimeFont();
    label.textAlignment = NSTextAlignmentCenter;
    label.textColor = DKMessageTimeReadableColor();
    label.lineBreakMode = NSLineBreakByTruncatingMiddle;
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = .72;
    label.layer.cornerRadius = 7;
    label.layer.masksToBounds = YES;
    BOOL capsule = DKPrefBool(DKKeyMessageTimeBackground);
    label.backgroundColor = capsule ? [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        return traits.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithRed:.13 green:.15 blue:.16 alpha:.9]
            : [UIColor colorWithRed:.93 green:.95 blue:.95 alpha:.95];
    }] : UIColor.clearColor;
    label.layer.borderWidth = capsule ? .5 : 0;
    UIColor *resolvedText = [label.textColor resolvedColorWithTraitCollection:label.traitCollection];
    label.layer.borderColor = [[resolvedText colorWithAlphaComponent:.20] CGColor];
    CGFloat opacity = DKMTFractionValue(DKKeyMessageTimeOpacity, 50);
    label.alpha = MIN(1, MAX(.35, opacity));
    label.accessibilityLabel = [@"消息时间 " stringByAppendingString:text ?: @""];
}

NSString *DKMessageTimeFormatTimestamp(NSTimeInterval timestamp) {
    timestamp = DKMTNormalizedTimestamp(timestamp);
    if (!timestamp) return @"";
    NSString *pattern = DKMTFormatPattern();
    NSDate *date = [NSDate dateWithTimeIntervalSince1970:timestamp];
    NSDate *now = NSDate.date;
    NSMutableDictionary *thread = NSThread.currentThread.threadDictionary;
    NSDateFormatter *formatter = thread[@"DKMT.MessageDateFormatter"];
    if (!formatter) { formatter = [NSDateFormatter new]; thread[@"DKMT.MessageDateFormatter"] = formatter; }
    formatter.locale = NSLocale.autoupdatingCurrentLocale;
    formatter.calendar = NSCalendar.autoupdatingCurrentCalendar;
    formatter.timeZone = NSTimeZone.localTimeZone;
    formatter.dateFormat = pattern;
    NSString *value = nil;
    @try { value = [formatter stringFromDate:date]; } @catch (__unused NSException *exception) {}
    if (!value.length) {
        formatter.dateFormat = @"HH:mm";
        value = [formatter stringFromDate:date];
    }
    NSMutableString *tokens = [NSMutableString string];
    BOOL inLiteral = NO;
    for (NSUInteger index = 0; index < pattern.length; index++) {
        unichar character = [pattern characterAtIndex:index];
        if (character == '\'') { inLiteral = !inLiteral; continue; }
        if (!inLiteral) [tokens appendFormat:@"%C", character];
    }
    BOOL includesDate = [tokens rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"yYuUrQqMLwWdDFgEec"]].location != NSNotFound;
    if (!DKPrefBool(DKKeyMessageTimeSmartDate) || includesDate) return value ?: @"";
    NSCalendar *calendar = NSCalendar.autoupdatingCurrentCalendar;
    if ([calendar isDate:date inSameDayAsDate:now]) return value ?: @"";
    NSDate *yesterday = [calendar dateByAddingUnit:NSCalendarUnitDay value:-1 toDate:now options:0];
    if (yesterday && [calendar isDate:date inSameDayAsDate:yesterday])
        return [@"昨天 " stringByAppendingString:value ?: @""];
    formatter.dateFormat = [calendar component:NSCalendarUnitYear fromDate:date] == [calendar component:NSCalendarUnitYear fromDate:now] ? @"MM-dd" : @"yyyy-MM-dd";
    return [NSString stringWithFormat:@"%@ %@", [formatter stringFromDate:date] ?: @"", value ?: @""];
}

#pragma mark - 几何与气泡查找

static DKMTLayoutRect DKMTLayoutRectFromCGRect(CGRect rect) {
    return (DKMTLayoutRect){rect.origin.x, rect.origin.y, rect.size.width, rect.size.height};
}

static CGRect DKMTCRectFromLayoutRect(DKMTLayoutRect rect) {
    return CGRectMake(rect.x, rect.y, rect.width, rect.height);
}

static BOOL DKMTValidRect(CGRect rect) {
    return !CGRectIsNull(rect) && !CGRectIsInfinite(rect)
        && isfinite(rect.origin.x + rect.origin.y + rect.size.width + rect.size.height)
        && rect.size.width > 8 && rect.size.height > 8;
}

@interface DKMTDecorationState : NSObject
@property(nonatomic, weak) UIViewController *controller;
@property(nonatomic, weak) id message;
@property(nonatomic) NSTimeInterval timestamp;
@property(nonatomic) BOOL outgoing;
@property(nonatomic) BOOL directionKnown;
@property(nonatomic, strong) UILabel *timeLabel;
@property(nonatomic, weak) UIView *bubbleView;
@property(nonatomic, weak) UIView *messageContentView;
@property(nonatomic, weak) UIView *timeAnchorView;
@property(nonatomic) NSUInteger geometryGeneration;
@property(nonatomic) NSUInteger layoutDepth;
@property(nonatomic) BOOL hasClockInset;
@property(nonatomic) CGRect unmodifiedContentFrame;
@property(nonatomic) CGRect insetContentFrame;
@property(nonatomic) BOOL queued;
@property(nonatomic) BOOL updating;
@property(nonatomic, copy) NSString *styleKey;
@end
@implementation DKMTDecorationState
@end

static DKMTDecorationState *DKMTStateForCell(UITableViewCell *cell, BOOL create) {
    DKMTDecorationState *state = objc_getAssociatedObject(cell, &kDKMTStateKey);
    if (!state && create) {
        state = [DKMTDecorationState new];
        objc_setAssociatedObject(cell, &kDKMTStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

static BOOL DKMTIsOwnDecoration(UIView *view, DKMTDecorationState *state) {
    return view == state.timeLabel;
}

static BOOL DKMTDisplayedInCell(UIView *view, UITableViewCell *cell) {
    if (![view isKindOfClass:UIView.class] || view == cell || view == cell.contentView) return NO;
    UIView *ancestor = view;
    for (NSUInteger depth = 0; ancestor && depth < 20; depth++, ancestor = ancestor.superview) {
        if (ancestor.hidden || ancestor.alpha < .01) return NO;
        if (ancestor == cell) return YES;
    }
    return NO;
}

static BOOL DKMTCanBeBubble(UIView *view, UITableViewCell *cell) {
    if (!DKMTDisplayedInCell(view, cell)) return NO;
    CGRect rect = [view convertRect:view.bounds toView:cell];
    if (!DKMTValidRect(rect) || rect.size.width > cell.bounds.size.width - 24 || !CGRectIntersectsRect(cell.bounds, rect)) return NO;
    NSString *name = NSStringFromClass(view.class);
    for (NSString *exclude in @[@"Avatar", @"Nickname", @"NameLabel", @"State", @"ReplyButton", @"QuickReply", @"Header", @"Footer"])
        if ([name containsString:exclude]) return NO;
    UIView *parent = view.superview;
    for (NSUInteger depth = 0; parent && parent != cell.contentView && depth < 12; depth++, parent = parent.superview) {
        if (![NSStringFromClass(parent.class) isEqual:@"AWEIMAudioContentView"]) continue;
        for (NSString *key in @[@"backPathView", @"forePathView", @"playStatusView"]) {
            UIView *wave = DKMTRead(parent, key);
            if ([wave isKindOfClass:UIView.class] && (view == wave || [view isDescendantOfView:wave])) return NO;
        }
    }
    return YES;
}

static UIView *DKMTActualBubbleView(UIView *view, UITableViewCell *cell) {
    if (![view isKindOfClass:UIView.class]) return nil;
    if ([NSStringFromClass(view.class) isEqualToString:@"AWEIMMessageBubbleGradientView"]) {
        for (NSString *key in @[@"userBubbleView", @"gradientView"]) {
            UIView *inner = DKMTRead(view, key);
            if (DKMTCanBeBubble(inner, cell) && [inner isDescendantOfView:view]) {
                if (![inner isKindOfClass:UIImageView.class] || [(UIImageView *)inner image]) return inner;
            }
        }
    }
    return DKMTCanBeBubble(view, cell) ? view : nil;
}

static NSInteger DKMTBubbleScore(UIView *view) {
    NSString *name = NSStringFromClass(view.class);
    if ([name isEqualToString:@"AWEIMShapeView"]) return 120;
    if ([name isEqualToString:@"AWEIMMessageBubbleGradientView"]) return 150;
    if ([name isEqualToString:@"AWEIMMessageBubbleThemeView"]) return 110;
    if ([name hasPrefix:@"AWEIM"] && [name containsString:@"Bubble"] && ![name containsString:@"Window"]) return 100;
    if ([name hasPrefix:@"AWEIM"] && ([name containsString:@"ImageContentView"] || [name containsString:@"VideoContentView"] || [name containsString:@"AudioContentView"])) return 95;
    if ([name hasPrefix:@"AWEIM"] && [name containsString:@"CardView"]) return 105;
    if ([name hasPrefix:@"AWEIM"] && [name hasSuffix:@"ContentView"] &&
        ([name containsString:@"Share"] || [name containsString:@"Feed"] || [name containsString:@"Aweme"] ||
         [name containsString:@"Lynx"] || [name containsString:@"BigPicture"] || [name containsString:@"LinkPreview"])) return 105;
    if ([name hasPrefix:@"AWEIM"] && ([name containsString:@"TextContent"] || [name containsString:@"RichText"])) return 80;
    if ([name hasPrefix:@"AWEIM"] && [name containsString:@"GiphyContentView"]) return 90;
    return 0;
}

static void DKMTConsiderBubble(UIView *view, UITableViewCell *cell, NSInteger priority, UIView **best, NSInteger *score) {
    if (![view isKindOfClass:UIView.class] || priority <= *score) return;
    UIView *actual = DKMTActualBubbleView(view, cell);
    if (actual) { *best = actual; *score = priority; }
}

static void DKMTFindBubbleInView(UIView *view, UITableViewCell *cell, NSUInteger depth, NSUInteger *budget, UIView **best, NSInteger *score) {
    if (depth > 8 || !*budget || view.hidden || view.alpha < .01) return;
    (*budget)--;
    NSInteger candidate = DKMTBubbleScore(view);
    DKMTConsiderBubble(view, cell, candidate, best, score);
    for (UIView *child in view.subviews) DKMTFindBubbleInView(child, cell, depth + 1, budget, best, score);
}

static UIView *DKMTContentFromComponents(id manager, UITableViewCell *cell, NSUInteger depth, NSUInteger *budget) {
    if (!manager || depth > 3 || !*budget) return nil;
    id components = DKMTRead(manager, @"components");
    if (![components isKindOfClass:NSArray.class]) return nil;
    for (id component in components) {
        if (!*budget) break;
        (*budget)--;
        NSString *name = NSStringFromClass([component class]);
        if (![name hasPrefix:@"AWEIM"] || ![name containsString:@"ContentComponent"]) continue;
        UIView *visible = DKMTRead(component, @"visibleContentView");
        if (DKMTCanBeBubble(visible, cell)) return visible;
        visible = DKMTRead(DKMTRead(component, @"presenter"), @"view");
        if (DKMTCanBeBubble(visible, cell)) return visible;
        visible = DKMTContentFromComponents(DKMTRead(component, @"componentManager"), cell, depth + 1, budget);
        if (visible) return visible;
    }
    return nil;
}

static UIView *DKMTFindBubble(UITableViewCell *cell, UIView **content) {
    id model = DKMTViewModelForCell(cell);
    UIView *visible = DKMTRead(cell, @"visibleContentView");
    if (!DKMTCanBeBubble(visible, cell)) {
        NSUInteger componentBudget = 48;
        visible = DKMTContentFromComponents(DKMTRead(model, @"componentManager"), cell, 0, &componentBudget);
    }
    if (!DKMTCanBeBubble(visible, cell)) visible = DKMTRead(cell, @"contentTargetView");
    *content = DKMTCanBeBubble(visible, cell) ? visible : nil;
    UIView *best = nil;
    NSInteger score = 0;
    NSUInteger budget = 220;
    DKMTConsiderBubble(DKMTRead(cell, @"bubbleView"), cell, 175, &best, &score);
    DKMTConsiderBubble(*content, cell, 90, &best, &score);
    DKMTFindBubbleInView(cell.contentView, cell, 0, &budget, &best, &score);
    if (*content && best && best != *content &&
        !CGRectIntersectsRect([best convertRect:best.bounds toView:cell], [(*content) convertRect:(*content).bounds toView:cell])) best = *content;
    return best;
}

static CGRect DKMTBubbleRect(UITableViewCell *cell, UIView *bubble, UIView *content) {
    CGRect rect = bubble ? [bubble convertRect:bubble.bounds toView:cell] : CGRectNull;
    if (bubble && [NSStringFromClass(bubble.class) isEqualToString:@"AWEIMShapeView"]) {
        CAShapeLayer *layer = DKMTRead(bubble, @"shapeLayer");
        if ([layer isKindOfClass:CAShapeLayer.class] && layer.path) {
            CGRect path = CGPathGetBoundingBox(layer.path);
            if (DKMTValidRect(path)) rect = [bubble convertRect:path toView:cell];
        }
    }
    if (content && content != bubble) {
        CGRect contentRect = [content convertRect:content.bounds toView:cell];
        CGRect combined = CGRectIsNull(rect) ? contentRect : CGRectUnion(rect, contentRect);
        if (DKMTValidRect(combined) && combined.size.width <= cell.bounds.size.width - 24) rect = combined;
    }
    if (DKMTValidRect(rect)) return rect;
    SEL selector = NSSelectorFromString(@"messageBubbleFrame");
    Method method = class_getInstanceMethod(cell.class, selector);
    char result[160] = {0};
    if (!method || method_getNumberOfArguments(method) != 2) return CGRectNull;
    method_getReturnType(method, result, sizeof(result));
    if (strcmp(result, @encode(CGRect)) != 0) return CGRectNull;
    rect = ((CGRect (*)(id, SEL))objc_msgSend)(cell, selector);
    return DKMTValidRect(rect) ? rect : CGRectNull;
}

static BOOL DKMTTimeAccessory(NSString *name) {
    for (NSString *part in @[@"Avatar", @"Portrait", @"Nickname", @"NameLabel", @"Quote", @"Reference", @"ReplyCard", @"ReplyDetail", @"ReplyButton", @"QuickReply", @"RepliedMessage", @"RefMessage", @"Header", @"Footer", @"TimeLabel", @"ReadStatus"])
        if ([name containsString:part]) return YES;
    return NO;
}

static void DKMTTimeAnchorInTree(UIView *view, UITableViewCell *cell, DKMTDecorationState *state, unsigned depth,
    NSUInteger *budget, NSInteger *bestScore, UIView **best) {
    if (!view || depth > 12 || !*budget || view.hidden || view.alpha < .01 || DKMTIsOwnDecoration(view, state)) return;
    --*budget;
    NSString *name = NSStringFromClass(view.class);
    if (DKMTTimeAccessory(name) || [name hasPrefix:@"DKMT"]) return;
    NSInteger score = 0;
    if ([name isEqual:@"AWEIMShapeView"] || [name containsString:@"MessageBubbleGradient"]) score = 160;
    else if ([name containsString:@"TextContent"] || [name containsString:@"RichText"]) score = 145;
    else if ([name containsString:@"Sticker"] || [name containsString:@"Emoticon"] || [name containsString:@"Emoji"] || [name containsString:@"Giphy"]) score = 140;
    else if (DKMTBubbleScore(view) > 0) score = 100;
    else if ([view isKindOfClass:UIImageView.class] && ((UIImageView *)view).image && view.bounds.size.height >= 25) score = 35;
    else if ([view isKindOfClass:UILabel.class] && [(UILabel *)view text].length) score = 20;
    if (score > 0 && score >= *bestScore) {
        UIView *candidate = DKMTActualBubbleView(view, cell);
        if (!candidate && score >= 80 && DKMTDisplayedInCell(view, cell)) {
            CGRect wide = [view convertRect:view.bounds toView:cell];
            if (DKMTValidRect(wide) && wide.size.width <= cell.bounds.size.width + .5 && CGRectIntersectsRect(cell.bounds, wide)) candidate = view;
        }
        if (candidate) {
            CGRect frame = [candidate convertRect:candidate.bounds toView:cell];
            if (score <= 35 && (CGRectGetMidX(frame) < 40 || CGRectGetMidX(frame) > CGRectGetMaxX(cell.bounds) - 40)) candidate = nil;
            if (candidate && (score > *bestScore || !*best || CGRectGetMinY(frame) < CGRectGetMinY([(*best) convertRect:(*best).bounds toView:cell]))) {
                *bestScore = score;
                *best = candidate;
            }
        }
    }
    for (UIView *child in view.subviews) DKMTTimeAnchorInTree(child, cell, state, depth + 1, budget, bestScore, best);
}

static CGRect DKMTVisibleObstacleBounds(UIView *view) {
    UIColor *background = view.backgroundColor;
    BOOL filled = background && CGColorGetAlpha(background.CGColor) > .01;
    if ([view isKindOfClass:UILabel.class]) {
        UILabel *label = (UILabel *)view;
        if (!label.text.length && !label.attributedText.length) return filled ? view.bounds : CGRectNull;
        if (filled) return view.bounds;
        CGRect text = [label textRectForBounds:label.bounds limitedToNumberOfLines:label.numberOfLines];
        return CGRectIsEmpty(text) ? view.bounds : CGRectIntersection(view.bounds, text);
    }
    if ([view isKindOfClass:UIImageView.class]) {
        UIImageView *image = (UIImageView *)view;
        if (!image.image && !image.highlightedImage && !image.animationImages.count && !filled) return CGRectNull;
    }
    return view.bounds;
}

static void DKMTCollectObstacles(UIView *view, UITableViewCell *cell, UIView *bubble, UIView *content, DKMTDecorationState *state,
    NSUInteger depth, NSUInteger *budget, DKMTLayoutRect *rects, size_t *count) {
    if (!view || depth > 8 || !*budget || *count >= 128 || view.hidden || view.alpha < .01 || DKMTIsOwnDecoration(view, state)) return;
    (*budget)--;
    if (view == bubble) return;
    NSString *name = NSStringFromClass(view.class);
    BOOL ornament = [name containsString:@"Separator"] || [name containsString:@"Background"] || [name containsString:@"Highlight"] || [name containsString:@"Selection"];
    BOOL container = (bubble && [bubble isDescendantOfView:view]) || (content && [content isDescendantOfView:view]);
    BOOL paint = DKMTTimeAccessory(name) || [view isKindOfClass:UILabel.class] || [view isKindOfClass:UIImageView.class]
        || [view isKindOfClass:UIControl.class] || [name containsString:@"Label"] || [name containsString:@"Avatar"];
    if (view != cell.contentView && paint && !ornament && !container) {
        CGRect local = DKMTVisibleObstacleBounds(view);
        if (!CGRectIsNull(local) && !CGRectIsEmpty(local)) {
            CGRect rect = CGRectIntersection(cell.bounds, [view convertRect:local toView:cell]);
            if (!CGRectIsNull(rect) && !CGRectIsEmpty(rect)) rects[(*count)++] = DKMTLayoutRectFromCGRect(CGRectInset(rect, -1, -1));
        }
    }
    for (UIView *child in view.subviews) DKMTCollectObstacles(child, cell, bubble, content, state, depth + 1, budget, rects, count);
}

static UIUserInterfaceStyle DKMTChatStyle(UIView *view) {
    Class cls = NSClassFromString(@"AWEUIThemeManager");
    Method method = cls ? class_getClassMethod(cls, NSSelectorFromString(@"isLightTheme")) : NULL;
    if (method && method_getNumberOfArguments(method) == 2) {
        char result[8] = {0};
        method_getReturnType(method, result, sizeof(result));
        if (result[0] == 'B' || result[0] == 'c')
            return ((BOOL (*)(id, SEL))objc_msgSend)(cls, NSSelectorFromString(@"isLightTheme")) ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
    }
    return view.window.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
}

#pragma mark - 行高与时间标签布局

static BOOL DKMTClockTableNeedsLayout(id table, NSString *key, BOOL enabled) {
    NSString *applied = objc_getAssociatedObject(table, &kDKMTClockAppliedKey);
    objc_setAssociatedObject(table, &kDKMTClockDesiredKey, key, OBJC_ASSOCIATION_COPY_NONATOMIC);
    if (!enabled && !applied) return NO;
    return ![applied isEqual:key];
}

@interface DKMTClockMetric : NSObject
@property(nonatomic) CGFloat nativeHeight;
@property(nonatomic) CGFloat width;
@property(nonatomic) CGFloat lane;
@property(nonatomic) BOOL needsSideFallback;
@property(nonatomic, weak) id excludedBinding;
@property(nonatomic, copy) NSString *layoutKey;
@end
@implementation DKMTClockMetric
@end

static DKMTClockMetric *DKMTMetricForModel(id model, BOOL create) {
    if (!model) return nil;
    DKMTClockMetric *metric = objc_getAssociatedObject(model, &kDKMTClockMetricKey);
    if (!metric && create) {
        metric = [DKMTClockMetric new];
        objc_setAssociatedObject(model, &kDKMTClockMetricKey, metric, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return metric;
}

static id DKMTListModelAtPath(UIViewController *controller, NSIndexPath *path) {
    if (!path || !controller) return nil;
    SEL sel = NSSelectorFromString(@"messageViewModelAtIndexPath:");
    for (NSString *key in @[@"listViewModel", @"viewModel", @"listVM"]) {
        id list = DKMTRead(controller, key);
        if (!list) continue;
        Method method = class_getInstanceMethod([list class], sel);
        if (!method || method_getNumberOfArguments(method) != 3) continue;
        char result[16] = {0};
        method_getReturnType(method, result, sizeof(result));
        if (result[0] != '@') continue;
        return ((id (*)(id, SEL, id))objc_msgSend)(list, sel, path);
    }
    return nil;
}

static CGFloat DKMTLaneHeight(void) {
    return ceil([DKMessageTimeFont() lineHeight]) + 10;
}

static BOOL DKMTClockWideMessage(id model, id message, CGFloat tableWidth) {
    id presentation = DKMTRead(model, @"message") ?: DKMTRead(DKMTRead(model, @"componentContext"), @"message") ?: message;
    id value = DKMTRead(presentation, @"messageSize");
    if (![value isKindOfClass:NSValue.class] || strcmp([value objCType], @encode(CGSize)) != 0 || !isfinite(tableWidth) || tableWidth <= 0) return NO;
    CGSize size = CGSizeZero;
    [value getValue:&size];
    if (!isfinite(size.width) || size.width <= 0) return NO;
    NSTimeInterval timestamp = DKMTTimestampForMessage(message);
    if (!timestamp) timestamp = DKMTTimestampForMessage(model);
    if (!timestamp) return NO;
    NSString *text = DKMessageTimeFormatTimestamp(timestamp);
    CGFloat clockWidth = MIN(200, ceil([text sizeWithAttributes:@{NSFontAttributeName:DKMessageTimeFont()}].width) + 10);
    CGFloat gutter = MIN(52, tableWidth * .13);
    return size.width + gutter + clockWidth + 9 > tableWidth;
}

static CGFloat (*gDKMTOriginalRowHeight)(id, SEL, UITableView *, NSIndexPath *);
static CGFloat DKMTChatRowHeight(UIViewController *controller, SEL cmd, UITableView *table, NSIndexPath *path) {
    CGFloat native = gDKMTOriginalRowHeight(controller, cmd, table, path);
    if (!DKPrefBool(DKKeyMessageTimeEnabled) || !isfinite(native) || native <= 0) return native;
    id model = DKMTListModelAtPath(controller, path);
    id message = DKMTMessageForViewModel(model);
    if (!model || (!message && !DKMTTimestampForMessage(model))) return native;
    DKMTClockMetric *metric = DKMTMetricForModel(model, YES);
    if (metric.excludedBinding == (message ?: model) || !DKMTClockAllowsRow(model, message, nil)) {
        metric.lane = 0;
        metric.needsSideFallback = NO;
        return native;
    }
    NSString *key = objc_getAssociatedObject(table, &kDKMTClockDesiredKey);
    if (fabs(metric.width - table.bounds.size.width) > .5 || !(metric.layoutKey == key || [metric.layoutKey isEqual:key]))
        metric.needsSideFallback = NO;
    metric.layoutKey = key;
    metric.width = table.bounds.size.width;
    metric.nativeHeight = native;
    metric.lane = DKMTPreferredPosition() != DKMTLayoutRight || metric.needsSideFallback || DKMTClockWideMessage(model, message, table.bounds.size.width)
        ? DKMTLaneHeight() : 0;
    return native + metric.lane;
}

static void DKMTRemeasureClockRows(UIViewController *controller) {
    UITableView *list = DKMTRead(controller, @"tableView");
    if (![list isKindOfClass:UITableView.class] || !list.window || objc_getAssociatedObject(list, &kDKMTClockHeightPendingKey)) return;
    objc_setAssociatedObject(list, &kDKMTClockHeightPendingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIViewController *owner = controller;
    __weak UITableView *target = list;
    dispatch_async(dispatch_get_main_queue(), ^{
        UITableView *table = target;
        if (!table) return;
        UIViewController *vc = owner;
        if (table.window && vc && DKMTRead(vc, @"tableView") == table && table.hasUncommittedUpdates) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 150 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
                if (!target) return;
                objc_setAssociatedObject(target, &kDKMTClockHeightPendingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                if (DKMTRead(owner, @"tableView") == target) DKMTRemeasureClockRows(owner);
            });
            return;
        }
        objc_setAssociatedObject(table, &kDKMTClockHeightPendingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!table.window || !vc || DKMTRead(vc, @"tableView") != table) return;
        NSString *layoutKey = objc_getAssociatedObject(table, &kDKMTClockDesiredKey);
        NSIndexPath *anchor = table.indexPathsForVisibleRows.firstObject;
        CGFloat dy = anchor ? table.contentOffset.y - CGRectGetMinY([table rectForRowAtIndexPath:anchor]) : 0;
        [UIView performWithoutAnimation:^{
            [table beginUpdates];
            [table endUpdates];
            [table layoutIfNeeded];
            objc_setAssociatedObject(table, &kDKMTClockAppliedKey, layoutKey, OBJC_ASSOCIATION_COPY_NONATOMIC);
            if (!table.isDragging && !table.isDecelerating && anchor && anchor.section < table.numberOfSections
                && anchor.row < [table numberOfRowsInSection:anchor.section]) {
                CGFloat low = -table.adjustedContentInset.top;
                CGFloat high = MAX(low, table.contentSize.height - table.bounds.size.height + table.adjustedContentInset.bottom);
                CGPoint offset = table.contentOffset;
                offset.y = MIN(high, MAX(low, CGRectGetMinY([table rectForRowAtIndexPath:anchor]) + dy));
                table.contentOffset = offset;
            }
            for (UITableViewCell *row in table.visibleCells) {
                DKMTDecorationState *state = DKMTStateForCell(row, NO);
                if (state && !state.controller) state.controller = vc;
                DKMTQueueCellUpdate(row);
            }
        }];
    });
}

static void DKMTRestoreClockInset(UITableViewCell *cell, DKMTDecorationState *state) {
    if (!state.hasClockInset) return;
    if (CGRectEqualToRect(cell.contentView.frame, state.insetContentFrame)) cell.contentView.frame = state.unmodifiedContentFrame;
    state.hasClockInset = NO;
}

static BOOL DKMTSetClockInset(UITableViewCell *cell, DKMTDecorationState *state, DKMTClockMetric *metric, BOOL show, BOOL above) {
    CGFloat lane = metric.lane;
    if (!show || !isfinite(lane + metric.nativeHeight + cell.bounds.size.height) || lane <= 0 || metric.nativeHeight <= 0
        || fabs(cell.bounds.size.height - metric.nativeHeight - lane) > 1.5) {
        DKMTRestoreClockInset(cell, state);
        return NO;
    }
    CGRect actual = cell.contentView.frame;
    if (!state.hasClockInset || !CGRectEqualToRect(actual, state.insetContentFrame)) state.unmodifiedContentFrame = actual;
    CGRect target = state.unmodifiedContentFrame;
    target.size.height = MIN(target.size.height, MAX(1, metric.nativeHeight - (CGRectGetMinY(target) - CGRectGetMinY(cell.bounds))));
    if (above) target.origin.y += lane;
    state.insetContentFrame = target;
    state.hasClockInset = YES;
    if (!CGRectEqualToRect(actual, target)) {
        cell.contentView.frame = target;
        [cell.contentView layoutIfNeeded];
    }
    return YES;
}

static id DKMTDisplayedMessageModel(UITableViewCell *cell, UIViewController *controller) {
    UITableView *table = DKMTRead(controller, @"tableView");
    if (![table isKindOfClass:UITableView.class]) return nil;
    NSIndexPath *path = [table indexPathForCell:cell];
    if (!path || [table cellForRowAtIndexPath:path] != cell) return nil;
    return DKMTListModelAtPath(controller, path);
}

static void DKMTResetMessageBinding(DKMTDecorationState *state) {
    if (!state) return;
    if (state.timeLabel && !state.timeLabel.hidden) state.timeLabel.hidden = YES;
    state.message = nil;
    state.timestamp = 0;
    state.outgoing = NO;
    state.directionKnown = NO;
    state.styleKey = nil;
    state.geometryGeneration = 0;
    state.timeAnchorView = nil;
    state.bubbleView = nil;
    state.messageContentView = nil;
}

static void DKMTUpdateCell(UITableViewCell *cell) {
    DKMTDecorationState *state = DKMTStateForCell(cell, NO);
    if (!NSThread.isMainThread || !state || state.updating || !state.controller || !cell.window) return;
    state.updating = YES;
    @try {
        BOOL timeEnabled = DKPrefBool(DKKeyMessageTimeEnabled);
        if (!timeEnabled) {
            DKMTRestoreClockInset(cell, state);
            if (state.timeLabel && !state.timeLabel.hidden) state.timeLabel.hidden = YES;
            return;
        }
        id timeModel = DKMTViewModelForCell(cell);
        id message = DKMTMessageForCell(cell);
        if (!message && timeEnabled) {
            timeModel = DKMTDisplayedMessageModel(cell, state.controller) ?: timeModel;
            message = DKMTMessageForViewModel(timeModel);
        }
        id binding = message ?: (timeEnabled ? timeModel : nil);
        if (!binding) {
            DKMTRestoreClockInset(cell, state);
            DKMTResetMessageBinding(state);
            return;
        }
        NSTimeInterval modelTime = message ? 0 : DKMTTimestampForMessage(timeModel);
        NSNumber *modelDirection = message ? nil : DKMTMessageDirection(timeModel);
        BOOL modelChanged = !message && (state.timestamp != modelTime || state.outgoing != modelDirection.boolValue
            || state.directionKnown != (modelDirection != nil));
        BOOL bindingChanged = state.message != binding || modelChanged;
        if (bindingChanged) {
            DKMTResetMessageBinding(state);
            state.message = binding;
            state.timestamp = message ? DKMTTimestampForMessage(message) : modelTime;
            if (!state.timestamp) state.timestamp = DKMTTimestampForMessage(timeModel);
            NSNumber *direction = message ? DKMTMessageDirection(message) : modelDirection;
            state.directionKnown = direction != nil;
            state.outgoing = direction.boolValue;
        }
        if (!state.timestamp) state.timestamp = DKMTTimestampForMessage(message) ?: DKMTTimestampForMessage(timeModel);
        id heightModel = DKMTDisplayedMessageModel(cell, state.controller) ?: timeModel;
        BOOL showTime = timeEnabled && state.timestamp > 0 && DKMTClockAllowsRow(timeModel, message, cell)
            && (heightModel == timeModel || DKMTClockAllowsRow(heightModel, DKMTMessageForViewModel(heightModel), nil));
        DKMTClockMetric *metric = DKMTMetricForModel(heightModel, showTime);
        if (!showTime) {
            DKMTRestoreClockInset(cell, state);
            if (metric.lane > 0) {
                metric.excludedBinding = DKMTMessageForViewModel(heightModel) ?: heightModel;
                metric.lane = 0;
                DKMTRemeasureClockRows(state.controller);
            }
            if (state.timeLabel && !state.timeLabel.hidden) state.timeLabel.hidden = YES;
            return;
        } else if (metric.excludedBinding) {
            metric.excludedBinding = nil;
            DKMTRemeasureClockRows(state.controller);
        }
        if ([DKMTRead(cell, @"isMultiselect") boolValue] || [DKMTRead(state.controller, @"isMultiselect") boolValue]) {
            if (state.timeLabel && !state.timeLabel.hidden) state.timeLabel.hidden = YES;
            return;
        }
        DKMTLayoutPosition requested = DKMTPreferredPosition();
        BOOL hasLane = DKMTSetClockInset(cell, state, metric, showTime, requested == DKMTLayoutAbove);
        UIView *content = state.messageContentView;
        UIView *bubble = state.bubbleView;
        if (state.geometryGeneration != gDKMTGeneration || !DKMTCanBeBubble(bubble, cell) || (content && !DKMTCanBeBubble(content, cell))) {
            content = nil;
            bubble = DKMTFindBubble(cell, &content);
            state.bubbleView = bubble;
            state.messageContentView = content;
            state.geometryGeneration = gDKMTGeneration;
        }
        CGRect bubbleRect = DKMTBubbleRect(cell, bubble, content);
        CGRect layoutBounds = CGRectIntersection(cell.bounds, [cell.contentView convertRect:cell.contentView.bounds toView:cell]);
        UIView *safeWindow = cell.window;
        CGRect visible = [safeWindow convertRect:safeWindow.safeAreaLayoutGuide.layoutFrame toView:cell];
        layoutBounds = CGRectIntersection(layoutBounds, CGRectMake(visible.origin.x, layoutBounds.origin.y, visible.size.width, layoutBounds.size.height));
        if (!DKMTValidRect(layoutBounds)) {
            if (state.timeLabel && !state.timeLabel.hidden) state.timeLabel.hidden = YES;
            return;
        }
        UIView *primary = state.timeAnchorView;
        if (showTime && !DKMTDisplayedInCell(primary, cell)) {
            NSInteger score = 0;
            NSUInteger budget = 185;
            UIView *found = nil;
            DKMTTimeAnchorInTree(cell.contentView, cell, state, 0, &budget, &score, &found);
            state.timeAnchorView = primary = found;
        }
        CGRect timeRect = CGRectNull;
        if (primary) {
            CGRect paint = DKMTVisibleObstacleBounds(primary);
            if (DKMTValidRect(paint)) timeRect = CGRectIntersection(layoutBounds, [primary convertRect:paint toView:cell]);
        }
        if (!DKMTValidRect(timeRect)) timeRect = CGRectIntersection(layoutBounds, bubbleRect);
        BOOL timeOutgoing = state.outgoing;
        if (showTime && !state.directionKnown && DKMTValidRect(timeRect)) {
            CGFloat right = CGRectGetMaxX(layoutBounds) - CGRectGetMaxX(timeRect);
            CGFloat left = CGRectGetMinX(timeRect) - CGRectGetMinX(layoutBounds);
            if (right >= 0 && right < 65 && left > right + 24) timeOutgoing = YES;
        }
        if (showTime && !DKMTValidRect(timeRect)) {
            CGFloat w = MAX(10, layoutBounds.size.width * .35), h = MIN(38, layoutBounds.size.height);
            CGFloat gutter = MIN(52, layoutBounds.size.width * .13);
            timeRect = CGRectMake(timeOutgoing ? CGRectGetMaxX(layoutBounds) - gutter - w : CGRectGetMinX(layoutBounds) + gutter,
                                  CGRectGetMidY(layoutBounds) - h / 2, w, h);
        }
        if (!DKMTValidRect(bubbleRect) || !CGRectIntersectsRect(cell.bounds, bubbleRect))
            bubbleRect = showTime ? timeRect : CGRectInset(layoutBounds, 8, 3);
        UIUserInterfaceStyle style = DKMTChatStyle(cell);
        if (!state.timeLabel) {
            state.timeLabel = [UILabel new];
            state.timeLabel.userInteractionEnabled = NO;
            state.timeLabel.isAccessibilityElement = YES;
            state.timeLabel.accessibilityIdentifier = @"DKMessageTime.Label";
            [cell.contentView addSubview:state.timeLabel];
        }
        UIView *clockParent = hasLane ? cell : cell.contentView;
        if (state.timeLabel.superview != clockParent) [clockParent addSubview:state.timeLabel];
        if (state.timeLabel.overrideUserInterfaceStyle != style) state.timeLabel.overrideUserInterfaceStyle = style;
        NSString *time = DKMessageTimeFormatTimestamp(state.timestamp);
        NSString *styleKey = [NSString stringWithFormat:@"%lu|%ld|%@", (unsigned long)gDKMTGeneration, (long)style, time];
        if (![state.styleKey isEqualToString:styleKey]) {
            state.styleKey = styleKey;
            DKMessageTimeConfigureLabel(state.timeLabel, time);
        }
        CGFloat timeWidth = MIN(200, ceil([time sizeWithAttributes:@{NSFontAttributeName:state.timeLabel.font}].width) + 10);
        DKMTLayoutItem timeItem = {timeWidth, ceil(state.timeLabel.font.lineHeight) + 4, showTime, requested};
        DKMTLayoutItem hiddenItem = {0, 0, 0, DKMTLayoutRight};
        DKMTLayoutRect obstacles[128];
        size_t count = 0;
        NSUInteger budget = 240;
        DKMTCollectObstacles(cell, cell, showTime && primary ? primary : bubble, content, state, 0, &budget, obstacles, &count);
        DKMTDecorationLayoutResult layout = DKMTComputeDecorationLayout(DKMTLayoutRectFromCGRect(layoutBounds),
            DKMTLayoutRectFromCGRect(bubbleRect), timeItem, hiddenItem, hiddenItem, timeOutgoing, obstacles, count);
        BOOL side = requested == DKMTLayoutRight;
        BOOL correctSide = timeOutgoing
            ? CGRectGetMaxX(DKMTCRectFromLayoutRect(layout.frames[0])) <= CGRectGetMinX(timeRect)
            : layout.frames[0].x >= CGRectGetMaxX(timeRect);
        BOOL cleanSide = side && layout.visible[0] && correctSide
            && DKMTLayoutFits(layout.frames[0], DKMTLayoutRectFromCGRect(layoutBounds), obstacles, count);
        if (showTime && metric && !hasLane && metric.nativeHeight > 0 && side && !cleanSide && !metric.needsSideFallback) {
            metric.needsSideFallback = YES;
            DKMTRemeasureClockRows(state.controller);
        }
        if (hasLane && !cleanSide) {
            DKMTLayoutRect row = DKMTLayoutRectFromCGRect(CGRectMake(CGRectGetMinX(layoutBounds), CGRectGetMinY(cell.bounds),
                layoutBounds.size.width, cell.bounds.size.height));
            DKMTLayoutRect band;
            if (DKMTClockLane(row, DKMTLayoutRectFromCGRect(layoutBounds), DKMTLayoutRectFromCGRect(timeRect),
                              timeItem, requested == DKMTLayoutAbove, timeOutgoing, &band)) {
                layout.frames[0] = band;
                layout.visible[0] = 1;
            }
        }
        state.timeLabel.hidden = !layout.visible[0];
        if (layout.visible[0]) {
            UIView *parent = state.timeLabel.superview;
            state.timeLabel.frame = [cell convertRect:DKMTCRectFromLayoutRect(layout.frames[0]) toView:parent];
            [parent bringSubviewToFront:state.timeLabel];
        }
    } @finally {
        state.updating = NO;
    }
}

static void DKMTQueueCellUpdate(UITableViewCell *cell) {
    DKMTDecorationState *state = DKMTStateForCell(cell, NO);
    if (!state || state.queued || state.updating) return;
    state.queued = YES;
    __weak UITableViewCell *weakCell = cell;
    dispatch_async(dispatch_get_main_queue(), ^{
        UITableViewCell *strongCell = weakCell;
        if (!strongCell) return;
        DKMTDecorationState *current = DKMTStateForCell(strongCell, NO);
        current.queued = NO;
        DKMTUpdateCell(strongCell);
    });
}

@interface DKMessageTimeCoordinator : NSObject
@property(nonatomic, strong) NSHashTable<UIViewController *> *controllers;
@property(nonatomic) BOOL scheduled;
@property(nonatomic) BOOL invalidationPending;
+ (instancetype)shared;
- (void)scheduleInvalidation:(BOOL)invalidate;
@end

@implementation DKMessageTimeCoordinator

+ (instancetype)shared {
    static DKMessageTimeCoordinator *coordinator;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        coordinator = [self new];
        coordinator.controllers = [NSHashTable weakObjectsHashTable];
        for (NSNotificationName name in @[UIApplicationSignificantTimeChangeNotification,
            NSSystemTimeZoneDidChangeNotification, NSCurrentLocaleDidChangeNotification,
            UIApplicationDidBecomeActiveNotification, UIContentSizeCategoryDidChangeNotification])
            [NSNotificationCenter.defaultCenter addObserver:coordinator selector:@selector(dk_changed:) name:name object:nil];
    });
    return coordinator;
}

- (void)dk_changed:(__unused NSNotification *)notification {
    [self scheduleInvalidation:YES];
}

- (void)scheduleInvalidation:(BOOL)invalidate {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self scheduleInvalidation:invalidate]; });
        return;
    }
    self.invalidationPending |= invalidate;
    if (self.scheduled) return;
    self.scheduled = YES;
    __weak DKMessageTimeCoordinator *weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(.04 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DKMessageTimeCoordinator *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.scheduled = NO;
        if (strongSelf.invalidationPending) {
            gDKMTGeneration++;
            strongSelf.invalidationPending = NO;
        }
        BOOL enabled = DKPrefBool(DKKeyMessageTimeEnabled);
        NSString *clockKey = enabled ? [NSString stringWithFormat:@"%ld|%.2f|%@|%d", (long)DKMessageTimePosition(),
            [DKMessageTimeFont() lineHeight], DKMTFormatPattern(), DKPrefBool(DKKeyMessageTimeSmartDate)] : @"off";
        for (UIViewController *controller in strongSelf.controllers.allObjects) {
            if (!controller.isViewLoaded || !controller.view.window) continue;
            UITableView *table = DKMTRead(controller, @"tableView");
            if (![table isKindOfClass:UITableView.class]) continue;
            if (DKMTClockTableNeedsLayout(table, clockKey, enabled)) DKMTRemeasureClockRows(controller);
            for (UITableViewCell *cell in table.visibleCells) {
                DKMTDecorationState *state = DKMTStateForCell(cell, YES);
                state.controller = controller;
                DKMTQueueCellUpdate(cell);
            }
            NSMutableIndexSet *sections = [NSMutableIndexSet indexSet];
            for (NSIndexPath *path in table.indexPathsForVisibleRows) [sections addIndex:path.section];
            [sections enumerateIndexesUsingBlock:^(NSUInteger section, __unused BOOL *stop) {
                DKMTUpdateOfficialHeader([table headerViewForSection:section]);
            }];
        }
    });
}

@end

void DKMessageTimeRefresh(void) {
    [[DKMessageTimeCoordinator shared] scheduleInvalidation:YES];
}

#pragma mark - 原生时间头

static void DKMTRestoreOfficialHeader(id header) {
    NSArray *saved = objc_getAssociatedObject(header, &kDKMTHeaderStateKey);
    if (saved.count != 4) return;
    if ([saved[0] isKindOfClass:UIView.class] && [(UIView *)saved[0] isHidden])
        [(UIView *)saved[0] setHidden:[saved[1] boolValue]];
    if ([saved[2] isKindOfClass:UIView.class] && [(UIView *)saved[2] isHidden])
        [(UIView *)saved[2] setHidden:[saved[3] boolValue]];
    objc_setAssociatedObject(header, &kDKMTHeaderStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void DKMTUpdateOfficialHeader(id header) {
    if (!header) return;
    if (!DKPrefBool(DKKeyMessageTimeEnabled) || !DKPrefBool(DKKeyMessageTimeHideOfficial)) {
        DKMTRestoreOfficialHeader(header);
        return;
    }
    UIView *label = DKMTRead(header, @"timeLabel");
    UIView *background = DKMTRead(header, @"timeLabelBgView");
    if (![label isKindOfClass:UIView.class] || ![background isKindOfClass:UIView.class]) return;
    NSArray *saved = objc_getAssociatedObject(header, &kDKMTHeaderStateKey);
    if (saved.count != 4 || saved[0] != label || saved[2] != background) {
        DKMTRestoreOfficialHeader(header);
        objc_setAssociatedObject(header, &kDKMTHeaderStateKey,
            @[label, @(label.hidden), background, @(background.hidden)], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!label.hidden) label.hidden = YES;
    if (!background.hidden) background.hidden = YES;
}

#pragma mark - 动态 Hook

static BOOL DKMTSignature(Class cls, SEL selector, const char *result, unsigned arguments) {
    if (!cls) return NO;
    Method method = class_getInstanceMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != arguments) return NO;
    char type[64] = {0};
    method_getReturnType(method, type, sizeof(type));
    if (type[0] != result[0]) return NO;
    for (unsigned index = 2; index < arguments; index++) {
        method_getArgumentType(method, index, type, sizeof(type));
        if (type[0] != '@') return NO;
    }
    return YES;
}

static BOOL DKMTHookMethod(Class cls, SEL selector, IMP replacement, IMP *original) {
    if (!cls || !selector || !replacement || !original) return NO;
    static NSObject *installationLock;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ installationLock = [NSObject new]; });
    @synchronized(installationLock) {
        Method method = class_getInstanceMethod(cls, selector);
        if (!method) return NO;
        IMP previous = method_getImplementation(method);
        if (previous == replacement) return YES;
        *original = previous;
        if (!class_addMethod(cls, selector, replacement, method_getTypeEncoding(method)))
            method_setImplementation(class_getInstanceMethod(cls, selector), replacement);
        return YES;
    }
}

static void (*gDKMTOriginalWillDisplay)(id, SEL, UITableView *, UITableViewCell *, NSIndexPath *);

static void DKMTWillDisplay(id controller, SEL selector, UITableView *table, UITableViewCell *cell, NSIndexPath *path) {
    gDKMTOriginalWillDisplay(controller, selector, table, cell, path);
    if (![cell isKindOfClass:UITableViewCell.class]) return;
    UIViewController *vc = [controller isKindOfClass:UIViewController.class] ? (UIViewController *)controller : nil;
    if (vc) [[DKMessageTimeCoordinator shared].controllers addObject:vc];
    DKMTDecorationState *state = DKMTStateForCell(cell, YES);
    DKMTRestoreClockInset(cell, state);
    if (state.message || state.timestamp) DKMTResetMessageBinding(state);
    state.controller = vc;
    if (!gDKMTInstalling) DKMTInstallCellHooks(NSStringFromClass(cell.class));
    DKMTQueueCellUpdate(cell);
}

static void DKMTInstallLifecycleHook(NSString *name) {
    NSString *key = [@"lifecycle:" stringByAppendingString:name];
    if ([gDKMTInstalledHooks containsObject:key]) return;
    Class cls = NSClassFromString(@"AWEIMMessageListViewController");
    SEL selector = NSSelectorFromString(name);
    if (!DKMTSignature(cls, selector, "v", 2)) return;
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(UIViewController *controller) {
        ((void (*)(id, SEL))original)(controller, selector);
        [[DKMessageTimeCoordinator shared].controllers addObject:controller];
        [[DKMessageTimeCoordinator shared] scheduleInvalidation:NO];
    });
    BOOL installed = DKMTHookMethod(cls, selector, replacement, &original);
    if (installed) [gDKMTInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DKMTInstallAppearanceHook(void) {
    NSString *key = @"lifecycle:viewDidAppear:";
    if ([gDKMTInstalledHooks containsObject:key]) return;
    Class cls = NSClassFromString(@"AWEIMMessageListViewController");
    if (!cls) return;
    SEL selector = @selector(viewDidAppear:);
    Method method = class_getInstanceMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != 3) return;
    char result[16] = {0}, argument[16] = {0};
    method_getReturnType(method, result, sizeof(result));
    method_getArgumentType(method, 2, argument, sizeof(argument));
    if (result[0] != 'v' || (argument[0] != 'B' && argument[0] != 'c')) return;
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(UIViewController *controller, BOOL animated) {
        ((void (*)(id, SEL, BOOL))original)(controller, selector, animated);
        [[DKMessageTimeCoordinator shared].controllers addObject:controller];
        [[DKMessageTimeCoordinator shared] scheduleInvalidation:YES];
    });
    BOOL installed = DKMTHookMethod(cls, selector, replacement, &original);
    if (installed) [gDKMTInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

static void DKMTInstallCellHooks(NSString *name) {
    if (!name.length) return;
    if (!gDKMTInstalledCells) gDKMTInstalledCells = [NSMutableSet set];
    if ([gDKMTInstalledCells containsObject:name]) return;
    Class cls = NSClassFromString(name);
    if (!cls || ![cls isSubclassOfClass:UITableViewCell.class]) return;
    [gDKMTInstalledCells addObject:name];
    if (!gDKMTInstalledHooks) gDKMTInstalledHooks = [NSMutableSet set];

    NSString *layoutKey = [name stringByAppendingString:@":layoutSubviews"];
    SEL layout = @selector(layoutSubviews);
    if (![gDKMTInstalledHooks containsObject:layoutKey] && DKMTSignature(cls, layout, "v", 2)) {
        __block IMP original = NULL;
        IMP replacement = imp_implementationWithBlock(^(UITableViewCell *cell) {
            DKMTDecorationState *state = DKMTStateForCell(cell, NO);
            if (state) state.layoutDepth++;
            @try { ((void (*)(id, SEL))original)(cell, layout); }
            @finally { if (state && state.layoutDepth) state.layoutDepth--; }
            if (state && !state.layoutDepth) DKMTQueueCellUpdate(cell);
        });
        BOOL installed = DKMTHookMethod(cls, layout, replacement, &original);
        if (installed) [gDKMTInstalledHooks addObject:layoutKey];
        else imp_removeBlock(replacement);
    }

    NSString *reuseKey = [name stringByAppendingString:@":prepareForReuse"];
    SEL reuse = @selector(prepareForReuse);
    if (![gDKMTInstalledHooks containsObject:reuseKey] && DKMTSignature(cls, reuse, "v", 2)) {
        __block IMP original = NULL;
        IMP replacement = imp_implementationWithBlock(^(UITableViewCell *cell) {
            DKMTDecorationState *state = DKMTStateForCell(cell, NO);
            DKMTRestoreClockInset(cell, state);
            DKMTResetMessageBinding(state);
            if (state) state.controller = nil;
            ((void (*)(id, SEL))original)(cell, reuse);
        });
        BOOL installed = DKMTHookMethod(cls, reuse, replacement, &original);
        if (installed) [gDKMTInstalledHooks addObject:reuseKey];
        else imp_removeBlock(replacement);
    }
}

static void DKMTInstallOfficialHeaderHook(void) {
    NSString *key = @"header:configWithText:chatHasBackground:";
    if ([gDKMTInstalledHooks containsObject:key]) return;
    Class cls = NSClassFromString(@"AWEIMMessageBaseHeaderView");
    if (!cls) return;
    SEL selector = NSSelectorFromString(@"configWithText:chatHasBackground:");
    Method method = class_getInstanceMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != 4) return;
    char result[16] = {0}, first[16] = {0}, last[16] = {0};
    method_getReturnType(method, result, sizeof(result));
    method_getArgumentType(method, 2, first, sizeof(first));
    method_getArgumentType(method, 3, last, sizeof(last));
    if (result[0] != 'v' || first[0] != '@' || (last[0] != 'B' && last[0] != 'c')) return;
    __block IMP original = NULL;
    IMP replacement = imp_implementationWithBlock(^(id header, id text, BOOL background) {
        DKMTRestoreOfficialHeader(header);
        ((void (*)(id, SEL, id, BOOL))original)(header, selector, text, background);
        DKMTUpdateOfficialHeader(header);
    });
    BOOL installed = DKMTHookMethod(cls, selector, replacement, &original);
    if (installed) [gDKMTInstalledHooks addObject:key];
    else imp_removeBlock(replacement);
}

void DKMessageTimeInstallHooks(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKMessageTimeInstallHooks(); });
        return;
    }
    if (gDKMTInstalling) return;
    gDKMTInstalling = YES;
    @try {
        if (!gDKMTInstalledHooks) gDKMTInstalledHooks = [NSMutableSet set];
        if (!gDKMTInstalledCells) gDKMTInstalledCells = [NSMutableSet set];
        [DKMessageTimeCoordinator shared];
        Class cls = NSClassFromString(@"AWEIMMessageListViewController");
        if (!gDKMTOriginalRowHeight) {
            SEL height = @selector(tableView:heightForRowAtIndexPath:);
            if (DKMTSignature(cls, height, @encode(CGFloat), 4)) {
                IMP old = NULL;
                if (DKMTHookMethod(cls, height, (IMP)DKMTChatRowHeight, &old))
                    gDKMTOriginalRowHeight = (CGFloat (*)(id, SEL, UITableView *, NSIndexPath *))old;
            }
        }
        if (!gDKMTOriginalWillDisplay) {
            SEL selector = @selector(tableView:willDisplayCell:forRowAtIndexPath:);
            if (DKMTSignature(cls, selector, "v", 5)) {
                IMP old = NULL;
                if (DKMTHookMethod(cls, selector, (IMP)DKMTWillDisplay, &old))
                    gDKMTOriginalWillDisplay = (void (*)(id, SEL, UITableView *, UITableViewCell *, NSIndexPath *))old;
            }
        }
        DKMTInstallLifecycleHook(@"viewDidLoad");
        DKMTInstallLifecycleHook(@"vm_afterReloadData");
        DKMTInstallLifecycleHook(@"vm_afterUpdateData");
        DKMTInstallAppearanceHook();
        for (NSString *name in @[@"AWEIMReusableCommonCell", @"AWEIMMessageBaseTableViewCell", @"AWEIMUserMessageTableViewCell",
            @"AWEIMCloseFriendInviteMessageTableViewCell", @"AWEIMInviteFriendTableViewCell",
            @"AWEIMShareH5GoodsMessageTableViewCell", @"AWEIMShareGameMessageTableViewCell",
            @"AWEIMShareLiveMessageTableViewCell", @"AWEIMTextLinkMessageTableViewCell",
            @"AWEIMThirdPartLinkMessageTableViewCell", @"AWEIMVoipMessageTableViewCell"])
            DKMTInstallCellHooks(name);
        DKMTInstallOfficialHeaderHook();
        gDKMTResolvedHooks = YES;
    } @finally {
        gDKMTInstalling = NO;
    }
}

%ctor {
    [NSUserDefaults.standardUserDefaults registerDefaults:@{
        DKKeyMessageTimeEnabled: @NO,
        DKKeyMessageTimeHideOfficial: @NO,
        DKKeyMessageTimePosition: @1,
        DKKeyMessageTimeFormat: @"HH:mm",
        DKKeyMessageTimeSmartDate: @YES,
        DKKeyMessageTimeFontSize: @11,
        DKKeyMessageTimeColor: @"#474747",
        DKKeyMessageTimeBackground: @YES,
        DKKeyMessageTimeOpacity: @50,
    }];
    DKInvalidatePreferences();
    // 不在启动期安装 Hook 或注册主队列通知监听，延迟到启动稳定后再装，避免影响开屏。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DKMessageTimeInstallHooks();
    });
}
