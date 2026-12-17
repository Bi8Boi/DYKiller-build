// DKInstagramPurifiedStubs.m — 提纯 stub：被砍掉的 DYe 模块（INS底栏/首页/消息/智能纯净/内容过滤相关/刷新率/原画/顶栏动效等）的空实现。
// 来源 SOLHK/DYe 2.6.8（MIT）。这些函数在提纯版中恒返回默认值，相关功能不启用。
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import "DKInstagramStyle.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DKSmartClean.h"
#import "DKSmartCleanChrome.h"
#import "DKRefreshRateCoordinator.h"
#import "DKVideoQualityRuntime.h"
#import "DKProfileSwipeWorks.h"
#import "DKTabBarPagePan.h"
#import "DKTopBarEntrance.h"
#import "DKTopBarMotionController.h"
#import "DKSideBarMallDarkTheme.h"

void DKInstagramDockSyncSiriaiLineFade(BOOL fading) {  }
BOOL DKInstagramIsLocallyReposted(NSString *awemeID) { return NO; }
void DKInstagramSetLocallyReposted(NSString *awemeID, BOOL reposted) {  }
void DKInstagramArmSilentSharePanelRepost(UIViewController *interactionVC,
                                          NSString *awemeID,
                                          BOOL wantUndo,
                                          void (^completion)(BOOL succeeded, BOOL isNowReposted)) {  }
void DKInstagramShareSheetRefresh(void) {  }
void DKInstagramHomeFeedRefresh(void) {  }
void DKInstagramHomeFeedSetVisible(BOOL visible) {  }
BOOL DKInstagramHomeFeedIsVisible(void) { return NO; }
void DKInstagramMessagesRefresh(void) {  }
void DKInstagramMessagesRefreshAppearance(void) {  }
void DKInstagramHomeFeedRefreshAppearance(void) {  }
void DKInstagramDockRefresh(void) {  }
void DKInstagramDockSyncSelection(void) {  }
CGRect DKInstagramDockFeedDockFrame(UIViewController *page) { return CGRectZero; }
CGFloat DKInstagramDockMacroTopInWindow(UIWindow *window) { return 0; }
CGFloat DKInstagramDockFallbackMacroTopInWindow(UIWindow *window) { return 0; }
BOOL DKInstagramDockFeedReady(void) { return NO; }
BOOL DKInstagramDockIsCompact(void) { return NO; }
BOOL DKInstagramDockMotionBusy(void) { return NO; }
BOOL DKInstagramDockIsCovered(void) { return NO; }
BOOL DKInstagramDockLineIsHidden(void) { return NO; }
CGFloat DKInstagramDockCurrentShown(void) { return 0; }
UIView * DKInstagramDockViewCurrent(void) { return nil; }
BOOL DKInstagramDockBeginFeedDrag(CGPoint originInWindow, BOOL *caughtMotion) { return NO; }
void DKInstagramDockUpdateFeedDragMotion(CGFloat target, CGFloat translationY, CGFloat velocityY,
                                         CGFloat windowX, NSTimeInterval timestamp) {  }
void DKInstagramDockUpdateFeedDragMotion2D(CGFloat target, CGFloat translationX, CGFloat translationY,
                                           CGFloat velocityX, CGFloat velocityY,
                                           CGPoint windowPoint, NSTimeInterval timestamp) {  }
