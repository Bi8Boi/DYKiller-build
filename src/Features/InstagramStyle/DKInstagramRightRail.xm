//
//  DKInstagramRightRail.xm
//  DYKiller / DYveil
//
//  第四阶段：右侧五键 Instagram Reels 互动栏（严格顺序：Like → Comment → Repost → Share → Save）：
//   - 保留原生 Like / Comment / Share / Save 的 AWEFeedVideoButton 真实点击、网络请求与错误回滚；
//   - 在 Comment 与 Share 之间插入真实 Repost（推荐给朋友）行，复用抖音原生 AFDRecommendToFriendEntranceLabel /
//     AFDFriendRecommendTagView 真实操作与真实状态同步（绝不拿分享面板冒充，绝不假改状态）；
//   - 动态重排 Share 到 Save 之前，关闭 Instagram风 后瞬时还原抖音原生顺序与移除转发槽位；
//   - 统一使用等宽数字格式（196 / 2,555 / 1.2万 / 18.7万），避免数字变化造成横向抖动。
//

#import "DKInstagramStyle.h"
#import "DKAdjustRange.h"
#import "DKInstagramHDR.h"
#import "DKInstagramIconView.h"
#import "DKInstagramMoreSheetView.h"
#import "DKGlassGuard.h"
#import "DKInstagramRuntimeBridge.h"
#import "DKInteractionAppearance.h"
#import "DKProgressOffset.h"
#import "DKSmartClean.h"
#import "DKUtils.h"
#import "DKKeys.h"
#import "DKVideoFeedTable.h"
#import "DKVideoSwitchSpeed.h"
#import "DKViewAdjust.h"
#import "DouyinHeaders.h"

#import <objc/message.h>
#import <objc/runtime.h>
#import <QuartzCore/QuartzCore.h>
#import <math.h>

static char kDKInsRightOrigOrderKey;
static char kDKInsRepostRowKey;
static char kDKInsMoreRowKey;
static char kDKInsRightSyncingKey;
static char kDKInsRightHiddenByUsKey;


static NSHashTable<AWEElementStackView *> *gInsRightStacks;

#pragma mark - Repost 行视图（与原生 AWEFeedVideoButton 像素级对齐）

@interface DKInsRepostRowView : UIView
@property (nonatomic, weak) UIViewController *interactionVC;
@property (nonatomic, strong, readonly) UIButton *hitButton;
@property (nonatomic, strong, readonly) DKInstagramIconView *iconView;
@property (nonatomic, strong, readonly) UILabel *countLabel;
- (void)syncWithInteractionVC:(UIViewController *)vc animated:(BOOL)animated;
@end

@implementation DKInsRepostRowView {
    NSLayoutConstraint *_heightConstraint;
    NSString *_lastAwemeID;
    BOOL _repostActive;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (CGRectIsEmpty(frame)) frame = CGRectMake(0.0, 0.0, 58.0, 67.0);
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.clearColor;
        self.clipsToBounds = NO;
        self.translatesAutoresizingMaskIntoConstraints = NO;
        _heightConstraint = [self.heightAnchor constraintEqualToConstant:67.0];
        _heightConstraint.priority = UILayoutPriorityRequired - 1;
        _heightConstraint.active = YES;

        _hitButton = [UIButton buttonWithType:UIButtonTypeCustom];
        _hitButton.backgroundColor = UIColor.clearColor;
        _hitButton.accessibilityLabel = @"转发推荐";
        [_hitButton addTarget:self action:@selector(handleDown)
             forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
        [_hitButton addTarget:self action:@selector(handleCancel)
             forControlEvents:UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
        [_hitButton addTarget:self action:@selector(handleTap)
             forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_hitButton];

        _iconView = [[DKInstagramIconView alloc] initWithKind:DKInstagramIconKindRepost];
        [_hitButton addSubview:_iconView];

        _countLabel = [[UILabel alloc] init];
        _countLabel.font = [UIFont monospacedDigitSystemFontOfSize:12.5 weight:UIFontWeightSemibold];
        _countLabel.textColor = UIColor.whiteColor;
        _countLabel.textAlignment = NSTextAlignmentCenter;
        _countLabel.userInteractionEnabled = NO;
        _countLabel.layer.shadowColor = UIColor.blackColor.CGColor;
        _countLabel.layer.shadowOffset = CGSizeMake(0.0, 1.0);
        _countLabel.layer.shadowRadius = 2.0;
        _countLabel.layer.shadowOpacity = 0.38f;
        [_hitButton addSubview:_countLabel];
        [self layoutSubviews];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat h = CGRectGetHeight(self.bounds);
    if (w <= 1.0 || h <= 1.0) return;

    // 与抖音原生右侧 AWEFeedVideoButton（frame={{22, 7}, {58, 53}}，容器 80×67）逐像素对齐。
    // 命中按钮铺满整行：UIControl 只在触点落于按钮 bounds 内时才派发 TouchUpInside，
    // 之前按钮只占右侧 58pt（x=22），左侧 22pt 即使命中到按钮也会被当成 TouchUpOutside。
    CGFloat btnW = MIN(w, 58.0);
    CGFloat btnX = MAX(0.0, w - btnW);
    CGFloat btnH = MIN(53.0, MAX(48.0, h - 10.0));
    CGFloat btnY = (h >= 60.0) ? 7.0 : MAX(0.0, (h - btnH) * 0.5);
    _hitButton.frame = CGRectMake(0.0, 0.0, w, h);
    _iconView.frame = CGRectMake(btnX + (btnW - 36.0) * 0.5, btnY, 36.0, 36.0);
    _countLabel.frame = CGRectMake(btnX, btnY + 37.0, btnW, 16.0);
}

- (void)syncWithInteractionVC:(UIViewController *)vc animated:(BOOL)animated {
    _interactionVC = vc;
    if (!vc) return;

    NSString *awemeID = nil;
    @try {
        id m = [vc valueForKey:@"model"];
        awemeID = [m valueForKey:@"itemID"];
    } @catch (__unused NSException *e) {}

    BOOL sameModel = (awemeID.length && [awemeID isEqualToString:_lastAwemeID]);
    if (!animated && sameModel && _countLabel.text.length > 0) {
        CGFloat hdrExp = DKInstagramSceneHDRExposureForInteractionVC(vc);
        _iconView.hdrExposure = hdrExp;
        DKInsSetLayerHDR(_countLabel.layer, NO);
        _countLabel.textColor = UIColor.whiteColor;
        _countLabel.alpha = 1.0;
        return;
    }
    if (awemeID.length) _lastAwemeID = [awemeID copy];

    BOOL active = NO;
    long long count = 0;
    BOOL supported = NO;
    DKInsQueryRepostState(vc, &active, &count, &supported);
    if (!active && awemeID.length && DKInstagramIsLocallyReposted(awemeID)) {
        active = YES;
        count += 1;
    }

    _repostActive = active;
    CGFloat hdrExp = DKInstagramSceneHDRExposureForInteractionVC(vc);
    _iconView.hdrExposure = hdrExp;
    DKInsSetLayerHDR(_countLabel.layer, NO);
    _countLabel.textColor = UIColor.whiteColor;
    _countLabel.alpha = 1.0;
    [_iconView setActive:active animated:(animated && sameModel)];

    NSString *formatted = DKInsFormatCountString(count);
    _countLabel.text = formatted.length ? formatted : @"转发";
}

- (void)handleDown {
    [_iconView setPressed:YES];
}

- (void)handleCancel {
    [_iconView setPressed:NO];
}

- (void)handleTap {
    [_iconView setPressed:NO];
    UIViewController *vc = _interactionVC;
    if (!vc) return;
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    BOOL invoked = DKInsTriggerRepostAction(vc);
    if (invoked) {
        // 触发真实原生动作后延迟回读模型与视图真实状态（绝不假造激活态）
        __weak typeof(self) weakSelf = self;
        __weak UIViewController *weakVC = vc;
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.18 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf syncWithInteractionVC:weakVC animated:YES];
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.65 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            [weakSelf syncWithInteractionVC:weakVC animated:YES];
        });
    }
}

