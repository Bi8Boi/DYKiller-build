//
//  DKInstagramStyle.m
//  DYKiller / Dye（提纯版）
//
//  INS 总开关与主页子开关判定。播放页模块（VideoLayout/RightRail/Author/
//  PlayerControls/LikeAnimation/TopBar）已于 0.7.7-ins2 整体移除，
//  其判定/刷新接口在此保留为恒关空实现，保证其余模块零副作用。
//

#import "DKInstagramStyle.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DKInsPlayback.h"

DKFeedStyleMode DKFeedStyleCurrentMode(void) {
    return DKPrefInteger(DKKeyFeedStyleMode) == DKFeedStyleModeInstagram
        ? DKFeedStyleModeInstagram : DKFeedStyleModeNative;
}

BOOL DKInstagramStyleEnabled(void) {
    return DKFeedStyleCurrentMode() == DKFeedStyleModeInstagram;
}

BOOL DKInstagramProfileUIActive(void) {
    return DKInstagramStyleEnabled() && !DKPrefBool(DKKeyInsProfileUI);
}

BOOL DKLeftSwipeProfileDefaultWorksEnabled(void) {
    return DKPrefBool(DKKeyLeftSwipeProfileDefaultWorks);
}

void DKInstagramStyleRefresh(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKInstagramStyleRefresh(); });
        return;
    }
    DKInstagramProfileRefresh();
    DKInsPlaybackRefreshAll();
}

NSString *DKInstagramStyleStatus(void) {
    return [NSString stringWithFormat:@"风格=%@ · INS主页=%d · INS播放页=%d",
        DKInstagramStyleEnabled() ? @"Instagram风" : @"原生",
        DKInstagramProfileUIActive(), DKInsPlaybackActive()];
}

#pragma mark - 已移除播放页模块：恒关判定与空刷新

BOOL DKInstagramTopBarLayoutActive(void) { return NO; }
BOOL DKInstagramMovesPublishToTopLeft(void) { return NO; }
BOOL DKInstagramHidesTopSearch(void) { return NO; }
BOOL DKInstagramTopBarAutoHideActive(void) { return NO; }
BOOL DKInstagramVideoFullscreenActive(void) { return NO; }
BOOL DKInstagramBottomBlurMaskActive(void) { return DKInsPlaybackBottomBlurActive(); }
DKInsDockBackdropMode DKInstagramDockBackdropMode(void) { return DKInsDockBackdropDefault; }
BOOL DKInstagramDockNoBackdropActive(void) { return NO; }
BOOL DKInstagramShowsCommentGrabber(void) { return DKInsPlaybackCommentSheetActive() && !DKPrefBool(DKKeyInsCommentGrabber); }
BOOL DKInstagramRightIconsActive(void) { return DKInsPlaybackRightRailActive(); }
BOOL DKInstagramShowsRightLike(void) { return DKInsPlaybackRightRailActive() && !DKPrefBool(DKKeyInsBtnLike); }
BOOL DKInstagramShowsRightComment(void) { return DKInsPlaybackRightRailActive() && !DKPrefBool(DKKeyInsBtnComment); }
BOOL DKInstagramShowsRightRepost(void) { return DKInsPlaybackRightRailActive() && !DKPrefBool(DKKeyInsPlaybackRepost); }
BOOL DKInstagramShowsRightShare(void) { return DKInsPlaybackRightRailActive() && !DKPrefBool(DKKeyInsBtnShare); }
BOOL DKInstagramShowsRightFavorite(void) { return DKInsPlaybackRightRailActive() && !DKPrefBool(DKKeyInsBtnFavorite); }
BOOL DKInstagramShowsRightMore(void) { return DKInsPlaybackRightRailActive() && !DKPrefBool(DKKeyInsBtnMore); }
BOOL DKInstagramCleansRightAvatarMusic(void) { return DKInsPlaybackRightRailActive() && !DKPrefBool(DKKeyInsRightCleanAvatarMusic); }
BOOL DKInstagramAuthorOverlayActive(void) { return DKInsPlaybackAuthorActive(); }
BOOL DKInstagramShowsFollowButton(void) { return DKInsPlaybackAuthorActive() && !DKPrefBool(DKKeyInsShowFollowButton); }
BOOL DKInstagramShowsRelatedBar(void) { return YES; }
BOOL DKInstagramBottomDockActive(void) { return NO; }
BOOL DKInstagramPlayerControlsActive(void) { return DKInsPlaybackToggleActive(); }
BOOL DKInstagramHomeFeedActive(void) { return NO; }
DKInsHomeTabTarget DKInstagramHomeTabTarget(void) { return DKInsHomeTabTargetDefault; }
BOOL DKInstagramMessagesUIActive(void) { return NO; }
BOOL DKInstagramLikeAnimationActive(void) { return DKInsPlaybackLikeAnimActive(); }
BOOL DKPlayerMuteButtonEnabled(void) { return NO; }
BOOL DKPlayerMuteRememberEnabled(void) { return NO; }

