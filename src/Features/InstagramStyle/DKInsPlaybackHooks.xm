//
//  DKInsPlaybackHooks.xm
//  DYKiller
//
//  Instagram 风格播放页的挂载点（自写）。挂载位置参考 DIIns 各模块的 Hook 目录：
//  交互层生命周期、双击点赞、暂停图标、进度条、倍速提示、评论容器、
//  长按面板、顶部提示条。全部 Hook 先判总闸门，关闭时只走 %orig，零副作用。
//  分享/更多面板、底栏、顶栏不挂任何 Hook，保持原生。
//

#import "DKInsPlayback.h"
#import "DKInstagramStyle.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DouyinHeaders.h"
#import "DKPlaybackOverlay.h"

@interface AWEAwemePlayVideoPauseIcon : UIView
- (void)playAnimationWithPaused:(BOOL)paused duration:(double)duration;
- (void)playAnimationWithPaused:(BOOL)paused duration:(double)duration customPauseIcon:(id)icon;
@end

@interface AWEPlayInteractionLikeAnimationView : UIView
- (void)showWithModel:(id)model withViewController:(id)viewController;
@end

@interface AWEPlayInteractionFavoriteElement : NSObject
- (void)playFavoriteAnimation;
@end

static UIViewController *DKInsPlaybackInteractionForView(UIView *view) {
    return DKPlayInteractionControllerForView(view);
}

#pragma mark - 交互层生命周期（FeedUI / BottomBlur 挂载）

%hook AWEPlayInteractionViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    if (DKInsPlaybackActive()) DKInsPlaybackAttachToInteraction(self);
}

- (void)viewDidLayoutSubviews {
    %orig;
    if (DKInsPlaybackActive()) DKInsPlaybackAttachToInteraction(self);
}

- (void)viewWillDisappear:(BOOL)animated {
    if (DKInsPlaybackActive()) DKInsPlaybackDetachFromInteraction(self);
    %orig;
}

- (void)viewDidDisappear:(BOOL)animated {
    if (DKInsPlaybackActive()) DKInsPlaybackDetachFromInteraction(self);
    %orig;
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (DKInsPlaybackActive()) DKInsPlaybackAttachToInteraction(self);
}

- (void)onPlayer:(id)player didDoubleClick:(id)event {
    %orig;
    if (DKInsPlaybackLikeAnimActive()) DKInsPlaybackPlayLikeHeart(self);
}

- (void)onVideoPlayerViewDoubleClicked:(id)event {
    %orig;
    if (DKInsPlaybackLikeAnimActive()) DKInsPlaybackPlayLikeHeart(self);
}

%end

#pragma mark - 原生容器隐藏防淡入（FeedUI）

// 覆盖层接管隐藏的原生左/右/底容器：抖音在出现、滑动复用、元素刷新时
// 会对容器做 alpha 淡入或直接 setHidden:NO，只压 alpha 会在动画期间与
// 覆盖层同屏重叠。被接管期间拦截一切「显示」写入，关闭功能还原时
// 接管标记已清除，写入恢复正常，零副作用。
%hook AWEElementStackView

- (void)setAlpha:(CGFloat)alpha {
    if (alpha > 0 && DKInsPlaybackHostViewSuppressed(self)) {
        %orig(0);
        return;
    }
    %orig;
}

- (void)setHidden:(BOOL)hidden {
    if (!hidden && DKInsPlaybackHostViewSuppressed(self)) {
        %orig(YES);
        return;
    }
    %orig;
}

%end

#pragma mark - 原生点赞/收藏特效（LikeAnim）

%hook AWEPlayInteractionLikeAnimationView

- (void)showWithModel:(id)model withViewController:(id)viewController {
    if (DKInsPlaybackLikeAnimActive() && !DKPrefBool(DKKeyInsPlaybackHideNativeLikeFX)) {
        return; // 已由自绘红心替代
    }
    %orig;
}

%end

%hook AWEPlayInteractionFavoriteElement

- (void)playFavoriteAnimation {
    %orig;
    if (DKInsPlaybackLikeAnimActive()) {
        UIViewController *vc = nil;
        @try { vc = [self valueForKey:@"viewController"]; } @catch (__unused NSException *e) {}
        if (!vc) {
            @try { vc = [self valueForKey:@"interactionViewController"]; }
            @catch (__unused NSException *e) {}
        }
        if ([vc isKindOfClass:UIViewController.class]) {
            DKInsPlaybackPlayFavoritePop(vc);
        }
    }
}

%end

#pragma mark - 中央播放/暂停指示（PlaybackToggle / QuickPanel）

%hook AWEAwemePlayVideoPauseIcon

