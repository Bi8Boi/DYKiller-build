//
//  DKFeedMenuFrame.xm
//  作品长按面板：给原生功能项加「细线描边」圆角框（方案 B）。
//
//  实现：
//   - 原生行（AWELongPressPanelSettingCell）：在 contentView 里叠一层不拦截触摸的框视图，
//     位置与原生卡片一致（左右 16pt，上下各缩 2pt，圆角 18pt），隐藏原生卡片底与行间分割线；
//     单按钮行把图标与标题作为一组居中到框内，带倍速/开关/箭头等右侧控件的行保持左对齐。
//   - 宫格格子（DKFeedGridTile）由 DKFeedMenuGrid.xm 调同一套样式接口，两列/三列/四列统一；
//     两列时行高与框高加大，图标和标题居中。
//   - 原生横向格子（AWEModernLongPressHorizontalSettingItemCell）与其它长按面板行也有兜底框。
//   - 只作用于长按面板；宫格内嵌行与弹幕设置面板不处理。关闭开关时恢复原生卡片底与分割线。
//

#import "DouyinHeaders.h"
#import "DKFeedMenuFrame.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <QuartzCore/QuartzCore.h>

static const CGFloat kDKFeedFrameHorizontalInset = 16.0;
static const CGFloat kDKFeedFrameVerticalInset = 2.0;
static const CGFloat kDKFeedFrameCornerRadius = 18.0;
static const CGFloat kDKFeedFrameBorderWidth = 0.75;
static const CGFloat kDKFeedFrameDarkFillAlpha = 0.045;
static const CGFloat kDKFeedFrameDarkHighlightAlpha = 0.13;
static const CGFloat kDKFeedFrameDarkBorderAlpha = 0.235;
static const CGFloat kDKFeedFrameLightFillAlpha = 0.035;
static const CGFloat kDKFeedFrameLightHighlightAlpha = 0.08;
static const CGFloat kDKFeedFrameLightBorderAlpha = 0.16;

static char kDKFeedFrameCellStateKey;

@interface DKFeedFrameCellState : NSObject
@property (nonatomic, weak) UIView *frameView;
@property (nonatomic, weak) UIView *cardView;
@property (nonatomic, weak) UIView *separatorView;
@property (nonatomic) BOOL originalCardHidden;
@property (nonatomic) BOOL originalSeparatorHidden;
@property (nonatomic) BOOL captured;
@end

@implementation DKFeedFrameCellState
@end

BOOL DKFeedMenuFrameEnabled(void) {
    return DKPrefBool(DKKeyFeedMenuFrame);
}

// 与 DKFeedMenuGlass 的面板外观判定一致：菜单标题色为浅色即深色面板。
static BOOL DKFeedFramePanelIsDark(UIView *view) {
    UITraitCollection *traits = view.traitCollection ?: UITraitCollection.currentTraitCollection;
    Class config = NSClassFromString(@"AWEModernLongPressPanelUIConfig");
    id color = [config respondsToSelector:@selector(itemTitleColor)]
        ? ((id (*)(id, SEL))objc_msgSend)(config, @selector(itemTitleColor)) : nil;
    if ([color isKindOfClass:UIColor.class]) {
        UIColor *resolved = [(UIColor *)color resolvedColorWithTraitCollection:traits];
        CGFloat red = 0.0, green = 0.0, blue = 0.0, alpha = 0.0;
        if ([resolved getRed:&red green:&green blue:&blue alpha:&alpha]) {
            CGFloat luminance = red * 0.2126 + green * 0.7152 + blue * 0.0722;
            return luminance > 0.5;
        }
    }
    UIUserInterfaceStyle style = traits.userInterfaceStyle;
    return style != UIUserInterfaceStyleLight;
}

UIView *DKFeedMenuFrameMakeView(void) {
    UIView *view = [[UIView alloc] initWithFrame:CGRectZero];
    view.userInteractionEnabled = NO;
    view.opaque = NO;
    view.backgroundColor = UIColor.clearColor;
    view.hidden = YES;
    view.layer.masksToBounds = YES;
    view.layer.allowsEdgeAntialiasing = YES;
    return view;
}

