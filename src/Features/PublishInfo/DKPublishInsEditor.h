//
//  DKPublishInsEditor.h
//  DYKiller / DYveil
//
//  Ins 播放页「时间与属地」编辑页：实时预览、自定义格式与快捷元素、文字颜色、播放页实时调节。
//

#ifndef DKPublishInsEditor_h
#define DKPublishInsEditor_h

#import <UIKit/UIKit.h>

@interface DKPublishInsEditorController : UIViewController

/// 以 pageSheet 方式从 presenter 弹出编辑页（内部包一层导航控制器）。
+ (void)presentFrom:(UIViewController *)presenter;

@end

#endif /* DKPublishInsEditor_h */
