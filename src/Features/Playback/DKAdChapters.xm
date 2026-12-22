// 自动跳过广告章节（参考 DY778 DY778AdChapters.m，MIT）。
// 抖音视频章节数据里带有广告章节标记时，播放到广告章节自动 seek 到章节结尾并提示。
// 使用动态 Hook + 方法签名校验，缺少章节字段或方法时自动降级为无操作，不影响正常播放。

#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DKPrompt.h"
#import "DKAdChapterPlan.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <math.h>
#import <string.h>

static NSUInteger gDKAdChapterEpoch;
static char kDKAdChapterStateKey;
static NSMutableSet<NSString *> *gDKAdChapterHooks;
static _Thread_local const void *gDKAdChapterIssuingSeek;
static BOOL gDKAdChapterInstalling;

@interface DKAdChapterSession : NSObject
@property (nonatomic, weak) id owner, model, player, context;
@property (nonatomic, copy) NSString *itemID;
@property (nonatomic, strong) NSArray *sourceChapters, *sourceAdIndices, *ranges, *chapterSnapshot, *indexSnapshot;
@property (nonatomic) NSUInteger chapterCount, indexCount, generation, epoch;
@property (nonatomic) double duration, target, beganAt, planCheckedAt;
@property (nonatomic, strong) DKAdChapterRange *suppressed, *pendingRange;
@property (nonatomic) BOOL pending, completed, danmakuSynced, resumeRequested;
@end
@implementation DKAdChapterSession @end

static BOOL DKAdChapterClassSignature(Class cls, SEL selector, char result, const char *arguments) {
    Method method = class_getInstanceMethod(cls, selector);
    if (!method || method_getNumberOfArguments(method) != strlen(arguments) + 2) return NO;
    char type[96] = {0};
    method_getReturnType(method, type, sizeof(type));
    const char *actual = type + strspn(type, "rnNoORV");
    if (!*actual || (result == 'B' ? !strchr("BcC", *actual) : *actual != result)) return NO;
    for (unsigned i = 0; arguments[i]; i++) {
        method_getArgumentType(method, i + 2, type, sizeof(type));
        actual = type + strspn(type, "rnNoORV");
        if (arguments[i] == 'B') {
            if (!*actual || !strchr("BcC", *actual)) return NO;
        } else if (arguments[i] == '?') {
            if (*actual != '@') return NO;
        } else if (*actual != arguments[i]) {
            return NO;
        }
    }
    return YES;
}

static BOOL DKAdChapterSignature(id object, SEL selector, char result, const char *arguments) {
    return object ? DKAdChapterClassSignature(object_getClass(object), selector, result, arguments) : NO;
}

static id DKAdChapterObject(id object, NSString *name) {
    if (!object || !name.length) return nil;
    SEL selector = NSSelectorFromString(name);
    return DKAdChapterSignature(object, selector, '@', "") ? ((id (*)(id, SEL))objc_msgSend)(object, selector) : nil;
}

static BOOL DKAdChapterBool(id object, NSString *name, BOOL fallback) {
    if (!object || !name.length) return fallback;
    SEL selector = NSSelectorFromString(name);
    return DKAdChapterSignature(object, selector, 'B', "") ? ((BOOL (*)(id, SEL))objc_msgSend)(object, selector) : fallback;
}

static double DKAdChapterDouble(id object, NSString *name) {
    if (!object || !name.length) return NAN;
    SEL selector = NSSelectorFromString(name);
    return DKAdChapterSignature(object, selector, 'd', "") ? ((double (*)(id, SEL))objc_msgSend)(object, selector) : NAN;
}

static NSString *DKAdChapterIdentifier(id value) {
    if ([value isKindOfClass:NSString.class]) return value;
    if ([value isKindOfClass:NSNumber.class]) return [value stringValue];
    return nil;
}

static void DKAdChapterCancel(DKAdChapterSession *state) {
    if (!state) return;
    state.generation++;
    state.pending = NO;
    state.completed = NO;
    state.pendingRange = nil;
    state.danmakuSynced = NO;
    state.resumeRequested = NO;
}