@end

#pragma mark - 第六键 More（=）行视图（点击弹出 Instagram 风格三段卡片操作面板）

@interface DKInsMoreRowView : UIView
@property (nonatomic, weak) UIViewController *interactionVC;
@property (nonatomic, strong, readonly) UIButton *hitButton;
@property (nonatomic, strong, readonly) DKInstagramIconView *iconView;
- (void)syncWithInteractionVC:(UIViewController *)vc;
- (void)dk_handleFallbackTap;
@end

// 第六键点击轨迹（最近 14 条），供探针输出定位「点击无响应」断在哪一层：按钮触摸 / 手势取消 / 行 Tap / 动作结果。
static NSMutableArray<NSString *> *gDKInsMoreTapTrace;
static void DKInsMoreTraceAppend(NSString *event) {
    if (!event.length || !NSThread.isMainThread) return;
    if (!gDKInsMoreTapTrace) gDKInsMoreTapTrace = [NSMutableArray array];
    [gDKInsMoreTapTrace addObject:event];
    while (gDKInsMoreTapTrace.count > 14) [gDKInsMoreTapTrace removeObjectAtIndex:0];
}
static NSString *DKInsMoreTapTraceText(void) {
    return gDKInsMoreTapTrace.count ? [gDKInsMoreTapTrace componentsJoinedByString:@"→"] : @"无";
}

// 祖先链上是否有「非 Tap」手势已识别（长按/滑动/捏合等）：被这类手势取消的触摸不算点击，避免滑动时误弹面板。
static BOOL DKInsMoreAncestorNonTapGestureActive(UIView *view) {
    for (UIView *v = view.superview; v; v = v.superview) {
        for (UIGestureRecognizer *g in v.gestureRecognizers) {
            if (!g.enabled) continue;
            UIGestureRecognizerState st = g.state;
            if (st != UIGestureRecognizerStateBegan && st != UIGestureRecognizerStateChanged
                && st != UIGestureRecognizerStateRecognized) continue;
            if ([g isKindOfClass:UITapGestureRecognizer.class]) continue;
            return YES;
        }
    }
    return NO;
}

// 原生抖音长按面板是否真的已经出现在屏幕上（呈现的 VC 链或窗口视图树里能看到 LongPressPanel 类）。
static BOOL DKInsLongPressPanelShowingInView(UIView *view, NSInteger depth) {
    if (!view || depth > 7) return NO;
    NSString *cls = NSStringFromClass(view.class);
    if ([cls containsString:@"LongPressPanel"] && !view.hidden && view.alpha > 0.01) return YES;
    for (UIView *sub in view.subviews) {
        if (DKInsLongPressPanelShowingInView(sub, depth + 1)) return YES;
    }
    return NO;
}

static BOOL DKInsLongPressPanelShowing(void) {
    for (UIWindow *window in UIApplication.sharedApplication.windows) {
        if (window.hidden || window.alpha <= 0.01) continue;
        UIViewController *vc = window.rootViewController;
        NSInteger guard = 0;
        while (vc && guard++ < 12) {
            if ([NSStringFromClass(vc.class) containsString:@"LongPressPanel"]) return YES;
            vc = (vc.presentedViewController && !vc.presentedViewController.isBeingDismissed) ? vc.presentedViewController : nil;
        }
        if (DKInsLongPressPanelShowingInView(window, 0)) return YES;
    }
    return NO;
}

// 行内命中按钮：除常规 TouchUpInside 外，若原生手势（cancelsTouchesInView=1）抢走触摸把按钮触摸取消，
// 只要抬手时仍是「短按 + 未拖动 + 落点在本行内」且不是长按/滑动手势，就按一次点击补发，保证整行左右都能触发。
@interface DKInsMoreHitButton : UIButton
@property (nonatomic, weak) DKInsMoreRowView *ownerRow;
@end

@implementation DKInsMoreHitButton {
    CGPoint _dkDownPoint;
    CFTimeInterval _dkDownTime;
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *touch = touches.anyObject;
    _dkDownPoint = [touch locationInView:self];
    _dkDownTime = CACurrentMediaTime();
    DKInsMoreTraceAppend(@"按下");
    [super touchesBegan:touches withEvent:event];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    DKInsMoreTraceAppend(@"抬起");
    [super touchesEnded:touches withEvent:event];
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    UITouch *touch = touches.anyObject;
    CGPoint point = [touch locationInView:self];
    CFTimeInterval duration = CACurrentMediaTime() - _dkDownTime;
    CGFloat dx = point.x - _dkDownPoint.x;
    CGFloat dy = point.y - _dkDownPoint.y;
    CGFloat moved = sqrt(dx * dx + dy * dy);
    BOOL inside = CGRectContainsPoint(self.bounds, point);
    BOOL otherGesture = DKInsMoreAncestorNonTapGestureActive(self);
    BOOL tapLike = inside && duration < 0.55 && moved < 18.0 && !otherGesture;
    DKInsMoreTraceAppend([NSString stringWithFormat:@"取消(%.2fs 移%.0f %@%@)", duration, moved,
                          inside ? @"内" : @"外", otherGesture ? @" 其它手势" : @""]);
    [super touchesCancelled:touches withEvent:event];
    if (tapLike && self.ownerRow) [self.ownerRow dk_handleFallbackTap];
}
@end

static const CGFloat kDKInsMusicTileSide = 26.0;
// 命中按钮在 34pt 行外上下各外扩 8pt（按钮高 = 行高 + 16），图标仍在按钮内垂直居中（视觉位置不变）。
static const CGFloat kDKInsMoreBtnTop = -8.0;
static const CGFloat kDKInsMoreBtnPadV = 16.0;

