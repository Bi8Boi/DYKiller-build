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
static char kDKTopBarIndicatorSubViewOriginalHidden;
static NSHashTable<UIView *> *gDKTopBarIndicatorViews;
static NSHashTable<UIView *> *gDKTopBarIndicatorSubViews;

static void DKTopBarHideIndicatorApplySubviews(id object) {
    UIView *container = object;
    if (!container) return;
    if (!gDKTopBarIndicatorSubViews) gDKTopBarIndicatorSubViews = [NSHashTable weakObjectsHashTable];
    NSMutableArray<UIView *> *targets = [NSMutableArray arrayWithArray:container.subviews];
    for (NSString *key in @[@"selectedLineView", @"selectedImageContainerView"]) {
        @try {
            id value = [container valueForKey:key];
            if ([value isKindOfClass:UIView.class] && ![targets containsObject:value]) [targets addObject:value];
        } @catch (__unused NSException *exception) {}
    }
    BOOL hide = DKPrefBool(DKKeyTopBarHideIndicator);
    for (UIView *subview in targets) {
        if (!subview) continue;
        [gDKTopBarIndicatorSubViews addObject:subview];
        if (hide) {
            if (!objc_getAssociatedObject(subview, &kDKTopBarIndicatorSubViewOriginalHidden)) {
                objc_setAssociatedObject(subview, &kDKTopBarIndicatorSubViewOriginalHidden, @(subview.hidden),
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            if (!subview.hidden) subview.hidden = YES;
        } else {
            NSNumber *original = objc_getAssociatedObject(subview, &kDKTopBarIndicatorSubViewOriginalHidden);
            if (original) {
                subview.hidden = original.boolValue;
                objc_setAssociatedObject(subview, &kDKTopBarIndicatorSubViewOriginalHidden, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
    }
}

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
        DKTopBarHideIndicatorApplySubviews(view);
    } else {
        NSNumber *original = objc_getAssociatedObject(view, &kDKTopBarIndicatorOriginalHidden);
        if (original) {
            view.hidden = original.boolValue;
            objc_setAssociatedObject(view, &kDKTopBarIndicatorOriginalHidden, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        DKTopBarHideIndicatorApplySubviews(view);
    }
}

static void DKTopBarHideIndicatorApplyToControl(id control) {
    if (!control) return;
    id container = nil;
    @try {
        container = [control valueForKey:@"selectedLineContainerView"];
    } @catch (__unused NSException *exception) {
        container = nil;
    }
    if (container) DKTopBarHideIndicatorApply(container);
}

static void DKTopBarHideIndicatorRefresh(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKTopBarHideIndicatorRefresh(); });
        return;
    }
    for (UIView *view in gDKTopBarIndicatorViews.allObjects) DKTopBarHideIndicatorApply(view);
    for (UIView *view in gDKTopBarIndicatorSubViews.allObjects) {
        BOOL hide = DKPrefBool(DKKeyTopBarHideIndicator);
        if (hide) {
            if (!view.hidden) view.hidden = YES;
        } else {
            NSNumber *original = objc_getAssociatedObject(view, &kDKTopBarIndicatorSubViewOriginalHidden);
            if (original) {
                view.hidden = original.boolValue;
                objc_setAssociatedObject(view, &kDKTopBarIndicatorSubViewOriginalHidden, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
    }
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
- (void)setHidden:(BOOL)hidden {
    if (DKPrefBool(DKKeyTopBarHideIndicator)) {
        if (!gDKTopBarIndicatorViews) gDKTopBarIndicatorViews = [NSHashTable weakObjectsHashTable];
        [gDKTopBarIndicatorViews addObject:(UIView *)self];
        if (!objc_getAssociatedObject(self, &kDKTopBarIndicatorOriginalHidden)) {
            objc_setAssociatedObject(self, &kDKTopBarIndicatorOriginalHidden, @(hidden),
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        %orig(YES);
        DKTopBarHideIndicatorApplySubviews(self);
    } else {
        %orig(hidden);
    }
}
- (void)setSelectedLineView:(id)view {
    %orig;
    if (view) DKTopBarHideIndicatorApplySubviews(self);
}
- (void)setSelectedImageContainerView:(id)view {
    %orig;
    if (view) DKTopBarHideIndicatorApplySubviews(self);
}
%end

%end

%group DKTopBarSegmentedControlHooks

%hook AWEFeedMultiTabSegmentedControl
- (void)layoutSubviews {
    %orig;
    DKTopBarHideIndicatorApplyToControl(self);
}
- (void)didMoveToWindow {
    %orig;
    DKTopBarHideIndicatorApplyToControl(self);
}
- (void)updateSelectedContainerViewWithItem:(id)item {
    %orig;
    DKTopBarHideIndicatorApplyToControl(self);
}
- (void)layoutSelectedLineViewWithIndex:(long long)index {
    %orig;
    DKTopBarHideIndicatorApplyToControl(self);
}
- (void)forceLayout {
    %orig;
    DKTopBarHideIndicatorApplyToControl(self);
}
- (void)setSelectedIndex:(long long)index {
    %orig;
    DKTopBarHideIndicatorApplyToControl(self);
}
- (void)setSelectedIndex:(long long)index animated:(BOOL)animated {
    %orig;
    DKTopBarHideIndicatorApplyToControl(self);
}
- (void)hpUpdateSelectedIndex:(long long)index animated:(BOOL)animated tapped:(BOOL)tapped isByUser:(BOOL)isByUser {
    %orig;
    DKTopBarHideIndicatorApplyToControl(self);
}
- (void)updateSelectedLineWhenSlidingDidScroll:(id)scrollView isFigureDragging:(BOOL)dragging {
    %orig;
    DKTopBarHideIndicatorApplyToControl(self);
}
- (void)reloadTopTabItems:(id)items selectedIndex:(long long)index {
    %orig;
    DKTopBarHideIndicatorApplyToControl(self);
}
- (void)tab:(id)tab changeToSelected:(BOOL)selected animated:(BOOL)animated index:(long long)index {
    %orig;
    DKTopBarHideIndicatorApplyToControl(self);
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
    if (NSClassFromString(@"AWEFeedMultiTabSegmentedControl")) {
        %init(DKTopBarSegmentedControlHooks);
    }
}
