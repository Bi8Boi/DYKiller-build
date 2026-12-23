//
//  DKMessageTime.h
//  DYKiller / DYveil
//
//  聊天消息自定义时间标签（参考 DY778 DY778MessageUI.m 的时间标签部分，MIT）。
//

#ifndef DKMessageTime_h
#define DKMessageTime_h

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 安装消息列表 / cell / 原生时间头的动态 Hook（幂等，主线程）。
void DKMessageTimeInstallHooks(void);

/// 设置变化后刷新可见聊天页的行高、时间标签与原生时间头。
void DKMessageTimeRefresh(void);

/// 当前设置下的时间字体、可读文字颜色、标签样式与时间文案。
UIFont *DKMessageTimeFont(void);
UIColor *DKMessageTimeReadableColor(void);
void DKMessageTimeConfigureLabel(UILabel *label, NSString *text);
NSString *DKMessageTimeFormatTimestamp(NSTimeInterval timestamp);

/// 当前标签位置：0 随收发贴边 / 1 气泡下方 / 2 气泡上方。
NSInteger DKMessageTimePosition(void);

#ifdef __cplusplus
}
#endif

#endif /* DKMessageTime_h */
