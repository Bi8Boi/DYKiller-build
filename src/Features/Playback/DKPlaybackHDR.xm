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
#import <dlfcn.h>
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

/// void 单指针参数方法：开启禁用 HDR 时直接跳过（如 TTMetalViewVP 的 EDR 元数据更新）。
static void DKDisableHDRHookVoidPointerMethod(Class cls, NSString *selectorName) {
    if (!cls || !selectorName.length) return;
    NSString *token = [NSString stringWithFormat:@"%s|%@|voidPtr", class_getName(cls), selectorName];
    NSMutableSet *hooked = DKDisableHDRHookedSet();
    if ([hooked containsObject:token]) return;
    SEL sel = NSSelectorFromString(selectorName);
    Method method = sel ? class_getInstanceMethod(cls, sel) : NULL;
    if (!method || method_getNumberOfArguments(method) != 3) return;
    char returnType[32] = {0};
    method_getReturnType(method, returnType, sizeof(returnType));
    if (!DKDisableHDRIsVoidType(returnType)) return;
    IMP original = method_getImplementation(method);
    id block = ^(id self, SEL _cmd, void *arg) {
        if (DKDisableHDRPref()) return;
        ((void (*)(id, SEL, void *))original)(self, _cmd, arg);
    };
    DKDisableHDRInstallReplacement(cls, sel, method, imp_implementationWithBlock(block));
    [hooked addObject:token];
}

/// 对象 getter：开启禁用 HDR 时固定返回 nil（如 CAMetalLayer.EDRMetadata）。
static void DKDisableHDRHookObjectGetterNil(Class cls, NSString *selectorName) {
    if (!cls || !selectorName.length) return;
    NSString *token = [NSString stringWithFormat:@"%s|%@|getO", class_getName(cls), selectorName];
    NSMutableSet *hooked = DKDisableHDRHookedSet();
    if ([hooked containsObject:token]) return;
    SEL sel = NSSelectorFromString(selectorName);
    Method method = sel ? class_getInstanceMethod(cls, sel) : NULL;
    if (!method) return;
    char returnType[32] = {0};
    method_getReturnType(method, returnType, sizeof(returnType));
    if (*DKDisableHDRStrippedType(returnType) != '@') return;
    IMP original = method_getImplementation(method);
    id block = ^id(id self, SEL _cmd) {
        if (DKDisableHDRPref()) return nil;
        return ((id (*)(id, SEL))original)(self, _cmd);
    };
    DKDisableHDRInstallReplacement(cls, sel, method, imp_implementationWithBlock(block));
    [hooked addObject:token];
}

/// 对象 setter：开启禁用 HDR 时把写入值改成 nil 再调用原生 setter（清空 EDRMetadata）。
static void DKDisableHDRHookObjectSetterForceNil(Class cls, NSString *selectorName) {
    if (!cls || !selectorName.length) return;
    NSString *token = [NSString stringWithFormat:@"%s|%@|setONil", class_getName(cls), selectorName];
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
        if (DKDisableHDRPref()) value = nil;
        ((void (*)(id, SEL, id))original)(self, _cmd, value);
    };
    DKDisableHDRInstallReplacement(cls, sel, method, imp_implementationWithBlock(block));
    [hooked addObject:token];
}

/// 抖音实际播放页用 TTMetalViewVP + CAMetalLayer 渲染（不是 AVPlayerLayer）。
/// HDR 视频的 EDR 高亮由 CAMetalLayer.wantsExtendedDynamicRangeContent / EDRMetadata 控制，
/// 这里从渲染层强制关闭，避免只改 AWE 标志但画面仍按 HDR/EDR 输出。
static NSString *DKDisableHDRStandardDynamicRange(void) {
    static NSString *value;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        CFStringRef *sym = (CFStringRef *)dlsym(RTLD_DEFAULT, "CADynamicRangeStandard");
        if (sym && *sym) value = (__bridge NSString *)(*sym);
        if (!value) value = @"CADynamicRangeStandard";
    });
    return value;
}