static NSArray *DKAdChapterIndicesFromModel(id model) {
    id data = DKAdChapterObject(model, @"chapterData");
    NSArray *indices = DKAdChapterObject(data, @"adChapterIndexArray");
    if (![indices isKindOfClass:NSArray.class] && [data isKindOfClass:NSDictionary.class]) {
        indices = ((NSDictionary *)data)[@"adChapterIndexArray"];
    }
    return [indices isKindOfClass:NSArray.class] ? indices : nil;
}

static BOOL DKAdChapterScope(DKAdChapterSession *state) {
    id owner = state.owner, model = state.model, player = state.player, context = state.context;
    if (!NSThread.isMainThread || !DKPrefBool(DKKeySkipAdChapters) || state.epoch != gDKAdChapterEpoch ||
        !owner || !model || !player || !context ||
        objc_getAssociatedObject(owner, &kDKAdChapterStateKey) != state ||
        UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return NO;
    if (DKAdChapterObject(owner, @"model") != model || DKAdChapterObject(player, @"model") != model ||
        DKAdChapterObject(owner, @"context") != context || DKAdChapterObject(context, @"model") != model ||
        DKAdChapterObject(owner, @"videoDelegate") != player || DKAdChapterObject(context, @"videoDelegate") != player ||
        ![DKAdChapterIdentifier(DKAdChapterObject(model, @"itemID")) isEqualToString:state.itemID]) return NO;
    if (!DKAdChapterBool(owner, @"isDisplaying", NO) || DKAdChapterBool(owner, @"isPreload", YES) ||
        DKAdChapterBool(owner, @"isSlidingPorgressSlider", YES) ||
        DKAdChapterBool(context, @"isSlidingVertically", NO) ||
        DKAdChapterBool(context, @"isSlideingProgressbar", NO) ||
        DKAdChapterBool(context, @"isScreenCasting", NO) ||
        DKAdChapterBool(player, @"pauseBySingleClick", YES)) return NO;
    if (![owner isKindOfClass:UIViewController.class]) return NO;
    UIView *view = ((UIViewController *)owner).viewIfLoaded;
    return view.window && !view.hidden && view.alpha > 0.01;
}

static id DKAdChapterDanmaku(DKAdChapterSession *state) {
    id dispatcher = DKAdChapterObject(state.owner, @"dispatcherManager");
    SEL lookup = NSSelectorFromString(@"controllerByClassName:");
    if (!DKAdChapterSignature(dispatcher, lookup, '@', "@")) return nil;
    id feed = ((id (*)(id, SEL, id))objc_msgSend)(dispatcher, lookup, @"AWEDanmakuFeedController");
    Class feedClass = NSClassFromString(@"AWEDanmakuFeedController");
    if (!feedClass || ![feed isKindOfClass:feedClass] ||
        DKAdChapterObject(feed, @"model") != state.model ||
        DKAdChapterObject(feed, @"context") != state.context) return nil;
    id danmaku = DKAdChapterObject(feed, @"danmakuController");
    if (DKAdChapterObject(danmaku, @"model") != state.model ||
        !DKAdChapterSignature(danmaku, NSSelectorFromString(@"onPlayerSeekProgressUpdate:"), 'v', "@")) return nil;
    return danmaku;
}

static NSArray *DKAdChapterNormalize(NSArray *chapters) {
    if (![chapters isKindOfClass:NSArray.class] || chapters.count > 8192) return @[];
    NSMutableArray *rows = [NSMutableArray arrayWithCapacity:chapters.count];
    for (id chapter in chapters) {
        id start = DKAdChapterObject(chapter, @"timestamp");
        id end = DKAdChapterObject(chapter, @"endTime");
        if (![start isKindOfClass:NSNumber.class]) return @[];
        NSMutableDictionary *row = [@{@"timestamp": start,
                                      @"isFake": @(DKAdChapterBool(chapter, @"isFake", YES))} mutableCopy];
        if (end) row[@"endTime"] = end;
        [rows addObject:row];
    }
    return rows;
}

static BOOL DKAdChapterRefresh(DKAdChapterSession *state, NSArray *chapters, NSArray *indices, double duration) {
    NSArray *normalized = DKAdChapterNormalize(chapters);
    NSArray *snapshot = [indices isKindOfClass:NSArray.class] ? [indices copy] : @[];
    BOOL changed = fabs(state.duration - duration) > 0.05 ||
        ![state.chapterSnapshot isEqualToArray:normalized] || ![state.indexSnapshot isEqualToArray:snapshot];
    state.sourceChapters = chapters;
    state.sourceAdIndices = indices;
    state.chapterCount = chapters.count;
    state.indexCount = indices.count;
    state.planCheckedAt = NSProcessInfo.processInfo.systemUptime;
    if (changed) {
        DKAdChapterCancel(state);
        state.suppressed = nil;
        state.duration = duration;
        state.chapterSnapshot = normalized;
        state.indexSnapshot = snapshot;
        state.ranges = DKAdChapterBuildRanges(normalized, snapshot, duration);
    }
    return changed;
}

static BOOL DKAdChapterMetadataCurrent(DKAdChapterSession *state) {
    NSArray *chapters = DKAdChapterObject(state.model, @"chapterList");
    NSArray *indices = DKAdChapterIndicesFromModel(state.model);
    if (![chapters isKindOfClass:NSArray.class] || ![indices isKindOfClass:NSArray.class]) return NO;
    return [state.chapterSnapshot isEqualToArray:DKAdChapterNormalize(chapters)] &&
           [state.indexSnapshot isEqualToArray:indices];
}

static void DKAdChapterShowToast(id owner, NSString *message) {
    if (!message.length) return;
    UIResponder *responder = [owner isKindOfClass:UIResponder.class] ? (UIResponder *)owner : nil;
    UIWindowScene *scene = DKPromptSceneForResponder(responder);
    if (!scene) return;
    DKPromptContent *content = [DKPromptContent new];
    content.icon = [UIImage systemImageNamed:@"checkmark" withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:15.0 weight:UIImageSymbolWeightSemibold]];
    content.title = message;
    content.subtitle = nil;
    content.capsule = YES;
    content.tone = DKPromptToneSuccess;
    DKPromptDismissOwner(@"ad_chapter", scene);
    DKPromptPostResult(content, scene, @"ad_chapter");
}

