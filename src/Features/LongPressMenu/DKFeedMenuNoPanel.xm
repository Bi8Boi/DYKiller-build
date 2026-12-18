//
//  DKFeedMenuNoPanel.xm
//  长按菜单：长按作品不弹出长按面板。
//
//  实现：
//   - 推荐页等播放页、主页作品格、搜索结果、私信作品等长按入口在弹面板前都问
//     -[AWELongPressPanelManager shouldShowPanelWhenUserDidLongPressWithModel:referString:scene:]，
//     返回 NO 时不弹面板；两参数版本转调这一个。开关开启时返回 NO。
//   - iPad 播放页的「更多」按钮用同一判定决定显示与弹出，开关开启时一并不显示。
//   - 屏幕两侧长按倍速是另一个手势，不经过这个判定。
//

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKLongPressMenu.h"
#import "DKSettings.h"
#import "DKUtils.h"

static BOOL gFeedMenuNoPanelTempBypass = NO;

void DKFeedMenuNoPanelSetTemporaryBypass(BOOL bypass) {
    gFeedMenuNoPanelTempBypass = bypass;
}

BOOL DKFeedMenuNoPanelIsTemporarilyBypassed(void) {
    return gFeedMenuNoPanelTempBypass;
}

%group DKFeedMenuNoPanelHooks

%hook AWELongPressPanelManager

- (BOOL)shouldShowPanelWhenUserDidLongPressWithModel:(id)model referString:(id)referString scene:(id)scene {
    return (DKPrefBool(DKKeyFeedMenuNoPanel) && !gFeedMenuNoPanelTempBypass) ? NO : %orig;
}

%end

%end

// test3：分享/长按面板恢复抖音原生，本模块 Hook 不再注册（旧偏好值也不生效）。
%ctor {
    if (NO) %init(DKFeedMenuNoPanelHooks); // test3 native panels: never installed
    // 不注册设置、不安装 Hook，长按恒弹出抖音原生面板；临时放行函数保留给 INS 更多菜单。
}