@implementation DKInsMoreRowView {
    NSLayoutConstraint *_heightConstraint;
    UIImageView *_coverView;
    NSTimer *_alternateTimer;
    BOOL _showingCover;
    NSString *_coverURLLoaded;
    NSString *_boundAwemeID;
    CFTimeInterval _lastTapTime;
    UITapGestureRecognizer *_rowTap;
    NSHashTable<UIGestureRecognizer *> *_rowTapYielding;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if (CGRectIsEmpty(frame)) frame = CGRectMake(0.0, 0.0, 58.0, 34.0);
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.clearColor;
        self.clipsToBounds = NO;
        self.translatesAutoresizingMaskIntoConstraints = NO;
        // 紧凑 34pt 行高（配合 dk_dockOpticalBounds 字形底边测量），使「=」紧接收藏计数下方并与左下角文案行水平精准对齐
        _heightConstraint = [self.heightAnchor constraintEqualToConstant:34.0];
        _heightConstraint.priority = UILayoutPriorityRequired - 1;
        _heightConstraint.active = YES;

        DKInsMoreHitButton *moreButton = [DKInsMoreHitButton buttonWithType:UIButtonTypeCustom];
        moreButton.ownerRow = self;
        _hitButton = moreButton;
        _hitButton.backgroundColor = UIColor.clearColor;
        _hitButton.accessibilityLabel = @"更多选项";
        [_hitButton addTarget:self action:@selector(handleDown)
             forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
        [_hitButton addTarget:self action:@selector(handleCancel)
             forControlEvents:UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
        [_hitButton addTarget:self action:@selector(handleTap)
             forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_hitButton];

        // 更多态：纯「=」图标，无外部方框
        _iconView = [[DKInstagramIconView alloc] initWithKind:DKInstagramIconKindMore];
        _iconView.userInteractionEnabled = NO;
        [_hitButton addSubview:_iconView];

        // 音乐封面态：精致 26×26 圆角小方块（圆角 6pt + 细白描边），与「=」光学中心重合，仅交叉淡入淡出不跳位
        _coverView = [[UIImageView alloc] initWithFrame:CGRectZero];
        _coverView.contentMode = UIViewContentModeScaleAspectFill;
        _coverView.clipsToBounds = YES;
        _coverView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.14];
        _coverView.layer.cornerRadius = 6.0;
        _coverView.layer.borderWidth = 1.5;
        _coverView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.90].CGColor;
        _coverView.userInteractionEnabled = NO;
        _coverView.alpha = 0.0;
        [_hitButton addSubview:_coverView];

        // 行级 Tap 兜底：原生手势（单击暂停/双击等）若 cancelTouchesInView 吃掉按钮触摸，本手势仍会识别并触发同一动作；
        // 与按钮 TouchUpInside 共用 handleTap 的 0.3s 去重，不会重复触发。
        // 优先级用显式 failure requirement 建立（[原生 Tap requireGestureRecognizerToFail:rowTap]）：
        // 不依赖 delegate 的 shouldBeRequiredToFailBy…（写反后本行 Tap 会等原生 Tap 失败，整行按钮都会被原生手势 cancel）。
        _rowTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleRowTapGesture:)];
        _rowTap.cancelsTouchesInView = NO;
        _rowTap.delaysTouchesBegan = NO;
        _rowTap.delaysTouchesEnded = NO;
        [self addGestureRecognizer:_rowTap];

        [self layoutSubviews];
    }
    return self;
}

- (CGSize)intrinsicContentSize {
    return CGSizeMake(58.0, 34.0);
}

- (CGRect)dk_dockOpticalBounds {
    // 用行自身几何推算「=」字形光学框：栈刚设置行 frame 时，行内按钮/图标可能仍是上一轮高度的旧 frame，
    // 直接读子视图 frame 会把光学底边算偏 5~10pt，导致右栏底边对齐忽高忽低。字形只取决于图标尺寸，按固定布局公式还原。
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat h = CGRectGetHeight(self.bounds);
    if (w <= 1.0 || h <= 1.0) return self.bounds;
    CGFloat btnW = MIN(w, 58.0);
    CGFloat glyphCenterX = w - btnW * 0.5;
    CGFloat iconY = kDKInsMoreBtnTop + (h + kDKInsMoreBtnPadV - 36.0) * 0.5;
    if (_iconView && CGRectGetWidth(_iconView.bounds) > 1.0 && CGRectGetHeight(_iconView.bounds) > 1.0) {
        CGRect optical = [_iconView dk_dockOpticalBounds];
        if (!CGRectIsEmpty(optical) && CGRectGetHeight(optical) > 1.0) {
            return CGRectMake(glyphCenterX - 18.0 + CGRectGetMinX(optical), iconY + CGRectGetMinY(optical),
                              CGRectGetWidth(optical), CGRectGetHeight(optical));
        }
    }
    return CGRectMake(glyphCenterX - 12.0, iconY + 5.9, 27.4, 18.3);
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.hidden || self.alpha <= 0.01 || !self.userInteractionEnabled) return NO;
    // 第六键整行都是合法点按区：行内按钮铺满整行并上下各外扩 8pt。
    return CGRectContainsPoint(CGRectInset(self.bounds, -12.0, -8.0), point);
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (![self pointInside:point withEvent:event]) return nil;
    // 整行（含外扩热区）一律交给行内按钮，不再受按钮 bounds 与行宽差异影响。
    if (_hitButton && !_hitButton.hidden && _hitButton.userInteractionEnabled) return _hitButton;
    return [super hitTest:point withEvent:event];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat h = CGRectGetHeight(self.bounds);
    if (w <= 1.0 || h <= 1.0) return;

    // 命中按钮铺满整行并上下各外扩 8pt：UIControl 只在触点落于按钮 bounds 内时才派发 TouchUpInside，
    // 之前按钮只占右侧 58pt（x=22），左侧 22pt 即使命中到按钮也会被当成 TouchUpOutside 而无响应。
    CGFloat btnW = MIN(w, 58.0);
    CGFloat glyphCenterX = w - btnW * 0.5;
    _hitButton.frame = CGRectMake(0.0, kDKInsMoreBtnTop, w, h + kDKInsMoreBtnPadV);
    CGRect glyphFrame = CGRectMake(glyphCenterX - 18.0, (CGRectGetHeight(_hitButton.bounds) - 36.0) * 0.5, 36.0, 36.0);
    _iconView.frame = glyphFrame;
    // 对齐 DKInstagramIconView 内部 +1.6pt 纵向光学中心，使 26×26 音乐方块与「=」双横杠中心完全重合
    CGFloat coverX = glyphCenterX - kDKInsMusicTileSide * 0.5;
    CGFloat coverY = CGRectGetMidY(glyphFrame) - kDKInsMusicTileSide * 0.5;
    _coverView.frame = CGRectMake(coverX, coverY, kDKInsMusicTileSide, kDKInsMusicTileSide);

    // 行内布局落定后立即刷新右栏底边对齐（此时图标/按钮 frame 才是最新值）。
    UIViewController *page = DKPlayInteractionControllerForView(self);
    if (page && page.isViewLoaded) DKInstagramRightRailAlignToAuthorCard(page);
    // 行进入/更换栈后补一次祖先 Tap 的失败要求（幂等，已处理的手势只记一次）。
    [self dk_rowTapTakesPriority];
}

#pragma mark - 行级 Tap 兜底（原生手势抢触摸时仍可触发）

// 让祖先链上的原生单击手势（单击暂停 / 双击点赞的单击识别等）必须等本行 Tap 失败后才识别。
// 用 [other requireGestureRecognizerToFail:_rowTap] 表达「other 等待 rowTap」，语义确定；
// 只处理 numberOfTapsRequired == 1 的 Tap，避免影响双击点赞与长按/滑动。
- (void)dk_rowTapTakesPriority {
    if (!_rowTap || !self.window) return;
    if (!_rowTapYielding) _rowTapYielding = [NSHashTable weakObjectsHashTable];
    for (UIView *v = self.superview; v && v != self.window; v = v.superview) {
        for (UIGestureRecognizer *g in v.gestureRecognizers) {
            if (!g || g == _rowTap || [_rowTapYielding containsObject:g]) continue;
            if (![g isKindOfClass:UITapGestureRecognizer.class]) continue;
            if (((UITapGestureRecognizer *)g).numberOfTapsRequired != 1) continue;
            [_rowTapYielding addObject:g];
            [g requireGestureRecognizerToFail:_rowTap];
        }
    }
}

