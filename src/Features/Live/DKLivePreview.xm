//
//  DKLivePreview.xm
//  DYKiller / DYveil
//
//  功能：各页面直播预览卡片上的直播信息 —— 液态玻璃「已开播」与「N 人在线」胶囊。
//  参考 DY778（MIT）的 DY778LivePreview 与 dyyytest 的直播信息实现。
//

#import "DKLiveInfo.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DKPrompt.h"
#import <objc/message.h>
#import <objc/runtime.h>
#import <math.h>
#include <string.h>

static const void *kDKLivePreviewStateKey = &kDKLivePreviewStateKey;
static NSHashTable *gDKLivePreviewOwners;
static NSMutableSet *gDKLivePreviewHooks;
static BOOL gDKLivePreviewInstalling;
static NSString *const kDKLivePreviewPosPrefix = @"DYKillerLivePreviewPos.";
static NSString *const kDKLivePreviewPinnedPrefix = @"DYKillerLivePreviewPinned.";

#pragma mark - 数据源

static void DKLivePreviewAddSource(NSMutableArray *sources, id object) {
    if (!object) return;
    if ([sources indexOfObjectIdenticalTo:object] != NSNotFound) return;
    [sources addObject:object];
}

static UIView *DKLivePreviewAnchorView(UIView *view, NSUInteger depth) {
    if (!view || depth > 6) return nil;
    NSString *className = NSStringFromClass(view.class);
    if ([className containsString:@"PrestreamGuide"] || [className containsString:@"EnterRoom"] ||
        [className containsString:@"PrestreamEnter"]) return view;
    if ([view isKindOfClass:UILabel.class]) {
        NSString *text = ((UILabel *)view).text;
        if ([text containsString:@"点击进入直播间"] || [text containsString:@"进入直播间"]) return view;
    }
    for (UIView *subview in view.subviews) {
        UIView *found = DKLivePreviewAnchorView(subview, depth + 1);
        if (found) return found;
    }
    return nil;
}

static void DKLivePreviewCollectStatusLabels(UIView *view, NSMutableArray *sources, NSUInteger depth) {
    if (!view || depth > 5) return;
    NSString *className = NSStringFromClass(view.class);
    if ([className containsString:@"AWELiveFeedStatusLabel"] || [className containsString:@"AWELivePrestreamGuideView"]) {
        DKLivePreviewAddSource(sources, view);
        DKLivePreviewAddSource(sources, DKLiveInfoValue(view, @"viewModel"));
        DKLivePreviewAddSource(sources, DKLiveInfoValue(view, @"model"));
    }
    for (UIView *subview in view.subviews) DKLivePreviewCollectStatusLabels(subview, sources, depth + 1);
}

static NSArray *DKLivePreviewSources(UIViewController *owner, id sourceModel) {
    NSMutableArray *sources = [NSMutableArray array];
    DKLivePreviewAddSource(sources, owner);
    DKLivePreviewAddSource(sources, sourceModel);
    for (NSString *key in @[@"model", @"viewModel", @"pageContext", @"roomService", @"previewRoomService",
                            @"prestreamModel", @"roomModel", @"room", @"cellModel", @"awemeModel"]) {
        id value = DKLiveInfoValue(owner, key);
        DKLivePreviewAddSource(sources, value);
        if (value) {
            for (NSString *childKey in @[@"roomModel", @"room", @"previewRoomService", @"roomService", @"pageContext", @"model"]) {
                DKLivePreviewAddSource(sources, DKLiveInfoValue(value, childKey));
            }
        }
    }
    DKLivePreviewCollectStatusLabels(owner.viewIfLoaded, sources, 0);
    return sources;
}

