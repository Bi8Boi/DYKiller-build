//
//  DKMessageSkin.h
//  DYKiller / DYveil
//
//  消息页美化：壁纸背景、顶部玻璃「消息」胶囊、筛选胶囊与分组玻璃卡片。
//  设置页与消息页 Hook 共用。
//

#ifndef DKMessageSkin_h
#define DKMessageSkin_h

#import <UIKit/UIKit.h>

#ifdef __cplusplus
extern "C" {
#endif

/// 壁纸或样式变化后广播（主线程）。
extern NSString *const DKMessageSkinDidChangeNotification;

/// 消息页背景图路径（应用 Caches/DYKiller/message-skin-wallpaper.jpg）；不存在返回 nil。
NSString *DKMessageSkinWallpaperPath(void);
BOOL DKMessageSkinHasWallpaper(void);
/// 保存 / 清除消息页背景图（主线程调用；保存后自动广播刷新）。
void DKMessageSkinSaveWallpaper(UIImage *image);
void DKMessageSkinClearWallpaper(void);
/// 让所有消息页重新套用当前设置。
void DKMessageSkinRefresh(void);
/// 诊断：壁纸、页面状态与前几条原生会话的解析结果。
NSString *DKMessageSkinStatus(void);

#ifdef __cplusplus
}
#endif

/// 会话条目（从原生消息列表模型转换而来）。
@interface DKMessageSkinItem : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *subtitle;
@property (nonatomic, copy) NSString *timeText;
@property (nonatomic, copy) NSString *avatarURL;
@property (nonatomic, copy) NSString *placeholderText;
@property (nonatomic) NSInteger unreadCount;
@property (nonatomic) BOOL hasUnreadDot;
@property (nonatomic) BOOL isPinned;
@property (nonatomic) BOOL isMuted;
/// 0 好友 / 1 群聊 / 2 系统通知
@property (nonatomic) NSInteger category;
@property (nonatomic, strong) NSIndexPath *nativeIndexPath;
/// 对应的原生会话模型（用于触发原生会话长按菜单）。
@property (nonatomic, strong) id nativeModel;
@end

/// 分组卡片数据。
@interface DKMessageSkinSection : NSObject
@property (nonatomic, copy) NSString *identifier;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *symbolName;
@property (nonatomic, copy) NSArray<DKMessageSkinItem *> *items;
@property (nonatomic, readonly) NSInteger totalUnreadCount;
@property (nonatomic, readonly) BOOL hasMutedUnreadDot;
@end

@interface DKMessageSkinView : UIView
@property (nonatomic, copy) NSArray<DKMessageSkinSection *> *sections;
@property (nonatomic, copy) void (^onSelectItem)(DKMessageSkinItem *item);
/// 长按会话行（point 为窗口坐标），用于弹出原生长按菜单。
@property (nonatomic, copy) void (^onLongPressItem)(DKMessageSkinItem *item, CGPoint pointInWindow);
/// 0 全部 / 1 未读 / 2 置顶 / 3 群聊
@property (nonatomic) NSInteger filterIndex;
- (void)reloadWithSections:(NSArray<DKMessageSkinSection *> *)sections;
- (void)refreshAppearance;
@end

/// 顶部「消息」玻璃胶囊。
@interface DKMessageSkinCapsuleView : UIView
@property (nonatomic, strong, readonly) UILabel *titleLabel;
- (void)refreshAppearance;
@end

/// 壁纸背景（无壁纸时使用深色渐变）+ 压暗层。
@interface DKMessageSkinBackdropView : UIView
@property (nonatomic) CGFloat dimAlpha;
@property (nonatomic, strong, readonly) UIImageView *imageView;
- (void)setWallpaperImage:(UIImage *)image;
- (void)refreshAppearance;
@end

#endif /* DKMessageSkin_h */
