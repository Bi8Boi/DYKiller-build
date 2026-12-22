// DKShareAntiGroup.xm — 分享防误建群（参考 DY778 DY778QuietUI.m，MIT）。
// 多选个人私信时隐藏「建群并发送」，保留「分别发送」并由其铺满整行。
// 兼容 AWEIMShareInputViewController 的建群按钮接口与 Swift ShareAdditionTextView 的按钮组。

#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <objc/message.h>
#import <string.h>

static BOOL gDKAntiGroupEnabled;
static NSMutableSet<NSString *> *gDKAntiGroupHooks;
static NSHashTable *gDKAntiGroupOwners;
static NSHashTable *gDKAntiGroupAdditionViews;
static char kDKAntiGroupHiddenButtonsKey;
static char kDKAntiGroupUpdatingKey;
static char kDKAntiGroupBottomDeliveredKey;
static BOOL gDKAntiGroupInstalling;

static BOOL DKAGSignature(Class cls, SEL sel, const char *result, NSArray<NSString *> *arguments) {
    Method m = class_getInstanceMethod(cls, sel);
    if (!m || method_getNumberOfArguments(m) != arguments.count + 2) return NO;
    NSMethodSignature *sig = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(m)];
    const char *r = sig.methodReturnType;
    if (!strcmp(result, "B") ? !strchr("BcC", r[0]) : strcmp(r, result) != 0) return NO;
    for (NSUInteger i = 0; i < arguments.count; i++) {
        const char *actual = [sig getArgumentTypeAtIndex:i + 2];
        const char *expected = arguments[i].UTF8String;
        if (!strcmp(expected, "B") ? !strchr("BcC", actual[0]) : strcmp(expected, actual) != 0) return NO;
    }
    return YES;
}

static BOOL DKAGInstall(NSString *className, NSString *name, const char *result,
                        NSArray<NSString *> *args, id block, IMP *original) {
    if (!className.length || !block) return NO;
    Class cls = NSClassFromString(className);
    SEL sel = NSSelectorFromString(name);
    if (!cls || !sel) return NO;
    if (!gDKAntiGroupHooks) gDKAntiGroupHooks = [NSMutableSet set];
    NSString *key = [className stringByAppendingFormat:@".%@", name];
    if ([gDKAntiGroupHooks containsObject:key]) return YES;
    if (!DKAGSignature(cls, sel, result, args)) return NO;
    Method method = class_getInstanceMethod(cls, sel);
    IMP replacement = imp_implementationWithBlock(block);
    IMP old = method_getImplementation(method);
    if (class_addMethod(cls, sel, replacement, method_getTypeEncoding(method))) {
        if (original) *original = old;
    } else {
        old = method_setImplementation(method, replacement);
        if (original) *original = old;
    }
    [gDKAntiGroupHooks addObject:key];
    return YES;
}

static id DKAGRead(id object, NSString *key) {
    if (!object || !key.length) return nil;
    @try {
        if ([object respondsToSelector:@selector(valueForKey:)]) return [object valueForKey:key];
    } @catch (__unused NSException *e) {}
    return nil;
}

static void DKAGWrite(id object, NSString *key, id value) {
    if (!object || !key.length) return;
    @try {
        if ([object respondsToSelector:@selector(setValue:forKey:)]) [object setValue:value forKey:key];
    } @catch (__unused NSException *e) {}
}

static Class DKAGAdditionClass(void) {
    return NSClassFromString(@"_TtC14AWEIMShareImpl21ShareAdditionTextView")
        ?: NSClassFromString(@"AWEIMShareImpl.ShareAdditionTextView");
}