static void DKAdChapterConfirm(DKAdChapterSession *state, NSUInteger generation) {
    if (!state.pending || state.generation != generation || !state.completed) return;
    if (!DKAdChapterScope(state) || !DKAdChapterMetadataCurrent(state) ||
        NSProcessInfo.processInfo.systemUptime - state.beganAt > 4) {
        DKAdChapterCancel(state);
        return;
    }
    id player = state.player;
    double actual = DKAdChapterDouble(player, @"currentPlaybackTime");
    DKAdChapterRange *range = state.pendingRange;
    BOOL nativeLoop = range.end >= state.duration && state.target > 1 && actual >= 0 && actual < 1 &&
        DKAdChapterBool(player, @"isPlaying", NO);
    if (!isfinite(actual) || (!nativeLoop && (actual < state.target - 0.06 || actual > state.target + 3.0))) return;
    if (!state.danmakuSynced) {
        id danmaku = DKAdChapterDanmaku(state);
        if (DKAdChapterBool(state.context, @"isShowingDanmakuView", NO) && !danmaku) {
            DKAdChapterCancel(state);
            return;
        }
        if (danmaku) {
            ((void (*)(id, SEL, id))objc_msgSend)(danmaku, NSSelectorFromString(@"onPlayerSeekProgressUpdate:"), @(actual));
        }
        state.danmakuSynced = YES;
    }
    if (!state.resumeRequested && !DKAdChapterBool(player, @"isPlaying", NO) &&
        DKAdChapterSignature(player, NSSelectorFromString(@"playState"), 'q', "") &&
        ((long long (*)(id, SEL))objc_msgSend)(player, NSSelectorFromString(@"playState")) == 2) {
        state.resumeRequested = YES;
        if (DKAdChapterSignature(state.owner, NSSelectorFromString(@"pause:"), 'v', "B")) {
            ((void (*)(id, SEL, BOOL))objc_msgSend)(state.owner, NSSelectorFromString(@"pause:"), NO);
        }
        if (DKAdChapterScope(state) &&
            DKAdChapterSignature(player, NSSelectorFromString(@"playWithAnimation"), 'v', "")) {
            ((void (*)(id, SEL))objc_msgSend)(player, NSSelectorFromString(@"playWithAnimation"));
        }
    }
    if (!DKAdChapterScope(state) || !state.pending || state.generation != generation ||
        !DKAdChapterBool(player, @"isPlaying", NO)) return;
    state.pending = NO;
    state.completed = NO;
    state.pendingRange = nil;
    NSString *message = [NSString stringWithFormat:@"已跳过 %lu 个广告章节", (unsigned long)range.chapterCount];
    DKAdChapterShowToast(state.owner, message);
}

