//
//  DKInteractionConfirm.xm
//  DYKiller
//
//  点赞 / 收藏二次确认：点击右侧互动栏的点赞或收藏按钮时先弹确认框，
//  确认后才发送原生 UIControl 事件；取消不改变任何状态。
//

#import "DKInteractionConfirm.h"
#import "DKInteractionIconRules.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DouyinHeaders.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>

static NSInteger gDKConfirmBypassDepth = 0;

BOOL DKInteractionConfirmBypassActive(void) {
    return gDKConfirmBypassDepth > 0;
}

static id DKConfirmSafeValue(id object, NSString *key) {
    if (!object || !key.length) return nil;
    @try { return [object valueForKey:key]; } @catch (__unused NSException *exception) { return nil; }
}

static UIWindow *DKConfirmTopWindow(UIWindow *preferred) {
    if (preferred && preferred.windowScene) return preferred;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:UIWindowScene.class]) continue;
        UIWindowScene *windowScene = (UIWindowScene *)scene;
        if (windowScene.activationState != UISceneActivationStateForegroundActive) continue;
        UIWindow *fallback = nil;
        for (UIWindow *window in windowScene.windows) {
            if (window.hidden || window.alpha <= 0.01) continue;
            if (window.isKeyWindow) return window;
            if (!fallback) fallback = window;
        }
        if (fallback) return fallback;
    }
    return preferred;
}

static id DKConfirmModelForObject(id object) {
    if (!object) return nil;
    for (NSString *key in @[ @"model", @"awemeModel", @"currentModel" ]) {
        id value = DKConfirmSafeValue(object, key);
        if (value && value != NSNull.null) return value;
    }
    return nil;
}

static id DKConfirmModelForView(UIView *view) {
    UIResponder *responder = view;
    while (responder) {
        if ([responder isKindOfClass:UIViewController.class]) {
            id model = DKConfirmModelForObject(responder);
            if (model) return model;
        }
        responder = responder.nextResponder;
    }
    return nil;
}

// 返回 1 已点赞/已收藏，0 未点赞/未收藏，-1 未知。
static NSInteger DKConfirmModelState(id model, BOOL like) {
    if (!model) return -1;
    NSArray<NSString *> *keys = like
        ? @[ @"userDigged", @"isDigged", @"digged" ]
        : @[ @"userFavorited", @"isCollected", @"collected", @"isFavorite", @"favorited" ];
    for (NSString *key in keys) {
        if (![model respondsToSelector:NSSelectorFromString(key)]) continue;
        id value = DKConfirmSafeValue(model, key);
        if ([value respondsToSelector:@selector(integerValue)]) return [value integerValue] != 0 ? 1 : 0;
    }
    return -1;
}

static BOOL DKConfirmButtonIsActive(AWEFeedVideoButton *button, BOOL like) {
    NSInteger state = DKConfirmModelState(DKConfirmModelForView(button), like);
    if (state >= 0) return state == 1;
    DKInteractionIconSlot slot = DKInteractionIconSlotForName(button.imageNameString);
    return like ? slot == DKInteractionIconLikeAfter : slot == DKInteractionIconFavoriteAfter;
}

@interface DKConfirmDialogView : UIView
@property (nonatomic, strong) UIView *card;
@property (nonatomic, copy) dispatch_block_t confirmBlock;
@property (nonatomic, copy) dispatch_block_t cancelBlock;
@property (nonatomic) BOOL finished;
- (void)buildWithTitle:(NSString *)title;
+ (instancetype)presentInWindow:(UIWindow *)window title:(NSString *)title
                         onConfirm:(dispatch_block_t)confirm onCancel:(dispatch_block_t)cancel;
@end

static __weak DKConfirmDialogView *gDKConfirmDialog = nil;

@implementation DKConfirmDialogView