void DKInstagramDockEndFeedDrag(BOOL compact, CGFloat velocityY, BOOL cancelReturn) {  }
void DKInstagramDockEndFeedDrag2D(BOOL compact, CGFloat velocityX, CGFloat velocityY, BOOL cancelReturn) {  }
void DKInstagramDockSetCompact(BOOL compact, BOOL animated) {  }
void DKInstagramDockReconcileIdle(BOOL hasActivePan) {  }
BOOL DKSmartCleanEnabled(void) { return NO; }
BOOL DKSmartCleanAutomaticEnabled(void) { return NO; }
DKSmartCleanScene DKSmartCleanManualScene(void) { return 0; }
NSUInteger DKSmartCleanConfigVersion(void) { return 0; }
DKSmartCleanRule DKSmartCleanResolve(DKSmartCleanScene scene, NSString *component) { return (DKSmartCleanRule){DKSmartCleanVisibilityInherit, 1.0, DKSmartCleanRuleSourceNone, NO}; }
DKSmartCleanRule DKSmartCleanResolveForState(DKSmartCleanScene scene, NSString *component, BOOL immersiveCoreActive) { return (DKSmartCleanRule){DKSmartCleanVisibilityInherit, 1.0, DKSmartCleanRuleSourceNone, NO}; }
void DKSmartCleanPerformLayoutPass(UIView *root, dispatch_block_t apply) {  }
BOOL DKSmartCleanKeepsPresetRows(UIViewController *page) { return NO; }
void DKSmartCleanHoldPresetLeaf(UIView *view, BOOL hidden, BOOL persistentBadge) {  }
DKSmartCleanRule DKSmartCleanRuleForView(UIView *view, NSString *component) { return (DKSmartCleanRule){DKSmartCleanVisibilityInherit, 1.0, DKSmartCleanRuleSourceNone, NO}; }
DKSmartCleanRule DKSmartCleanRuleForOwnedView(UIView *view, DKSmartCleanScene scene, NSString *component) { return (DKSmartCleanRule){DKSmartCleanVisibilityInherit, 1.0, DKSmartCleanRuleSourceNone, NO}; }
DKSmartCleanScene DKSmartCleanCurrentScene(void) { return 0; }
NSString * DKSmartCleanCurrentSceneReason(void) { return nil; }
void DKSmartCleanObserveOwnedScene(UIView *view, DKSmartCleanScene scene) {  }
void DKSmartCleanPlaybackDidChange(UIViewController *page, BOOL displaying) {  }
void DKSmartCleanCommentDidChange(UIViewController *controller, BOOL displaying) {  }
BOOL DKSmartCleanCommentIsActiveInWindow(UIWindow *window) { return NO; }
DKCleanPhase DKSmartCleanStateForPage(UIViewController *page) { return 0; }
BOOL DKSmartCleanIsImmersiveCoreActiveForPage(UIViewController *page) { return NO; }
BOOL DKSmartCleanIsImmersiveCoreActiveForView(UIView *view) { return NO; }
BOOL DKSmartCleanChromeTransitionPending(void) { return NO; }
void DKSmartCleanPagePlayerEvent(UIViewController *page, id sender, BOOL stopped, BOOL firstFrame) {  }
BOOL DKSmartCleanTracksWindow(UIWindow *window) { return NO; }
void DKSmartCleanWindowSetTouching(UIWindow *window, BOOL touching) {  }
void DKSmartCleanFeedSetTransitioning(UIScrollView *table, BOOL transitioning) {  }
void DKSmartCleanPageRecheck(UIViewController *page) {  }
void DKSmartCleanFeedOwnerDidSettle(UIViewController *owner) {  }
void DKSmartCleanPlaybackEnvironmentDidChange(void) {  }
void DKSmartCleanPlayerControllerDidChange(UIViewController *sender, BOOL stopped, BOOL firstFrame) {  }
void DKSmartCleanPageSetProgressSliding(UIViewController *page, BOOL sliding) {  }
void DKSmartCleanPageSetOverlayActive(UIViewController *page, BOOL active) {  }
void DKSmartCleanPageDidSwitchWork(UIViewController *page, NSString *workID) {  }
void DKSmartCleanPageDidAppear(UIViewController *page) {  }
void DKSmartCleanPageDidDisappear(UIViewController *page) {  }
UIViewController * DKSmartCleanPlaybackPageInWindow(UIWindow *window) { return nil; }
UIViewController * DKSmartCleanActivePlaybackPage(void) { return nil; }
BOOL DKSmartCleanIsQuickClearActiveForPage(UIViewController * _Nullable page) { return NO; }
BOOL DKSmartCleanQuickClearOwns(UIView *view) { return NO; }
BOOL DKSmartCleanQuickClearShouldClaimControl(UIView *view) { return NO; }
BOOL DKSmartCleanQuickClearIsClearedForPage(UIViewController * _Nullable page) { return NO; }
void DKSmartCleanQuickClearHideViewTree(UIView *root) {  }
void DKSmartCleanQuickClearFeedDidDisappear(UIViewController *owner) {  }
void DKSmartCleanQuickClearCell(UIViewController *owner, UITableViewCell *cell, BOOL displaying) {  }
void DKSmartCleanQuickClearPageDidLayout(UIViewController *page) {  }
void DKSmartCleanSetImmersiveDelay(NSTimeInterval seconds) {  }
void DKSmartCleanBeginAdapterPass(NSString *owner, UIWindow *window) {  }
void DKSmartCleanReportOutcome(UIView *view, DKSmartCleanScene scene, NSString *component,
                               NSString *owner, DKSmartCleanOutcomeKind outcome,
                               NSString *targetClass, NSString *structuredIdentity, NSString *detail) {  }
