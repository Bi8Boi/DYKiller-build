//
//  DKInstagramSettings.xm
//  DYKiller / Dye
//
//  「Instagram风」设置项注册（0.7.7-ins2 起仅主页）：原生 / Instagram风 一键切换与主页子开关。
//

#import "DKInstagramPalette.h"
#import "DKInstagramStyle.h"
#import "DKInsMoreMenuProbe.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"

static AWESettingItemModel *DKInsSubSwitch(NSString *key, NSString *title, NSString *info) {
    AWESettingItemModel *item = DKMakeInvertedSwitch(key, title, info);
    DKSettingsOnChange(item, ^{
        DKInstagramStyleRefresh();
    });
    return item;
}

%ctor {
    DKSettingsRegister(DKKeyFeedStyleMode, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeChoice(DKKeyFeedStyleMode, @"刷视频界面风格",
                                                 @[ @"原生", @"Instagram风" ]);
        DKSettingsOnChange(item, ^{
            DKInstagramStyleRefresh();
        });
        return DKSettingsWithInfo(item,
            @"「原生」保持抖音原貌；「Instagram风」仅将个人主页与作者主页切换为 Instagram 风格（播放页保持原生）；"
            @"下方各项可单独开关，关闭后实时无损还原。");
    });

    DKSettingsRegister(DKKeyInsDarkPalette, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeChoice(DKKeyInsDarkPalette, @"暗黑配色",
                                                 @[ @"INS 暗黑", @"原生暗黑" ]);
        DKSettingsOnChange(item, ^{
            DKInstagramProfileRefresh();
        });
        return DKSettingsWithInfo(item,
            @"Instagram 风格主页自带暗黑（不依赖强制全局暗色），此处选择暗黑配色：默认 INS 暗黑，可切回抖音原生暗黑。");
    });

    DKSettingsRegister(DKKeyInsProfileHideAvatarPlus, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyInsProfileHideAvatarPlus, @"隐藏头像加号",
            @"只隐藏自己主页头像右下角的加号。头像、左上角发布和便签气泡保持原样。");
        DKSettingsOnChange(item, ^{ DKInstagramProfileRefresh(); });
        return item;
    });

    DKSettingsRegister(DKKeyInsProfileHideNoteBubble, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyInsProfileHideNoteBubble, @"隐藏头像便签气泡",
            @"隐藏 Instagram 风格个人主页头像左上角的「打造你的专属空间…」便签气泡，头像与其余信息保持不变。");
        DKSettingsOnChange(item, ^{
            DKInstagramProfileRefresh();
        });
        return item;
    });

    DKSettingsRegister(DKKeyInsProfileHideHeaderName, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyInsProfileHideHeaderName, @"隐藏主页头像旁名字",
            @"隐藏 Instagram 风格主页头像右侧上方的昵称（顶部导航栏已展示名字），三列作品/粉丝/关注数据自动相对头像垂直居中。");
        DKSettingsOnChange(item, ^{
            DKInstagramProfileRefresh();
        });
        return item;
    });

    DKSettingsRegister(DKKeyInsProfileHideAddFriendBtn, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyInsProfileHideAddFriendBtn, @"隐藏自己主页右侧加好友按钮",
            @"只隐藏自己主页「编辑主页 / 分享主页」右侧的方形加好友按钮，双主按钮自动等宽铺满；不影响他人主页。");
        DKSettingsOnChange(item, ^{
            DKInstagramProfileRefresh();
        });
        return item;
    });

    DKSettingsRegister(DKKeyInsProfileHideOtherAddFriendBtn, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyInsProfileHideOtherAddFriendBtn, @"隐藏他人主页右侧加好友按钮",
            @"只隐藏他人主页「关注 / 发消息」右侧的方形推荐加好友按钮，双主按钮自动等宽铺满；不影响自己主页。默认关闭（显示）。");
        DKSettingsOnChange(item, ^{
            DKInstagramProfileRefresh();
        });
        return item;
    });

    DKSettingsRegister(DKKeyInsProfileFollowBtnColor, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeChoice(DKKeyInsProfileFollowBtnColor, @"主页关注按钮颜色",
                                                 @[ @"原生", @"红色" ]);
        DKSettingsOnChange(item, ^{
            DKInstagramProfileRefresh();
        });
        return DKSettingsWithInfo(item,
            @"自定义 Instagram 风格作者主页未关注时「关注」按钮的配色：「原生」保持 Instagram 蓝色；"
            @"「红色」使用醒目红色，无需重启即时生效。");
    });

    DKSettingsRegister(DKKeyInsProfileInfoPopoverStyle, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeChoice(DKKeyInsProfileInfoPopoverStyle, @"主页名字资料弹窗样式",
                                                 @[ @"原生", @"液态玻璃", @"模糊玻璃" ]);
        DKSettingsOnChange(item, ^{
            DKInstagramProfileRefresh();
        });
        return DKSettingsWithInfo(item,
            @"自定义主页点击顶部名字弹出的「公开资料」卡片外观：「原生」为实色圆角气泡卡片；"
            @"「液态玻璃」为 iOS 26+ 清透折射液态玻璃；「模糊玻璃」为柔和磨砂毛玻璃，无需重启点击即生效。");
    });
    DKSettingsRegister(DKKeyInsProfileInfoPopoverOpacity, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakePercentSlider(DKKeyInsProfileInfoPopoverOpacity, @"资料弹窗透明度", @"100% 为现状，调低玻璃变淡、背后内容更透。", 100, ^(__unused NSInteger percent) { DKInstagramProfileRefresh(); });
        return DKSettingsWithInfo(item, @"100% 为现状，调低玻璃变淡、背后内容更透。");
    });

    DKSettingsRegister(DKKeyInsMoreMenuStyle, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeChoice(DKKeyInsMoreMenuStyle, @"更多菜单样式",
                                                 @[ @"原生", @"液态玻璃", @"模糊玻璃" ]);
        return DKSettingsWithInfo(item,
            @"自定义主页「···」更多菜单卡片外观：「原生」为实色深色卡片；"
            @"「液态玻璃」为 iOS 26+ 清透折射液态玻璃；「模糊玻璃」为柔和磨砂毛玻璃（默认），下次打开菜单生效。");
    });
    DKSettingsRegister(DKKeyInsMoreMenuOpacity, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakePercentSlider(DKKeyInsMoreMenuOpacity, @"更多菜单透明度", @"100% 为现状，调低玻璃变淡、背后内容更透。", 100, nil);
        return DKSettingsWithInfo(item, @"100% 为现状，调低玻璃变淡、背后内容更透。");
    });

    DKSettingsRegister(DKKeyInsMoreMenuDebug, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyInsMoreMenuDebug, @"更多菜单调试日志",
            @"开启后主页更多菜单呈现时把类名与菜单文字打到 NSLog，方便定位样式未生效问题。默认关闭。");
    });

    DKSettingsRegister(DKKeyInsMoreMenuProbeCopy, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeAction(DKKeyInsMoreMenuProbeCopy, @"复制菜单探针日志",
            @"ins7probe：先去他人主页点一次「···」弹出原生菜单（探针只记录结构，不改样子），再回来点此项把日志复制到剪贴板发回。",
            ^(AWESettingItemModel *actionItem, UIViewController *presenter) {
                DKInsMoreMenuProbeCopyLog(presenter);
            });
        return DKSettingsWithoutBackup(item);
    });

    DKSettingsRegister(DKKeyInsProfileUI, ^AWESettingItemModel *{
        return DKInsSubSwitch(DKKeyInsProfileUI, @"Instagram 主页风格（我的与作者）",
            @"在开启 Instagram风 时，将个人主页与作者主页改造为 Instagram 风格（清洁顶栏、头像与状态便签、三列作品/粉丝/关注数据、双圆角按钮与纯图标作品栏），关闭后即时还原原生界面。");
    });

}
