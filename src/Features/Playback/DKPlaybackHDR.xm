// 全局禁用 HDR（参考 dyyytest DYInsPro_DisableGlobalHDR）。
// 开启后从系统 AVPlayer 与抖音视频模型/播放器两层同时关闭 HDR：
// 1) AVPlayer 不再报告可用 HDR 模式，AVPlayerItem 不再按帧应用 HDR 显示元数据；
// 2) AWEVideoModel / AWEPlayVideoViewController 的 HDR 标志、setter 与 HDR 播放模式入口被关闭。
// 所有钩子在调用时读取开关，打开开关后下一段视频立即生效，无需重启；关闭开关即恢复原生行为。

#import "DKKeys.h"
#import "DKUtils.h"
#import "DKSettings.h"
#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <string.h>

static BOOL DKDisableHDRPref(void) {
    return DKPrefBool(DKKeyPlaybackDisableHDR);
}

#pragma mark - 系统播放层（AVFoundation）

%hook AVPlayer

+ (AVPlayerHDRMode)availableHDRModes {
    if (DKDisableHDRPref()) return (AVPlayerHDRMode)0;
    return %orig;
}

+ (BOOL)eligibleForHDRPlayback {
    if (DKDisableHDRPref()) return NO;
    return %orig;
}

%end

%hook AVPlayerItem

- (void)setAppliesPerFrameHDRDisplayMetadata:(BOOL)applies {
    if (DKDisableHDRPref()) applies = NO;
    %orig(applies);
}

- (BOOL)appliesPerFrameHDRDisplayMetadata {
    if (DKDisableHDRPref()) return NO;
    return %orig;
}

%end

#pragma mark - 抖音视频模型 / 播放器

static NSMutableSet<NSString *> *DKDisableHDRHookedSet(void) {
    static NSMutableSet<NSString *> *set;
    if (!set) set = [NSMutableSet set];
    return set;
}

static const char *DKDisableHDRStrippedType(const char *type) {
    if (!type) return "";
    while (*type && strchr("rnNoORV", *type)) type++;
    return type;
}

static BOOL DKDisableHDRIsBoolType(const char *type) {
    const char *stripped = DKDisableHDRStrippedType(type);
    return *stripped == 'B' || *stripped == 'c' || *stripped == 'C';
}

static BOOL DKDisableHDRIsVoidType(const char *type) {
    return *DKDisableHDRStrippedType(type) == 'v';
}

static void DKDisableHDRInstallReplacement(Class cls, SEL sel, Method method, IMP replacement) {
    if (!class_addMethod(cls, sel, replacement, method_getTypeEncoding(method))) {
        method_setImplementation(method, replacement);
    }
}

/// BOOL getter：开启禁用 HDR 时固定返回 NO。
static void DKDisableHDRHookBoolGetter(Class cls, NSString *selectorName) {
    if (!cls || !selectorName.length) return;
    NSString *token = [NSString stringWithFormat:@"%s|%@|get", class_getName(cls), selectorName];
    NSMutableSet *hooked = DKDisableHDRHookedSet();
    if ([hooked containsObject:token]) return;
    SEL sel = NSSelectorFromString(selectorName);
    Method method = sel ? class_getInstanceMethod(cls, sel) : NULL;
    if (!method) return;
    char returnType[32] = {0};
    method_getReturnType(method, returnType, sizeof(returnType));
    if (!DKDisableHDRIsBoolType(returnType)) return;
    IMP original = method_getImplementation(method);
    id block = ^BOOL(id self, SEL _cmd) {
        if (DKDisableHDRPref()) return NO;
        return ((BOOL (*)(id, SEL))original)(self, _cmd);
    };
    DKDisableHDRInstallReplacement(cls, sel, method, imp_implementationWithBlock(block));
    [hooked addObject:token];
}

/// BOOL setter：开启禁用 HDR 时强制写入 NO，保留原生 setter 的其余副作用。
static void DKDisableHDRHookBoolSetter(Class cls, NSString *selectorName) {
    if (!cls || !selectorName.length) return;
    NSString *token = [NSString stringWithFormat:@"%s|%@|setB", class_getName(cls), selectorName];
    NSMutableSet *hooked = DKDisableHDRHookedSet();
    if ([hooked containsObject:token]) return;
    SEL sel = NSSelectorFromString(selectorName);
    Method method = sel ? class_getInstanceMethod(cls, sel) : NULL;
    if (!method || method_getNumberOfArguments(method) != 3) return;
    char returnType[32] = {0};
    method_getReturnType(method, returnType, sizeof(returnType));
    if (!DKDisableHDRIsVoidType(returnType)) return;
    char argType[32] = {0};
    method_getArgumentType(method, 2, argType, sizeof(argType));
    if (!DKDisableHDRIsBoolType(argType)) return;
    IMP original = method_getImplementation(method);
    id block = ^(id self, SEL _cmd, BOOL value) {
        if (DKDisableHDRPref()) value = NO;
        ((void (*)(id, SEL, BOOL))original)(self, _cmd, value);
    };
    DKDisableHDRInstallReplacement(cls, sel, method, imp_implementationWithBlock(block));
    [hooked addObject:token];
}

