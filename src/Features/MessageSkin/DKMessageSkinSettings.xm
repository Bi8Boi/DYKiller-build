//
//  DKMessageSkinSettings.xm
//  DYKiller / DYveil
//
//  消息页美化的设置项：总开关、背景图、筛选胶囊、壁纸压暗与卡片玻璃材质。
//

#import "DKMessageSkin.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import <PhotosUI/PhotosUI.h>
#import <objc/runtime.h>

static char kDKMsgSkinPickerRelayKey;
static BOOL gDKMsgSkinPickerBusy = NO;

@interface DKMsgSkinPickerRelay : NSObject <PHPickerViewControllerDelegate, UIAdaptivePresentationControllerDelegate>
@property (nonatomic, weak) UIViewController *presenter;
@end

@implementation DKMsgSkinPickerRelay

+ (void)presentFrom:(UIViewController *)presenter {
    if (!presenter || !presenter.view.window || gDKMsgSkinPickerBusy) return;
    gDKMsgSkinPickerBusy = YES;
    PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
    configuration.filter = PHPickerFilter.imagesFilter;
    configuration.selectionLimit = 1;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration];
    DKMsgSkinPickerRelay *relay = [DKMsgSkinPickerRelay new];
    relay.presenter = presenter;
    picker.delegate = relay;
    picker.presentationController.delegate = relay;
    objc_setAssociatedObject(picker, &kDKMsgSkinPickerRelayKey, relay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    DKSettingsApplyAppearance(picker, presenter);
    [presenter presentViewController:picker animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    NSItemProvider *provider = results.firstObject.itemProvider;
    [picker dismissViewControllerAnimated:YES completion:^{
        gDKMsgSkinPickerBusy = NO;
        if (!provider) return;
        [provider loadObjectOfClass:UIImage.class completionHandler:^(id<NSItemProviderReading> object, __unused NSError *error) {
            UIImage *image = [object isKindOfClass:UIImage.class] ? (UIImage *)object : nil;
            if (!image) return;
            dispatch_async(dispatch_get_main_queue(), ^{
                DKMessageSkinSaveWallpaper(image);
                DKSettingsReloadCurrentPage();
            });
        }];
    }];
}

- (void)presentationControllerDidDismiss:(UIPresentationController *)presentationController {
    (void)presentationController;
    gDKMsgSkinPickerBusy = NO;
}

@end

%ctor {
    // 默认开启筛选胶囊与玻璃材质（registerDefaults 不发通知，需手动让设置缓存失效）。
    [NSUserDefaults.standardUserDefaults registerDefaults:@{
        DKKeyMessageSkinPills: @YES,
        DKKeyMessageSkinGlass: @YES,
        DKKeyMessageMenuGlass: @YES,
        DKKeyMessageMenuGlassClear: @YES,
    }];
    DKInvalidatePreferences();

    DKSettingsRegister(DKKeyMessageSkinEnabled, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyMessageSkinEnabled, @"开启消息页美化",
            @"把消息页改成壁纸背景 + 液态玻璃分组卡片：顶部「消息」玻璃胶囊、全部 / 未读 / 置顶 / 群聊筛选胶囊，"
            @"以及置顶会话 / 好友消息 / 群聊消息 / 系统通知四组可折叠卡片。关闭后立即恢复原生消息列表。");
        return DKSettingsOnChange(item, ^{ DKMessageSkinRefresh(); });
    });

    DKSettingsRegister(DKKeyMessageSkinWallpaperPick, ^AWESettingItemModel *{
        NSString *detail = DKMessageSkinHasWallpaper() ? @"已设置" : @"未设置（默认深色渐变）";
        AWESettingItemModel *item = DKMakeAction(DKKeyMessageSkinWallpaperPick, @"消息页背景图", detail,
            ^(__unused AWESettingItemModel *sender, UIViewController *presenter) {
                [DKMsgSkinPickerRelay presentFrom:presenter];
            });
        return DKSettingsWithoutBackup(DKSettingsWithInfo(item,
            @"选择一张照片作为消息页壁纸；开启「消息页美化」后生效。图片会压缩到 1800px 内并保存在应用缓存目录，不进备份。"));
    });

    DKSettingsRegister(DKKeyMessageSkinWallpaperClear, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeAction(DKKeyMessageSkinWallpaperClear, @"清除消息页背景图", @"",
            ^(__unused AWESettingItemModel *sender, __unused UIViewController *presenter) {
                DKMessageSkinClearWallpaper();
                DKSettingsReloadCurrentPage();
            });
        return DKSettingsWithoutBackup(DKSettingsMarkDestructive(DKSettingsWithInfo(item,
            @"移除已设置的壁纸，恢复默认深色渐变背景。")));
    });

    DKSettingsRegister(DKKeyMessageSkinPills, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyMessageSkinPills, @"显示筛选胶囊",
            @"在消息页顶部显示「全部 / 未读 / 置顶 / 群聊」四个玻璃筛选胶囊；未读只显示有未读的会话，置顶只看置顶会话，群聊只看群聊。");
        return DKSettingsOnChange(item, ^{ DKMessageSkinRefresh(); });
    });

    DKSettingsRegister(DKKeyMessageSkinDim, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakePercentSlider(DKKeyMessageSkinDim, @"壁纸压暗", @"调整壁纸上的黑色压暗程度：越高文字与玻璃卡片越清晰。",
                                                        35, ^(__unused NSInteger percent) { DKMessageSkinRefresh(); });
        return DKSettingsWithInfo(item, @"仅在设置消息页背景图后生效；未设置壁纸时使用默认深色渐变背景。");
    });

    DKSettingsRegister(DKKeyMessageSkinGlass, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeGlassChoice(DKKeyMessageSkinGlass, DKKeyMessageSkinGlassClear, @"卡片玻璃材质",
            ^{ DKMessageSkinRefresh(); });
        return DKSettingsWithInfo(item,
            @"分组卡片与筛选胶囊的材质：关闭为深色半透明卡片；模糊玻璃使用系统 Regular；清透玻璃显示更多壁纸细节。"
            @"顶部「消息」胶囊与筛选胶囊跟随同一档位。");
    });

    DKSettingsRegister(DKKeyMessageMenuGlass, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeGlassChoice(DKKeyMessageMenuGlass, DKKeyMessageMenuGlassClear, @"长按菜单玻璃材质", nil);
        return DKSettingsWithInfo(item,
            @"会话长按弹出的操作菜单材质：关闭恢复抖音原生卡片；模糊玻璃为磨砂毛玻璃；清透玻璃更通透、透出更多壁纸细节。"
            @"下次打开长按菜单生效。");
    });
}
