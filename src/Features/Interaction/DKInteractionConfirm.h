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

#ifdef __cplusplus
}
#endif

#endif /* DKInteractionConfirm_h */
