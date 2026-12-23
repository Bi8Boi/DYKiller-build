//
//  DKFeedMenuFrame.h
//  作品长按面板功能项加框（细线描边）共用样式接口。
//

#ifndef DKFeedMenuFrame_h
#define DKFeedMenuFrame_h

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 「长按面板功能加框」是否开启。
BOOL DKFeedMenuFrameEnabled(void);

/// 创建一个不拦截触摸的框视图，颜色/圆角由 DKFeedMenuFrameApplyView 配置。
UIView *DKFeedMenuFrameMakeView(void);

/// 按面板深浅色与按下态配置框的底色、圆角与细描边。
void DKFeedMenuFrameApplyView(UIView *frameView, UIView *referenceView, BOOL highlighted);

#ifdef __cplusplus
}
#endif

#endif /* DKFeedMenuFrame_h */
