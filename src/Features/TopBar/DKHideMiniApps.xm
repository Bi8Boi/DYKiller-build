// DKHideMiniApps.xm — 隐藏左侧栏「常用小程序」模块（RecentVisitApp 容器所在 cell）。

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKUtils.h"

%hook AWELeftSideBarRecentVisitAppContainerView

- (void)layoutSubviews {
    %orig;
    if (!DKPrefBool(DKKeySideBarHideMiniApps)) return;
    UIView *cell = (UIView *)self;
    while (cell && ![cell isKindOfClass:UICollectionViewCell.class]) cell = cell.superview;
    if (!cell) return;
    cell.hidden = YES;
    CGRect frame = cell.frame;
    if (frame.size.height > 0) {
        frame.size.height = 0;
        cell.frame = frame;
    }
}

%end