BOOL DKInstagramTopBarFeedReadyInWindow(UIWindow *window) { return NO; }
BOOL DKInstagramTopBarIsHidden(void) { return NO; }
BOOL DKInstagramTopBarCanHorizontalReveal(void) { return NO; }
CGFloat DKInstagramTopBarCurrentHideProgress(void) { return 0; }
UIView *DKInstagramTopBarContainerCurrent(void) { return nil; }
void DKInstagramTopBarBeginDrag(void) {}
void DKInstagramTopBarUpdateDragProgress(CGFloat hideProgress) {}
void DKInstagramTopBarEndDrag(BOOL hidden, CGFloat velocityY, BOOL cancelReturn) {}
void DKInstagramTopBarSetHidden(BOOL hidden, BOOL animated) {}
void DKInstagramTopBarSetHiddenWithOmega(BOOL hidden, BOOL animated, CGFloat omega) {}
void DKInstagramTopBarReconcileIdle(BOOL hasActivePan) {}
void DKInstagramTopBarSyncPauseVisibility(BOOL paused, BOOL animated) {}
void DKInstagramTopBarSyncSelection(DKInsTopNavTab tab) {}
void DKInstagramTopBarSyncChannelState(void) {}
void DKInstagramTopBarScrollWillBeginDragging(UIScrollView *scrollView) {}
void DKInstagramTopBarScrollDidScroll(UIScrollView *scrollView) {}
void DKInstagramTopBarScrollDidEndDragging(UIScrollView *scrollView, BOOL decelerate) {}
void DKInstagramTopBarScrollDidEndDecelerating(UIScrollView *scrollView) {}
void DKInstagramTopBarHandleFeedPan(UIPanGestureRecognizer *pan, UITableView *table) {}

void DKInstagramVideoLayoutRefresh(void) {}
void DKInstagramTopBarSyncHDR(void) {}
CGFloat DKInstagramSceneHDRExposureForInteractionVC(UIViewController *interactionVC) { return 1.0; }
CGFloat DKInstagramCurrentGlobalHDRExposure(void) { return 1.0; }
void DKInstagramRightRailRefresh(void) { DKInsPlaybackRefreshAll(); }
void DKInstagramAuthorOverlayRefresh(void) { DKInsPlaybackRefreshAll(); }
void DKInstagramAuthorPublishInfoRefresh(void) {}
void DKInstagramAuthorSyncLayoutForPage(UIViewController *page) {}
void DKInstagramAuthorSyncLayoutForPageWithDockTop(UIViewController *page, CGFloat dockTop) {}
CGFloat DKInstagramAuthorSyncLiveDockTopForPage(UIViewController *page, CGFloat dockTop) { return dockTop; }
void DKInstagramAuthorEnsurePopulatedForPage(UIViewController *page) {}
CGFloat DKInstagramAuthorTargetAvatarTopForPage(UIViewController *page, CGFloat dockTop) { return 0; }
void DKInstagramPlayerControlsRefresh(void) { DKInsPlaybackRefreshAll(); }