+ (instancetype)presentInWindow:(UIWindow *)window title:(NSString *)title
                      onConfirm:(dispatch_block_t)confirm onCancel:(dispatch_block_t)cancel {
    if (!window || gDKConfirmDialog) return nil;
    DKConfirmDialogView *view = [[self alloc] initWithFrame:window.bounds];
    view.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    view.confirmBlock = confirm;
    view.cancelBlock = cancel;
    [window addSubview:view];
    [window bringSubviewToFront:view];
    gDKConfirmDialog = view;
    [view buildWithTitle:title];
    view.alpha = 0.0;
    view.card.transform = CGAffineTransformMakeScale(0.92, 0.92);
    [UIView animateWithDuration:0.24 delay:0.0 usingSpringWithDamping:0.86 initialSpringVelocity:0.0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{
        view.alpha = 1.0;
        view.card.transform = CGAffineTransformIdentity;
    } completion:nil];
    return view;
}

- (void)buildWithTitle:(NSString *)title {
    self.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.45];
    UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleBackgroundTap:)];
    [self addGestureRecognizer:tap];

    CGFloat width = MIN(366.0, MAX(280.0, CGRectGetWidth(self.bounds) - 72.0));
    CGFloat height = 252.0;
    self.card = [[UIView alloc] initWithFrame:CGRectMake(round((CGRectGetWidth(self.bounds) - width) / 2.0),
                                                        round((CGRectGetHeight(self.bounds) - height) / 2.0),
                                                        width, height)];
    self.card.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin
        | UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;
    self.card.backgroundColor = UIColor.whiteColor;
    self.card.layer.cornerRadius = 30.0;
    self.card.layer.cornerCurve = kCACornerCurveContinuous;
    self.card.clipsToBounds = YES;
    [self addSubview:self.card];

    UIView *iconWell = [[UIView alloc] initWithFrame:CGRectMake(round((width - 48.0) / 2.0), 22.0, 48.0, 48.0)];
    iconWell.backgroundColor = [UIColor colorWithWhite:0.95 alpha:1.0];
    iconWell.layer.cornerRadius = 24.0;
    [self.card addSubview:iconWell];
    UIImageView *glyph = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"checkmark.shield.fill"
        withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:21.0 weight:UIImageSymbolWeightSemibold]]];
    glyph.tintColor = [UIColor colorWithWhite:0.10 alpha:1.0];
    glyph.contentMode = UIViewContentModeCenter;
    glyph.frame = iconWell.bounds;
    [iconWell addSubview:glyph];

    UILabel *label = [UILabel new];
    label.text = title ?: @"确认操作?";
    label.font = [UIFont systemFontOfSize:20.0 weight:UIFontWeightBold];
    label.textColor = [UIColor colorWithWhite:0.06 alpha:1.0];
    label.textAlignment = NSTextAlignmentCenter;
    label.frame = CGRectMake(16.0, 82.0, width - 32.0, 28.0);
    [self.card addSubview:label];

    UIButton *confirm = [UIButton buttonWithType:UIButtonTypeCustom];
    confirm.frame = CGRectMake(20.0, 128.0, width - 40.0, 48.0);
    confirm.backgroundColor = [UIColor colorWithWhite:0.07 alpha:1.0];
    confirm.layer.cornerRadius = 14.0;
    confirm.layer.cornerCurve = kCACornerCurveContinuous;
    confirm.titleLabel.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightSemibold];
    [confirm setTitle:@"确认" forState:UIControlStateNormal];
    [confirm setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    [confirm addTarget:self action:@selector(handleConfirm) forControlEvents:UIControlEventTouchUpInside];
    [self.card addSubview:confirm];

    UIButton *cancel = [UIButton buttonWithType:UIButtonTypeCustom];
    cancel.frame = CGRectMake(20.0, 184.0, width - 40.0, 48.0);
    cancel.backgroundColor = [UIColor colorWithWhite:0.95 alpha:1.0];
    cancel.layer.cornerRadius = 14.0;
    cancel.layer.cornerCurve = kCACornerCurveContinuous;
    cancel.titleLabel.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightMedium];
    [cancel setTitle:@"取消" forState:UIControlStateNormal];
    [cancel setTitleColor:[UIColor colorWithWhite:0.55 alpha:1.0] forState:UIControlStateNormal];
    [cancel addTarget:self action:@selector(handleCancel) forControlEvents:UIControlEventTouchUpInside];
    [self.card addSubview:cancel];
}

