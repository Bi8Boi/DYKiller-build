//
//  DKFollowConfirm.xm
//  DYKiller
//
//  关注二次确认：原生视频页头像下方「关注(+)」入口先弹与点赞/收藏一致的确认框，
//  确认后再走真实原生关注链路；取消不改变关注状态。
//

#import "DKInteractionConfirm.h"
#import "DKInstagramRuntimeBridge.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DouyinHeaders.h"
#import <objc/runtime.h>

static char kDKFollowGuardKey;
static char kDKFollowBypassKey;

static UIViewController *DKFollowInteractionControllerForView(UIView *view);
static BOOL DKFollowControllerState(UIViewController *vc, BOOL *found);
static BOOL DKFollowTextIndicatesFollowed(UIView *view, NSInteger depth);

@interface DKFollowConfirmHelper : NSObject
+ (instancetype)shared;
- (void)handleGuardTap:(UIButton *)sender;
@end

@implementation DKFollowConfirmHelper

+ (instancetype)shared {
    static DKFollowConfirmHelper *helper;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ helper = [[self alloc] init]; });
    return helper;
}

- (void)handleGuardTap:(UIButton *)sender {
    UIView *prompt = sender.superview;
    if (!prompt) return;
    UIViewController *vc = DKFollowInteractionControllerForView(prompt);
    BOOL found = NO;
    BOOL followed = DKFollowControllerState(vc, &found);
    if (!found) followed = DKFollowTextIndicatesFollowed(prompt, 0);
    NSString *title = followed ? @"确认取消关注？" : @"确认关注该作者？";
    __weak UIView *weakPrompt = prompt;
    __weak UIViewController *weakVC = vc;
    BOOL shown = DKInteractionConfirmPresent(title, ^{
        UIView *p = weakPrompt;
        UIViewController *c = weakVC;
        if (p) objc_setAssociatedObject(p, &kDKFollowBypassKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (c) DKInsTriggerFollowToggle(c, followed);
        if (p) objc_setAssociatedObject(p, &kDKFollowBypassKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    });
    (void)shown;
}

@end

static UIViewController *DKFollowInteractionControllerForView(UIView *view) {
    UIViewController *fallback = nil;
    UIResponder *responder = view.nextResponder;
    while (responder) {
        if ([responder isKindOfClass:UIViewController.class]) {
            UIViewController *vc = (UIViewController *)responder;
            if (!fallback) fallback = vc;
            if ([NSStringFromClass(vc.class) containsString:@"Interaction"]) return vc;
        }
        responder = responder.nextResponder;
    }
    return fallback;
}

static BOOL DKFollowControllerState(UIViewController *vc, BOOL *found) {
    if (found) *found = NO;
    if (!vc) return NO;
    for (NSString *modelKey in @[ @"model", @"awemeModel", @"currentModel" ]) {
        id model = nil;
        @try { model = [vc valueForKey:modelKey]; } @catch (__unused NSException *e) { model = nil; }
        if (!model) continue;
        for (NSString *stateKey in @[ @"followStatus", @"authorFollowStatus", @"isFollowed", @"followed" ]) {
            id value = nil;
            @try { value = [model valueForKey:stateKey]; } @catch (__unused NSException *e) { value = nil; }
            if (!value) continue;
            if (found) *found = YES;
            if ([value respondsToSelector:@selector(integerValue)]) return [value integerValue] != 0;
            if ([value respondsToSelector:@selector(boolValue)]) return [value boolValue];
        }
    }
    return NO;
}

static BOOL DKFollowTextIndicatesFollowed(UIView *view, NSInteger depth) {
    if (!view || depth > 4) return NO;
    if ([view isKindOfClass:UILabel.class]) {
        NSString *text = ((UILabel *)view).text ?: @"";
        if ([text containsString:@"已关注"] || [text containsString:@"互相关注"]) return YES;
    }
    if ([view isKindOfClass:UIButton.class]) {
        NSString *text = [((UIButton *)view) titleForState:UIControlStateNormal] ?: @"";
        if ([text containsString:@"已关注"] || [text containsString:@"互相关注"]) return YES;
    }
    NSString *label = view.accessibilityLabel ?: @"";
    if ([label containsString:@"已关注"] || [label containsString:@"互相关注"]) return YES;
    for (UIView *sub in view.subviews) {
        if (DKFollowTextIndicatesFollowed(sub, depth + 1)) return YES;
    }
    return NO;
}

static UIButton *DKFollowGuardForPrompt(UIView *prompt) {
    UIButton *guard = objc_getAssociatedObject(prompt, &kDKFollowGuardKey);
    if (!guard) {
        guard = [UIButton buttonWithType:UIButtonTypeCustom];
        guard.backgroundColor = UIColor.clearColor;
        guard.isAccessibilityElement = NO;
        guard.accessibilityLabel = nil;
        [guard addTarget:[DKFollowConfirmHelper shared]
                  action:@selector(handleGuardTap:)
        forControlEvents:UIControlEventTouchUpInside];
        objc_setAssociatedObject(prompt, &kDKFollowGuardKey, guard, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return guard;
}

static void DKFollowGuardInstallIfNeeded(UIView *prompt) {
    UIButton *guard = objc_getAssociatedObject(prompt, &kDKFollowGuardKey);
    if (!DKPrefBool(DKKeyConfirmFollow)) {
        guard.hidden = YES;
        guard.userInteractionEnabled = NO;
        return;
    }
    guard = DKFollowGuardForPrompt(prompt);
    if (guard.superview != prompt) {
        [prompt addSubview:guard];
        [prompt bringSubviewToFront:guard];
    }
    guard.frame = prompt.bounds;
    guard.hidden = NO;
    guard.userInteractionEnabled = YES;
}

%group DKFollowConfirmHooks
%hook AWEPlayInteractionFollowPromptView

- (void)layoutSubviews {
    %orig;
    DKFollowGuardInstallIfNeeded(self);
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (!DKPrefBool(DKKeyConfirmFollow)) {
        UIButton *guard = objc_getAssociatedObject(self, &kDKFollowGuardKey);
        guard.hidden = YES;
        guard.userInteractionEnabled = NO;
        return %orig;
    }
    if (self.hidden || self.alpha <= 0.05 || !self.userInteractionEnabled
        || objc_getAssociatedObject(self, &kDKFollowBypassKey)) {
        return %orig;
    }
    if (!CGRectContainsPoint(self.bounds, point)) return %orig;
    UIButton *guard = DKFollowGuardForPrompt(self);
    if (guard.superview != self) {
        [self addSubview:guard];
        [self bringSubviewToFront:guard];
    }
    guard.frame = self.bounds;
    guard.hidden = NO;
    guard.userInteractionEnabled = YES;
    return guard;
}

%end
%end

%ctor {
    if (NSClassFromString(@"AWEPlayInteractionFollowPromptView")) {
        %init(DKFollowConfirmHooks);
    }
}
