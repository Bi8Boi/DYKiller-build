// DKProfilePublishInfo.h — 主页作品的发布时间 / 地区与双列卡片高度的刷新入口。
#import <Foundation/Foundation.h>

@class UIView;

#ifdef __cplusplus
extern "C" {
#endif

/// 刷新主页作品的发布时间、地区与双列卡片高度。
void DKProfilePublishInfoRefresh(void);

#ifdef __cplusplus
}
#endif

#ifdef __cplusplus
extern "C" {
#endif
// 提纯自 DYe 2.6.8 的增量声明（实现见 DKInstagramPurifiedStubs.m）
void DKProfileEnsureVisibleWorkCoversInView(UIView *profileView);
NSString *DKProfileLatestVisibleWorkLocation(UIView *profileView);
#ifdef __cplusplus
}
#endif