- (void)playAnimationWithPaused:(BOOL)paused duration:(double)duration {
    if (DKInsPlaybackToggleActive()) {
        UIViewController *vc = DKInsPlaybackInteractionForView(self);
        if (vc) {
            self.hidden = YES;
            DKInsPlaybackShowToggleIndicator(vc, paused);
            return;
        }
    }
    %orig;
}

- (void)playAnimationWithPaused:(BOOL)paused duration:(double)duration customPauseIcon:(id)icon {
    if (DKInsPlaybackToggleActive()) {
        UIViewController *vc = DKInsPlaybackInteractionForView(self);
        if (vc) {
            self.hidden = YES;
            DKInsPlaybackShowToggleIndicator(vc, paused);
            return;
        }
    }
    %orig;
}

%end

#pragma mark - 进度条与倍速（ProgressAndSpeed）

%hook AWEFeedProgressSlider

- (void)layoutSubviews {
    %orig;
    if (DKInsPlaybackProgressActive()) DKInsPlaybackStyleProgressSlider(self);
}

- (void)setAlpha:(CGFloat)alpha {
    if (DKInsPlaybackProgressActive() && alpha < 1) {
        %orig(1);
        return;
    }
    %orig;
}

%end

%hook AFDFastSpeedView

- (void)layoutSubviews {
    %orig;
    DKInsPlaybackStyleSpeedView(self);
}

- (void)didMoveToWindow {
    %orig;
    if (self.window) DKInsPlaybackStyleSpeedView(self);
}

%end

#pragma mark - 评论区（CommentSheet）

%hook AWECommentContainerViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    DKInsPlaybackStyleCommentSheet(self);
}

- (void)viewDidLayoutSubviews {
    %orig;
    DKInsPlaybackStyleCommentSheet(self);
}

%end

#pragma mark - 长按面板（LongPressUI）

%hook AWEVideoLongPressPanelViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    DKInsPlaybackStyleLongPressPanel(self);
}

- (void)viewDidLayoutSubviews {
    %orig;
    DKInsPlaybackStyleLongPressPanel(self);
}

%end

%hook AWEModernLongPressPanelTableViewController

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    DKInsPlaybackStyleLongPressPanel(self);
}

- (void)viewDidLayoutSubviews {
    %orig;
    DKInsPlaybackStyleLongPressPanel(self);
}

%end

#pragma mark - 顶部提示条（TopDropMenu）

%hook AFDSnackBar

- (void)layoutSubviews {
    %orig;
    DKInsPlaybackStyleSnackBar(self);
}

- (void)didMoveToWindow {
    %orig;
    if (self.window) DKInsPlaybackStyleSnackBar(self);
}

%end

%hook AWEPlayInteractionSnackBar

- (void)layoutSubviews {
    %orig;
    DKInsPlaybackStyleSnackBar(self);
}

- (void)didMoveToWindow {
    %orig;
    if (self.window) DKInsPlaybackStyleSnackBar(self);
}

%end

#pragma mark - 串页显隐闸门（参考 DIInsEnhancedMore 的挂载点）

// 参考包不靠播放页自身生命周期判断显隐，而是在切 tab、导航 push/pop、
// present/dismiss 时统一收起覆盖层。我们之前缺这组闸门，切到主页/
// 图文页时 feed cell 还在层级里，覆盖层就残留串页。
%hook UITabBarController
- (void)setSelectedIndex:(NSUInteger)index {
    if (DKInsPlaybackActive()) DKInsPlaybackHideAllOverlays();
    %orig;
}
- (void)setSelectedViewController:(UIViewController *)vc {
    if (DKInsPlaybackActive()) DKInsPlaybackHideAllOverlays();
    %orig;
}
%end

%hook UINavigationController
- (void)pushViewController:(UIViewController *)vc animated:(BOOL)animated {
    if (DKInsPlaybackActive()) DKInsPlaybackHideAllOverlays();
    %orig;
}
- (UIViewController *)popViewControllerAnimated:(BOOL)animated {
    if (DKInsPlaybackActive()) DKInsPlaybackHideAllOverlays();
    return %orig;
}
- (NSArray *)popToRootViewControllerAnimated:(BOOL)animated {
    if (DKInsPlaybackActive()) DKInsPlaybackHideAllOverlays();
    return %orig;
}
%end

%hook UIViewController
- (void)presentViewController:(UIViewController *)vc animated:(BOOL)animated completion:(void (^)(void))completion {
    if (DKInsPlaybackActive()) DKInsPlaybackHideAllOverlays();
    %orig;
}
- (void)dismissViewControllerAnimated:(BOOL)animated completion:(void (^)(void))completion {
    if (DKInsPlaybackActive()) DKInsPlaybackHideAllOverlays();
    %orig;
}
%end