- (void)handleRowTapGesture:(UITapGestureRecognizer *)tap {
    if (tap.state != UIGestureRecognizerStateEnded) return;
    DKInsMoreTraceAppend(@"行Tap");
    [self handleTap];
}

// 按钮触摸被原生手势取消后的补发入口（与 TouchUpInside / 行 Tap 共用 handleTap 的 0.3s 去重）。
- (void)dk_handleFallbackTap {
    DKInsMoreTraceAppend(@"取消补发");
    [self handleTap];
}

- (void)handleDown {
    [_iconView setPressed:YES];
}

- (void)handleCancel {
    [_iconView setPressed:NO];
}

- (void)syncWithInteractionVC:(UIViewController *)vc {
    _interactionVC = vc;
    if (!vc) return;
    // 模型绑定后原生手势可能才挂到祖先上，再补一次失败要求。
    [self dk_rowTapTakesPriority];
    DKInsAuthorSnapshot *snap = DKInsReadAuthorSnapshot(vc);
    NSString *awemeID = snap.awemeID ?: @"";
    if (![_boundAwemeID isEqualToString:awemeID]) {
        _boundAwemeID = [awemeID copy];
        _coverURLLoaded = nil;
        _coverView.image = nil;
        _showingCover = NO;
        _coverView.alpha = 0.0;
        _iconView.alpha = 1.0;
        _hitButton.accessibilityLabel = @"更多选项";
    }
    [self dk_refreshCoverWithSnapshot:snap];
}

- (void)dk_refreshCover {
    UIViewController *vc = _interactionVC;
    if (!vc) return;
    [self dk_refreshCoverWithSnapshot:DKInsReadAuthorSnapshot(vc)];
}

- (void)dk_refreshCoverWithSnapshot:(DKInsAuthorSnapshot *)snap {
    if (!snap) return;
    if (snap.liveMusicCoverImage) {
        _coverView.image = snap.liveMusicCoverImage;
        _coverURLLoaded = snap.musicCoverURL;
        return;
    }
    NSString *urlString = snap.musicCoverURL;
    if (!urlString.length || [urlString isEqualToString:_coverURLLoaded]) return;
    _coverURLLoaded = [urlString copy];
    NSString *expectedAweme = [_boundAwemeID copy];
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) return;
    __weak __typeof__(self) weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, __unused NSURLResponse *r, NSError *e) {
        if (e || !data.length) return;
        UIImage *img = [UIImage imageWithData:data];
        if (!img) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            DKInsMoreRowView *strongSelf = weakSelf;
            if (!strongSelf) return;
            if (expectedAweme.length && ![strongSelf->_boundAwemeID isEqualToString:expectedAweme]) return;
            if ([strongSelf->_coverURLLoaded isEqualToString:urlString]) {
                strongSelf->_coverView.image = img;
            }
        });
    }] resume];
}

- (void)dk_alternateTick {
    if (!self.window || self.hidden) return;
    [self dk_refreshCover];
    if (!_coverView.image) {
        // 无封面时保持 More 态，不闪空
        if (_showingCover) {
            _showingCover = NO;
            _coverView.alpha = 0.0;
            _iconView.alpha = 1.0;
            _hitButton.accessibilityLabel = @"更多选项";
        }
        return;
    }
    _showingCover = !_showingCover;
    _hitButton.accessibilityLabel = _showingCover ? @"音乐" : @"更多选项";
    [UIView animateWithDuration:0.35 delay:0.0 options:UIViewAnimationOptionCurveEaseInOut | UIViewAnimationOptionBeginFromCurrentState animations:^{
        self->_coverView.alpha = self->_showingCover ? 1.0 : 0.0;
        self->_iconView.alpha = self->_showingCover ? 0.0 : 1.0;
    } completion:nil];
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [_alternateTimer invalidate];
    _alternateTimer = nil;
    if (self.window) {
        [self dk_refreshCover];
        [self dk_rowTapTakesPriority];
        __weak __typeof__(self) weakSelf = self;
        _alternateTimer = [NSTimer scheduledTimerWithTimeInterval:3.0 repeats:YES block:^(__unused NSTimer *timer) {
            [weakSelf dk_alternateTick];
        }];
        [NSRunLoop.mainRunLoop addTimer:_alternateTimer forMode:NSRunLoopCommonModes];
    }
}

- (void)dealloc {
    [_alternateTimer invalidate];
}

- (void)handleTap {
    [_iconView setPressed:NO];
    UIViewController *vc = _interactionVC;
    if (!vc) {
        DKInsMoreTraceAppend(@"点击(无控制器)");
        return;
    }
    // 行内按钮 TouchUpInside 与行级 Tap 手势共用本入口：0.3s 内只触发一次。
    CFTimeInterval now = CACurrentMediaTime();
    if (now - _lastTapTime < 0.30) {
        DKInsMoreTraceAppend(@"去重");
        return;
    }
    _lastTapTime = now;
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];

    if (_showingCover) {
        DKInsMoreTraceAppend(@"点击(音乐封面)");
        BOOL opened = DKInsOpenMusicDetail(vc);
        DKInsMoreTraceAppend(opened ? @"结果(音乐页)" : @"结果(音乐未打开)");
        return;
    }

    // 更多态：先走原生 showDislikeOnVideo。抖音 41.5 上该入口会返回成功但并不弹面板，
    // 因此 0.45s 后确认原生面板是否真的出现；没有则兜底弹出 INS 底部操作面板，保证点击必有响应。
    BOOL triggered = DKInsTriggerNativeLongPressPanel(vc);
    DKInsMoreTraceAppend(triggered ? @"点击(更多)=已触发" : @"点击(更多)=未触发");
    __weak typeof(self) weakSelf = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        DKInsMoreRowView *row = weakSelf;
        if (!row || !row.window || row.hidden) return;
        if (DKInsLongPressPanelShowing()) {
            DKInsMoreTraceAppend(@"原生面板已显示");
            return;
        }
        DKInsMoreTraceAppend(@"原生未显示→INS面板");
        [row presentInsMoreSheet];
    });
}

// 材质：新键「更菜单液态玻璃」DKMakeGlassChoice 为总开关+清透档；未设置且为 iOS 26+ 时沿用旧「更多菜单样式」单选
// （0 原生 / 1 液态玻璃 / 2 模糊玻璃）。返回值：0 原生 / 1 液态玻璃 / 2 模糊玻璃。
static NSInteger DKInsMoreSheetEffectiveStyle(void) {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    if ([d objectForKey:DKKeyInsMoreSheetGlass]) {
        if (!DKPrefBool(DKKeyInsMoreSheetGlass) || !DKGlassOSAvailable()) {
            return DKGlassOSAvailable() ? 0 : (DKPrefInteger(DKKeyInsMoreSheetStyle) == 0 ? 0 : 2);
        }
        return DKPrefBool(DKKeyInsMoreSheetGlassClear) ? 1 : 2;
    }
    NSInteger legacy = DKPrefInteger(DKKeyInsMoreSheetStyle);
    if (legacy == 1 && !DKGlassOSAvailable()) legacy = 2;
    return legacy;
}

