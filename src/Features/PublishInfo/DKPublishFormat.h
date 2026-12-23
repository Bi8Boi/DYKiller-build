//
//  DKPublishFormat.h
//  DYKiller / DYveil
//
//  Ins 播放页「时间与属地」：自定义格式（yyyy / yy / MM / dd / HH / mm / ss / {rel} / {ip} / {city} /
//  {region} / {weather}）、四种文字颜色（默认 / 纯色 / 双色渐变 / 分项配色）与位置 / 缩放 / 透明度。
//  只依赖 UIKit 与 Foundation；格式编辑页与播放页共用同一套解析与着色。
//

#ifndef DKPublishFormat_h
#define DKPublishFormat_h

#import <UIKit/UIKit.h>

@class DKPublishInsStyle, DKPublishInsPaletteCache;

#ifdef __cplusplus
extern "C" {
#endif

/// 默认格式：时间 · 完整地区（与旧版两行内容一致，改为单行以配合关注按钮右侧排版）。
extern NSString *const DKPublishInsDefaultFormat;

/// 已保存的格式（去首尾空白）；未保存或为空返回 nil。
NSString *DKPublishInsFormatStored(void);
/// 实际生效的格式：已保存值，否则 DKPublishInsDefaultFormat。
NSString *DKPublishInsFormatEffective(void);
/// 设置行右侧显示的文字：当前格式（换行显示为 ↵），未设置时显示默认提示。
NSString *DKPublishInsFormatDisplayText(void);

/// 快捷元素：@{ @"title": 按钮标题, @"token": 插入的占位符 }，顺序与编辑页一致。
NSArray<NSDictionary<NSString *, NSString *> *> *DKPublishInsQuickTokens(void);

/// 分项配色：部件键（year / month / day / time / rel / ip / city / region / weather）与显示名。
NSArray<NSString *> *DKPublishInsColorParts(void);
NSString *DKPublishInsPartTitle(NSString *part);
NSString *DKPublishInsPartColorKey(NSString *part);

/// 按格式与样式生成富文本。timeOn / locationOn 对应「显示具体发布时间」「显示发布地区」两个开关；
/// 关闭时相应占位符渲染为空，首尾多余的分隔符自动去掉。cache 传 nil 时使用临时缓存。
NSAttributedString *DKPublishInsRenderText(NSString *format, DKPublishInsStyle *style,
                                           NSTimeInterval seconds, NSString *ipText, NSString *cityText,
                                           NSString *regionText, NSString *weatherText,
                                           BOOL timeOn, BOOL locationOn,
                                           UIFont *font, UIColor *baseColor, CGFloat displayScale,
                                           DKPublishInsPaletteCache *cache);

/// 编辑页实时预览：固定样例（2 小时前 / 广东 / 深圳 / 广东 深圳 / 晴）。
NSAttributedString *DKPublishInsRenderPreview(DKPublishInsStyle *style, BOOL timeOn, BOOL locationOn,
                                              UIFont *font, UIColor *baseColor, CGFloat displayScale);

/// 把「播放页实时调节」的位置 / 缩放 / 透明度应用到 Ins 时间属地标签。
void DKPublishInsApplyLabelAppearance(UILabel *label);
/// 清除标签上的位置 / 缩放 / 透明度（恢复默认）。
void DKPublishInsClearLabelAppearance(UILabel *label);

/// 天气文字（wttr.in，按城市缓存 30 分钟）。无缓存时发起查询并在主线程回调 resolved 后返回 nil。
NSString *DKPublishWeatherText(NSString *city, void (^resolved)(void));

#ifdef __cplusplus
}
#endif

/// 颜色模式（存为整数）：0 默认 / 1 纯色 / 2 双色渐变 / 3 分项配色。
typedef NS_ENUM(NSInteger, DKPublishInsColorMode) {
    DKPublishInsColorModeDefault = 0,
    DKPublishInsColorModeSolid = 1,
    DKPublishInsColorModeGradient = 2,
    DKPublishInsColorModePerPart = 3,
};

/// 渲染样式快照（编辑页草稿与播放页实际读取共用）。
@interface DKPublishInsStyle : NSObject
@property (nonatomic, copy) NSString *format;
@property (nonatomic) DKPublishInsColorMode colorMode;
@property (nonatomic, copy) NSString *color1;   // #AARRGGBB
@property (nonatomic, copy) NSString *color2;   // #AARRGGBB
@property (nonatomic, copy) NSDictionary<NSString *, NSString *> *partColors; // 部件 → #AARRGGBB
+ (instancetype)currentStyle;
@end

/// 默认模式沿用「文字颜色」页的时间 / 地区改色时，按作品缓存生成的配色。
@interface DKPublishInsPaletteCache : NSObject
@property (nonatomic, copy) NSString *timeSignature;
@property (nonatomic, copy) NSString *locationSignature;
@property (nonatomic, copy) NSArray<UIColor *> *timeColors;
@property (nonatomic, copy) NSArray<UIColor *> *locationColors;
@end

#endif /* DKPublishFormat_h */
