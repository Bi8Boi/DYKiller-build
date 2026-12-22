//
//  DKOpacitySliderSheet.h
//  DYKiller
//
//  0–100 透明度调节底部面板：标尺滑块 + 加减步进 + 数字精确输入 + 重置 + 应用。
//  样式参考 dyyytest 的 DISettingsSliderSheet / DIInsRulerSlider。
//

#ifndef DKOpacitySliderSheet_h
#define DKOpacitySliderSheet_h

#import <UIKit/UIKit.h>

@interface DKOpacitySliderSheet : UIViewController

- (instancetype)initWithTitle:(NSString *)title
                     minValue:(NSInteger)minValue
                     maxValue:(NSInteger)maxValue
                 defaultValue:(NSInteger)defaultValue
                 currentValue:(NSInteger)currentValue
                   liveChange:(void (^)(NSInteger value))liveChange
                      onApply:(void (^)(NSInteger value))onApply;

@end

#endif /* DKOpacitySliderSheet_h */