static id DKLivePreviewRoom(NSArray *sources, NSString **outIdentifier) {
    for (id source in sources) {
        id room = DKLiveInfoRoomFrom(source, 0);
        if (!room) continue;
        NSString *identifier = DKLiveInfoRoomIdentifier(room);
        if (identifier.length) {
            if (outIdentifier) *outIdentifier = identifier;
            return room;
        }
        if (DKLiveInfoRoomStart(room, nil, 0) > 0 || DKLiveInfoViewerCount(room, 0) > 0) {
            if (outIdentifier) *outIdentifier = @"";
            return room;
        }
    }
    for (id source in sources) {
        if (DKLiveInfoRoomStart(source, nil, 0) > 0 || DKLiveInfoViewerCount(source, 0) > 0) {
            if (outIdentifier) *outIdentifier = DKLiveInfoRoomIdentifier(source) ?: @"";
            return source;
        }
    }
    if (outIdentifier) *outIdentifier = @"";
    return nil;
}

static double DKLivePreviewStart(NSArray *sources, NSString *roomID) {
    double fallback = 0;
    for (id source in sources) {
        double start = DKLiveInfoRoomStart(source, roomID, 0);
        if (start > 0) return start;
        if (fallback <= 0) {
            id room = DKLiveInfoRoomFrom(source, 0);
            if (room) {
                start = DKLiveInfoRoomStart(room, roomID, 0);
                if (start > 0) fallback = start;
            }
        }
    }
    return fallback;
}

static long long DKLivePreviewViewerCount(NSArray *sources) {
    long long fallback = -1;
    for (id source in sources) {
        long long count = DKLiveInfoViewerCount(source, 0);
        if (count > 0) return count;
        if (fallback <= 0) {
            id room = DKLiveInfoRoomFrom(source, 0);
            if (room) {
                count = DKLiveInfoViewerCount(room, 0);
                if (count > 0) fallback = count;
            }
        }
    }
    return fallback;
}

#pragma mark - 预览卡片状态

@interface DKLivePreviewState : NSObject <UIGestureRecognizerDelegate>
@property(nonatomic, weak) UIViewController *owner;
@property(nonatomic, strong) DKLiveInfoOverlayView *overlay;
@property(nonatomic, strong) NSTimer *timer;
@property(nonatomic, strong) id request;
@property(nonatomic, strong) id sourceModel;
@property(nonatomic, copy) NSString *roomID;
@property(nonatomic) double start;
@property(nonatomic) long long viewerCount;
@property(nonatomic) double lastRequest;
@property(nonatomic) CFTimeInterval lastViewerRead;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) NSUInteger attempts;
@property(nonatomic) BOOL active;
@property(nonatomic) BOOL dragging;
@property(nonatomic) CGPoint dragOrigin;
@property(nonatomic) CGSize dragBounds;
@property(nonatomic, strong) UIPanGestureRecognizer *pan;
@property(nonatomic, strong) UILongPressGestureRecognizer *hold;
- (void)refresh;
- (void)stop;
- (void)applySettings;
@end

@implementation DKLivePreviewState

- (void)dealloc {
    [_timer invalidate];
    [_overlay removeFromSuperview];
}

- (NSString *)positionPrefix {
    UIView *root = self.owner.viewIfLoaded;
    return CGRectGetWidth(root.bounds) > CGRectGetHeight(root.bounds) ? @"landscape" : @"portrait";
}

- (BOOL)pinned {
    return [[NSUserDefaults standardUserDefaults] boolForKey:[kDKLivePreviewPinnedPrefix stringByAppendingString:self.positionPrefix]];
}

- (void)setPinned:(BOOL)pinned {
    [[NSUserDefaults standardUserDefaults] setBool:pinned forKey:[kDKLivePreviewPinnedPrefix stringByAppendingString:self.positionPrefix]];
}

- (CGRect)available {
    UIView *root = self.owner.viewIfLoaded;
    CGRect bounds = root.bounds;
    if (root.window) bounds = CGRectIntersection(bounds, [root convertRect:root.window.bounds fromView:root.window]);
    return CGRectIsNull(bounds) ? CGRectZero : CGRectInset(bounds, 6, 6);
}

- (void)updateInteraction {
    BOOL pinned = self.pinned;
    if (pinned) self.dragging = NO;
    self.pan.enabled = !pinned;
    self.overlay.accessibilityHint = pinned ? @"位置已固定，长按取消固定" : @"拖动调整位置，长按固定";
}