NSString * DKSmartCleanActualSummaryForCurrentScene(void) { return nil; }
NSString * DKSmartCleanActualDetailsForCurrentScene(void) { return nil; }
NSString * DKSmartCleanDiagnostics(void) { return nil; }
void DKSmartCleanRegisterRefresh(NSString *owner, dispatch_block_t refresh) {  }
void DKSmartCleanConfigurationDidChange(void) {  }
void DKSmartCleanOwnerConfigurationDidChange(NSString *owner) {  }
void DKSmartCleanSetPassthrough(UIView *view, BOOL passthrough) {  }
void DKSmartCleanSetPassthroughForOwner(UIView *view, NSString *owner, BOOL passthrough) {  }
BOOL DKSmartCleanSuppressesFallbackHit(UIView *container, UIView *hit, CGPoint point) { return NO; }
BOOL DKSmartCleanChromeIsHidden(UIView *view) { return NO; }
BOOL DKSmartCleanInheritsChromeFade(UIView *view, DKSmartCleanRule rule, NSString *component) { return NO; }
void DKFeedTopChromeApplyDockPose(UIWindow *window, UIView *container, CGFloat progress, CGFloat shellY) {  }
BOOL DKRefreshRateDeviceSupportsHighRefresh(void) { return NO; }
NSInteger DKRefreshRateHardwareMaxFPS(UIScreen * _Nullable screen) { return 0; }
BOOL DKRefreshRateIsActive(void) { return NO; }
void DKRefreshRateReconcile(void) {  }
void DKRefreshRateConfigureDisplayLink(CADisplayLink * _Nullable link,
                                       DKRefreshRateClient client,
                                       UIScreen * _Nullable screen) {  }
void DKRefreshRateRecordUIAnimationTimestamp(CFTimeInterval timestamp, NSInteger expectedFPS) {  }
void DKRefreshRateResetUIAnimationClock(void) {  }
NSString * _Nonnull DKRefreshRateDiagnostics(void) { return nil; }
void DKRefreshRateSetTestingOverrides(NSInteger hardwareMaxFPS, NSInteger foregroundState) {  }
void DKRefreshRateProbeHostAdaptersNow(void) {  }
void DKVideoQualityStartNetworkMonitor(void) {  }
BOOL DKVideoQualityIsUnmeteredWiFi(void) { return NO; }
DKVideoQualityMode DKVideoQualityConfiguredMode(void) { return 0; }
BOOL DKVideoQualityWifiOnlyEnabled(void) { return NO; }
DKVideoQualityMode DKVideoQualityEffectiveMode(void) { return 0; }
DKDownloadVideoCodecMode DKDownloadVideoCodecConfiguredMode(void) { return 0; }
void DKVideoQualityBypassBegin(void) {  }
void DKVideoQualityBypassEnd(void) {  }
BOOL DKVideoQualityIsBypassed(void) { return NO; }
NSHashTable * DKVideoQualityCreateDeferredAwemeTable(void) { return nil; }
NSString * DKVideoQualityAwemeID(id aweme) { return nil; }
NSString * DKVideoQualityPublicShareURL(id aweme) { return nil; }
NSDictionary * DKVideoQualityCreatePlaybackBundle(DKOriginalVideoCandidate *candidate, id nativeGear,
                                                 NSString *awemeID, NSString **reason) { return nil; }