static void DKAdChapterSeek(DKAdChapterSession *state, DKAdChapterRange *range) {
    if (!DKAdChapterScope(state) || !DKAdChapterBool(state.player, @"isPlaying", NO)) return;
    NSArray *chapters = DKAdChapterObject(state.model, @"chapterList");
    NSArray *indices = DKAdChapterIndicesFromModel(state.model);
    if (![chapters isKindOfClass:NSArray.class] || ![indices isKindOfClass:NSArray.class] ||
        DKAdChapterRefresh(state, chapters, indices, state.duration)) return;
    SEL seek = NSSelectorFromString(@"setPlayerSeekTime:completion:");
    if (!DKAdChapterSignature(state.player, seek, 'v', "d?")) return;
    if (DKAdChapterBool(state.context, @"isShowingDanmakuView", NO) && !DKAdChapterDanmaku(state)) return;
    double actual = DKAdChapterDouble(state.player, @"currentPlaybackTime");
    if (!isfinite(actual) || actual < range.start || actual >= range.end) return;

    double target = MIN(range.end, MAX(0, state.duration - 0.03));
    if (target - actual < 0.15) return;
    state.target = target;
    state.beganAt = NSProcessInfo.processInfo.systemUptime;
    state.pending = YES;
    state.completed = NO;
    state.danmakuSynced = NO;
    state.resumeRequested = NO;
    state.pendingRange = range;
    state.suppressed = range;
    NSUInteger generation = ++state.generation;
    __weak DKAdChapterSession *weakState = state;

    void (^completion)(BOOL) = ^(BOOL finished) {
        dispatch_async(dispatch_get_main_queue(), ^{
            DKAdChapterSession *current = weakState;
            if (!current.pending || current.generation != generation) return;
            if (!finished || !DKAdChapterScope(current)) {
                DKAdChapterCancel(current);
                return;
            }
            current.completed = YES;
            @try { DKAdChapterConfirm(current, generation); }
            @catch (__unused NSException *e) { DKAdChapterCancel(current); }
            for (NSNumber *delay in @[@0.12, @0.4, @1.0]) {
                if (!current.pending) break;
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{
                    DKAdChapterSession *later = weakState;
                    @try { DKAdChapterConfirm(later, generation); }
                    @catch (__unused NSException *e) { DKAdChapterCancel(later); }
                });
            }
        });
    };
    const void *previous = gDKAdChapterIssuingSeek;
    gDKAdChapterIssuingSeek = (__bridge const void *)state;
    @try {
        ((void (*)(id, SEL, double, id))objc_msgSend)(state.player, seek, target, completion);
    } @catch (__unused NSException *e) {
        DKAdChapterCancel(state);
        return;
    } @finally {
        gDKAdChapterIssuingSeek = previous;
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 4 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        DKAdChapterSession *current = weakState;
        if (current.pending && current.generation == generation) DKAdChapterCancel(current);
    });
}