static void DKAGSharePrepare(id owner) {
    if (!NSThread.isMainThread || !gDKAntiGroupEnabled) return;
    if (!gDKAntiGroupOwners) gDKAntiGroupOwners = [NSHashTable weakObjectsHashTable];
    [gDKAntiGroupOwners addObject:owner];
    if ([DKAGRead(owner, @"isGroupShare") boolValue]) DKAGWrite(owner, @"groupShare", @NO);
    if ([DKAGRead(owner, @"isSelectedCreateGroupButton") boolValue])
        DKAGWrite(owner, @"isSelectedCreateGroupButton", @NO);
    id button = DKAGRead(owner, @"createGroupButton");
    if ([button isKindOfClass:UIButton.class] && [(UIButton *)button isSelected])
        [(UIButton *)button setSelected:NO];
}

static NSInteger DKAGButtonKind(UIButton *button) {
    if (![button isKindOfClass:UIButton.class]) return 0;
    NSMutableArray *pending = [NSMutableArray arrayWithObject:button];
    NSUInteger count = 0;
    while (pending.count && count++ < 24) {
        UIView *view = pending.lastObject;
        [pending removeLastObject];
        NSString *text = view == button ? button.currentTitle
            : [view isKindOfClass:UILabel.class] ? [(UILabel *)view text] : nil;
        if ([text isKindOfClass:NSString.class] && text.length <= 80) {
            text = [[text componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
                    componentsJoinedByString:@""].lowercaseString;
            if ([@[@"建群并发送", @"建群並發送", @"creategroupandsend"] containsObject:text]) return 1;
            if ([@[@"分别发送", @"分別發送", @"sendseparately"] containsObject:text]) return 2;
        }
        for (UIView *child in view.subviews) if (pending.count < 24) [pending addObject:child];
    }
    return 0;
}

static void DKAGAdditionRestore(UIView *owner) {
    for (UIButton *button in objc_getAssociatedObject(owner, &kDKAntiGroupHiddenButtonsKey))
        button.hidden = NO;
    objc_setAssociatedObject(owner, &kDKAntiGroupHiddenButtonsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void DKAGAdditionApply(id object) {
    UIView *owner = object;
    if (!NSThread.isMainThread || ![owner isKindOfClass:UIView.class]) return;
    Class additionClass = DKAGAdditionClass();
    if (!additionClass || ![owner isKindOfClass:additionClass]) return;
    if (!gDKAntiGroupAdditionViews) gDKAntiGroupAdditionViews = [NSHashTable weakObjectsHashTable];
    [gDKAntiGroupAdditionViews addObject:owner];
    if (!gDKAntiGroupEnabled || !owner.window) { DKAGAdditionRestore(owner); return; }

    NSArray *previous = objc_getAssociatedObject(owner, &kDKAntiGroupHiddenButtonsKey);
    NSMutableArray *pending = [NSMutableArray arrayWithObject:owner];
    NSMutableArray *hidden = [NSMutableArray new];
    NSUInteger count = 0;
    while (pending.count && count++ < 128) {
        UIView *view = pending.lastObject;
        [pending removeLastObject];
        if ([view isKindOfClass:UIStackView.class]) {
            NSArray *buttons = [(UIStackView *)view arrangedSubviews];
            if (buttons.count == 2 && [buttons[0] isKindOfClass:UIButton.class]
                && [buttons[1] isKindOfClass:UIButton.class]) {
                UIButton *create = nil, *send = nil;
                for (UIButton *button in buttons) {
                    NSInteger kind = DKAGButtonKind(button);
                    if (kind == 1) create = button;
                    if (kind == 2) send = button;
                }
                if (create && send && !send.hidden && (!create.hidden || [previous containsObject:create])) {
                    [hidden addObject:create];
                    if (!create.hidden) create.hidden = YES;
                }
            }
        }
        for (UIView *child in view.subviews) if (pending.count < 128) [pending addObject:child];
    }
    for (UIButton *old in previous) if (![hidden containsObject:old] && old.hidden) old.hidden = NO;
    if (![previous isEqual:hidden] && (previous || hidden.count))
        objc_setAssociatedObject(owner, &kDKAntiGroupHiddenButtonsKey, hidden.count ? hidden : nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL DKAGAdditionBegin(id owner, BOOL nativeReconfiguring) {
    if (!NSThread.isMainThread || [objc_getAssociatedObject(owner, &kDKAntiGroupUpdatingKey) boolValue]) return NO;
    objc_setAssociatedObject(owner, &kDKAntiGroupUpdatingKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (nativeReconfiguring) DKAGAdditionRestore(owner);
    return YES;
}

static void DKAGAdditionEnd(id owner, BOOL entered) {
    if (!entered) return;
    @try { DKAGAdditionApply(owner); }
    @finally { objc_setAssociatedObject(owner, &kDKAntiGroupUpdatingKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC); }
}

static void DKAGDiscoverAdditionViews(void) {
    Class cls = DKAGAdditionClass();
    UIWindow *window = UIApplication.sharedApplication.windows.firstObject;
    for (UIWindow *candidate in UIApplication.sharedApplication.windows) {
        if (candidate.isKeyWindow) { window = candidate; break; }
    }
    if (!cls || !window) return;
    NSMutableArray *pending = [NSMutableArray arrayWithObject:window];
    NSUInteger count = 0;
    while (pending.count && count++ < 2400) {
        UIView *view = pending.lastObject;
        [pending removeLastObject];
        if ([view isKindOfClass:cls]) { DKAGAdditionApply(view); continue; }
        for (UIView *child in view.subviews) if (pending.count < 2400) [pending addObject:child];
    }
}

static void DKAGInstallKnown(void) {
    if (!gDKAntiGroupEnabled || gDKAntiGroupInstalling) return;
    gDKAntiGroupInstalling = YES;
    @try {
        Class addition = DKAGAdditionClass();
        NSString *additionName = addition ? NSStringFromClass(addition) : nil;
        if (additionName.length) {
            for (NSString *name in @[@"updateButtons:", @"updateWithConfig:"]) {
                __block IMP original = NULL;
                DKAGInstall(additionName, name, "v", @[@"@"], ^(id owner, id value) {
                    BOOL entered = DKAGAdditionBegin(owner, YES);
                    @try {
                        if (original) ((void (*)(id, SEL, id))original)(owner, NSSelectorFromString(name), value);
                    } @finally { DKAGAdditionEnd(owner, entered); }
                }, &original);
            }
            for (NSString *name in @[@"updateButtonLayout", @"didMoveToSuperview", @"didMoveToWindow"]) {
                __block IMP original = NULL;
                DKAGInstall(additionName, name, "v", @[], ^(id owner) {
                    BOOL entered = DKAGAdditionBegin(owner, NO);
                    @try {
                        if (original) ((void (*)(id, SEL))original)(owner, NSSelectorFromString(name));
                    } @finally { DKAGAdditionEnd(owner, entered); }
                }, &original);
            }
        }
        static IMP originalShow = NULL;
        DKAGInstall(@"AWEIMShareInputViewController", @"shouldShowCreatGroupButton", "B", @[],
                    ^BOOL(id owner) {
            BOOL allowed = originalShow
                ? ((BOOL (*)(id, SEL))originalShow)(owner, NSSelectorFromString(@"shouldShowCreatGroupButton"))
                : NO;
            if (NSThread.isMainThread) {
                if (!gDKAntiGroupOwners) gDKAntiGroupOwners = [NSHashTable weakObjectsHashTable];
                [gDKAntiGroupOwners addObject:owner];
            }
            return gDKAntiGroupEnabled ? NO : allowed;
        }, &originalShow);

        static IMP originalBottom = NULL;
        DKAGInstall(@"AWEIMShareInputViewController", @"showBottomCreatGroupButton:", "v", @[@"B"],
                    ^(id owner, BOOL show) {
            DKAGSharePrepare(owner);
            if (gDKAntiGroupEnabled && NSThread.isMainThread
                && objc_getAssociatedObject(owner, &kDKAntiGroupBottomDeliveredKey))
                objc_setAssociatedObject(owner, &kDKAntiGroupBottomDeliveredKey, @YES,
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (originalBottom)
                ((void (*)(id, SEL, BOOL))originalBottom)(owner,
                    NSSelectorFromString(@"showBottomCreatGroupButton:"), gDKAntiGroupEnabled ? NO : show);
        }, &originalBottom);

        static IMP originalUpdate = NULL;
        DKAGInstall(@"AWEIMShareInputViewController", @"updateUIWithSelectedShareList:", "v", @[@"@"],
                    ^(id owner, id recipients) {
            DKAGSharePrepare(owner);
            BOOL track = gDKAntiGroupEnabled && NSThread.isMainThread
                && !objc_getAssociatedObject(owner, &kDKAntiGroupBottomDeliveredKey);
            if (track) objc_setAssociatedObject(owner, &kDKAntiGroupBottomDeliveredKey, @NO,
                                                OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            BOOL delivered = NO;
            @try {
                if (originalUpdate)
                    ((void (*)(id, SEL, id))originalUpdate)(owner,
                        NSSelectorFromString(@"updateUIWithSelectedShareList:"), recipients);
            } @finally {
                if (track) {
                    delivered = [objc_getAssociatedObject(owner, &kDKAntiGroupBottomDeliveredKey) boolValue];
                    objc_setAssociatedObject(owner, &kDKAntiGroupBottomDeliveredKey, nil,
                                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
            }
            if (track) {
                id legacy = DKAGRead(owner, @"createGroupButton");
                if ([legacy isKindOfClass:UIButton.class] && !((UIButton *)legacy).hidden)
                    [(UIButton *)legacy setHidden:YES];
                SEL bottom = NSSelectorFromString(@"showBottomCreatGroupButton:");
                if (!delivered && DKAGSignature(object_getClass(owner), bottom, "v", @[@"B"]))
                    ((void (*)(id, SEL, BOOL))objc_msgSend)(owner, bottom, NO);
            }
        }, &originalUpdate);
    } @finally { gDKAntiGroupInstalling = NO; }
}

void DKShareAntiGroupRefresh(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKShareAntiGroupRefresh(); });
        return;
    }
    gDKAntiGroupEnabled = DKPrefBool(DKKeyShareHideCreateGroup);
    DKAGInstallKnown();
    if (gDKAntiGroupAdditionViews) {
        for (UIView *view in gDKAntiGroupAdditionViews.allObjects) DKAGAdditionApply(view);
    }
    if (gDKAntiGroupEnabled) DKAGDiscoverAdditionViews();
    if (!gDKAntiGroupOwners) gDKAntiGroupOwners = [NSHashTable weakObjectsHashTable];
    for (id owner in gDKAntiGroupOwners.allObjects) {
        if (![(UIViewController *)owner isViewLoaded] || ![(UIViewController *)owner view].window) continue;
        SEL update = NSSelectorFromString(@"updateUIWithSelectedShareList:");
        if (DKAGSignature(object_getClass(owner), update, "v", @[@"@"])) {
            id list = DKAGRead(owner, @"currentShareList");
            ((void (*)(id, SEL, id))objc_msgSend)(owner, update, list);
        }
    }
}

%ctor {
    DKSettingsRegister(DKKeyShareHideCreateGroup, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyShareHideCreateGroup, @"分享防误建群",
            @"多选个人私信分享时移除「建群并发送」，保留原生「分别发送」并铺满整行。修改后重新打开分享栏生效。");
        DKSettingsOnChange(item, ^{ DKShareAntiGroupRefresh(); });
        return item;
    });
    // 启动期不做任何 Hook 安装或类扫描；仅在用户已开启该功能时延迟初始化。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (DKPrefBool(DKKeyShareHideCreateGroup)) DKShareAntiGroupRefresh();
    });
    [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                 usingBlock:^(__unused NSNotification *note) {
        if (DKPrefBool(DKKeyShareHideCreateGroup)) DKShareAntiGroupRefresh();
    }];
    [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                 usingBlock:^(__unused NSNotification *note) {
        BOOL enabled = DKPrefBool(DKKeyShareHideCreateGroup);
        if (enabled != gDKAntiGroupEnabled) DKShareAntiGroupRefresh();
    }];
}