NSString * DKVideoQualityExtractVideoIDFromURLModel(id urlModel) { return nil; }
NSString * DKVideoQualityExtractVideoIDFromAddrDict(NSDictionary *addr) { return nil; }
void DKProfileSwipeObserveWindowEvent(UIWindow *window, UIEvent *event) {  }
void DKProfileSwipeMarkNonSwipeEntry(DKProfileEntrySource source) {  }
BOOL DKProfileSwipeIsActiveFeedLeftSwipe(void) { return NO; }
NSString * DKProfileSwipeWorksStatus(void) { return nil; }
UITabBarController * DKTabBarControllerForView(UIView *view) { return nil; }
BOOL DKTabBarHostIsVisibleOnScreen(UIView *host, UIView *bar) { return NO; }
BOOL DKTabBarScrollViewIsVerticalCandidate(UIScrollView *scrollView) { return NO; }
DKTabBarPageTouchRoute DKTabBarClassifyPageTouch(UITabBarController *tabController,
    UIView *host,
    UIView *bar,
    UIView *plusKey,
    UIView *touchView,
    CGPoint locationInWindow,
    BOOL (^isNativeFeedTable)(UITableView *table),
    UIScrollView * __autoreleasing *outPrimary,
    UIScrollView * __autoreleasing *outOuter) { return 0; }
void DKTopBarEntranceRefresh(void) {  }
DKTopBarCollapseMode DKTopBarCollapseCurrentMode(void) { return 0; }
DKTopBarCollapseMode DKTopBarCollapseResolvedMode(void) { return 0; }
BOOL DKTopBarMotionIsActive(void) { return NO; }
BOOL DKTopBarMotionFeedReady(void) { return NO; }
BOOL DKTopBarMotionIsCompact(void) { return NO; }
CGFloat DKTopBarMotionCurrentShown(void) { return 0; }
BOOL DKTopBarMotionHasActiveDirectPan(void) { return NO; }
UIView * DKTopBarMotionContainerCurrent(void) { return nil; }
void DKTopBarMotionSyncContainer(UIView *container,
                                 UIView *leftItem,
                                 UIView *leftCircle,
                                 UIView *rightItem,
                                 UIView *rightCircle,
                                 UIView *segmentControl,
                                 UIView *capsuleView,
                                 UIView *pillView,
                                 UIView *scrollContainer,
                                 UIView *arrowView,
                                 DKTopBarRestMetrics restMetrics,
                                 BOOL lightPage,
                                 CGFloat refreshTipProgress) {  }
BOOL DKTopBarMotionHandleHitTest(UIView *container,
                                 CGPoint point,
                                 UIEvent *event,
                                 UIView **outHitView) { return NO; }
void DKTopBarMotionSetRefreshTipProgress(CGFloat progress) {  }
BOOL DKTopBarMotionBeginFeedDrag(CGPoint originInWindow, BOOL *caughtMotion) { return NO; }
void DKTopBarMotionUpdateFeedDrag(CGFloat target, CGFloat rawTranslationY, CGFloat velocityY,
                                  CGFloat windowX, NSTimeInterval timestamp) {  }
void DKTopBarMotionEndFeedDrag(BOOL compact, CGFloat velocityY, BOOL cancelReturn) {  }
void DKTopBarMotionSetCompact(BOOL compact, BOOL animated) {  }
void DKTopBarMotionReconcileIdle(BOOL hasActivePan) {  }
void DKTopBarMotionSyncSiriaiLineFade(BOOL fading) {  }
void DKTopBarMotionRefresh(void) {  }
void DKTopBarMotionTeardown(UIView *container) {  }
NSString * DKTopBarMotionStatus(void) { return nil; }
void DKSideBarMallDarkThemeRefresh(void) {  }
BOOL DKSideBarMallShouldForceLightStatusBarInWindow(UIWindow * _Nullable window) { return NO; }

@implementation DKTabBarTapDelivery
- (void)beginItem:(UITabBarItem *)item {}
- (BOOL)finishAtTime:(NSTimeInterval)time { return NO; }
- (BOOL)consumeNativeItem:(UITabBarItem *)item atTime:(NSTimeInterval)time { return NO; }
@end

// ---- DYe 较新版本在既有模块新增的 API，v11 无对应实现：给安全默认语义 ----
#import "DKSettings.h"
#import "DKSettingsInternal.h"
#import "DouyinHeaders.h"

