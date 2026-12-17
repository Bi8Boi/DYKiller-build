// DKCommentGlass.h — 评论区液态玻璃的槽位查询与输入栏覆盖刷新接口。

#ifndef DKCommentGlass_h
#define DKCommentGlass_h

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 最近接管的评论面板槽位；未接管过时为 nil。
UIView *DKCommentGlassCurrentSlot(void);

/// 最近接管的输入框胶囊槽位；未接管过时为 nil。
UIView *DKCommentGlassCurrentField(void);

/// 最近接管的输入栏容器，用作主面板让位与输入区清色的基准；未接管过时为 nil。
UIView *DKCommentGlassCurrentInputContainer(void);

/// 在场的输入区附件栏快照（小表情栏 / 发布引导栏，位于 UITextEffectsWindow），按 window 自行过滤。
NSArray<UIView *> *DKCommentGlassCurrentEmoticonBars(void);

/// 本次会话拦下评论区不透明绘制优化网关的次数。
NSUInteger DKCommentGlassRenderOptimizeBlocks(void);

/// 输入栏显隐改变后，按当前实际覆盖重新同步主面板玻璃。
void DKCommentGlassRefreshInputCoverage(UIView *container);

#ifdef __cplusplus
}
#endif


#ifdef __cplusplus
extern "C" {
#endif
// 提纯自 DYe 2.6.8 的增量声明（实现见 DKInstagramPurifiedStubs.m）
UIUserInterfaceStyle DKCommentGlassEffectiveStyle(void);
void DKCommentGlassRefreshActiveController(void);
void DKCommentSyncPanelContinuousTopCorners(UIViewController *controller);
#ifdef __cplusplus
}
#endif

#endif /* DKCommentGlass_h */