- (void)savePosition {
    if (!self.overlay) return;
    CGRect available = [self available];
    CGSize size = self.overlay.bounds.size;
    if (available.size.width <= 0 || available.size.height <= 0) return;
    CGFloat x = (self.overlay.frame.origin.x - available.origin.x) / MAX(1, available.size.width - size.width);
    CGFloat y = (self.overlay.frame.origin.y - available.origin.y) / MAX(1, available.size.height - size.height);
    NSString *prefix = [kDKLivePreviewPosPrefix stringByAppendingString:self.positionPrefix];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setDouble:MAX(0, MIN(1, x)) forKey:[prefix stringByAppendingString:@".x"]];
    [defaults setDouble:MAX(0, MIN(1, y)) forKey:[prefix stringByAppendingString:@".y"]];
}

- (void)removeOverlay {
    self.dragging = NO;
    [self.overlay removeFromSuperview];
    self.overlay = nil;
    self.pan = nil;
    self.hold = nil;
}

- (void)stop {
    self.generation++;
    [self.timer invalidate];
    self.timer = nil;
    self.request = nil;
    [self removeOverlay];
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    UIView *root = self.owner.viewIfLoaded;
    if (self.pinned || !self.active || !self.overlay || !root.window) { self.dragging = NO; return; }
    CGRect available = [self available];
    if (pan.state == UIGestureRecognizerStateBegan) {
        self.dragging = YES;
        self.dragOrigin = self.overlay.frame.origin;
        self.dragBounds = root.bounds.size;
    }
    if (!CGSizeEqualToSize(self.dragBounds, root.bounds.size)) { self.dragging = NO; [self place]; return; }
    CGPoint translation = [pan translationInView:root];
    CGSize size = self.overlay.bounds.size;
    CGFloat x = MAX(CGRectGetMinX(available), MIN(self.dragOrigin.x + translation.x, CGRectGetMaxX(available) - size.width));
    CGFloat y = MAX(CGRectGetMinY(available), MIN(self.dragOrigin.y + translation.y, CGRectGetMaxY(available) - size.height));
    self.overlay.frame = CGRectMake(x, y, size.width, size.height);
    if (pan.state == UIGestureRecognizerStateEnded) {
        [self savePosition];
        self.dragging = NO;
        [self place];
    } else if (pan.state == UIGestureRecognizerStateCancelled || pan.state == UIGestureRecognizerStateFailed) {
        self.dragging = NO;
        [self place];
    }
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture != self.hold || gesture.state != UIGestureRecognizerStateBegan || !self.overlay || self.dragging) return;
    BOOL pinned = !self.pinned;
    if (pinned) [self savePosition];
    self.pinned = pinned;
    [self updateInteraction];
    UIImpactFeedbackGenerator *generator = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [generator impactOccurred];
    DKLiveInfoShowToast(self.owner, pinned ? @"位置已固定，长按可取消" : @"已取消固定，可拖动调整");
}

- (void)ensureOverlayInRoot:(UIView *)root {
    if (self.overlay) return;
    DKLiveInfoOverlayView *overlay = [[DKLiveInfoOverlayView alloc] initWithFrame:CGRectZero];
    overlay.userInteractionEnabled = YES;
    [overlay applyStyle];
    self.overlay = overlay;
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handlePan:)];
    pan.maximumNumberOfTouches = 1;
    pan.delegate = self;
    self.pan = pan;
    [overlay addGestureRecognizer:pan];
    UILongPressGestureRecognizer *hold = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
    hold.minimumPressDuration = 0.4;
    hold.allowableMovement = 12;
    hold.delegate = self;
    hold.cancelsTouchesInView = YES;
    self.hold = hold;
    [overlay addGestureRecognizer:hold];
    [self updateInteraction];
    [root addSubview:overlay];
    for (UIView *view = root.superview; view; view = view.superview) {
        if (![view isKindOfClass:UIScrollView.class]) continue;
        UIScrollView *scrollView = (UIScrollView *)view;
        if (scrollView.panGestureRecognizer && scrollView.panGestureRecognizer != pan) {
            [scrollView.panGestureRecognizer requireGestureRecognizerToFail:pan];
        }
    }
}

