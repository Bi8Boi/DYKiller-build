#import "DKPublishInfo.h"
#import "DKPublishFormat.h"
#import "DKPublishInsEditor.h"
#import "DKProfilePublishInfo.h"
#import "DKColorScheme.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKSmartClean.h"
#import "DKUtils.h"

// 颜色自带不透明度（#AARRGGBB），不再跟随「文案透明度」；样例按默认不透明显示。
static DKColorSample *DKPublishSample(NSString *text) {
    DKColorSample *sample = [DKColorSample new];
    sample.text = text;
    sample.alphaEditable = YES;
    sample.alpha = ^CGFloat { return 1; };
    sample.alphaNote = ^NSString *(CGFloat alpha) {
        return @"不透明度由颜色自己决定（选择器里的「不透明度」），不再跟随「文案透明度」。";
    };
    return sample;
}

static AWESettingItemModel *DKPublishRefreshing(AWESettingItemModel *item, NSString *info) {
    return DKSettingsOnChange(DKSettingsWithInfo(item, info), ^{ DKPublishInfoRefresh(); });
}

// 时间、地区两段文字的颜色设置，结构相同。
static void DKRegisterPartColors(BOOL location) {
    NSString *part = location ? @"地区" : @"时间";
    NSString *subject = location ? @"发布地区" : @"具体发布时间";
    NSString *enabledKey = location ? DKKeyPublishLocationColorEnabled : DKKeyPublishTimeColorEnabled;
    NSString *modeKey = location ? DKKeyPublishLocationColorMode : DKKeyPublishTimeColorMode;
    NSString *fixedKey = location ? DKKeyPublishLocationFixedColor : DKKeyPublishTimeFixedColor;
    NSString *hexKey = location ? DKKeyPublishLocationHexColor : DKKeyPublishTimeHexColor;
    NSString *gradientKey = location ? DKKeyPublishLocationGradientColors : DKKeyPublishTimeGradientColors;
    NSString *sampleText = location ? @"四川 成都" : @"2026-07-25 03:03:47";

    DKSettingsRegister(enabledKey, ^AWESettingItemModel *{
        return DKSettingsOnChange(DKMakeSwitch(enabledKey, [NSString stringWithFormat:@"启用%@文字改色", part],
            [NSString stringWithFormat:@"接管%@的文字颜色。关闭后恢复默认颜色；%@颜色设置保留。", subject, part]),
            ^{ DKPublishInfoRefresh(); });
    });
    DKSettingsRegister(modeKey, ^AWESettingItemModel *{
        return DKPublishRefreshing(DKMakeChoice(modeKey, @"颜色模式", DKColorSchemeModeTitles()),
            @"六种模式互斥。固定颜色使用下方颜色面板；随机纯色、随机渐变按作品各生成一次；固定彩虹使用红橙黄绿青蓝紫；"
            @"自定义渐变按输入顺序；旋转彩虹每条作品轮换七色起始色，不是逐帧动画。");
    });
    DKSettingsRegister(fixedKey, ^AWESettingItemModel *{
        return DKPublishRefreshing(DKMakeColorPicker(fixedKey, [NSString stringWithFormat:@"选择%@文字颜色", part], DKPublishSample(sampleText)),
            [NSString stringWithFormat:@"通过色谱或 RGB 滑块选择%@文字颜色。仅在%@文字改色开启且颜色模式为「固定颜色」时可用。", part, part]);
    });
    DKSettingsRegister(hexKey, ^AWESettingItemModel *{
        return DKPublishRefreshing(DKMakeColorHexInput(hexKey, fixedKey, [NSString stringWithFormat:@"%@十六进制颜色入口", part], DKPublishSample(sampleText)),
            @"支持 #RGB、#RRGGBB 和 #AARRGGBB，# 可省略；八位输入的前两位就是不透明度，会一并保存。与颜色选择器共用固定颜色值。");
    });
    DKSettingsRegister(gradientKey, ^AWESettingItemModel *{
        return DKPublishRefreshing(DKMakeColorGradientInput(gradientKey, [NSString stringWithFormat:@"%@渐变颜色", part], DKPublishSample(sampleText)),
            [NSString stringWithFormat:@"输入 2–8 个十六进制颜色并以英文逗号分隔，顺序即为从左至右的渐变顺序。仅在%@颜色模式为「自定义渐变」时生效。", part]);
    });
}

static void DKPublishVisibilityChanged(void) {
    DKSmartCleanOwnerConfigurationDidChange(@"feed.info");
    DKPublishInfoRefresh();
}

