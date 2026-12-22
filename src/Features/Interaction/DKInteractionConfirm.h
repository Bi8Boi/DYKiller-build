//
//  DKInteractionConfirm.h
//  DYKiller
//
//  点赞 / 收藏二次确认：拦截右侧互动按钮的点击，弹出确认框后再执行原生操作。
//
#ifndef DKInteractionConfirm_h
#define DKInteractionConfirm_h

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 确认后重放原生按钮事件期间为 YES，用于放行图标乐观动画。
BOOL DKInteractionConfirmBypassActive(void);

/// 弹出与点赞/收藏一致的确认框；确认后执行 onConfirm。
/// 返回 YES 表示已被确认框接管（含已有确认框时吞掉重复点击），NO 表示无法弹出。
BOOL DKInteractionConfirmPresent(NSString *title, void (^onConfirm)(void));

#ifdef __cplusplus
}
#endif

#endif /* DKInteractionConfirm_h */
