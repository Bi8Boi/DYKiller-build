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
        AWESettingItemModel *item = DKMakeChoice(DKKeyFeedStyleMode, @"主页界面风格",
                                                 @[ @"原生", @"Instagram风" ]);
        DKSettingsOnChange(item, ^{
            DKInstagramStyleRefresh();
        });
        return DKSettingsWithInfo(item,
            @"「原生」保持抖音原貌；「Instagram风」将个人主页、作者主页与播放页切换为 Instagram 风格；"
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

    DKSettingsRegister(DKKeyInsMoreMenuStyle, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeChoice(DKKeyInsMoreMenuStyle, @"更多菜单样式",
                                                 @[ @"原生", @"液态玻璃", @"模糊玻璃" ]);
        return DKSettingsWithInfo(item,
            @"自定义主页「···」更多菜单卡片外观：「原生」为实色深色卡片；"
            @"「液态玻璃」为 iOS 26+ 清透折射液态玻璃；「模糊玻璃」为柔和磨砂毛玻璃（默认），下次打开菜单生效。");
    });

    DKSettingsRegister(DKKeyInsProfileUI, ^AWESettingItemModel *{
        return DKInsSubSwitch(DKKeyInsProfileUI, @"Instagram 主页风格（我的与作者）",
            @"在开启 Instagram风 时，将个人主页与作者主页改造为 Instagram 风格（清洁顶栏、头像与状态便签、三列作品/粉丝/关注数据、双圆角按钮与纯图标作品栏），关闭后即时还原原生界面。");
    });

    // Instagram 播放页（test2）：子开关反转存储、默认开启，仅 Instagram风 下生效。
    DKSettingsRegister(DKKeyInsPlaybackUI, ^AWESettingItemModel *{
        return DKInsSubSwitch(DKKeyInsPlaybackUI, @"Instagram 播放页",
            @"播放页切换为 Instagram Reels 风格：右侧线框互动栏（点赞/评论/转发/分享/收藏，更多与音乐封面约 2 秒交替）、左下作者信息区、双击红心与中央玻璃播放指示。分享/更多面板与底栏保持原生，关闭后即时还原。");
    });
    DKSettingsRegister(DKKeyInsRightIcons, ^AWESettingItemModel *{
        return DKInsSubSwitch(DKKeyInsRightIcons, @"播放页右侧互动栏",
            @"右侧六键改为 Instagram 线框图标与规范计数，动作仍走抖音原生。关闭后恢复抖音右侧栏。");
    });
    DKSettingsRegister(DKKeyInsBtnLike, ^AWESettingItemModel *{
        return DKInsSubSwitch(DKKeyInsBtnLike, @"右侧栏 · 点赞", @"在 Instagram 播放页右侧栏显示点赞按钮。");
    });
    DKSettingsRegister(DKKeyInsBtnComment, ^AWESettingItemModel *{
        return DKInsSubSwitch(DKKeyInsBtnComment, @"右侧栏 · 评论", @"在 Instagram 播放页右侧栏显示评论按钮。");
    });
    DKSettingsRegister(DKKeyInsPlaybackRepost, ^AWESettingItemModel *{
        return DKInsSubSwitch(DKKeyInsPlaybackRepost, @"右侧栏 · 转发", @"在 Instagram 播放页右侧栏显示转发（推荐给朋友）按钮与真实计数。");
    });
    DKSettingsRegister(DKKeyInsBtnShare, ^AWESettingItemModel *{
        return DKInsSubSwitch(DKKeyInsBtnShare, @"右侧栏 · 分享", @"在 Instagram 播放页右侧栏显示分享按钮，面板保持抖音原生。");
    });
    DKSettingsRegister(DKKeyInsBtnFavorite, ^AWESettingItemModel *{
        return DKInsSubSwitch(DKKeyInsBtnFavorite, @"右侧栏 · 收藏", @"在 Instagram 播放页右侧栏显示收藏按钮。");
    });
    DKSettingsRegister(DKKeyInsBtnMore, ^AWESettingItemModel *{
        return DKInsSubSwitch(DKKeyInsBtnMore, @"右侧栏 · 更多", @"右侧栏底部显示「···」更多按钮，与音乐封面约 2 秒交替展示。");
    });
    DKSettingsRegister(DKKeyInsPlaybackMusicSquare, ^AWESettingItemModel *{
        return DKInsSubSwitch(DKKeyInsPlaybackMusicSquare, @"右侧栏 · 音乐封面", @"右侧栏底部显示方形音乐封面，与更多按钮约 2 秒交替展示，点击进入音乐详情。");
    });
    DKSettingsRegister(DKKeyInsRightCleanAvatarMusic, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyInsRightCleanAvatarMusic, @"右侧栏显示作者头像",
            @"在右侧栏顶部显示作者头像（默认关，保持纯图标右侧栏；头像已在左下作者区）。");
        DKSettingsOnChange(item, ^{ DKInstagramStyleRefresh(); });
        return item;
    });
    DKSettingsRegister(DKKeyInsAuthorOverlay, ^AWESettingItemModel *{
        return DKInsSubSwitch(DKKeyInsAuthorOverlay, @"播放页作者信息区",
            @"左下角显示 Instagram 风格作者区：渐变环头像、昵称、关注按钮、可展开文案、音乐行与发布日期。");
    });
    DKSettingsRegister(DKKeyInsShowFollowButton, ^AWESettingItemModel *{
        return DKInsSubSwitch(DKKeyInsShowFollowButton, @"作者区关注按钮", @"在作者信息区昵称旁显示关注/已关注按钮。");
    });
    DKSettingsRegister(DKKeyInsBottomBlurMask, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyInsBottomBlurMask, @"播放页底部模糊遮罩",
            @"播放页底部叠加渐变模糊遮罩，提升作者区与右侧栏可读性。默认关闭。");
        DKSettingsOnChange(item, ^{ DKInstagramStyleRefresh(); });
        return item;
    });
    DKSettingsRegister(DKKeyInsPlayerControls, ^AWESettingItemModel *{
        return DKInsSubSwitch(DKKeyInsPlayerControls, @"中央玻璃播放指示",
            @"暂停/恢复时在屏幕中央显示玻璃圆播放/暂停指示，替代抖音原生暂停图标。");
    });
    DKSettingsRegister(DKKeyInsLikeAnimation, ^AWESettingItemModel *{
        return DKInsSubSwitch(DKKeyInsLikeAnimation, @"双击红心动画",
            @"双击视频播放 Instagram 渐变红心与星点微爆，收藏时弹出提示。");
    });
    DKSettingsRegister(DKKeyInsPlaybackHideNativeLikeFX, ^AWESettingItemModel *{
        return DKInsSubSwitch(DKKeyInsPlaybackHideNativeLikeFX, @"隐藏原生点赞特效",
            @"开启双击红心时隐藏抖音原生点赞动画，避免两套特效叠加。");
    });
    DKSettingsRegister(DKKeyInsPlaybackProgress, ^AWESettingItemModel *{
        return DKInsSubSwitch(DKKeyInsPlaybackProgress, @"细线进度条常显",
            @"播放进度条改为 Instagram 细线样式并保持常显。");
    });
    DKSettingsRegister(DKKeyInsPlaybackSpeedGlass, ^AWESettingItemModel *{
        return DKInsSubSwitch(DKKeyInsPlaybackSpeedGlass, @"倍速提示玻璃化",
            @"长按倍速提示改为深色玻璃胶囊。");
    });
    DKSettingsRegister(DKKeyInsPlaybackCommentSheet, ^AWESettingItemModel *{
        return DKInsSubSwitch(DKKeyInsPlaybackCommentSheet, @"评论区圆角把手",
            @"评论区顶部改为 Instagram sheet 圆角并显示下拉把手。");
    });
    DKSettingsRegister(DKKeyInsCommentGrabber, ^AWESettingItemModel *{
        return DKInsSubSwitch(DKKeyInsCommentGrabber, @"评论区顶部把手", @"评论区顶部居中显示白色下拉短条。");
    });
    DKSettingsRegister(DKKeyInsPlaybackLongPressGlass, ^AWESettingItemModel *{
        return DKInsSubSwitch(DKKeyInsPlaybackLongPressGlass, @"长按面板圆角把手",
            @"长按面板顶部改为圆角并显示把手，菜单内容保持抖音原生。");
    });
    DKSettingsRegister(DKKeyInsPlaybackCleanScreen, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyInsPlaybackCleanScreen, @"播放页清屏模式",
            @"隐藏作者区、右侧栏与底部遮罩，只看视频。也可在播放页双指点按随时切换。默认关闭。");
        DKSettingsOnChange(item, ^{ DKInstagramStyleRefresh(); });
        return item;
    });
    DKSettingsRegister(DKKeyInsRightStackScale, ^AWESettingItemModel *{
        return DKMakePercentSlider(DKKeyInsRightStackScale, @"右侧栏缩放",
            @"Instagram 播放页右侧栏整体缩放（100 为默认）。", 100,
            ^(__unused NSInteger percent) { DKInstagramStyleRefresh(); });
    });
    DKSettingsRegister(DKKeyInsRightStackSpacing, ^AWESettingItemModel *{
        return DKMakePercentSlider(DKKeyInsRightStackSpacing, @"右侧栏间距",
            @"Instagram 播放页右侧栏按钮间距（100 为默认）。", 100,
            ^(__unused NSInteger percent) { DKInstagramStyleRefresh(); });
    });
    DKSettingsRegister(DKKeyInsRightStackOffsetX, ^AWESettingItemModel *{
        return DKMakePercentSlider(DKKeyInsRightStackOffsetX, @"右侧栏横移",
            @"Instagram 播放页右侧栏横向位置（50 为默认，越大越靠右）。", 50,
            ^(__unused NSInteger percent) { DKInstagramStyleRefresh(); });
    });
    DKSettingsRegister(DKKeyInsRightStackAlpha, ^AWESettingItemModel *{
        return DKMakePercentSlider(DKKeyInsRightStackAlpha, @"右侧栏不透明度",
            @"Instagram 播放页右侧栏整体不透明度（100 为默认）。", 100,
            ^(__unused NSInteger percent) { DKInstagramStyleRefresh(); });
    });
}
