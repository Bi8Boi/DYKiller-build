//
//  DKTopBarHideIndicator.xm
//  功能：隐藏首页顶部频道名称下方的白色横线指示条（AWEFeedMultiTabSelectedContainerView）。
//

#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import <objc/runtime.h>
#import <UIKit/UIKit.h>

static char kDKTopBarIndicatorOriginalHidden;
static NSHashTable<UIView *> *gDKTopBarIndicatorViews;

static void DKTopBarHideIndicatorApply(id object) {
    UIView *view = object;
    if (!view) return;
    if (!gDKTopBarIndicatorViews) gDKTopBarIndicatorViews = [NSHashTable weakObjectsHashTable];
    [gDKTopBarIndicatorViews addObject:view];
    BOOL hide = DKPrefBool(DKKeyTopBarHideIndicator);
    if (hide) {
        if (!objc_getAssociatedObject(view, &kDKTopBarIndicatorOriginalHidden)) {
            objc_setAssociatedObject(view, &kDKTopBarIndicatorOriginalHidden, @(view.hidden),
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (!view.hidden) view.hidden = YES;
    } else {
        NSNumber *original = objc_getAssociatedObject(view, &kDKTopBarIndicatorOriginalHidden);
        if (original) {
            view.hidden = original.boolValue;
            objc_setAssociatedObject(view, &kDKTopBarIndicatorOriginalHidden, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
}

static void DKTopBarHideIndicatorRefresh(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKTopBarHideIndicatorRefresh(); });
        return;
    }
    for (UIView *view in gDKTopBarIndicatorViews.allObjects) DKTopBarHideIndicatorApply(view);
}

%group DKTopBarHideIndicatorHooks

%hook AWEFeedMultiTabSelectedContainerView
- (void)layoutSubviews {
    %orig;
    DKTopBarHideIndicatorApply(self);
}
- (void)didMoveToWindow {
    %orig;
    DKTopBarHideIndicatorApply(self);
}
- (void)updateDisplayInfoWithItem:(id)item andRatio:(double)ratio {
    %orig;
    DKTopBarHideIndicatorApply(self);
}
%end

%end

%ctor {
    DKSettingsRegister(DKKeyTopBarHideIndicator, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyTopBarHideIndicator, @"隐藏顶部频道指示线",
            @"隐藏首页顶部频道名称下方的白色横线指示条。");
        DKSettingsOnChange(item, ^{ DKTopBarHideIndicatorRefresh(); });
        return item;
    });
    if (NSClassFromString(@"AWEFeedMultiTabSelectedContainerView")) {
        %init(DKTopBarHideIndicatorHooks);
    }
}
