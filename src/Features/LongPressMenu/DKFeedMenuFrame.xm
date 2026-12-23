//
//  DKFeedMenuFrame.xm
//  作品长按面板：给原生功能项加「细线描边」圆角框（方案 B）。
//
//  实现：
//   - 原生行（AWELongPressPanelSettingCell）：在 contentView 里叠一层不拦截触摸的框视图，
//     位置与原生卡片一致（左右 16pt，上下各缩 3pt，圆角 18pt），隐藏原生卡片底与行间分割线；
//     按下态由框视图的底色变化接管，不改变原生点击与布局。
//   - 宫格格子（DKFeedGridTile）由 DKFeedMenuGrid.xm 调同一套样式接口，两列/三列/四列统一。
//   - 只作用于 AWELongPressPanelTableViewController 里的行；宫格内嵌的原生行与其它面板不处理。
//   - 关闭开关时隐藏框并恢复原生卡片底与分割线；设置在下一次打开长按面板时生效。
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
static const CGFloat kDKFeedFrameVerticalInset = 3.0;
static const CGFloat kDKFeedFrameCornerRadius = 18.0;
static const CGFloat kDKFeedFrameBorderWidth = 0.75;
static const CGFloat kDKFeedFrameDarkFillAlpha = 0.028;
static const CGFloat kDKFeedFrameDarkHighlightAlpha = 0.10;
static const CGFloat kDKFeedFrameDarkBorderAlpha = 0.235;
static const CGFloat kDKFeedFrameLightFillAlpha = 0.022;
static const CGFloat kDKFeedFrameLightHighlightAlpha = 0.065;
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

static BOOL DKFeedFrameCellAllowed(UIView *cell) {
    // 宫格里的原生行（DKFeedGridTile 内嵌）不单独加框，由外层格子统一处理。
    if ([cell.superview isKindOfClass:UIControl.class]) return NO;
    Class panelClass = NSClassFromString(@"AWELongPressPanelTableViewController");
    if (!panelClass) return NO;
    UIView *view = cell.superview;
    while (view && ![view isKindOfClass:UITableView.class]) view = view.superview;
    if ([view isKindOfClass:UITableView.class]) {
        id delegate = ((UITableView *)view).delegate;
        if ([delegate isKindOfClass:panelClass]) return YES;
    }
    SEL ancestorSel = NSSelectorFromString(@"_viewControllerForAncestor");
    if ([cell respondsToSelector:ancestorSel]) {
        id controller = ((id (*)(id, SEL))objc_msgSend)(cell, ancestorSel);
        if ([controller isKindOfClass:panelClass]) return YES;
    }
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

static void DKFeedFrameApplyCell(UIView *cell) {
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
        UIView *frameView = DKFeedMenuFrameMakeView();
        state.frameView = frameView;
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
        else [host insertSubview:frameView atIndex:0];
    } else if (card && card.superview == host) {
        // 保持框在原生卡片之上、mainView 内容之下。
        NSInteger frameIndex = [host.subviews indexOfObjectIdenticalTo:frameView];
        NSInteger cardIndex = [host.subviews indexOfObjectIdenticalTo:card];
        if (frameIndex < cardIndex) [host insertSubview:frameView aboveSubview:card];
    }
    CGFloat width = MAX(0.0, host.bounds.size.width - kDKFeedFrameHorizontalInset * 2.0);
    CGFloat height = MAX(0.0, host.bounds.size.height - kDKFeedFrameVerticalInset * 2.0);
    frameView.frame = CGRectMake(kDKFeedFrameHorizontalInset, kDKFeedFrameVerticalInset, width, height);
    frameView.hidden = NO;
    DKFeedMenuFrameApplyView(frameView, cell, tableCell.isHighlighted);
}

%group DKFeedMenuFrameHooks

%hook AWELongPressPanelTableViewController

// 原生在 willDisplay 里重画卡片底/分割线，画完后再套一次框，避免被原生状态覆盖。
- (void)setSectionCornreRadiusAndLines:(UITableViewCell *)cell forRowAtIndexPath:(NSIndexPath *)indexPath {
    %orig;
    if ([cell isKindOfClass:NSClassFromString(@"AWELongPressPanelSettingCell")]) DKFeedFrameApplyCell(cell);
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
}
