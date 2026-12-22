// DKHideMiniApps.xm — 隐藏左侧栏「常用小程序」模块：记录其 indexPath，尺寸归零不留空位。
// 参考 main 分支实现：在容器 layoutSubviews 时直接隐藏 cell，并持久记住 indexPath，
// 即使侧栏模型刷新重建列表，后续排版也能从一开始就返回零高度，避免先展开再收缩的闪动。

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DKDrawerClean.h"
#import <objc/runtime.h>

static NSIndexPath *DKMiniAppsIndexPath;
static char kDKMiniAppsCellHidden;
static char kDKMiniAppsCellOrigHidden;

static BOOL DKMiniAppsHidden(void) {
    return DKPrefBool(DKKeySideBarHideMiniApps) || DKPrefBool(DKDrawerKey(NO, @"常用小程序"));
}

static void DKMiniAppsApplyCell(id object) {
    UIView *cell = object;
    if (!cell) return;
    if (DKMiniAppsHidden()) {
        if (!objc_getAssociatedObject(cell, &kDKMiniAppsCellHidden)) {
            objc_setAssociatedObject(cell, &kDKMiniAppsCellOrigHidden, @(cell.hidden),
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(cell, &kDKMiniAppsCellHidden, @YES,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (!cell.hidden) cell.hidden = YES;
    } else if (objc_getAssociatedObject(cell, &kDKMiniAppsCellHidden)) {
        NSNumber *orig = objc_getAssociatedObject(cell, &kDKMiniAppsCellOrigHidden);
        cell.hidden = orig ? orig.boolValue : NO;
        objc_setAssociatedObject(cell, &kDKMiniAppsCellHidden, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(cell, &kDKMiniAppsCellOrigHidden, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

%hook AWELeftSideBarRecentVisitAppContainerView

- (void)layoutSubviews {
    %orig;
    UIView *cell = (UIView *)self;
    while (cell && ![cell isKindOfClass:UICollectionViewCell.class]) cell = cell.superview;
    if (!cell) return;
    UIView *v = cell.superview;
    while (v && ![v isKindOfClass:UICollectionView.class]) v = v.superview;
    if (v) {
        NSIndexPath *ip = [(UICollectionView *)v indexPathForCell:(UICollectionViewCell *)cell];
        if (ip && ![ip isEqual:DKMiniAppsIndexPath]) {
            DKMiniAppsIndexPath = ip;
            if (DKMiniAppsHidden())
                [((UICollectionView *)v).collectionViewLayout invalidateLayout];
        }
    }
    DKMiniAppsApplyCell(cell);
}

%end

%hook AWELeftSideBarViewController

- (CGSize)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout *)layout sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    if (DKMiniAppsHidden() && DKMiniAppsIndexPath && [indexPath isEqual:DKMiniAppsIndexPath])
        return CGSizeZero;
    return %orig;
}

%end