- (void)handleBackgroundTap:(UITapGestureRecognizer *)recognizer {
    if (recognizer.state != UIGestureRecognizerStateEnded) return;
    CGPoint point = [recognizer locationInView:self.card];
    if (!CGRectContainsPoint(self.card.bounds, point)) [self handleCancel];
}

- (void)handleConfirm {
    if (self.finished) return;
    self.finished = YES;
    dispatch_block_t block = self.confirmBlock;
    self.confirmBlock = nil;
    self.cancelBlock = nil;
    [self dismissWithCompletion:^{ if (block) block(); }];
}

- (void)handleCancel {
    if (self.finished) return;
    self.finished = YES;
    self.confirmBlock = nil;
    self.cancelBlock = nil;
    [self dismissWithCompletion:nil];
}

- (void)dismissWithCompletion:(dispatch_block_t)completion {
    [UIView animateWithDuration:0.18 delay:0.0 options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseIn
                     animations:^{
        self.alpha = 0.0;
        self.card.transform = CGAffineTransformMakeScale(0.96, 0.96);
    } completion:^(__unused BOOL finished) {
        if (gDKConfirmDialog == self) gDKConfirmDialog = nil;
        [self removeFromSuperview];
        if (completion) completion();
    }];
}

@end

BOOL DKInteractionConfirmPresent(NSString *title, void (^onConfirm)(void)) {
    if (gDKConfirmDialog) return YES;
    UIWindow *window = DKConfirmTopWindow(nil);
    if (!window) return NO;
    DKConfirmDialogView *dialog = [DKConfirmDialogView presentInWindow:window
        title:title ?: @"确认操作?"
        onConfirm:onConfirm
        onCancel:nil];
    return dialog != nil;
}

static CFTimeInterval gDKConfirmDoubleTapBypassUntil = 0;

static BOOL DKConfirmDoubleTapNeedsPrompt(UIViewController *controller) {
    if (!DKPrefBool(DKKeyConfirmLike)) return NO;
    if (DKPrefBool(DKKeyDoubleTapOpenComment)) return NO;
    if (DKInteractionConfirmBypassActive() || CACurrentMediaTime() < gDKConfirmDoubleTapBypassUntil) return NO;
    if (DKConfirmModelState(DKConfirmModelForObject(controller), YES) == 1) return NO;
    return YES;
}

static NSString *DKConfirmTitleForButton(AWEFeedVideoButton *button, BOOL like) {
    BOOL active = DKConfirmButtonIsActive(button, like);
    if (like) return active ? @"确认取消点赞?" : @"确认点赞?";
    return active ? @"确认取消收藏?" : @"确认收藏?";
}

// 返回 YES 表示本次点击已被确认框接管（含已有确认框时吞掉重复点击）。
static BOOL DKConfirmInterceptButton(AWEFeedVideoButton *button, dispatch_block_t replay) {
    if (!button || gDKConfirmBypassDepth > 0) return NO;
    DKInteractionIconSlot slot = DKInteractionIconSlotForName(button.imageNameString);
    BOOL isLike = slot == DKInteractionIconLikeBefore || slot == DKInteractionIconLikeAfter;
    BOOL isFavorite = slot == DKInteractionIconFavoriteBefore || slot == DKInteractionIconFavoriteAfter;
    BOOL confirmLike = isLike && DKPrefBool(DKKeyConfirmLike);
    BOOL confirmFavorite = isFavorite && DKPrefBool(DKKeyConfirmFavorite);
    if (!confirmLike && !confirmFavorite) return NO;
    if (gDKConfirmDialog) return YES;
    UIWindow *window = DKConfirmTopWindow(button.window);
    if (!window) return NO;
    DKConfirmDialogView *dialog = [DKConfirmDialogView presentInWindow:window
        title:DKConfirmTitleForButton(button, isLike)
        onConfirm:^{
            gDKConfirmBypassDepth++;
            if (replay) replay();
            gDKConfirmBypassDepth--;
        } onCancel:nil];
    return dialog != nil;
}

%group DKConfirmButtonHooks
%hook AWEFeedVideoButton

- (void)sendActionsForControlEvents:(UIControlEvents)controlEvents {
    if (!(controlEvents & UIControlEventTouchUpInside)) {
        %orig;
        return;
    }
    AWEFeedVideoButton *button = self;
    UIControlEvents events = controlEvents;
    if (DKConfirmInterceptButton(button, ^{
        [button sendActionsForControlEvents:events];
    })) return;
    %orig;
}