- (void)place {
    UIView *root = self.owner.viewIfLoaded;
    if (!root || !self.overlay || self.dragging) return;
    CGSize size = [self.overlay sizeThatFits:root.bounds.size];
    if (size.width <= 0 || size.height <= 0) {
        self.overlay.hidden = YES;
        return;
    }
    CGRect available = [self available];
    if (CGRectIsNull(available) || available.size.width < 72 || available.size.height < 24) {
        self.overlay.hidden = YES;
        return;
    }
    NSString *prefix = [kDKLivePreviewPosPrefix stringByAppendingString:self.positionPrefix];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSNumber *savedX = [defaults objectForKey:[prefix stringByAppendingString:@".x"]];
    NSNumber *savedY = [defaults objectForKey:[prefix stringByAppendingString:@".y"]];
    CGFloat x = CGRectGetMidX(available) - size.width * 0.5;
    CGFloat y = available.origin.y + available.size.height * 0.56 - size.height * 0.5;
    if ([savedX isKindOfClass:NSNumber.class] && [savedY isKindOfClass:NSNumber.class]) {
        x = available.origin.x + MAX(0, MIN(1, savedX.doubleValue)) * MAX(0, available.size.width - size.width);
        y = available.origin.y + MAX(0, MIN(1, savedY.doubleValue)) * MAX(0, available.size.height - size.height);
    } else {
        UIView *anchor = DKLivePreviewAnchorView(root, 0);
        if (anchor && anchor.window && !anchor.hidden && anchor.alpha > 0.01) {
            CGRect anchorFrame = [anchor convertRect:anchor.bounds toView:root];
            if (anchorFrame.size.width > 1 && anchorFrame.size.height > 1) {
                x = CGRectGetMidX(anchorFrame) - size.width * 0.5;
                y = CGRectGetMinY(anchorFrame) - size.height - 10.0;
            }
        }
    }
    x = MAX(CGRectGetMinX(available), MIN(x, CGRectGetMaxX(available) - size.width));
    y = MAX(CGRectGetMinY(available), MIN(y, CGRectGetMaxY(available) - size.height));
    CGRect frame = CGRectMake(round(x), round(y), size.width, size.height);
    if (!CGRectEqualToRect(self.overlay.frame, frame)) self.overlay.frame = frame;
    if (self.overlay.superview != root) [root addSubview:self.overlay];
    self.overlay.hidden = NO;
    if (root.subviews.lastObject != self.overlay) [root bringSubviewToFront:self.overlay];
}

- (void)applySettings {
    if (!self.overlay) return;
    [self.overlay applyStyle];
    [self place];
}

- (BOOL)needsFetch {
    if (DKLiveInfoViewersEnabled() && self.viewerCount <= 0) return YES;
    if (DKLiveInfoCardDurationEnabled() && self.start <= 0) return YES;
    return NO;
}

- (void)fetchRoomInfo {
    if (self.request || self.attempts >= 3 || !self.roomID.length) return;
    if (self.lastRequest > 0 && CACurrentMediaTime() - self.lastRequest < 10) return;
    Class cls = NSClassFromString(@"HTSLiveRoomAPI");
    if (!DKLiveInfoRoomAPIAvailable(cls)) return;
    long long roomValue = self.roomID.longLongValue;
    if (roomValue <= 0) return;
    NSNumber *room = @(roomValue);
    SEL initSelector = NSSelectorFromString(@"initWithRoomID:");
    SEL fetchSelector = NSSelectorFromString(@"fetchRoomInfoWithRoomID:completion:");
    id api = ((id (*)(id, SEL, NSNumber *))objc_msgSend)([cls alloc], initSelector, room);
    if (!api) return;
    self.request = api;
    self.attempts++;
    self.lastRequest = CACurrentMediaTime();
    NSUInteger generation = self.generation;
    NSString *identifier = self.roomID;
    __weak typeof(self) weakSelf = self;
    __weak id weakAPI = api;
    void (^completion)(id, id, id) = ^(id result, __unused id serverTime, id error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            DKLivePreviewState *state = weakSelf;
            if (!state || !weakAPI || state.request != weakAPI || state.generation != generation ||
                ![state.roomID isEqualToString:identifier] || !state.active) return;
            state.request = nil;
            if (!error) {
                id roomObject = DKLiveInfoRoomFrom(result, 0) ?: result;
                double start = DKLiveInfoRoomStart(roomObject, identifier, 0);
                if (start > 0) state.start = start;
                long long count = DKLiveInfoViewerCount(roomObject, 0);
                if (count > 0) state.viewerCount = count;
            }
            [state refresh];
        });
    };
    ((void (*)(id, SEL, NSNumber *, id))objc_msgSend)(api, fetchSelector, room, completion);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        DKLivePreviewState *state = weakSelf;
        if (state && state.generation == generation && weakAPI && state.request == weakAPI) {
            state.request = nil;
            [state refresh];
        }
    });
}