void DKFeedMenuFrameApplyView(UIView *frameView, UIView *referenceView, BOOL highlighted) {
    if (!frameView) return;
    BOOL dark = DKFeedFramePanelIsDark(referenceView ?: frameView);
    UIColor *fill = dark
        ? [UIColor colorWithWhite:1.0 alpha:(highlighted ? kDKFeedFrameDarkHighlightAlpha : kDKFeedFrameDarkFillAlpha)]
        : [UIColor colorWithWhite:0.0 alpha:(highlighted ? kDKFeedFrameLightHighlightAlpha : kDKFeedFrameLightFillAlpha)];
    UIColor *border = dark
        ? [UIColor colorWithWhite:1.0 alpha:kDKFeedFrameDarkBorderAlpha]
        : [UIColor colorWithWhite:0.0 alpha:kDKFeedFrameLightBorderAlpha];
    frameView.backgroundColor = fill;
    CALayer *layer = frameView.layer;
    layer.cornerRadius = kDKFeedFrameCornerRadius;
    layer.cornerCurve = kCACornerCurveContinuous;
    layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner | kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner;
    layer.borderWidth = kDKFeedFrameBorderWidth;
    layer.borderColor = border.CGColor;
    layer.masksToBounds = YES;
}

static BOOL DKFeedFrameClassNameContains(id object, NSString *needle) {
    if (!object || !needle.length) return NO;
    return [NSStringFromClass([object class]) containsString:needle];
}

static BOOL DKFeedFrameCellAllowed(UIView *cell) {
    // 宫格里的原生行（DKFeedGridTile 内嵌）不单独加框，由外层格子统一处理。
    if (DKFeedFrameClassNameContains(cell.superview, @"DKFeedGridTile")) return NO;
    SEL ancestorSel = NSSelectorFromString(@"_viewControllerForAncestor");
    // 弹幕设置面板复用同一套长按行 cell，但不是作品长按面板。
    for (UIView *view = cell; view; view = view.superview) {
        if (DKFeedFrameClassNameContains(view, @"Danmaku")) return NO;
        if (![view respondsToSelector:ancestorSel]) continue;
        id controller = ((id (*)(id, SEL))objc_msgSend)(view, ancestorSel);
        if (DKFeedFrameClassNameContains(controller, @"Danmaku")) return NO;
    }
    for (UIView *view = cell.superview; view; view = view.superview) {
        if (DKFeedFrameClassNameContains(view, @"LongPressPanel")) return YES;
        if (![view respondsToSelector:ancestorSel]) continue;
        id controller = ((id (*)(id, SEL))objc_msgSend)(view, ancestorSel);
        if (DKFeedFrameClassNameContains(controller, @"LongPressPanel")) return YES;
    }
    UIView *view = cell.superview;
    while (view && ![view isKindOfClass:UITableView.class]) view = view.superview;
    if ([view isKindOfClass:UITableView.class]) {
        id delegate = ((UITableView *)view).delegate;
        if (DKFeedFrameClassNameContains(delegate, @"Danmaku")) return NO;
        if (DKFeedFrameClassNameContains(delegate, @"LongPressPanel")) return YES;
    }
    // 兜底：长按行 cell 本身只在长按面板与弹幕设置里出现；弹幕已在上方排除。
    if ([cell isKindOfClass:NSClassFromString(@"AWELongPressPanelSettingCell")]) return YES;
    return NO;
}