%ctor {
    DKSettingsRegister(DKKeyPublishTimeEnabled, ^AWESettingItemModel *{
        return DKSettingsOnChange(DKMakeSwitch(DKKeyPublishTimeEnabled, @"显示具体发布时间",
            @"在视频和图文下显示作品的年月日与时分秒，在朋友页评论中补充时分。按设备时区展示。"), ^{ DKPublishVisibilityChanged(); });
    });
    DKSettingsRegister(DKKeyPublishLocationEnabled, ^AWESettingItemModel *{
        return DKSettingsOnChange(DKMakeSwitch(DKKeyPublishLocationEnabled, @"显示发布地区",
            @"根据抖音返回的数据，在视频和图文下显示发布地区，在朋友页评论中显示评论 IP 属地。网络属地可能与实际所在位置不同。"),
            ^{ DKPublishVisibilityChanged(); });
    });
    DKSettingsRegister(DKKeyPublishInsPosition, ^AWESettingItemModel *{
        return DKPublishRefreshing(DKMakeChoice(DKKeyPublishInsPosition, @"Ins 风格显示位置",
            @[ @"播放页关注按钮右侧", @"展开文案头像昵称旁", @"两处均显示" ]),
            @"按所选位置在播放页「关注」按钮右侧显示已开启的发布时间和发布地区，适用于视频和图文；展开文案时显示在文案下方。");
    });
    DKSettingsRegister(DKKeyPublishInsFormat, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeAction(DKKeyPublishInsFormat, @"时间与属地", DKPublishInsFormatDisplayText(),
            ^(__unused AWESettingItemModel *sender, UIViewController *presenter) {
                [DKPublishInsEditorController presentFrom:presenter];
            });
        DKSettingsWithInfo(item, @"自定义 Ins 播放页「关注」按钮右侧的发布时间与属地格式：支持 yyyy / yy / MM / dd / HH / mm / ss 日期占位符，以及 {rel} 相对时间、{ip} IP属地、{city} 城市、{region} 完整地区、{weather} 天气。点开可实时预览、组合快捷元素，并设置文字颜色与播放页实时调节（位置 / 缩放 / 透明）。");
        NSMutableArray<DKSettingsValue *> *values = [NSMutableArray arrayWithObjects:
            [DKSettingsValue stringWithKey:DKKeyPublishInsFormat maxWidth:96],
            [DKSettingsValue integerWithKey:DKKeyPublishInsColorMode minimum:DKPublishInsColorModeDefault maximum:DKPublishInsColorModePerPart],
            [DKSettingsValue colorWithKey:DKKeyPublishInsColor1 gradient:NO],
            [DKSettingsValue colorWithKey:DKKeyPublishInsColor2 gradient:NO],
            [DKSettingsValue integerWithKey:DKKeyPublishInsOffsetX minimum:-60 maximum:60],
            [DKSettingsValue integerWithKey:DKKeyPublishInsOffsetY minimum:-100 maximum:100],
            [DKSettingsValue integerWithKey:DKKeyPublishInsScale minimum:25 maximum:100],
            [DKSettingsValue integerWithKey:DKKeyPublishInsOpacity minimum:0 maximum:100],
            nil];
        for (NSString *part in DKPublishInsColorParts()) {
            [values addObject:[DKSettingsValue colorWithKey:DKPublishInsPartColorKey(part) gradient:NO]];
        }
        return DKSettingsWithValues(item, values, ^NSString *(NSArray *stored, __unused BOOL brief) {
            return DKPublishInsFormatDisplayText();
        });
    });
    DKRegisterPartColors(NO);
    DKRegisterPartColors(YES);
    DKSettingsRegister(DKKeyGeoNamesUsername, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeTextInputWithPrompt(DKKeyGeoNamesUsername, @"国外解析账号", @"GeoNames 用户名", 40,
            @"填写 GeoNames 用户名，用于解析国外详细地区。留空时使用已有国家或属地信息。", @"未填写", @"清空账号");
        return DKSettingsOnChange(DKSettingsWithInfo(item,
            @"填写 GeoNames 用户名以解析国外详细地区，播放页与主页共用。需开启播放页或主页的发布地区显示。"),
            ^{ DKPublishInfoRefresh(); DKProfilePublishInfoRefresh(); });
    });
    DKSettingsRegister(DKKeyGeoNamesRegister, ^AWESettingItemModel *{
        return DKSettingsWithInfo(DKMakeWebLink(DKKeyGeoNamesRegister, @"注册 GeoNames 账号", @"https://www.geonames.org/login"),
            @"在系统浏览器中打开 GeoNames 官网注册页面，注册免费账号。");
    });
    DKSettingsRegister(DKKeyGeoNamesWebServices, ^AWESettingItemModel *{
        return DKSettingsWithInfo(DKMakeWebLink(DKKeyGeoNamesWebServices, @"启用 Web Services", @"https://www.geonames.org/manageaccount"),
            @"登录后在账户管理页面启用 Free Web Services，账号才能用于地名查询。");
    });
}