- (void)refresh {
    if (!self.active || !DKLiveInfoAnyCardEnabled()) {
        if (self.timer || self.overlay || self.request) [self stop];
        return;
    }
    UIView *root = self.owner.viewIfLoaded;
    BOOL visible = root.window && !root.hidden && root.alpha > 0.01 &&
                   UIApplication.sharedApplication.applicationState == UIApplicationStateActive;
    if (!visible) { [self stop]; return; }

    NSArray *sources = DKLivePreviewSources(self.owner, self.sourceModel);
    NSString *identifier = @"";
    id room = DKLivePreviewRoom(sources, &identifier);
    if (![identifier isEqualToString:self.roomID ?: @""]) {
        self.generation++;
        self.request = nil;
        self.roomID = identifier;
        self.start = 0;
        self.viewerCount = -1;
        self.attempts = 0;
        self.lastRequest = 0;
        self.lastViewerRead = 0;
    }
    if (room) {
        double start = DKLivePreviewStart(sources, identifier);
        if (start > 0) self.start = start;
        CFTimeInterval now = CACurrentMediaTime();
        if (now - self.lastViewerRead >= DKLiveInfoRefreshInterval() || self.viewerCount <= 0) {
            long long count = DKLivePreviewViewerCount(sources);
            if (count > 0) self.viewerCount = count;
            self.lastViewerRead = now;
        }
    }

    [self ensureOverlayInRoot:root];
    [self.overlay applyStyle];
    NSString *elapsed = DKLiveInfoCardDurationEnabled() ? DKLiveInfoElapsedLabel(self.start) : nil;
    self.overlay.durationText = elapsed.length ? [@"已开播 " stringByAppendingString:elapsed] : nil;
    NSString *countText = nil;
    if (DKLiveInfoViewersEnabled() && self.viewerCount > 0) {
        NSString *label = DKLiveInfoCountLabel(self.viewerCount);
        if (label.length) countText = [label stringByAppendingString:@" 人在线"];
    }
    self.overlay.viewerText = countText;
    [self.overlay updateTexts];
    if (self.overlay.durationText.length || self.overlay.viewerText.length) {
        [self place];
    } else {
        self.overlay.hidden = YES;
        [self place];
        if (self.overlay) self.overlay.hidden = YES;
    }
    if (identifier.length && [self needsFetch]) [self fetchRoomInfo];

    if (!self.timer) {
        __weak typeof(self) weakSelf = self;
        self.timer = [NSTimer timerWithTimeInterval:1.0 repeats:YES block:^(NSTimer *timer) {
            DKLivePreviewState *state = weakSelf;
            if (state) [state refresh];
            else [timer invalidate];
        }];
        self.timer.tolerance = 0.1;
        [NSRunLoop.mainRunLoop addTimer:self.timer forMode:NSRunLoopCommonModes];
    }
}

- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    if (gestureRecognizer == self.pan) return !self.pinned && !self.dragging;
    if (gestureRecognizer == self.hold) return !self.dragging;
    return YES;
}

@end

#pragma mark - 激活与刷新

static DKLivePreviewState *DKLivePreviewStateForOwner(UIViewController *owner, BOOL create) {
    DKLivePreviewState *state = objc_getAssociatedObject(owner, kDKLivePreviewStateKey);
    if (!state && create) {
        state = [DKLivePreviewState new];
        state.owner = owner;
        objc_setAssociatedObject(owner, kDKLivePreviewStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!gDKLivePreviewOwners) gDKLivePreviewOwners = [NSHashTable weakObjectsHashTable];
        [gDKLivePreviewOwners addObject:owner];
    }
    return state;
}