// 兜底：弹出 Instagram 风格三段底部操作面板（音乐头 / 拍同款 / 合拍和拼接 / 听抖音 / 保存视频 / 播放与更多选项 / 不感兴趣 / 举报）。
- (void)presentInsMoreSheet {
    UIViewController *vc = _interactionVC;
    if (!vc) return;
    UIWindow *win = self.window ?: vc.viewIfLoaded.window;
    if (!win) return;
    DKInsAuthorSnapshot *snap = DKInsReadAuthorSnapshot(vc);
    NSString *title = snap.musicTitle.length
        ? snap.musicTitle
        : (snap.authorName.length ? [NSString stringWithFormat:@"原创音频 · %@", snap.authorName] : @"原创音频");
    __weak UIViewController *weakVC = vc;
    [DKInstagramMoreSheetView presentInWindow:win
                                        style:(NSInteger)DKInsMoreSheetEffectiveStyle()
                                   audioTitle:title
                                audioSubtitle:@"音频 · 去听音乐"
                                   coverImage:snap.liveMusicCoverImage
                                     coverURL:snap.musicCoverURL
                                    configure:^(DKInstagramMoreSheetView *sheet) {
        sheet.onTapMusic = ^{ UIViewController *sVC = weakVC; if (sVC) DKInsOpenMusicDetail(sVC); };
        sheet.onTapShootSame = ^{ UIViewController *sVC = weakVC; if (sVC) DKInsTriggerShootSame(sVC); };
        sheet.onTapDuet = ^{ UIViewController *sVC = weakVC; if (sVC) DKInsTriggerDuet(sVC); };
        sheet.onTapListenDouyin = ^{ UIViewController *sVC = weakVC; if (sVC) DKInsTriggerListenDouyin(sVC); };
        sheet.onTapSaveMedia = ^{ UIViewController *sVC = weakVC; if (sVC) DKInsTriggerSaveMedia(sVC); };
        sheet.onTapClearScreen = ^{
            UIViewController *sVC = weakVC;
            UIWindow *host = sVC.viewIfLoaded.window;
            if (host) DKSmartCleanQuickClearToggleInWindow(host);
        };
        sheet.onTapMoreNative = ^{ UIViewController *sVC = weakVC; if (sVC) DKInsTriggerNativeLongPressPanel(sVC); };
        sheet.onTapDislike = ^{ UIViewController *sVC = weakVC; if (sVC) DKInsTriggerDislike(sVC); };
        sheet.onTapReport = ^{ UIViewController *sVC = weakVC; if (sVC) DKInsTriggerReport(sVC); };
    }];
}

@end

#pragma mark - 右侧栈识别与 Instagram 六键重排及独立开关

typedef NS_ENUM(NSInteger, DKInsRightRowRole) {
    DKInsRightRowOther = 0,
    DKInsRightRowLike,
    DKInsRightRowComment,
    DKInsRightRowFavorite,
    DKInsRightRowShare,
};

static DKInsRightRowRole DKInsRoleForRightRow(UIView *row) {
    if (!row || [row isKindOfClass:DKInsRepostRowView.class] || [row isKindOfClass:DKInsMoreRowView.class]) {
        return DKInsRightRowOther;
    }
    if (![row respondsToSelector:@selector(element)]) return DKInsRightRowOther;
    id elem = ((id (*)(id, SEL))objc_msgSend)(row, @selector(element));
    if (!elem) return DKInsRightRowOther;
    NSString *clsName = NSStringFromClass([elem class]);
    if ([clsName containsString:@"LikeElement"]) return DKInsRightRowLike;
    if ([clsName containsString:@"CommentElement"]) return DKInsRightRowComment;
    if ([clsName containsString:@"FavoriteElement"]) return DKInsRightRowFavorite;
    if ([clsName containsString:@"ShareElement"]) return DKInsRightRowShare;
    return DKInsRightRowOther;
}