CGFloat DKAdjustDockTranslation(UIView *view) { return 0; }
CGFloat DKAdjustLayoutAlpha(UIView *view) { return view ? view.alpha : 1.0; }
void DKAdjustPresentationAlphaForOwner(UIView *view, NSString *owner, CGFloat factor) {
    // DYe 原语义是按 owner 叠乘 presentation alpha；提纯 stub 若直接写 view.alpha
    // 会把宿主视图打到 0（黑屏嫌疑之一），故恒空实现。
}
void DKAdjustSetDockTranslation(UIView *view, CGFloat translationY) {}
void DKAdjustSetSmartCollapsed(UIView *view, BOOL collapsed) {}
UIUserInterfaceStyle DKCommentGlassEffectiveStyle(void) { return UIUserInterfaceStyleUnspecified; }
void DKCommentGlassRefreshActiveController(void) {}
void DKCommentHeaderRefreshChrome(void) {}
void DKCommentSyncPanelContinuousTopCorners(UIViewController *controller) {}
CGFloat DKDetailStoryAuthorBottom(UIView *root, CGFloat limit, BOOL apply) { return limit; }
void DKFeedMenuNoPanelSetTemporaryBypass(BOOL bypass) {}
void DKNotifyPluginAppearanceDidChange(void) {
    [NSNotificationCenter.defaultCenter postNotificationName:DKPluginAppearanceDidChangeNotification object:nil];
}
BOOL DKForceGlobalDarkModeEnabled(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"DYKillerForceGlobalDarkMode"];
}
UIUserInterfaceStyle DKPluginInterfaceStyle(UIView *refView) {
    if (DKForceGlobalDarkModeEnabled()) return UIUserInterfaceStyleDark;
    // 跟随抖音主题（AWEUIThemeManager），不是系统黑浅：抖音可独立于系统切深浅。
    Class mgrCls = NSClassFromString(@"AWEUIThemeManager");
    SEL sharedSel = NSSelectorFromString(@"sharedInstance");
    SEL lightSel = NSSelectorFromString(@"isLightTheme");
    if (mgrCls && [mgrCls respondsToSelector:sharedSel]) {
        id mgr = ((id (*)(id, SEL))objc_msgSend)(mgrCls, sharedSel);
        if (mgr && [mgr respondsToSelector:lightSel]) {
            BOOL isLight = ((BOOL (*)(id, SEL))objc_msgSend)(mgr, lightSel);
            return isLight ? UIUserInterfaceStyleLight : UIUserInterfaceStyleDark;
        }
    }
    if (refView) return refView.traitCollection.userInterfaceStyle;
    return UITraitCollection.currentTraitCollection.userInterfaceStyle;
}
void DKProfileEnsureVisibleWorkCoversInView(UIView *profileView) {}
NSString *DKProfileLatestVisibleWorkLocation(UIView *profileView) { return nil; }
CGFloat DKProgressOffsetActiveSyncDockTop(void) { return 0; }
CGFloat DKProgressOffsetAuthorDockTopForPage(UIViewController *page) { return 0; }
void DKProgressOffsetRefreshDock(void) {}
void DKProgressOffsetRequestDockResync(void) {}
void DKProgressOffsetRequestPageResync(UIViewController *page) {}
void DKProgressOffsetRegisterSyncObserver(void (^observer)(UIViewController *page)) {}
NSAttributedString *DKPublishInfoInsText(AWEAwemeModel *model, BOOL expanded, UIFont *font, UIColor *color, CGFloat displayScale) { return nil; }
void DKSearchAppearanceRefresh(void) {}
UIUserInterfaceStyle DKSystemInterfaceStyle(UIView *refView) {
    // 原 stub 对 nil 返回 Unspecified，导致 isLightTheme hook 恒判深色；改读系统 trait。
    if (DKForceGlobalDarkModeEnabled()) return UIUserInterfaceStyleDark;
    if (refView) return refView.traitCollection.userInterfaceStyle;
    return UITraitCollection.currentTraitCollection.userInterfaceStyle;
}
BOOL DKTabBarTriggerPublishAction(void) { return NO; }
void DKTopBarGlassTeardownIfNeeded(UIView *container) {}
BOOL DKTopBarHideUntilPausedEnabled(void) { return NO; }
BOOL DKTopBarPauseVisibilityIsPaused(void) { return NO; }
void DKTopBarPauseVisibilitySetPaused(BOOL paused, BOOL animated) {}
BOOL DKVideoFeedSmoothScrollIsCoastingFlyBy(UITableView *table) { return NO; }
BOOL DKVideoFeedTableIsSelectedRoot(UITableView *table, BOOL *waitingForMount) {
    if (waitingForMount) *waitingForMount = NO;
    return NO;
}
void DKVideoFeedTableRefresh(void) {}
void DKVideoFullscreenSyncAfterChange(void) {}
BOOL DKVideoIsProfileCoverPreview(UIView *view) { return NO; }
void DKVideoPageChromeRefresh(void) {}
BOOL DKVideoSearchViewportActive(UIView *table) { return NO; }
BOOL DKVideoUsesNativeSearchGeometry(UIView *view, UIViewController *owner) { return NO; }