static void DKLivePreviewActivate(UIViewController *owner) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKLivePreviewActivate(owner); }); return; }
    if (!owner || !DKLiveInfoAnyCardEnabled()) return;
    DKLivePreviewState *state = DKLivePreviewStateForOwner(owner, YES);
    state.active = YES;
    [state refresh];
}

static void DKLivePreviewDeactivate(UIViewController *owner) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKLivePreviewDeactivate(owner); }); return; }
    DKLivePreviewState *state = DKLivePreviewStateForOwner(owner, NO);
    if (!state) return;
    state.active = NO;
    [state stop];
}

void DKLivePreviewRefreshAll(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKLivePreviewRefreshAll(); }); return; }
    for (UIViewController *owner in gDKLivePreviewOwners.allObjects) {
        DKLivePreviewState *state = DKLivePreviewStateForOwner(owner, NO);
        if (!state) continue;
        if (!DKLiveInfoAnyCardEnabled()) {
            state.active = NO;
            [state stop];
        } else if (state.active || owner.viewIfLoaded.window) {
            state.active = YES;
            [state applySettings];
            [state refresh];
        }
    }
}

void DKLivePreviewResetPositions(void) {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    for (NSString *orientation in @[@"portrait", @"landscape"]) {
        for (NSString *axis in @[@"x", @"y"]) [defaults removeObjectForKey:[[kDKLivePreviewPosPrefix stringByAppendingString:orientation] stringByAppendingFormat:@".%@", axis]];
        [defaults removeObjectForKey:[kDKLivePreviewPinnedPrefix stringByAppendingString:orientation]];
    }
    for (UIViewController *owner in gDKLivePreviewOwners.allObjects) {
        DKLivePreviewState *state = DKLivePreviewStateForOwner(owner, NO);
        if (!state) continue;
        [state updateInteraction];
        [state place];
    }
}

#pragma mark - 动态 Hook

static void DKLivePreviewHookMethod(NSString *name, const char *arguments, NSInteger mode) {
    Class cls = NSClassFromString(@"AWELiveNewPreStreamViewController");
    SEL selector = NSSelectorFromString(name);
    Method method = cls ? class_getInstanceMethod(cls, selector) : NULL;
    NSString *key = [@"AWELiveNewPreStreamViewController." stringByAppendingString:name];
    if (!method || [gDKLivePreviewHooks containsObject:key]) return;
    NSMethodSignature *signature = [NSMethodSignature signatureWithObjCTypes:method_getTypeEncoding(method)];
    if (signature.methodReturnType[0] != 'v' || signature.numberOfArguments != strlen(arguments) + 2) return;
    for (NSUInteger i = 0; arguments[i]; i++) {
        const char *actual = [signature getArgumentTypeAtIndex:i + 2];
        if (arguments[i] == 'B') {
            if (actual[0] != 'B' && actual[0] != 'c' && actual[0] != 'C') return;
        } else if (actual[0] != arguments[i]) {
            return;
        }
    }
    __block IMP original = NULL;
    void (^perform)(UIViewController *, id, BOOL) = ^(UIViewController *owner, id object, BOOL flag) {
        if (mode == 2) DKLivePreviewDeactivate(owner);
        else if (mode == 1) DKLivePreviewActivate(owner);
        if (!strcmp(arguments, "B")) ((void (*)(id, SEL, BOOL))original)(owner, selector, flag);
        else if (!strcmp(arguments, "@")) ((void (*)(id, SEL, id))original)(owner, selector, object);
        else ((void (*)(id, SEL))original)(owner, selector);
        if (!NSThread.isMainThread) return;
        DKLivePreviewState *state = DKLivePreviewStateForOwner(owner, NO);
        if (mode == 3) {
            state = DKLivePreviewStateForOwner(owner, YES);
            state.sourceModel = object;
            if (state.active) [state refresh];
        } else if (mode == 4) {
            if (state) {
                state.sourceModel = nil;
                state.active = NO;
                [state stop];
            }
        } else if (mode == 0) {
            if (state && !state.active && DKLiveInfoAnyCardEnabled() && owner.viewIfLoaded.window) {
                CGRect frame = [owner.view convertRect:owner.view.bounds toView:owner.view.window];
                CGRect intersection = CGRectIntersection(frame, owner.view.window.bounds);
                if (!CGRectIsNull(intersection) && intersection.size.width * intersection.size.height >= frame.size.width * frame.size.height * 0.25) {
                    state.active = YES;
                    [state refresh];
                }
            } else if (state && state.active) {
                if (!state.overlay) [state refresh];
                else [state place];
            }
        } else if (mode == 1 && state && state.active) {
            [state refresh];
        }
    };
    IMP replacement;
    if (!strcmp(arguments, "B")) replacement = imp_implementationWithBlock(^(UIViewController *owner, BOOL flag) { perform(owner, nil, flag); });
    else if (!strcmp(arguments, "@")) replacement = imp_implementationWithBlock(^(UIViewController *owner, id object) { perform(owner, object, NO); });
    else replacement = imp_implementationWithBlock(^(UIViewController *owner) { perform(owner, nil, NO); });
    IMP previous = method_getImplementation(method);
    if (class_addMethod(cls, selector, replacement, method_getTypeEncoding(method))) original = previous;
    else original = method_setImplementation(method, replacement);
    [gDKLivePreviewHooks addObject:key];
}

