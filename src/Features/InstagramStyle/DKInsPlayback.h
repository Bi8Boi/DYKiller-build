//
//  DKInsPlayback.h
//  DYKiller
//
//  Instagram 风格播放页（test2）：功能面参考 DYins 的 DIIns 播放页模块
//  （FeedUI / PlaybackToggle / ProgressAndSpeed / LikeAnim / BottomBlur /
//  CommentSheet / LongPressUI / QuickPanel / TopDropMenu / StoryAndLiveRing），
//  实现全部为本项目自写：右侧线框互动栏、左下作者信息区、底部渐变模糊、
//  中央玻璃播放/暂停、双击红心、细进度条、倍速玻璃提示、评论区圆角把手、
//  长按面板圆角、清屏模式。分享/更多面板保持抖音原生，底栏与顶栏不改动。
//
//  总闸门：仅当「主页界面风格」选 Instagram风 且播放页子开关开启时生效；
//  关闭时所有 Hook 直接走原生路径并撤下覆盖层，零副作用。
//

#ifndef DKInsPlayback_h
#define DKInsPlayback_h

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 播放页总闸门（Instagram风 + 播放页子开关）。
BOOL DKInsPlaybackActive(void);

/// 子功能判定（均已含总闸门）。
BOOL DKInsPlaybackRightRailActive(void);
BOOL DKInsPlaybackAuthorActive(void);
BOOL DKInsPlaybackBottomBlurActive(void);
BOOL DKInsPlaybackToggleActive(void);
BOOL DKInsPlaybackLikeAnimActive(void);
BOOL DKInsPlaybackProgressActive(void);
BOOL DKInsPlaybackCommentSheetActive(void);

/// 设置变更后刷新全部已挂载的播放页覆盖层（无需重启）。
void DKInsPlaybackRefreshAll(void);

/// 该原生容器当前是否被播放页覆盖层接管隐藏（Hook 拦截抖音淡入动画用）。
BOOL DKInsPlaybackHostViewSuppressed(UIView *view);

/// 交互层控制器出现/布局/消失时由 Hook 调用，维护覆盖层生命周期。
void DKInsPlaybackAttachToInteraction(UIViewController *interactionVC);
void DKInsPlaybackDetachFromInteraction(UIViewController *interactionVC);
void DKInsPlaybackHideAllOverlays(void);

/// 双击点赞红心动画（在交互层视图中心偏上播放，自绘渐变红心）。
void DKInsPlaybackPlayLikeHeart(UIViewController *interactionVC);
/// 收藏书签弹出动画。
void DKInsPlaybackPlayFavoritePop(UIViewController *interactionVC);

/// 中央玻璃播放/暂停指示（暂停时显示播放三角，恢复时短暂显示双竖线）。
void DKInsPlaybackShowToggleIndicator(UIViewController *interactionVC, BOOL paused);

/// 评论区容器圆角 + 顶部把手（IG sheet 形态）。
void DKInsPlaybackStyleCommentSheet(UIViewController *commentVC);
/// 长按面板圆角 + 把手。
void DKInsPlaybackStyleLongPressPanel(UIViewController *panelVC);
/// 顶部提示条（snack bar）玻璃胶囊化。
void DKInsPlaybackStyleSnackBar(UIView *snackBar);
/// 倍速提示玻璃化。
void DKInsPlaybackStyleSpeedView(UIView *speedView);
/// 进度条细线化与常显。
void DKInsPlaybackStyleProgressSlider(UIView *slider);

#ifdef __cplusplus
}
#endif

#endif /* DKInsPlayback_h */

// test2 run78 artifact upload timed out on GitHub side; retrigger.
