// 作品分享面板精简已停用：Hook 不注册，功能按钮完全走抖音原生。
// test3：分享/长按面板恢复抖音原生，本模块 Hook 不再注册（旧偏好值也不生效）。
#import "DouyinHeaders.h"
#import "DKShareMenu.h"
#import <objc/runtime.h>

static char kDKShareMenuWorkContextKey;

%group DKShareMenuCleanHooks
%hook AWESharePanelFunctionsDataManager

- (void)fetchSharePanelFunctionConfigWithScene:(id)scene shareContext:(AWEShareContext *)context
                         customConfiguration:(id)configuration shareView:(id)shareView {
    BOOL work = [context respondsToSelector:@selector(aweme)] && context.aweme != nil;
    objc_setAssociatedObject(self, &kDKShareMenuWorkContextKey, @(work), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig;
}

- (void)setDataSource:(NSArray *)dataSource {
    if ([objc_getAssociatedObject(self, &kDKShareMenuWorkContextKey) boolValue]) {
        dataSource = DKShareMenuFilter(dataSource);
    }
    %orig(dataSource);
}

%end
%end

%ctor {
    if (NO) %init(DKShareMenuCleanHooks); // test3 native panels: never installed
}
