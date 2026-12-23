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

/// 把原生长按行里的图标与标题作为一组居中到 targetRect（host 坐标系）；有右侧控件/整行控件时跳过。
void DKFeedMenuFrameCenterCellContent(UIView *cell, UIView *host, CGRect targetRect);

/// 把横向格子（AWEModernLongPressHorizontalSettingItemCell）的图标与文字作为一组居中到 targetRect。
void DKFeedMenuFrameCenterHorizontalCellContent(UIView *cell, UIView *host, CGRect targetRect);

#ifdef __cplusplus
}
#endif

#endif /* DKFeedMenuFrame_h */