static DKFeedFrameCellState *DKFeedFrameStateForCell(UIView *cell) {
    DKFeedFrameCellState *state = objc_getAssociatedObject(cell, &kDKFeedFrameCellStateKey);
    if (!state) {
        state = [DKFeedFrameCellState new];
        objc_setAssociatedObject(cell, &kDKFeedFrameCellStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

static void DKFeedFrameRestoreCell(UIView *cell, DKFeedFrameCellState *state) {
    if (!state) return;
    if (state.frameView) state.frameView.hidden = YES;
    if (state.captured) {
        if (state.cardView) state.cardView.hidden = state.originalCardHidden;
        if (state.separatorView) state.separatorView.hidden = state.originalSeparatorHidden;
        state.captured = NO;
    }
}

static void DKFeedFrameCenterViews(NSArray<UIView *> *views, UIView *host, CGRect targetRect) {
    if (!host || views.count == 0) return;
    for (UIView *view in views) {
        if (view) view.transform = CGAffineTransformIdentity;
    }
    CGRect group = CGRectNull;
    for (UIView *view in views) {
        if (!view || view.hidden || view.alpha <= 0.01) continue;
        if (CGRectIsEmpty(view.bounds)) continue;
        CGRect rect = [view convertRect:view.bounds toView:host];
        if (CGRectIsEmpty(rect)) continue;
        group = CGRectIsNull(group) ? rect : CGRectUnion(group, rect);
    }
    if (CGRectIsNull(group) || CGRectIsEmpty(group) || CGRectIsEmpty(targetRect)) return;
    CGFloat dx = CGRectGetMidX(targetRect) - CGRectGetMidX(group);
    CGFloat dy = CGRectGetMidY(targetRect) - CGRectGetMidY(group);
    CGAffineTransform transform = CGAffineTransformMakeTranslation(dx, dy);
    for (UIView *view in views) {
        if (view && !view.hidden) view.transform = transform;
    }
}

static id DKFeedFrameValue(id object, NSString *selectorName) {
    SEL selector = NSSelectorFromString(selectorName);
    if (!object || ![object respondsToSelector:selector]) return nil;
    return ((id (*)(id, SEL))objc_msgSend)(object, selector);
}

void DKFeedMenuFrameCenterCellContent(UIView *cell, UIView *host, CGRect targetRect) {
    if (!cell || !host) return;
    Class rowClass = NSClassFromString(@"AWELongPressPanelSettingCell");
    if (!rowClass || ![cell isKindOfClass:rowClass]) return;
    UIView *total = DKFeedFrameValue(cell, @"totalView");
    UIView *right = DKFeedFrameValue(cell, @"rightSubView");
    if (![total isKindOfClass:UIView.class]) total = nil;
    if (![right isKindOfClass:UIView.class]) right = nil;
    if (total && !total.hidden && !CGRectIsEmpty(total.bounds)) return;
    if (right && !right.hidden && !CGRectIsEmpty(right.bounds)) return;
    UIView *icon = DKFeedFrameValue(cell, @"iconImageView");
    UIView *title = DKFeedFrameValue(cell, @"titleLable");
    if (![icon isKindOfClass:UIView.class] || ![title isKindOfClass:UIView.class]) return;
    DKFeedFrameCenterViews(@[ icon, title ], host, targetRect);
}

void DKFeedMenuFrameCenterHorizontalCellContent(UIView *cell, UIView *host, CGRect targetRect) {
    if (!cell || !host) return;
    UIView *icon = DKFeedFrameValue(cell, @"buttonIcon");
    UIView *label = DKFeedFrameValue(cell, @"buttonLabel");
    if (![icon isKindOfClass:UIView.class] || ![label isKindOfClass:UIView.class]) return;
    DKFeedFrameCenterViews(@[ icon, label ], host, targetRect);
}

static void DKFeedFrameApplySettingCell(UIView *cell) {
    if (!cell || ![cell isKindOfClass:NSClassFromString(@"AWELongPressPanelSettingCell")]) return;
    if (!DKFeedFrameCellAllowed(cell)) return;

    UITableViewCell *tableCell = (UITableViewCell *)cell;
    AWELongPressPanelSettingCell *row = (AWELongPressPanelSettingCell *)cell;
    UIView *card = [row respondsToSelector:@selector(sectionBackgroundView)] ? row.sectionBackgroundView : nil;
    UIView *separator = [row respondsToSelector:@selector(sectionSeparatorView)] ? row.sectionSeparatorView : nil;
    UIView *host = tableCell.contentView;
    if (!host || CGRectIsEmpty(host.bounds)) return;

    DKFeedFrameCellState *state = DKFeedFrameStateForCell(cell);
    if (!DKFeedMenuFrameEnabled()) {
        DKFeedFrameRestoreCell(cell, state);
        return;
    }

    if (state.cardView != card || state.separatorView != separator) {
        state.cardView = card;
        state.separatorView = separator;
        state.captured = NO;
    }
    if (!state.frameView) {
        state.frameView = DKFeedMenuFrameMakeView();
    }
    UIView *frameView = state.frameView;
    if (!state.captured) {
        state.originalCardHidden = card ? card.hidden : NO;
        state.originalSeparatorHidden = separator ? separator.hidden : NO;
        state.captured = YES;
    }
    if (card) card.hidden = YES;
    if (separator) separator.hidden = YES;

    if (frameView.superview != host) {
        if (card && card.superview == host) [host insertSubview:frameView aboveSubview:card];
        else [host addSubview:frameView];
    } else if (card && card.superview == host) {
        NSInteger frameIndex = [host.subviews indexOfObjectIdenticalTo:frameView];
        NSInteger cardIndex = [host.subviews indexOfObjectIdenticalTo:card];
        if (frameIndex < cardIndex) [host insertSubview:frameView aboveSubview:card];
    } else if (frameView != host.subviews.lastObject) {
        [host bringSubviewToFront:frameView];
    }
    CGFloat width = MAX(0.0, host.bounds.size.width - kDKFeedFrameHorizontalInset * 2.0);
    CGFloat height = MAX(0.0, host.bounds.size.height - kDKFeedFrameVerticalInset * 2.0);
    frameView.frame = CGRectMake(kDKFeedFrameHorizontalInset, kDKFeedFrameVerticalInset, width, height);
    frameView.hidden = NO;
    DKFeedMenuFrameApplyView(frameView, cell, tableCell.isHighlighted);
    DKFeedMenuFrameCenterCellContent(cell, host, frameView.frame);
}

static BOOL DKFeedFrameContainsHorizontalCell(UIView *view) {
    Class cls = NSClassFromString(@"AWEModernLongPressHorizontalSettingItemCell");
    if (cls && [view isKindOfClass:cls]) return YES;
    for (UIView *subview in view.subviews) {
        if (DKFeedFrameContainsHorizontalCell(subview)) return YES;
    }
    return NO;
}

static UIView *DKFeedFrameFirstHorizontalCell(UIView *view) {
    Class cls = NSClassFromString(@"AWEModernLongPressHorizontalSettingItemCell");
    if (cls && [view isKindOfClass:cls]) return view;
    for (UIView *subview in view.subviews) {
        UIView *found = DKFeedFrameFirstHorizontalCell(subview);
        if (found) return found;
    }
    return nil;
}

// 兜底：1 列模式或新版面板若改用其它 UITableViewCell，仍给每个功能行加框。
static void DKFeedFrameApplyGenericCell(UIView *cell) {
    if (![cell isKindOfClass:UITableViewCell.class]) return;
    if ([cell isKindOfClass:NSClassFromString(@"AWELongPressPanelSettingCell")]) return;
    if (DKFeedFrameClassNameContains(cell, @"DKFeedGrid")) return;
    if (!DKFeedFrameCellAllowed(cell)) return;

    UITableViewCell *tableCell = (UITableViewCell *)cell;
    UIView *host = tableCell.contentView;
    if (!host || CGRectIsEmpty(tableCell.bounds)) return;
    DKFeedFrameCellState *state = DKFeedFrameStateForCell(cell);
    if (!DKFeedMenuFrameEnabled()) {
        if (state.frameView) state.frameView.hidden = YES;
        return;
    }
    if (!state.frameView) state.frameView = DKFeedMenuFrameMakeView();
    UIView *frameView = state.frameView;
    if (frameView.superview != tableCell) [tableCell addSubview:frameView];
    else if (frameView != tableCell.subviews.lastObject) [tableCell bringSubviewToFront:frameView];
    CGFloat width = MAX(0.0, tableCell.bounds.size.width - kDKFeedFrameHorizontalInset * 2.0);
    CGFloat height = MAX(0.0, tableCell.bounds.size.height - kDKFeedFrameVerticalInset * 2.0);
    frameView.frame = CGRectMake(kDKFeedFrameHorizontalInset, kDKFeedFrameVerticalInset, width, height);
    frameView.hidden = NO;
    DKFeedMenuFrameApplyView(frameView, tableCell, tableCell.isHighlighted);
    // 1 列模式下原生可能用横向格子包在普通 cell 里：把图标与文字也居中到框内。
    UIView *horizontal = DKFeedFrameFirstHorizontalCell(tableCell);
    if (horizontal) {
        [horizontal layoutIfNeeded];
        DKFeedMenuFrameCenterHorizontalCellContent(horizontal, tableCell, frameView.frame);
    }
}

static void DKFeedFrameApplyHorizontalCell(UIView *cell) {
    if (!cell || DKFeedFrameClassNameContains(cell.superview, @"DKFeedGridTile")) return;
    // 外层已经是 UITableViewCell 时由外层统一加框，避免套两层。
    for (UIView *ancestor = cell.superview; ancestor; ancestor = ancestor.superview) {
        if ([ancestor isKindOfClass:UITableViewCell.class]) return;
    }
    if (!DKFeedFrameCellAllowed(cell)) return;
    UICollectionViewCell *collectionCell = (UICollectionViewCell *)cell;
    UIView *host = collectionCell.contentView;
    if (!host || CGRectIsEmpty(cell.bounds)) return;
    DKFeedFrameCellState *state = DKFeedFrameStateForCell(cell);
    if (!DKFeedMenuFrameEnabled()) {
        if (state.frameView) state.frameView.hidden = YES;
        return;
    }
    if (!state.frameView) state.frameView = DKFeedMenuFrameMakeView();
    UIView *frameView = state.frameView;
    if (frameView.superview != host) [host addSubview:frameView];
    else if (frameView != host.subviews.lastObject) [host bringSubviewToFront:frameView];
    CGRect card = CGRectInset(cell.bounds, 3.0, 2.0);
    frameView.frame = [host convertRect:card fromView:cell];
    frameView.hidden = NO;
    DKFeedMenuFrameApplyView(frameView, cell, collectionCell.isHighlighted);
    if ([cell respondsToSelector:@selector(setSeparatorHidden:)]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(cell, @selector(setSeparatorHidden:), YES);
    }
    DKFeedMenuFrameCenterHorizontalCellContent(cell, cell, card);
}

static void DKFeedFrameApplyCell(UIView *cell) {
    if (!cell) return;
    if ([cell isKindOfClass:NSClassFromString(@"AWELongPressPanelSettingCell")]) DKFeedFrameApplySettingCell(cell);
    else DKFeedFrameApplyGenericCell(cell);
}

%group DKFeedMenuFrameHooks

%hook AWELongPressPanelTableViewController

// 原生在 willDisplay 里重画卡片底/分割线，画完后再套一次框，避免被原生状态覆盖。
- (void)setSectionCornreRadiusAndLines:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath {
    %orig;
    DKFeedFrameApplyCell(cell);
}

- (void)tableView:(UITableView *)tableView willDisplayCell:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath {
    %orig;
    DKFeedFrameApplyCell(cell);
}

%end

%hook AWELongPressPanelSettingCell

- (void)layoutSubviews {
    %orig;
    DKFeedFrameApplyCell(self);
}

- (void)setHighlighted:(BOOL)highlighted animated:(BOOL)animated {
    %orig;
    DKFeedFrameApplyCell(self);
}

- (void)setSelected:(BOOL)selected animated:(BOOL)animated {
    %orig;
    DKFeedFrameApplyCell(self);
}

- (void)updateSectionBackgroundWithMaskedCorners:(unsigned long long)corners showSeparator:(BOOL)showSeparator {
    %orig;
    DKFeedFrameApplyCell(self);
}

%end

%end

%group DKFeedMenuHorizontalFrameHooks

%hook AWEModernLongPressHorizontalSettingItemCell

- (void)layoutSubviews {
    %orig;
    DKFeedFrameApplyHorizontalCell(self);
}

%end

%end

static void DKFeedMenuFrameInstallHorizontalHooks(void) {
    static BOOL installed = NO;
    if (installed) return;
    if (!NSClassFromString(@"AWEModernLongPressHorizontalSettingItemCell")) return;
    installed = YES;
    %init(DKFeedMenuHorizontalFrameHooks);
}

%ctor {
    [NSUserDefaults.standardUserDefaults registerDefaults:@{ DKKeyFeedMenuFrame: @YES }];
    DKInvalidatePreferences();
    DKSettingsRegister(DKKeyFeedMenuFrame, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyFeedMenuFrame, @"长按面板功能加框", nil);
        return DKSettingsWithInfo(item,
            @"给视频与图文长按面板的每个功能项加细线圆角框（方案 B）：框只加在功能项上，不改变原生长按面板的点击、倍速、开关和分组逻辑；"
            @"可与「长按菜单液态玻璃」叠加。下次打开长按面板时生效。");
    });
    if (NSClassFromString(@"AWELongPressPanelSettingCell")) {
        %init(DKFeedMenuFrameHooks);
    }
    DKFeedMenuFrameInstallHorizontalHooks();
    // 抖音的现代面板类可能在插件构造后才加载，稍后重试安装。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DKFeedMenuFrameInstallHorizontalHooks();
    });
}