/// 无参 void 方法（如 setEnablePlayHDRMode）：开启禁用 HDR 时直接拦截，不进入 HDR 播放模式。
static void DKDisableHDRHookVoidMethod(Class cls, NSString *selectorName) {
    if (!cls || !selectorName.length) return;
    NSString *token = [NSString stringWithFormat:@"%s|%@|void", class_getName(cls), selectorName];
    NSMutableSet *hooked = DKDisableHDRHookedSet();
    if ([hooked containsObject:token]) return;
    SEL sel = NSSelectorFromString(selectorName);
    Method method = sel ? class_getInstanceMethod(cls, sel) : NULL;
    if (!method || method_getNumberOfArguments(method) != 2) return;
    char returnType[32] = {0};
    method_getReturnType(method, returnType, sizeof(returnType));
    if (!DKDisableHDRIsVoidType(returnType)) return;
    IMP original = method_getImplementation(method);
    id block = ^(id self, SEL _cmd) {
        if (DKDisableHDRPref()) return;
        ((void (*)(id, SEL))original)(self, _cmd);
    };
    DKDisableHDRInstallReplacement(cls, sel, method, imp_implementationWithBlock(block));
    [hooked addObject:token];
}

/// 对象 setter（如 setHDRVideoMode:）：开启禁用 HDR 时拦截写入，避免进入 HDR 模式。
static void DKDisableHDRHookObjectSetter(Class cls, NSString *selectorName) {
    if (!cls || !selectorName.length) return;
    NSString *token = [NSString stringWithFormat:@"%s|%@|setO", class_getName(cls), selectorName];
    NSMutableSet *hooked = DKDisableHDRHookedSet();
    if ([hooked containsObject:token]) return;
    SEL sel = NSSelectorFromString(selectorName);
    Method method = sel ? class_getInstanceMethod(cls, sel) : NULL;
    if (!method || method_getNumberOfArguments(method) != 3) return;
    char returnType[32] = {0};
    method_getReturnType(method, returnType, sizeof(returnType));
    if (!DKDisableHDRIsVoidType(returnType)) return;
    char argType[32] = {0};
    method_getArgumentType(method, 2, argType, sizeof(argType));
    if (*DKDisableHDRStrippedType(argType) != '@') return;
    IMP original = method_getImplementation(method);
    id block = ^(id self, SEL _cmd, id value) {
        if (DKDisableHDRPref()) return;
        ((void (*)(id, SEL, id))original)(self, _cmd, value);
    };
    DKDisableHDRInstallReplacement(cls, sel, method, imp_implementationWithBlock(block));
    [hooked addObject:token];
}

static void DKDisableHDRInstallAppHooks(void) {
    Class videoModel = NSClassFromString(@"AWEVideoModel");
    if (videoModel) {
        DKDisableHDRHookBoolGetter(videoModel, @"enableHDR");
        DKDisableHDRHookBoolSetter(videoModel, @"setEnableHDR:");
        DKDisableHDRHookBoolGetter(videoModel, @"isHDRVideo");
        DKDisableHDRHookBoolSetter(videoModel, @"setIsHDRVideo:");
    }
    Class playVC = NSClassFromString(@"AWEPlayVideoViewController");
    if (playVC) {
        DKDisableHDRHookBoolGetter(playVC, @"enableHDR");
        DKDisableHDRHookBoolSetter(playVC, @"setEnableHDR:");
        DKDisableHDRHookBoolGetter(playVC, @"awe_isHDRVideo");
        DKDisableHDRHookBoolGetter(playVC, @"awe_isCurrentVideoHDR");
        DKDisableHDRHookBoolSetter(playVC, @"setEnablePlayHDR:");
        DKDisableHDRHookBoolSetter(playVC, @"setupHDREnable:");
        DKDisableHDRHookBoolSetter(playVC, @"setHadjustedWithHDR:");
        DKDisableHDRHookVoidMethod(playVC, @"setEnablePlayHDRMode");
        DKDisableHDRHookObjectSetter(playVC, @"setHDRVideoMode:");
    }
    Class mergedPlayer = NSClassFromString(@"AWEDPlayerViewController_Merge");
    if (mergedPlayer) {
        DKDisableHDRHookBoolGetter(mergedPlayer, @"enableHDR");
        DKDisableHDRHookBoolSetter(mergedPlayer, @"setEnableHDR:");
    }
}

static void DKDisableHDRRetryInstall(NSInteger remaining) {
    DKDisableHDRInstallAppHooks();
    BOOL ready = NSClassFromString(@"AWEVideoModel") != nil
        && NSClassFromString(@"AWEPlayVideoViewController") != nil;
    if (ready || remaining <= 0) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        DKDisableHDRRetryInstall(remaining - 1);
    });
}

%ctor {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        [NSUserDefaults.standardUserDefaults registerDefaults:@{ DKKeyPlaybackDisableHDR: @NO }];
        DKInvalidatePreferences();
        // 先尝试立即安装；抖音类尚未加载时在主队列异步重试。
        DKDisableHDRInstallAppHooks();
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            DKDisableHDRRetryInstall(8);
        });
    });
    DKSettingsRegister(DKKeyPlaybackDisableHDR, ^AWESettingItemModel *{
        return DKSettingsOnChange(DKMakeSwitch(DKKeyPlaybackDisableHDR, @"全局禁用 HDR",
            @"从系统 AVPlayer 与抖音视频模型/播放器两层同时关闭 HDR：不再报告可用 HDR 模式，"
            @"不按帧应用 HDR 显示元数据，并拦截 HDR 播放模式与 HDR 视频标志。开启后播放的视频按 SDR 处理，"
            @"下一段视频生效；关闭开关即恢复抖音原生 HDR 播放。"), ^{
                DKInvalidatePreferences();
            });
    });
}