/// iOS 26+ 的 CALayer.preferredDynamicRange（CADynamicRangeConstrainedHigh / Standard）：
/// 开启禁用 HDR 时强制回落 Standard，避免系统/插件把图层或视频输出标记为高动态范围。
static void DKDisableHDRInstallPreferredDynamicRangeHooks(void) {
    Class layer = NSClassFromString(@"CALayer");
    if (!layer) return;
    SEL setSel = NSSelectorFromString(@"setPreferredDynamicRange:");
    Method setMethod = class_getInstanceMethod(layer, setSel);
    if (setMethod && method_getNumberOfArguments(setMethod) == 3) {
        char returnType[32] = {0};
        method_getReturnType(setMethod, returnType, sizeof(returnType));
        char argType[32] = {0};
        method_getArgumentType(setMethod, 2, argType, sizeof(argType));
        if (DKDisableHDRIsVoidType(returnType) && *DKDisableHDRStrippedType(argType) == '@') {
            NSString *token = [NSString stringWithFormat:@"%s|%@|setONil", class_getName(layer), @"setPreferredDynamicRange:"];
            if (![DKDisableHDRHookedSet() containsObject:token]) {
                IMP original = method_getImplementation(setMethod);
                id block = ^(id self, SEL _cmd, id value) {
                    if (DKDisableHDRPref()) value = DKDisableHDRStandardDynamicRange();
                    ((void (*)(id, SEL, id))original)(self, _cmd, value);
                };
                DKDisableHDRInstallReplacement(layer, setSel, setMethod, imp_implementationWithBlock(block));
                [DKDisableHDRHookedSet() addObject:token];
            }
        }
    }
    SEL getSel = NSSelectorFromString(@"preferredDynamicRange");
    Method getMethod = class_getInstanceMethod(layer, getSel);
    if (getMethod) {
        char returnType[32] = {0};
        method_getReturnType(getMethod, returnType, sizeof(returnType));
        if (*DKDisableHDRStrippedType(returnType) == '@') {
            NSString *token = [NSString stringWithFormat:@"%s|%@|getO", class_getName(layer), @"preferredDynamicRange"];
            if (![DKDisableHDRHookedSet() containsObject:token]) {
                IMP original = method_getImplementation(getMethod);
                id block = ^id(id self, SEL _cmd) {
                    if (DKDisableHDRPref()) return DKDisableHDRStandardDynamicRange();
                    return ((id (*)(id, SEL))original)(self, _cmd);
                };
                DKDisableHDRInstallReplacement(layer, getSel, getMethod, imp_implementationWithBlock(block));
                [DKDisableHDRHookedSet() addObject:token];
            }
        }
    }
}

static void DKDisableHDRApplyToLayer(id layer) {
    if (!layer) return;
    if ([layer respondsToSelector:@selector(setWantsExtendedDynamicRangeContent:)]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(layer, @selector(setWantsExtendedDynamicRangeContent:), NO);
    }
    if ([layer respondsToSelector:@selector(setEDRMetadata:)]) {
        ((void (*)(id, SEL, id))objc_msgSend)(layer, @selector(setEDRMetadata:), nil);
    }
    if ([layer respondsToSelector:@selector(setPreferredDynamicRange:)]) {
        ((void (*)(id, SEL, id))objc_msgSend)(layer, @selector(setPreferredDynamicRange:), DKDisableHDRStandardDynamicRange());
    }
}

static void DKDisableHDRApplyToMetalView(id view) {
    if (!view) return;
    id layer = ((id (*)(id, SEL))objc_msgSend)(view, @selector(layer));
    DKDisableHDRApplyToLayer(layer);
    if ([view respondsToSelector:@selector(getMetalLayer)]) {
        id metalLayer = ((id (*)(id, SEL))objc_msgSend)(view, @selector(getMetalLayer));
        DKDisableHDRApplyToLayer(metalLayer);
    }
}