static void DKAdChapterObserve(id owner, double time, double duration) {
    if (!NSThread.isMainThread || !DKPrefBool(DKKeySkipAdChapters) ||
        !isfinite(time) || !isfinite(duration) || duration <= 0) return;
    DKAdChapterSession *state = objc_getAssociatedObject(owner, &kDKAdChapterStateKey);
    id model = DKAdChapterObject(owner, @"model");
    id player = DKAdChapterObject(owner, @"videoDelegate");
    id context = DKAdChapterObject(owner, @"context");
    NSString *itemID = DKAdChapterIdentifier(DKAdChapterObject(model, @"itemID"));
    if (!model || !player || !context || !itemID.length) {
        DKAdChapterCancel(state);
        return;
    }
    if (!state || state.model != model || state.player != player || state.context != context ||
        ![state.itemID isEqualToString:itemID]) {
        DKAdChapterCancel(state);
        state = [DKAdChapterSession new];
        state.owner = owner;
        state.model = model;
        state.player = player;
        state.context = context;
        state.itemID = itemID;
        state.epoch = gDKAdChapterEpoch;
        objc_setAssociatedObject(owner, &kDKAdChapterStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(context, &kDKAdChapterStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(player, &kDKAdChapterStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (state.epoch != gDKAdChapterEpoch) {
        DKAdChapterCancel(state);
        state.epoch = gDKAdChapterEpoch;
    }
    if (!DKAdChapterScope(state)) {
        DKAdChapterCancel(state);
        return;
    }
    NSArray *chapters = DKAdChapterObject(model, @"chapterList");
    NSArray *indices = DKAdChapterIndicesFromModel(model);
    if (![chapters isKindOfClass:NSArray.class] || ![indices isKindOfClass:NSArray.class]) {
        DKAdChapterCancel(state);
        return;
    }
    if (state.sourceChapters != chapters || state.sourceAdIndices != indices ||
        state.chapterCount != chapters.count || state.indexCount != indices.count ||
        fabs(state.duration - duration) > 0.05 ||
        NSProcessInfo.processInfo.systemUptime - state.planCheckedAt >= 1.0) {
        DKAdChapterRefresh(state, chapters, indices, duration);
    }
    if (state.pending) {
        DKAdChapterConfirm(state, state.generation);
        return;
    }
    DKAdChapterRange *range = DKAdChapterRangeAtTime(state.ranges, time);
    BOOL fullVideo = state.suppressed && state.suppressed.start == 0 && state.suppressed.end >= state.duration;
    if (state.suppressed && !fullVideo &&
        (time < state.suppressed.start || time >= state.suppressed.end)) state.suppressed = nil;
    if (!range || range == state.suppressed) return;
    DKAdChapterSeek(state, range);
}

static BOOL DKAdChapterInstallHook(NSString *className, NSString *name, char result, const char *arguments,
                                   id block, IMP *original) {
    Class cls = NSClassFromString(className);
    SEL selector = NSSelectorFromString(name);
    if (!cls || !selector || !block) return NO;
    if (!gDKAdChapterHooks) gDKAdChapterHooks = [NSMutableSet set];
    NSString *key = [className stringByAppendingFormat:@".%@", name];
    if ([gDKAdChapterHooks containsObject:key]) return YES;
    if (!DKAdChapterClassSignature(cls, selector, result, arguments)) return NO;
    Method method = class_getInstanceMethod(cls, selector);
    IMP replacement = imp_implementationWithBlock(block);
    IMP old = method_getImplementation(method);
    if (class_addMethod(cls, selector, replacement, method_getTypeEncoding(method))) {
        if (original) *original = old;
    } else {
        old = method_setImplementation(method, replacement);
        if (original) *original = old;
    }
    [gDKAdChapterHooks addObject:key];
    return YES;
}

static void DKAdChapterInstallKnown(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKAdChapterInstallKnown(); });
        return;
    }
    if (gDKAdChapterInstalling) return;
    gDKAdChapterInstalling = YES;
    if (!gDKAdChapterHooks) gDKAdChapterHooks = [NSMutableSet set];

    Class interactionCls = NSClassFromString(@"AWEPlayInteractionViewController");
    if (interactionCls) {
        SEL periodic = NSSelectorFromString(@"videoPlayPeriodObserver:duration:");
        if (DKAdChapterClassSignature(interactionCls, periodic, 'v', "dd")) {
            __block IMP original = NULL;
            id block = ^(id owner, double time, double duration) {
                ((void (*)(id, SEL, double, double))original)(owner, periodic, time, duration);
                @try { DKAdChapterObserve(owner, time, duration); }
                @catch (__unused NSException *e) {
                    DKAdChapterCancel(objc_getAssociatedObject(owner, &kDKAdChapterStateKey));
                }
            };
            DKAdChapterInstallHook(@"AWEPlayInteractionViewController", @"videoPlayPeriodObserver:duration:",
                                   'v', "dd", block, &original);
        }
        for (NSString *name in @[@"pause:", @"viewWillDisappear:", @"setIsDisplaying:"]) {
            SEL selector = NSSelectorFromString(name);
            if (!DKAdChapterClassSignature(interactionCls, selector, 'v', "B")) continue;
            __block IMP original = NULL;
            id block = ^(id owner, BOOL value) {
                if ([name isEqualToString:@"setIsDisplaying:"] ? !value
                    : ([name isEqualToString:@"viewWillDisappear:"] || value)) {
                    DKAdChapterCancel(objc_getAssociatedObject(owner, &kDKAdChapterStateKey));
                }
                ((void (*)(id, SEL, BOOL))original)(owner, selector, value);
            };
            DKAdChapterInstallHook(@"AWEPlayInteractionViewController", name, 'v', "B", block, &original);
        }
        SEL setModel = NSSelectorFromString(@"setModel:");
        if (DKAdChapterClassSignature(interactionCls, setModel, 'v', "@")) {
            __block IMP original = NULL;
            id block = ^(id owner, id model) {
                DKAdChapterSession *state = objc_getAssociatedObject(owner, &kDKAdChapterStateKey);
                if (state && state.model != model) {
                    DKAdChapterCancel(state);
                    objc_setAssociatedObject(owner, &kDKAdChapterStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
                ((void (*)(id, SEL, id))original)(owner, setModel, model);
            };
            DKAdChapterInstallHook(@"AWEPlayInteractionViewController", @"setModel:", 'v', "@", block, &original);
        }
    }

    Class playerCls = NSClassFromString(@"AWEPlayVideoViewController");
    if (playerCls) {
        SEL seek = NSSelectorFromString(@"setPlayerSeekTime:completion:");
        if (DKAdChapterClassSignature(playerCls, seek, 'v', "d?")) {
            __block IMP original = NULL;
            id block = ^(id player, double time, id completion) {
                DKAdChapterSession *state = objc_getAssociatedObject(player, &kDKAdChapterStateKey);
                if (state.pending && gDKAdChapterIssuingSeek != (__bridge const void *)state) {
                    DKAdChapterCancel(state);
                }
                ((void (*)(id, SEL, double, id))original)(player, seek, time, completion);
            };
            DKAdChapterInstallHook(@"AWEPlayVideoViewController", @"setPlayerSeekTime:completion:",
                                   'v', "d?", block, &original);
        }
    }

    for (NSArray *binding in @[@[@"AWEPlayInteractionContext", @"setIsSlideingProgressbar:"],
                               @[@"AWEPlayVideoViewController", @"setPauseBySingleClick:"]]) {
        Class target = NSClassFromString(binding[0]);
        SEL selector = NSSelectorFromString(binding[1]);
        if (!target || !DKAdChapterClassSignature(target, selector, 'v', "B")) continue;
        __block IMP original = NULL;
        id block = ^(id object, BOOL value) {
            if (value) DKAdChapterCancel(objc_getAssociatedObject(object, &kDKAdChapterStateKey));
            ((void (*)(id, SEL, BOOL))original)(object, selector, value);
        };
        DKAdChapterInstallHook(binding[0], binding[1], 'v', "B", block, &original);
    }
    gDKAdChapterInstalling = NO;
}

static void DKAdChapterDeferredInstall(NSUInteger remaining) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKAdChapterDeferredInstall(remaining); });
        return;
    }
    BOOL hasInteraction = NSClassFromString(@"AWEPlayInteractionViewController") != nil;
    BOOL hasPlayer = NSClassFromString(@"AWEPlayVideoViewController") != nil;
    if (hasInteraction || hasPlayer) DKAdChapterInstallKnown();
    if ((hasInteraction && hasPlayer) || remaining == 0) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{ DKAdChapterDeferredInstall(remaining - 1); });
}

%ctor {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            DKAdChapterDeferredInstall(6);
            [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationWillResignActiveNotification
                                                            object:nil
                                                             queue:nil
                                                        usingBlock:^(__unused NSNotification *note) {
                dispatch_async(dispatch_get_main_queue(), ^{ gDKAdChapterEpoch++; });
            }];
        });
    });
    DKSettingsRegister(DKKeySkipAdChapters, ^AWESettingItemModel *{
        return DKSettingsOnChange(DKMakeSwitch(DKKeySkipAdChapters, @"自动跳过广告章节",
            @"检测视频章节中的广告章节标记，播放到广告章节时自动跳到章节结尾并提示「已跳过 N 个广告章节」；"
            @"仅对带章节数据的视频生效，无章节数据时保持原生播放。"), ^{
                gDKAdChapterEpoch++;
                DKAdChapterInstallKnown();
            });
    });
}
