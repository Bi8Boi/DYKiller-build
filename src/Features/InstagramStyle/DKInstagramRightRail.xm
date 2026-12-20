//
//  DKInstagramRightRail.xm
//  DYKiller / Dye
//
//  第四阶段：右侧五键 Instagram Reels 互动栏（严格顺序：Like → Comment → Repost → Share → Save）：
//   - 保留原生 Like / Comment / Share / Save 的 AWEFeedVideoButton 真实点击、网络请求与错误回滚；
//   - 在 Comment 与 Share 之间插入真实 Repost（推荐给朋友）行，复用抖音原生 AFDRecommendToFriendEntranceLabel /
//     AFDFriendRecommendTagView 真实操作与真实状态同步（绝不拿分享面板冒充，绝不假改状态）；
//   - 动态重排 Share 到 Save 之前，关闭 Instagram风 后瞬时还原抖音原生顺序与移除转发槽位；
//   - 统一使用等宽数字格式（196 / 2,555 / 1.2万 / 18.7万），避免数字变化造成横向抖动。
//

#import "DKInstagramStyle.h"
#import "DKInstagramHDR.h"
#import "DKInstagramIconView.h"
#import "DKInstagramMoreSheetView.h"
#import "DKInstagramRuntimeBridge.h"
#import "DKInteractionAppearance.h"
#import "DKProgressOffset.h"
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
        DKInsSetLayerHDR(_countLabel.layer, hdrExp > 1.02);
        _countLabel.textColor = DKInsHDRWhiteColor(1.0, hdrExp);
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
    DKInsSetLayerHDR(_countLabel.layer, hdrExp > 1.02);
    _countLabel.textColor = DKInsHDRWhiteColor(1.0, hdrExp);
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
@end

static const CGFloat kDKInsMusicTileSide = 26.0;

@implementation DKInsMoreRowView {
    NSLayoutConstraint *_heightConstraint;
    UIImageView *_coverView;
    NSTimer *_alternateTimer;
    BOOL _showingCover;
    NSString *_coverURLLoaded;
    NSString *_boundAwemeID;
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

        _hitButton = [UIButton buttonWithType:UIButtonTypeCustom];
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
        [self layoutSubviews];
    }
    return self;
}

- (CGSize)intrinsicContentSize {
    return CGSizeMake(58.0, 34.0);
}

- (CGRect)dk_dockOpticalBounds {
    if (_iconView && !CGRectIsEmpty(_iconView.bounds)) {
        return [_iconView convertRect:[_iconView dk_dockOpticalBounds] toView:self];
    }
    CGFloat w = MAX(58.0, CGRectGetWidth(self.bounds));
    CGFloat h = MAX(34.0, CGRectGetHeight(self.bounds));
    return CGRectMake(w - 41.0, (h - 11.0) * 0.5, 24.0, 11.0);
}

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.hidden || self.alpha <= 0.01 || !self.userInteractionEnabled) return NO;
    // 第六键整行都是合法点按区：视觉上「=」/封面只占 58pt 宽按钮，左半边之前落到栈外无响应。
    return CGRectContainsPoint(CGRectInset(self.bounds, -12.0, -8.0), point);
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (![self pointInside:point withEvent:event]) return nil;
    CGPoint inBtn = [self convertPoint:point toView:_hitButton];
    if (CGRectContainsPoint(CGRectInset(_hitButton.bounds, -4.0, -4.0), inBtn)) {
        return _hitButton;
    }
    return [super hitTest:point withEvent:event];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat h = CGRectGetHeight(self.bounds);
    if (w <= 1.0 || h <= 1.0) return;

    // 命中按钮铺满整行：UIControl 只在触点落于按钮 bounds 内时才派发 TouchUpInside，
    // 之前按钮只占右侧 58pt（x=22），左侧 22pt 即使命中到按钮也会被当成 TouchUpOutside 而无响应。
    CGFloat btnW = MIN(w, 58.0);
    CGFloat glyphCenterX = w - btnW * 0.5;
    _hitButton.frame = CGRectMake(0.0, -5.0, w, h + 10.0);
    CGRect glyphFrame = CGRectMake(glyphCenterX - 18.0, (CGRectGetHeight(_hitButton.bounds) - 36.0) * 0.5, 36.0, 36.0);
    _iconView.frame = glyphFrame;
    // 对齐 DKInstagramIconView 内部 +1.6pt 纵向光学中心，使 26×26 音乐方块与「=」双横杠中心完全重合
    CGFloat coverX = glyphCenterX - kDKInsMusicTileSide * 0.5;
    CGFloat coverY = CGRectGetMidY(glyphFrame) - kDKInsMusicTileSide * 0.5;
    _coverView.frame = CGRectMake(coverX, coverY, kDKInsMusicTileSide, kDKInsMusicTileSide);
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
    if (!vc) return;
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];

    if (_showingCover) {
        DKInsOpenMusicDetail(vc);
        return;
    }

    // 更多态直接弹出抖音原生长按菜单
    DKInsTriggerNativeLongPressPanel(vc);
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
    CGFloat dy = cardBottom - restOpticalBottom;
    if (!isfinite(dy) || fabs(dy) > 240.0) return;
    NSNumber *prev = objc_getAssociatedObject(right, &kDKInsRailAlignLastDyKey);
    if (prev && fabs(prev.doubleValue - dy) < 0.25 && fabs(DKAdjustDockTranslation(right) - dy) < 0.25) return;
    objc_setAssociatedObject(right, &kDKInsRailAlignLastDyKey, @(dy), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [UIView performWithoutAnimation:^{
        DKAdjustSetDockTranslation(right, dy);
    }];
    [CATransaction commit];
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
