// DKGlassTabBarFeedCompat.xm
// test3 compatibility boundary after the main bottom-bar implementation is restored.
// The test3 feed-motion APIs belonged to the removed TikTok/SiriAI extension. They
// deliberately report an inactive feed-motion engine and never claim to consume a
// gesture. Instagram Dock has its own DKInstagramDock* API and is not routed here.

#import "DKGlassTabBar.h"
#import <UIKit/UIKit.h>
#import <math.h>

BOOL DKGlassTabBarUsesMatte(void) { return NO; }
BOOL DKGlassTabBarUsesPinkMistGlass(void) { return NO; }
BOOL DKGlassTabBarUsesSakuraSelected(void) { return NO; }

BOOL DKGlassTabBarFeedCompact(void) { return NO; }
BOOL DKGlassTabBarFeedReady(void) { return NO; }
CGFloat DKGlassTabBarCurrentFeedShown(void) { return 0.0; }
BOOL DKGlassTabBarFeedMotionBusy(void) { return NO; }
void DKGlassTabBarSetFeedPaging(__unused UITableView *table, __unused BOOL paging) {}
BOOL DKGlassTabBarFeedLineIsHidden(void) { return NO; }
void DKGlassTabBarSyncSiriaiLineFade(__unused BOOL fading) {}
BOOL DKGlassTabBarFeedIsCovered(__unused UIViewController *page) { return NO; }
CGRect DKGlassTabBarFeedDockFrame(__unused UIViewController *page) { return CGRectNull; }
CGFloat DKGlassTabBarCurrentMacroDockTopInWindow(__unused UIWindow *window) { return NAN; }
CGFloat DKGlassTabBarFallbackMacroDockTopInWindow(__unused UIWindow *window) { return NAN; }

BOOL DKGlassTabBarBeginFeedDrag(__unused CGPoint originInWindow, BOOL *caughtMotion) {
    if (caughtMotion) *caughtMotion = NO;
    return NO;
}
void DKGlassTabBarUpdateFeedDragMotion(__unused CGFloat target, __unused CGFloat translationY,
                                      __unused CGFloat velocityY, __unused CGFloat windowX,
                                      __unused NSTimeInterval timestamp) {}
void DKGlassTabBarUpdateFeedDragMotion2D(__unused CGFloat target, __unused CGFloat translationX,
                                         __unused CGFloat translationY, __unused CGFloat velocityX,
                                         __unused CGFloat velocityY, __unused CGPoint windowPoint,
                                         __unused NSTimeInterval timestamp) {}
void DKGlassTabBarEndFeedDrag(__unused BOOL compact, __unused CGFloat velocityY,
                              __unused BOOL cancelReturn) {}
void DKGlassTabBarEndFeedDrag2D(__unused BOOL compact, __unused CGFloat velocityX,
                                __unused CGFloat velocityY, __unused BOOL cancelReturn) {}
void DKGlassTabBarSetFeedCompact(__unused BOOL compact, __unused BOOL animated) {}
void DKGlassTabBarReconcileFeedIdle(__unused BOOL hasActivePan) {}
BOOL DKGlassTabBarFeedAllowsHit(__unused UIView *bar, __unused CGPoint point) { return YES; }
