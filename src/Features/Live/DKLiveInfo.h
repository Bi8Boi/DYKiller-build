//
//  DKLiveInfo.h
//  DYKiller / DYveil
//
//  直播信息公共接口：房间字段读取、液态玻璃胶囊与刷新入口。
//

#ifndef DKLiveInfo_h
#define DKLiveInfo_h

#import <UIKit/UIKit.h>

BOOL DKLiveInfoViewersEnabled(void);
BOOL DKLiveInfoCardDurationEnabled(void);
BOOL DKLiveInfoDurationEnabled(void);
BOOL DKLiveInfoAnyCardEnabled(void);
BOOL DKLiveInfoAnyInRoomEnabled(void);

NSInteger DKLiveInfoInteger(NSString *key, NSInteger fallback);
NSInteger DKLiveInfoCountFormat(void);
NSInteger DKLiveInfoGlassStyle(void);
NSInteger DKLiveInfoRefreshInterval(void);

id DKLiveInfoValue(id object, NSString *key);
id DKLiveInfoRoomFrom(id object, NSUInteger depth);
NSString *DKLiveInfoRoomIdentifier(id room);
double DKLiveInfoRoomStart(id room, NSString *roomID, NSUInteger depth);
long long DKLiveInfoViewerCount(id room, NSUInteger depth);
BOOL DKLiveInfoRoomAPIAvailable(Class cls);
NSString *DKLiveInfoCountLabel(long long count);
NSString *DKLiveInfoElapsedLabel(double start);

void DKLiveInfoRefreshAll(void);
void DKLivePreviewRefreshAll(void);
void DKLiveInfoInstallHooks(void);
void DKLiveInfoResetPositions(void);
void DKLivePreviewResetPositions(void);
void DKLiveInfoShowToast(UIViewController *owner, NSString *title);

/// 单颗液态玻璃胶囊（彩色圆点 + 文本）。
@interface DKLiveGlassPillView : UIView
@property (nonatomic, strong) UIView *dotView;
@property (nonatomic, strong) UILabel *label;
@property (nonatomic, strong) UIVisualEffectView *effectView;
@property (nonatomic, strong) UIView *tintView;
@property (nonatomic, copy) NSString *text;
- (instancetype)initWithDotColor:(UIColor *)dotColor;
- (void)applyStyle;
@end

/// 直播信息浮层：开播时长胶囊 + 在线人数胶囊（上下排列）。
@interface DKLiveInfoOverlayView : UIView
@property (nonatomic, strong) DKLiveGlassPillView *durationPill;
@property (nonatomic, strong) DKLiveGlassPillView *viewerPill;
@property (nonatomic, copy) NSString *durationText;
@property (nonatomic, copy) NSString *viewerText;
- (void)applyStyle;
- (void)updateTexts;
@end

#endif