void DKLivePreviewInstallHooks(void) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKLivePreviewInstallHooks(); }); return; }
    if (gDKLivePreviewInstalling) return;
    gDKLivePreviewInstalling = YES;
    if (!gDKLivePreviewHooks) gDKLivePreviewHooks = [NSMutableSet new];
    if (NSClassFromString(@"AWELiveNewPreStreamViewController")) {
        DKLivePreviewHookMethod(@"configureWithModel:", "@", 3);
        DKLivePreviewHookMethod(@"setModel:", "@", 3);
        DKLivePreviewHookMethod(@"setViewModel:", "@", 3);
        DKLivePreviewHookMethod(@"pageWillAppear:", "B", 1);
        DKLivePreviewHookMethod(@"viewWillAppear:", "B", 1);
        DKLivePreviewHookMethod(@"pageDidAppear:", "B", 1);
        DKLivePreviewHookMethod(@"viewDidAppear:", "B", 1);
        DKLivePreviewHookMethod(@"pageWillDisappear:", "B", 2);
        DKLivePreviewHookMethod(@"viewWillDisappear:", "B", 2);
        DKLivePreviewHookMethod(@"pageDidDisappear:", "B", 2);
        DKLivePreviewHookMethod(@"viewDidDisappear:", "B", 2);
        DKLivePreviewHookMethod(@"didEndDisplaying", "", 2);
        DKLivePreviewHookMethod(@"viewDidLayoutSubviews", "", 0);
        DKLivePreviewHookMethod(@"prepareForReuse", "", 4);
        DKLivePreviewHookMethod(@"reset", "", 4);
    }
    gDKLivePreviewInstalling = NO;
}

static void DKLivePreviewDeferredInstall(NSUInteger remaining) {
    if (!NSThread.isMainThread) { dispatch_async(dispatch_get_main_queue(), ^{ DKLivePreviewDeferredInstall(remaining); }); return; }
    if (NSClassFromString(@"AWELiveNewPreStreamViewController")) {
        DKLivePreviewInstallHooks();
        return;
    }
    if (remaining == 0) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        DKLivePreviewDeferredInstall(remaining - 1);
    });
}

%ctor {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            DKLivePreviewDeferredInstall(6);
        });
        [NSNotificationCenter.defaultCenter addObserverForName:NSBundleDidLoadNotification object:nil queue:nil
                                                     usingBlock:^(NSNotification *note) {
            NSArray *classes = note.userInfo[NSLoadedClasses];
            for (NSString *name in classes) {
                if ([name isEqualToString:@"AWELiveNewPreStreamViewController"]) {
                    dispatch_async(dispatch_get_main_queue(), ^{ DKLivePreviewInstallHooks(); });
                    break;
                }
            }
        }];
    });
}