- (void)_onTouchUpInside {
    AWEFeedVideoButton *button = self;
    if (DKConfirmInterceptButton(button, ^{
        ((void (*)(id, SEL))objc_msgSend)(button, @selector(_onTouchUpInside));
    })) return;
    %orig;
}

- (void)_onSafeTouchUpInside:(id)touch withEvent:(id)event {
    AWEFeedVideoButton *button = self;
    id strongTouch = touch;
    id strongEvent = event;
    if (DKConfirmInterceptButton(button, ^{
        ((void (*)(id, SEL, id, id))objc_msgSend)(button, @selector(_onSafeTouchUpInside:withEvent:), strongTouch, strongEvent);
    })) return;
    %orig;
}

%end
%end

%group DKConfirmDoubleTapPlayerHooks
%hook AWEPlayInteractionViewController
- (void)onPlayer:(id)player didDoubleClick:(id)event {
    if (!DKConfirmDoubleTapNeedsPrompt(self)) {
        %orig;
        return;
    }
    if (gDKConfirmDialog) return;
    UIWindow *window = DKConfirmTopWindow(self.viewIfLoaded.window);
    if (!window) {
        %orig;
        return;
    }
    AWEPlayInteractionViewController *controller = self;
    DKConfirmDialogView *dialog = [DKConfirmDialogView presentInWindow:window title:@"确认点赞?"
        onConfirm:^{
            gDKConfirmDoubleTapBypassUntil = CACurrentMediaTime() + 0.9;
            gDKConfirmBypassDepth++;
            [controller onPlayer:player didDoubleClick:event];
            gDKConfirmBypassDepth--;
        } onCancel:nil];
    if (!dialog) %orig;
}
%end
%end

%group DKConfirmDoubleTapInteractionHooks
%hook AWEPlayInteractionViewController
- (void)onVideoPlayerViewDoubleClicked:(id)event {
    if (!DKConfirmDoubleTapNeedsPrompt(self)) {
        %orig;
        return;
    }
    if (gDKConfirmDialog) return;
    UIWindow *window = DKConfirmTopWindow(self.viewIfLoaded.window);
    if (!window) {
        %orig;
        return;
    }
    AWEPlayInteractionViewController *controller = self;
    DKConfirmDialogView *dialog = [DKConfirmDialogView presentInWindow:window title:@"确认点赞?"
        onConfirm:^{
            gDKConfirmDoubleTapBypassUntil = CACurrentMediaTime() + 0.9;
            gDKConfirmBypassDepth++;
            [controller onVideoPlayerViewDoubleClicked:event];
            gDKConfirmBypassDepth--;
        } onCancel:nil];
    if (!dialog) %orig;
}
%end
%end

%ctor {
    DKSettingsRegister(DKKeyConfirmLike, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyConfirmLike, @"点赞二次确认",
            @"点击右侧点赞按钮时先弹出确认框，确认后才点赞或取消点赞；取消不改变状态。");
    });
    DKSettingsRegister(DKKeyConfirmFavorite, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyConfirmFavorite, @"收藏二次确认",
            @"点击右侧收藏按钮时先弹出确认框，确认后才收藏或取消收藏；取消不改变状态。");
    });
    DKSettingsRegister(DKKeyConfirmFollow, ^AWESettingItemModel *{
        return DKMakeSwitch(DKKeyConfirmFollow, @"关注二次确认",
            @"点击关注或取消关注时先弹出确认框，确认后才关注或取消关注；取消不改变状态。");
    });
    %init(DKConfirmButtonHooks);
    Class feed = NSClassFromString(@"AWEPlayInteractionViewController");
    if (feed && [feed instancesRespondToSelector:@selector(onPlayer:didDoubleClick:)]) {
        %init(DKConfirmDoubleTapPlayerHooks);
    }
    if (feed && [feed instancesRespondToSelector:@selector(onVideoPlayerViewDoubleClicked:)]) {
        %init(DKConfirmDoubleTapInteractionHooks);
    }
}
