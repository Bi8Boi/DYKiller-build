// DKTabBarAppearanceSettings.xm — 外观定制设置项：底栏样式、拍摄按钮与底栏文字。

#import "DKTabBarAppearance.h"
#import "DKPlusIcon.h"
#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKSettings.h"

// 底栏文字的显示宽度上限：6 个汉字（12 个字母数字）。
static const NSUInteger kDKTitleMaxWidth = 12;

static void DKRegisterTitle(NSString *key, NSString *name) {
    DKSettingsRegister(key, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeTextInput(key, name, name, kDKTitleMaxWidth);
        DKSettingsOnChange(item, ^{ DKTabBarAppearanceRefresh(); });
        return DKSettingsWithInfo(item, [NSString stringWithFormat:
            @"修改底栏「%@」显示的文字，最多 6 个汉字；留空为抖音默认。「图标+文字」样式下同样显示修改后的文字。", name]);
    });
}

%ctor {
    // 未显式配置拍摄样式但已有自定义图片时，自动对齐为自定义图片选项。
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    if (![defaults objectForKey:DKKeyPlusStyle] && DKPlusIconCustom()) {
        [defaults setInteger:DKPlusStyleCustom forKey:DKKeyPlusStyle];
    }
    // 合并收缩样式默认开：首次运行先播种为 YES，之后以用户设置为准。
    if (![defaults objectForKey:DKKeyGlassTabBarMergedShrink]) {
        [defaults setBool:YES forKey:DKKeyGlassTabBarMergedShrink];
    }

    DKSettingsRegister(DKKeyTabBarStyle, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeChoice(DKKeyTabBarStyle, @"底栏样式", @[ @"默认", @"单图标", @"图标 + 文字" ]);
        DKSettingsOnChange(item, ^{ DKTabBarAppearanceRefresh(); });
        return DKSettingsWithInfo(item,
            @"首页、朋友或商城、消息、我四项的显示方式：默认为抖音原样文字；单图标只显示图标；图标 + 文字在图标下方显示一行小字。"
            @"悬浮玻璃底栏与抖音原生底栏都生效。");
    });

    DKSettingsRegister(DKKeyTabBarIconStyle, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeChoice(DKKeyTabBarIconStyle, @"图标样式", @[ @"原版", @"TikTok 风格" ]);
        DKSettingsOnChange(item, ^{ DKTabBarAppearanceRefresh(); });
        return DKSettingsWithInfo(item,
            @"插件自绘底栏图标的画法：原版与抖音设计稿一致；TikTok 风格为更简洁的描边图标，图形全部由插件代码绘制。"
            @"「底栏样式」选了单图标或图标 + 文字时、以及悬浮玻璃底栏里生效。");
    });

    DKSettingsRegister(DKKeyGlassTabBarMergedShrink, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyGlassTabBarMergedShrink, @"合并收缩样式",
            @"滚动时底栏整体缩小，图标保留");
        DKSettingsOnChange(item, ^{ DKTabBarAppearanceRefresh(); });
        return DKSettingsWithInfo(item,
            @"仿 XHSBottomGlass 的合并底栏样式 + 低栏收缩效果：刷视频或滑动列表时，悬浮玻璃胶囊与拍摄键"
            @"作为一个整体以底边中心为锚缩放，图标保留可见：下滑缩到 72%，上滑短暂放大到 112%，"
            @"滑动停止即恢复原大小。弹簧参数与原项目一致。与「动态收缩」同时开时以动态收缩为准（本项不生效）。");
    });

    DKSettingsRegister(DKKeyPlusStyle, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeChoiceConfirm(DKKeyPlusStyle, @"拍摄按钮",
            @[ @"默认", @"新图标", @"新双色图标", @"自定义图片" ],
            ^(NSInteger index, UIViewController *presenter, dispatch_block_t commit) {
                // 还没有自定义图片时先选图，写盘成功才切过去；取消则保持原选项。
                if (index != DKPlusStyleCustom || DKPlusIconCustom()) {
                    commit();
                    return;
                }
                DKPlusIconPick(presenter, ^(BOOL picked) {
                    if (picked) commit();
                });
            });
        DKSettingsOnChange(item, ^{ DKTabBarAppearanceRefresh(); });
        return DKSettingsWithInfo(item,
            @"底栏中间拍摄按钮的图标：默认为抖音原样；新图标为实心照相机；新双色图标带抖音青红描边；"
            @"自定义图片使用「更换拍摄图标」里的图片，首次选择时会先打开相册。悬浮玻璃底栏与抖音原生底栏都生效。");
    });

    DKRegisterTitle(DKKeyTabTitleHome, @"首页");
    DKRegisterTitle(DKKeyTabTitleFriends, @"朋友");
    DKRegisterTitle(DKKeyTabTitleMall, @"商城");
    DKRegisterTitle(DKKeyTabTitleNotification, @"消息");
    DKRegisterTitle(DKKeyTabTitleProfile, @"我");
}
