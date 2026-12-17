//
//  DKInsMoreMenuProbe.h
//  DYKiller / ins7probe
//
//  更多菜单探针：只记录原生菜单结构，不隐藏、不覆盖、不拦截点击。
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

#ifdef __cplusplus
extern "C" {
#endif

/// 扫描 root 是否为他人主页「···」原生菜单（菜单文字命中 >=3 项）；
/// 命中则把结构日志追加保存（内存 + NSUserDefaults 最近一份）并返回 YES。
/// entry 为入口标识（present / sheetWillAppear / sheetDidAppear / sheetLayout / popover）。
/// presented/presenter 可空，present 入口时传入记录呈现路径。
BOOL DKInsMoreMenuProbeScan(UIView *root, NSString *entry,
                            UIViewController *_Nullable presented,
                            UIViewController *_Nullable presenter);

/// 设置页「复制菜单探针日志」动作：复制最近一份日志到剪贴板并 toast；
/// 无日志时 toast 提示先去他人主页点一次「···」。
void DKInsMoreMenuProbeCopyLog(UIViewController *_Nullable presenter);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END