static BOOL DKInsApplyNativeRightRowVisible(UIView *row, BOOL visible) {
    if (!row) return NO;
    BOOL hiddenByUs = [objc_getAssociatedObject(row, &kDKInsRightHiddenByUsKey) boolValue];
    if (!visible) {
        BOOL changed = NO;
        if (!hiddenByUs) {
            objc_setAssociatedObject(row, &kDKInsRightHiddenByUsKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            changed = YES;
        }
        if (!row.isHidden) { row.hidden = YES; changed = YES; }
        if (!DKAdjustIsSmartCollapsed(row)) { DKAdjustSetSmartCollapsed(row, YES); changed = YES; }
        return changed;
    } else if (hiddenByUs) {
        objc_setAssociatedObject(row, &kDKInsRightHiddenByUsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DKAdjustSetSmartCollapsed(row, NO);
        if (row.isHidden) row.hidden = NO;
        return YES;
    }
    return NO;
}

static void DKInsSyncRightRailStack(AWEElementStackView *stack) {
    if (!stack || objc_getAssociatedObject(stack, &kDKInsRightSyncingKey)) return;
    AWEPlayInteractionViewController *vc = (id)DKPlayInteractionControllerForView(stack);
    if (!vc || vc.rightContainerView != stack) return;
    UIView *likeRow = nil;
    UIView *commentRow = nil;
    UIView *favoriteRow = nil;
    UIView *shareRow = nil;
    for (UIView *r in stack.arrangedSubviews) {
        DKInsRightRowRole role = DKInsRoleForRightRow(r);
        if (role == DKInsRightRowLike) likeRow = r;
        else if (role == DKInsRightRowComment) commentRow = r;
        else if (role == DKInsRightRowFavorite) favoriteRow = r;
        else if (role == DKInsRightRowShare) shareRow = r;
    }
    if (!likeRow || !commentRow) return;
    objc_setAssociatedObject(stack, &kDKInsRightSyncingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    if (!gInsRightStacks) gInsRightStacks = [NSHashTable weakObjectsHashTable];
    [gInsRightStacks addObject:stack];

    BOOL active = DKInstagramRightIconsActive();
    DKInsRepostRowView *repostRow = objc_getAssociatedObject(stack, &kDKInsRepostRowKey);
    DKInsMoreRowView *moreRow = objc_getAssociatedObject(stack, &kDKInsMoreRowKey);
    BOOL mutated = NO;

    if (active) {
        // 首次接管记下抖音原生行顺序，供切回「原生」时瞬时精确复原。
        if (!objc_getAssociatedObject(stack, &kDKInsRightOrigOrderKey)) {
            NSMutableArray<UIView *> *orig = [NSMutableArray array];
            for (UIView *r in stack.arrangedSubviews) {
                if (![r isKindOfClass:DKInsRepostRowView.class] && ![r isKindOfClass:DKInsMoreRowView.class]) {
                    [orig addObject:r];
                }
            }
            objc_setAssociatedObject(stack, &kDKInsRightOrigOrderKey, orig, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }

        // 1. 确保 Share 排在 Favorite（Save）之前 → 顺序严格为 Like → Comment → Repost → Share → Save → More(=)
        if (shareRow && favoriteRow) {
            NSUInteger shareIdx = [stack.arrangedSubviews indexOfObjectIdenticalTo:shareRow];
            NSUInteger favIdx = [stack.arrangedSubviews indexOfObjectIdenticalTo:favoriteRow];
            if (shareIdx != NSNotFound && favIdx != NSNotFound && shareIdx > favIdx) {
                [stack removeArrangedSubview:shareRow];
                [stack insertArrangedSubview:shareRow atIndex:favIdx];
                mutated = YES;
            }
        }

        // 2. 应用四个原生键独立显隐开关（Like / Comment / Share / Favorite）
        if (DKInsApplyNativeRightRowVisible(likeRow, DKInstagramShowsRightLike())) mutated = YES;
        if (DKInsApplyNativeRightRowVisible(commentRow, DKInstagramShowsRightComment())) mutated = YES;
        if (DKInsApplyNativeRightRowVisible(shareRow, DKInstagramShowsRightShare())) mutated = YES;
        if (DKInsApplyNativeRightRowVisible(favoriteRow, DKInstagramShowsRightFavorite())) mutated = YES;

        // 3. 在 Comment 之后、Share 之前按开关挂载真实 Repost（推荐给朋友）行
        BOOL showRepost = DKInstagramShowsRightRepost();
        if (showRepost && commentRow) {
            if (!repostRow) {
                repostRow = [[DKInsRepostRowView alloc] initWithFrame:CGRectZero];
                objc_setAssociatedObject(stack, &kDKInsRepostRowKey, repostRow, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            NSUInteger commentIdx = [stack.arrangedSubviews indexOfObjectIdenticalTo:commentRow];
            NSUInteger curRepostIdx = [stack.arrangedSubviews indexOfObjectIdenticalTo:repostRow];
            NSUInteger targetIdx = (commentIdx != NSNotFound) ? (commentIdx + 1) : stack.arrangedSubviews.count;
            if (curRepostIdx == NSNotFound) {
                [stack insertArrangedSubview:repostRow atIndex:MIN(targetIdx, stack.arrangedSubviews.count)];
                mutated = YES;
            } else if (curRepostIdx != targetIdx && curRepostIdx + 1 != targetIdx) {
                [stack removeArrangedSubview:repostRow];
                NSUInteger cIdx2 = [stack.arrangedSubviews indexOfObjectIdenticalTo:commentRow];
                NSUInteger ins = (cIdx2 != NSNotFound) ? (cIdx2 + 1) : stack.arrangedSubviews.count;
                [stack insertArrangedSubview:repostRow atIndex:MIN(ins, stack.arrangedSubviews.count)];
                mutated = YES;
            }
            repostRow.hidden = NO;
            [repostRow syncWithInteractionVC:vc animated:NO];
        } else if (repostRow) {
            DKAdjustSetDockTranslation(repostRow, 0);
            DKAdjustTransform(repostRow, CGAffineTransformIdentity);
            [stack removeArrangedSubview:repostRow];
            [repostRow removeFromSuperview];
            objc_setAssociatedObject(stack, &kDKInsRepostRowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            repostRow = nil;
            mutated = YES;
        }

        // 4. 在 Favorite（Save）下方按开关挂载第六键 More（=）行
        BOOL showMore = DKInstagramShowsRightMore();
        UIView *anchorBeforeMore = favoriteRow ?: shareRow ?: repostRow ?: commentRow ?: likeRow;
        if (showMore && anchorBeforeMore) {
            if (!moreRow) {
                moreRow = [[DKInsMoreRowView alloc] initWithFrame:CGRectZero];
                objc_setAssociatedObject(stack, &kDKInsMoreRowKey, moreRow, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            [moreRow syncWithInteractionVC:vc];
            moreRow.iconView.hdrExposure = DKInstagramSceneHDRExposureForInteractionVC(vc);
            NSUInteger anchorIdx = [stack.arrangedSubviews indexOfObjectIdenticalTo:anchorBeforeMore];
            NSUInteger curMoreIdx = [stack.arrangedSubviews indexOfObjectIdenticalTo:moreRow];
            NSUInteger targetIdx = (anchorIdx != NSNotFound) ? (anchorIdx + 1) : stack.arrangedSubviews.count;
            if (curMoreIdx == NSNotFound) {
                [stack insertArrangedSubview:moreRow atIndex:MIN(targetIdx, stack.arrangedSubviews.count)];
                mutated = YES;
            } else if (curMoreIdx != targetIdx && curMoreIdx + 1 != targetIdx) {
                [stack removeArrangedSubview:moreRow];
                NSUInteger aIdx2 = [stack.arrangedSubviews indexOfObjectIdenticalTo:anchorBeforeMore];
                NSUInteger ins = (aIdx2 != NSNotFound) ? (aIdx2 + 1) : stack.arrangedSubviews.count;
                [stack insertArrangedSubview:moreRow atIndex:MIN(ins, stack.arrangedSubviews.count)];
                mutated = YES;
            }
            moreRow.hidden = NO;
        } else if (moreRow) {
            DKAdjustSetDockTranslation(moreRow, 0);
            DKAdjustTransform(moreRow, CGAffineTransformIdentity);
            [stack removeArrangedSubview:moreRow];
            [moreRow removeFromSuperview];
            objc_setAssociatedObject(stack, &kDKInsMoreRowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            moreRow = nil;
            mutated = YES;
        }
    } else {
        // 关闭 Instagram风 时彻底拆掉 Repost / More 行、还原被单独隐藏的原生键并无损复原抖音原生顺序
        if (repostRow) {
            DKAdjustSetDockTranslation(repostRow, 0);
            DKAdjustTransform(repostRow, CGAffineTransformIdentity);
            [stack removeArrangedSubview:repostRow];
            [repostRow removeFromSuperview];
            objc_setAssociatedObject(stack, &kDKInsRepostRowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            mutated = YES;
        }
        if (moreRow) {
            DKAdjustSetDockTranslation(moreRow, 0);
            DKAdjustTransform(moreRow, CGAffineTransformIdentity);
            [stack removeArrangedSubview:moreRow];
            [moreRow removeFromSuperview];
            objc_setAssociatedObject(stack, &kDKInsMoreRowKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            mutated = YES;
        }
        for (UIView *r in stack.arrangedSubviews) {
            if (DKInsApplyNativeRightRowVisible(r, YES)) mutated = YES;
        }
        NSArray<UIView *> *orig = objc_getAssociatedObject(stack, &kDKInsRightOrigOrderKey);
        if (orig.count > 0) {
            objc_setAssociatedObject(stack, &kDKInsRightOrigOrderKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            NSUInteger cursor = 0;
            for (UIView *r in orig) {
                if (DKInsApplyNativeRightRowVisible(r, YES)) mutated = YES;
                if (r.superview == stack && [stack.arrangedSubviews containsObject:r]) {
                    NSUInteger cur = [stack.arrangedSubviews indexOfObjectIdenticalTo:r];
                    if (cur != cursor && cursor < stack.arrangedSubviews.count) {
                        [stack removeArrangedSubview:r];
                        [stack insertArrangedSubview:r atIndex:MIN(cursor, stack.arrangedSubviews.count)];
                        mutated = YES;
                    }
                    cursor++;
                }
            }
        }
    }

    objc_setAssociatedObject(stack, &kDKInsRightSyncingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void DKInstagramRightRailRefresh(void) {
    for (AWEElementStackView *stack in gInsRightStacks.allObjects) {
        DKInsSyncRightRailStack(stack);
        [stack setNeedsLayout];
    }
}

#pragma mark - INS 右栏底边对齐（与左下作者/文案卡底边对齐）

// 抖音原生布局会把右侧栈底边贴到 related 栏 / 进度条容器上方：有「相关搜索」等底部栏目时整栏被顶高 30pt，
// 行数不同时位置也不同。INS 作者浮层激活时，右栏底边应固定对齐左下作者/文案卡的底边：
// 取右栏最底一行可见内容的光学底边（「=」/收藏等字形），把整栈平移到与作者卡底边齐平。
// 平移写入 Dock 平移通道（DKAdjustSetDockTranslation），与「互动区域上移」的外观偏移叠加，互不覆盖。
static char kDKInsRailAlignLastDyKey;

// 用户自由调节：INS 播放页右侧互动栏的左右偏移（正值右移）。纵向偏移在下方对齐计算里与作者卡底边叠加。
CGFloat DKInsRailHorizontalOffset(void) {
    if (!DKInstagramStyleEnabled()) return 0.0;
    return (CGFloat)DKAdjustValue(DKKeyInsRailOffsetX);
}

void DKInstagramRightRailAlignToAuthorCard(UIViewController *page) {
    if (!NSThread.isMainThread || !page) return;
    if (!page.isViewLoaded) return;
    UIView *root = page.view;
    UIView *right = nil;
    SEL rightSel = NSSelectorFromString(@"rightContainerView");
    if ([page respondsToSelector:rightSel]) {
        right = ((id (*)(id, SEL))objc_msgSend)(page, rightSel);
    }
    if (!right || right.superview != root) return;
    if (!DKInstagramAuthorOverlayActive()) {
        // 关闭 Instagram 作者浮层后撤回对齐平移，右栏回到抖音原生位置。
        objc_setAssociatedObject(right, &kDKInsRailAlignLastDyKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (fabs(DKAdjustDockTranslation(right)) > 0.001) DKAdjustSetDockTranslation(right, 0.0);
        return;
    }
    if (right.hidden || right.alpha <= 0.01) return;
    Class cardCls = NSClassFromString(@"DKInstagramAuthorView");
    UIView *card = nil;
    for (UIView *sub in root.subviews) {
        if (cardCls && [sub isKindOfClass:cardCls] && !sub.hidden && sub.alpha > 0.01 && !CGRectIsEmpty(sub.bounds)) {
            card = sub;
            break;
        }
    }
    if (!card) return;
    CGFloat cardBottom = CGRectGetMaxY(card.frame);
    CGFloat rootH = CGRectGetHeight(root.bounds);
    if (!isfinite(cardBottom) || !(cardBottom > rootH * 0.35 && cardBottom <= rootH + 110.0)) return;
    CGFloat stackH = CGRectGetHeight(right.bounds);
    if (stackH <= 1.0) return;

    NSArray<UIView *> *rows = [right isKindOfClass:UIStackView.class]
        ? ((UIStackView *)right).arrangedSubviews : right.subviews;
    CGFloat opticalInStack = NAN;
    for (UIView *row in rows.reverseObjectEnumerator) {
        if (row.hidden || row.alpha <= 0.01 || CGRectIsEmpty(row.bounds)) continue;
        // 栈只设置行 frame；行内按钮/图标的 frame 要等该行自己的 layoutSubviews 才更新（可能还是上一轮高度的旧值）。
        // 测量前先强制行内布局落定，否则光学底边会偏差 5~10pt，造成右栏底边偶尔对不齐。
        [row layoutIfNeeded];
        CGFloat bottom = NAN;
        SEL opticalSel = NSSelectorFromString(@"dk_dockOpticalBounds");
        if ([row respondsToSelector:opticalSel]) {
            CGRect local = ((CGRect (*)(id, SEL))objc_msgSend)(row, opticalSel);
            CGRect r = [row convertRect:local toView:right];
            if (!CGRectIsEmpty(r)) bottom = CGRectGetMaxY(r);
        }
        if (!isfinite(bottom)) {
            for (UIView *sub in row.subviews) {
                if (sub.hidden || CGRectIsEmpty(sub.bounds)) continue;
                CGRect r;
                if ([sub respondsToSelector:opticalSel]) {
                    CGRect local = ((CGRect (*)(id, SEL))objc_msgSend)(sub, opticalSel);
                    r = [sub convertRect:local toView:right];
                } else {
                    r = [sub convertRect:sub.bounds toView:right];
                }
                if (CGRectIsEmpty(r)) continue;
                bottom = isfinite(bottom) ? MAX(bottom, CGRectGetMaxY(r)) : CGRectGetMaxY(r);
            }
        }
        if (isfinite(bottom)) {
            opticalInStack = bottom;
            break;
        }
    }
    if (!isfinite(opticalInStack)) opticalInStack = stackH;

    CGFloat restBottom = CGRectGetMaxY(DKAdjustLayoutFrame(right));
    if (!isfinite(restBottom)) return;
    CGFloat restOpticalBottom = restBottom - (stackH - opticalInStack);
    // 外观 transform（互动区域上移 / 缩放等）也作用在整栈上：DKAdjustLayoutFrame 取的是不含 transform 的布局框，
    // 若直接按它求 dy，最终光学底边会再被外观 ty 带偏（「上移=10pt」时右栏就比文案高 10pt）。
    // 这里把外观 ty 一并计入，让最终「光学底边」严格落在作者卡底边（文案底边）上。
    CGFloat dockNow = DKAdjustDockTranslation(right);
    CGFloat appearanceTy = right.transform.ty - dockNow;
    if (!isfinite(appearanceTy)) appearanceTy = 0.0;
    CGFloat dy = (cardBottom - (CGFloat)DKAdjustValue(DKKeyInsRailOffsetY)) - (restOpticalBottom + appearanceTy);
    if (!isfinite(dy) || fabs(dy) > 240.0) return;
    NSNumber *prev = objc_getAssociatedObject(right, &kDKInsRailAlignLastDyKey);
    if (prev && fabs(prev.doubleValue - dy) < 0.25 && fabs(dockNow - dy) < 0.25) return;
    objc_setAssociatedObject(right, &kDKInsRailAlignLastDyKey, @(dy), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [UIView performWithoutAnimation:^{
        DKAdjustSetDockTranslation(right, dy);
    }];
    [CATransaction commit];
}

NSString *DKInstagramRightRailAlignDiagnostics(void) {
    if (!NSThread.isMainThread) return @"右栏对齐=(非主线程跳过)";
    UIWindow *window = nil;
    for (AWEElementStackView *s in gInsRightStacks.allObjects) {
        if (!s.window || s.hidden || s.superview.hidden) continue;
        AWEPlayInteractionViewController *vc = (id)DKPlayInteractionControllerForView(s);
        if (!vc || !vc.isViewLoaded || vc.rightContainerView != s || !vc.isDisplaying) continue;
        window = s.window;
        UIView *root = vc.view;
        UIView *card = nil;
        Class cardCls = NSClassFromString(@"DKInstagramAuthorView");
        for (UIView *sub in root.subviews) {
            if (cardCls && [sub isKindOfClass:cardCls] && !sub.hidden && sub.alpha > 0.01) { card = sub; break; }
        }
        CGRect layout = DKAdjustLayoutFrame(s);
        CGFloat dock = DKAdjustDockTranslation(s);
        CGFloat appearance = s.transform.ty - dock;
        return [NSString stringWithFormat:@"右栏对齐 stack.y=%.2f h=%.2f ty=%.2f(外观=%.2f dock=%.2f) 布局底=%.2f 视觉底=%.2f 卡底=%@ 屏幕=%@",
                layout.origin.y, layout.size.height, s.transform.ty, appearance, dock,
                CGRectGetMaxY(layout), CGRectGetMaxY(layout) + s.transform.ty,
                card ? [NSString stringWithFormat:@"%.2f", CGRectGetMaxY(card.frame)] : @"无",
                window ? NSStringFromCGRect([s convertRect:s.bounds toView:window]) : @"-"];
    }
    return @"右栏对齐=(无可见右栈)";
}

NSString *DKInstagramMoreRowHitDiagnostics(void) {
    // 只读诊断：报告当前屏内右栈第六键（更多）行的真实 hitTest 归属与祖先手势，用于定位「左半边无响应」被谁截获。
    if (!NSThread.isMainThread) return @"更多行命中=(非主线程跳过)";
    UIWindow *window = nil;
    AWEElementStackView *stack = nil;
    for (AWEElementStackView *s in gInsRightStacks.allObjects) {
        if (!s.window || !s.superview || s.hidden) continue;
        AWEPlayInteractionViewController *vc = (id)DKPlayInteractionControllerForView(s);
        if (!vc || !vc.isViewLoaded || vc.rightContainerView != s) continue;
        CGRect inWindow = [s convertRect:s.bounds toView:s.window];
        if (CGRectIsEmpty(inWindow) || !CGRectIntersectsRect(inWindow, s.window.bounds)) continue;
        stack = s;
        window = s.window;
        if (vc.isDisplaying) break;
    }
    if (!stack || !window) return @"更多行命中=(无可见右栈)";
    UIView *row = objc_getAssociatedObject(stack, &kDKInsMoreRowKey);
    if (!row || row.hidden || !row.window) return @"更多行命中=(无可见更多行)";
    CGRect rowInWindow = [row convertRect:row.bounds toView:window];
    NSMutableArray<NSString *> *probes = [NSMutableArray array];
    NSArray<NSNumber *> *offsets = @[@(-12), @(2), @(12), @(22), @(40), @(70), @(86)];
    for (NSNumber *off in offsets) {
        CGPoint pt = CGPointMake(CGRectGetMinX(rowInWindow) + off.doubleValue, CGRectGetMidY(rowInWindow));
        UIView *hit = [window hitTest:pt withEvent:nil];
        BOOL inside = hit && (hit == row || [hit isDescendantOfView:row]);
        [probes addObject:[NSString stringWithFormat:@"x%+d→%@%@", off.intValue,
                           hit ? NSStringFromClass(hit.class) : @"nil", inside ? @"✓" : @"✗"]];
    }
    NSMutableArray<NSString *> *gestures = [NSMutableArray array];
    NSUInteger depth = 0;
    for (UIView *v = row; v && v != window && depth < 8; v = v.superview, depth++) {
        for (UIGestureRecognizer *g in v.gestureRecognizers) {
            NSString *extra = @"";
            if ([g isKindOfClass:UITapGestureRecognizer.class]) {
                extra = [NSString stringWithFormat:@"/taps=%lu", (unsigned long)((UITapGestureRecognizer *)g).numberOfTapsRequired];
            } else if ([g isKindOfClass:UILongPressGestureRecognizer.class]) {
                extra = [NSString stringWithFormat:@"/press=%.2f", ((UILongPressGestureRecognizer *)g).minimumPressDuration];
            }
            [gestures addObject:[NSString stringWithFormat:@"%@%@/cancels=%d", NSStringFromClass(g.class), extra,
                                 (int)g.cancelsTouchesInView]];
        }
    }
    DKInsMoreRowView *moreRow = (DKInsMoreRowView *)row;
    return [NSString stringWithFormat:@"更多行命中 row=%@ 按钮=%@ 探针[%@] 轨迹[%@] 手势启用=%d 祖先手势[%@]",
            NSStringFromCGRect(row.frame), NSStringFromCGRect(moreRow.hitButton.frame),
            [probes componentsJoinedByString:@" "], DKInsMoreTapTraceText(),
            (int)(moreRow.gestureRecognizers.count > 0),
            gestures.count ? [gestures componentsJoinedByString:@","] : @"无"];
}

#pragma mark - Hooks

%hook AWEElementStackView

- (void)layoutSubviews {
    DKInsSyncRightRailStack(self);
    %orig;
    UIViewController *page = DKPlayInteractionControllerForView(self);
    if (page && page.isViewLoaded) DKInstagramRightRailAlignToAuthorCard(page);
}

%end

// The stack layout hook applies the rail before native layout and
// DKElementStackHooks notifies the progress layer afterwards. Avoid doing
// both twice, and let offscreen model binds share the upcoming display pass.
void DKInsPrepareRightRail(AWEPlayInteractionViewController *page, BOOL entering) {
    if (!DKInstagramRightIconsActive()) return;
    UIView *right = page.rightContainerView;
    if (![right isKindOfClass:%c(AWEElementStackView)]) return;
    UITableView *table = (id)DKFeedTableForView(right);
    BOOL scrolling = table && (table.dragging || table.decelerating || DKVideoSwitchSpeedIsAnimatingTable(table));
    // 滑动过程中若右侧栈已完成首轮重排且具有有效尺寸，直接轻量同步显隐而不强推同步 layoutIfNeeded，避免详情页/推荐流翻页掉帧。
    if (entering && scrolling && !CGRectIsEmpty(right.bounds)
        && objc_getAssociatedObject(right, &kDKInsRightOrigOrderKey) != nil) {
        DKInsSyncRightRailStack((AWEElementStackView *)right);
        return;
    }
    [right setNeedsLayout];
    // 复用时 setModel: 和 willDisplay 常在同一帧。移动中的旧页面只标脏，入屏前仍同步排好。
    if (!entering) {
        if (!right.window) return;
        if (scrolling) return;
    }
    [UIView performWithoutAnimation:^{ [right layoutIfNeeded]; }];
}

%group DKInsLongPressDismissHook
%hook AWELongPressPanelManager

- (void)dismissWithAnimation:(BOOL)animated completion:(id)completion {
    if (DKInsIsDirectLongPressVMDispatching()) {
        %orig(NO, nil);
        if (completion) {
            void (^blk)(void) = completion;
            if (NSThread.isMainThread) blk();
            else dispatch_async(dispatch_get_main_queue(), blk);
        }
        return;
    }
    if (DKInsIsHeadlessLongPressDismissInstant()) {
        %orig(NO, completion);
        return;
    }
    %orig;
}

%end
%end

%ctor {
    %init;
    Class mgrCls = NSClassFromString(@"AWELongPressPanelManager");
    if (mgrCls && class_getInstanceMethod(mgrCls, NSSelectorFromString(@"dismissWithAnimation:completion:"))) {
        %init(DKInsLongPressDismissHook);
    }
}
