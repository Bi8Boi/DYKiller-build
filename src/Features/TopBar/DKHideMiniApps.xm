// DKHideMiniApps.xm — 隐藏左侧栏「常用小程序」模块：记录其 indexPath，尺寸归零不留空位。

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKUtils.h"

static NSIndexPath *DKMiniAppsIndexPath;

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
            if (DKPrefBool(DKKeySideBarHideMiniApps))
                [((UICollectionView *)v).collectionViewLayout invalidateLayout];
        }
    }
    cell.hidden = DKPrefBool(DKKeySideBarHideMiniApps);
}

%end

%hook AWELeftSideBarViewController

- (CGSize)collectionView:(UICollectionView *)collectionView layout:(UICollectionViewLayout *)layout sizeForItemAtIndexPath:(NSIndexPath *)indexPath {
    CGSize size = %orig;
    if (DKPrefBool(DKKeySideBarHideMiniApps) && DKMiniAppsIndexPath && [indexPath isEqual:DKMiniAppsIndexPath])
        size.height = 0;
    return size;
}

%end