AWESettingItemModel *DKMakeInvertedSwitch(NSString *key, NSString *title, NSString *detail) {
    AWESettingItemModel *item = DKMakeSwitch(key, title, detail);
    item.isSwitchOn = ![NSUserDefaults.standardUserDefaults boolForKey:key];
    __weak AWESettingItemModel *weakItem = item;
    item.switchChangedBlock = ^{
        __strong AWESettingItemModel *it = weakItem;
        if (!it.isEnable) return;
        BOOL shown = !it.isSwitchOn;
        it.isSwitchOn = shown;
        [NSUserDefaults.standardUserDefaults setBool:!shown forKey:it.identifier];
        DKSettingsValuesChanged();
    };
    return item;
}
BOOL DKAdjustIsSmartCollapsed(UIView *view) { return NO; }
BOOL DKAdjustLeafIsHeldHidden(UIView *view) { return NO; }
BOOL DKAppearanceFollowsDouyin(void) {
    // DKKeyAppearanceFollowMode: 0 跟随系统 / 1 跟随抖音（与 DYe 一致）。
    return [[NSUserDefaults standardUserDefaults] integerForKey:@"DYKillerAppearanceFollowMode"] == 1;
}
BOOL DKBypassDouyinThemeOverride(void) { return NO; }
typedef BOOL (^DKFeedMenuRawGroupsInterceptor)(id tableVC, NSArray *rawGroups);
void DKLongPressMenuRegisterRawGroupsInterceptor(DKFeedMenuRawGroupsInterceptor interceptor) {}

// ---- 0.7.7-ins2：播放页移除后保留的最小桩 ----
#import "DKInstagramLikeAnimation.h"
@implementation DKInstagramLikeAnimation
+ (void)playDoubleTapHeartInView:(UIView *)hostView atPoint:(CGPoint)tapPoint targetPoint:(CGPoint)targetPoint onLand:(dispatch_block_t)onLand { if (onLand) onLand(); }
+ (void)playButtonLikeBurstInView:(UIView *)hostView atPoint:(CGPoint)buttonCenter {}
+ (void)animateLikeButtonView:(UIView *)buttonView liked:(BOOL)liked inHostView:(UIView *)hostView {}
+ (void)pulseLandingButtonView:(UIView *)buttonView {}
+ (BOOL)hasRecentDoubleTapWithin:(NSTimeInterval)seconds { return NO; }
+ (void)showRepostToastInWindow:(UIWindow *)window reposted:(BOOL)reposted bottomInset:(CGFloat)bottomInset onUndo:(dispatch_block_t)onUndo {}
+ (void)attachLiquidGlassPressMotionToButton:(UIButton *)button {}
+ (void)playLiquidGlassSpecularSweepOnView:(UIView *)view lightTheme:(BOOL)lightTheme {}
@end

UIImage *DKInsCachedAvatarImageForCandidates(NSArray<NSString *> *urlStrings, NSString *authorUID) { return nil; }
void DKInsStoreAvatarImageForCandidates(UIImage *image, NSArray<NSString *> *urlStrings, NSString *authorUID) {}
NSString *DKInstagramPlayerControlsStatus(void) { return @""; }