static void DKDisableHDRApplyToSubviews(UIView *view) {
    if (!view) return;
    Class metalCls = NSClassFromString(@"TTMetalViewVP");
    if (metalCls && [view isKindOfClass:metalCls]) {
        DKDisableHDRApplyToMetalView(view);
    }
    for (UIView *sub in view.subviews) {
        DKDisableHDRApplyToSubviews(sub);
    }
}

static void DKDisableHDRApplyToAllWindows(void) {
    if (!DKDisableHDRPref()) return;
    for (UIWindow *window in UIApplication.sharedApplication.windows) {
        DKDisableHDRApplyToSubviews(window);
    }
}

/// 在 TTMetalViewVP 布局/挂窗时再次强制关闭 EDR，覆盖开关切换前已创建的图层。
static void DKDisableHDRHookRenderViewLifecycle(Class cls, NSString *selectorName) {
    if (!cls || !selectorName.length) return;
    NSString *token = [NSString stringWithFormat:@"%s|%@|lifecycle", class_getName(cls), selectorName];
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
        ((void (*)(id, SEL))original)(self, _cmd);
        if (DKDisableHDRPref()) DKDisableHDRApplyToMetalView(self);
    };
    DKDisableHDRInstallReplacement(cls, sel, method, imp_implementationWithBlock(block));
    [hooked addObject:token];
}

static void DKDisableHDRInstallRenderHooks(void) {
    Class metalView = NSClassFromString(@"TTMetalViewVP");
    if (metalView) {
        DKDisableHDRHookBoolSetter(metalView, @"setWantsExtendedDynamicRangeContent:");
        DKDisableHDRHookBoolGetter(metalView, @"wantsExtendedDynamicRangeContent");
        DKDisableHDRHookObjectSetterForceNil(metalView, @"setEDRMetadata:");
        DKDisableHDRHookObjectGetterNil(metalView, @"EDRMetadata");
        // HDR 视频的 EDR 颜色空间/传递函数元数据更新入口：开启禁用时不再写入。
        DKDisableHDRHookVoidPointerMethod(metalView, @"checkAndUpdateColorSpaceTransFuncEDRMeataData:");
        DKDisableHDRHookVoidPointerMethod(metalView, @"_checkAndUpdateColorSpaceTransFuncEDRMeataData:");
        DKDisableHDRHookVoidPointerMethod(metalView, @"_checkAndUpdateColorSpaceTransFuncEDRMeataDataWait:");
        DKDisableHDRHookRenderViewLifecycle(metalView, @"layoutSubviews");
        DKDisableHDRHookRenderViewLifecycle(metalView, @"didMoveToWindow");
    }
    Class metalLayer = NSClassFromString(@"CAMetalLayer");
    if (metalLayer) {
        DKDisableHDRHookBoolSetter(metalLayer, @"setWantsExtendedDynamicRangeContent:");
        DKDisableHDRHookBoolGetter(metalLayer, @"wantsExtendedDynamicRangeContent");
        DKDisableHDRHookObjectSetterForceNil(metalLayer, @"setEDRMetadata:");
        DKDisableHDRHookObjectGetterNil(metalLayer, @"EDRMetadata");
    }
    // 部分旧路径/普通图层也会设置该开关；一并关闭，保证全局禁用 HDR。
    Class layer = NSClassFromString(@"CALayer");
    if (layer) {
        DKDisableHDRHookBoolSetter(layer, @"setWantsExtendedDynamicRangeContent:");
        DKDisableHDRHookBoolGetter(layer, @"wantsExtendedDynamicRangeContent");
    }
    DKDisableHDRInstallPreferredDynamicRangeHooks();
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
    DKDisableHDRInstallRenderHooks();
}

static void DKDisableHDRRetryInstall(NSInteger remaining) {
    DKDisableHDRInstallAppHooks();
    BOOL ready = NSClassFromString(@"AWEPlayVideoViewController") != nil
        && NSClassFromString(@"TTMetalViewVP") != nil
        && NSClassFromString(@"CAMetalLayer") != nil;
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
                dispatch_async(dispatch_get_main_queue(), ^{
                    DKDisableHDRApplyToAllWindows();
                });
            });
    });
}
