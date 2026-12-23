//
//  DKMessageSkin.xm
//  DYKiller / DYveil
//
//  消息页美化：在原生消息列表上方叠加壁纸 + 玻璃胶囊 + 筛选胶囊 + 分组卡片。
//  数据从原生会话列表模型转换；点击卡片行时转交原生 tableView 的选中代理打开会话。
//

#import "DKMessageSkin.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DouyinHeaders.h"

#import <objc/message.h>
#import <objc/runtime.h>
#import <math.h>

NSString *const DKMessageSkinDidChangeNotification = @"DKMessageSkinDidChangeNotification";

static char kDKMsgSkinStateKey;
static NSHashTable<UIViewController *> *gDKMsgSkinVCs;

#pragma mark - 壁纸存取

static NSString *DKMsgSkinWallpaperFilePath(void) {
    NSString *support = NSSearchPathForDirectoriesInDomains(NSApplicationSupportDirectory, NSUserDomainMask, YES).firstObject;
    return support ? [support stringByAppendingPathComponent:@"DYKiller/message-skin-wallpaper.jpg"] : nil;
}

static NSString *DKMsgSkinLegacyWallpaperFilePath(void) {
    NSString *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
    return caches ? [caches stringByAppendingPathComponent:@"DYKiller/message-skin-wallpaper.jpg"] : nil;
}

NSString *DKMessageSkinWallpaperPath(void) {
    NSFileManager *manager = NSFileManager.defaultManager;
    NSString *path = DKMsgSkinWallpaperFilePath();
    if (path.length && [manager fileExistsAtPath:path]) return path;
    // 旧版本保存在 Caches（可能被系统清理）；首次读取时迁移到 Application Support。
    NSString *legacy = DKMsgSkinLegacyWallpaperFilePath();
    if (legacy.length && [manager fileExistsAtPath:legacy]) {
        if (path.length) {
            [manager createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES attributes:nil error:NULL];
            if ([manager copyItemAtPath:legacy toPath:path error:NULL]) return path;
        }
        return legacy;
    }
    return nil;
}

BOOL DKMessageSkinHasWallpaper(void) {
    return DKMessageSkinWallpaperPath() != nil;
}

void DKMessageSkinSaveWallpaper(UIImage *image) {
    if (!image) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        CGSize size = image.size;
        CGFloat maxSide = 1800.0;
        CGFloat factor = MIN(1.0, maxSide / MAX(size.width, size.height));
        UIImage *target = image;
        if (factor < 0.999 && size.width > 0 && size.height > 0) {
            CGSize scaled = CGSizeMake(MAX(1.0, round(size.width * factor)), MAX(1.0, round(size.height * factor)));
            UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
            format.scale = 1.0;
            format.opaque = YES;
            UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:scaled format:format];
            target = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
                [image drawInRect:CGRectMake(0.0, 0.0, scaled.width, scaled.height)];
                (void)context;
            }];
        }
        NSData *data = UIImageJPEGRepresentation(target, 0.86);
        NSString *path = DKMsgSkinWallpaperFilePath();
        BOOL ok = NO;
        if (data.length && path.length) {
            [NSFileManager.defaultManager createDirectoryAtPath:path.stringByDeletingLastPathComponent
                                   withIntermediateDirectories:YES attributes:nil error:NULL];
            ok = [data writeToFile:path atomically:YES];
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!ok) return;
            DKInvalidatePreferences();
            [NSNotificationCenter.defaultCenter postNotificationName:DKMessageSkinDidChangeNotification object:nil];
            DKMessageSkinRefresh();
        });
    });
}

void DKMessageSkinClearWallpaper(void) {
    NSString *path = DKMsgSkinWallpaperFilePath();
    if (path.length) [NSFileManager.defaultManager removeItemAtPath:path error:NULL];
    DKInvalidatePreferences();
    [NSNotificationCenter.defaultCenter postNotificationName:DKMessageSkinDidChangeNotification object:nil];
    DKMessageSkinRefresh();
}

#pragma mark - 状态

@interface DKMessageSkinState : NSObject
@property (nonatomic, weak) UIViewController *vc;
@property (nonatomic, weak) UITableView *table;
@property (nonatomic) CGFloat tableAlpha;
@property (nonatomic) BOOL tableHidden;
@property (nonatomic) BOOL tableUserInteraction;
@property (nonatomic, strong) DKMessageSkinBackdropView *backdrop;
@property (nonatomic, strong) DKMessageSkinBackdropView *navBackdrop;
@property (nonatomic, weak) UIView *navBackdropHost;
@property (nonatomic, weak) UIView *styledNavBar;
@property (nonatomic, strong) id styledNavBarSavedBg;
@property (nonatomic) BOOL styledNavBarBgSaved;
@property (nonatomic, strong) DKMessageSkinView *skinView;
@property (nonatomic, strong) DKMessageSkinCapsuleView *capsule;
@property (nonatomic, strong) NSMutableArray<UIView *> *hiddenViews;
@property (nonatomic) BOOL active;
@end

@implementation DKMessageSkinState
@end

#pragma mark - 原生对象读取

static id DKMsgSafeValue(id object, NSArray<NSString *> *keys) {
    if (!object) return nil;
    for (NSString *key in keys) {
        if (![object respondsToSelector:NSSelectorFromString(key)]) continue;
        @try {
            id value = [object valueForKey:key];
            if (value && value != NSNull.null) return value;
        } @catch (NSException *exception) {
        }
    }
    return nil;
}

static NSString *DKMsgTrimmed(id value) {
    if ([value isKindOfClass:NSAttributedString.class]) value = ((NSAttributedString *)value).string;
    if ([value isKindOfClass:NSNumber.class]) value = ((NSNumber *)value).stringValue;
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *text = [(NSString *)value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return text.length ? text : nil;
}

static NSString *DKMsgStringValue(id object, NSArray<NSString *> *keys) {
    id value = DKMsgSafeValue(object, keys);
    return DKMsgTrimmed(value);
}

static BOOL DKMsgBoolValue(id object, NSArray<NSString *> *keys, BOOL fallback) {
    id value = DKMsgSafeValue(object, keys);
    if ([value isKindOfClass:NSNumber.class]) return [(NSNumber *)value boolValue];
    if ([value isKindOfClass:NSString.class]) return [(NSString *)value boolValue];
    return fallback;
}

static NSInteger DKMsgIntegerValue(id object, NSArray<NSString *> *keys, NSInteger fallback) {
    id value = DKMsgSafeValue(object, keys);
    if ([value respondsToSelector:@selector(integerValue)]) return [value integerValue];
    return fallback;
}

// 原生头像可能是字符串、NSURL、字符串数组或 AWEURLModel（originURLList / URLList / urlList）。
static NSString *DKMsgURLString(id value, NSUInteger depth) {
    if (!value || depth > 4) return nil;
    if ([value isKindOfClass:NSString.class]) {
        NSString *text = [(NSString *)value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        return [text hasPrefix:@"http"] ? text : nil;
    }
    if ([value isKindOfClass:NSURL.class]) return ((NSURL *)value).absoluteString;
    if ([value isKindOfClass:NSArray.class]) {
        for (id item in (NSArray *)value) {
            NSString *url = DKMsgURLString(item, depth + 1);
            if (url.length) return url;
        }
        return nil;
    }
    if ([value isKindOfClass:NSDictionary.class]) {
        NSDictionary *dictionary = (NSDictionary *)value;
        for (NSString *key in @[ @"urlList", @"URLList", @"originURLList", @"url", @"uri" ]) {
            NSString *url = DKMsgURLString(dictionary[key], depth + 1);
            if (url.length) return url;
        }
        return nil;
    }
    for (NSString *key in @[ @"originURLList", @"URLList", @"urlList", @"urls", @"url", @"uri" ]) {
        id nested = DKMsgSafeValue(value, @[key]);
        NSString *url = DKMsgURLString(nested, depth + 1);
        if (url.length) return url;
    }
    return nil;
}

static NSString *DKMsgAvatarURL(id model, id element, id peer) {
    NSArray<NSString *> *modelKeys = @[ @"avatarURLModel", @"avatarIconURLModel", @"secondaryAvatarURLModel",
                                        @"avatarThumb", @"avatarMedium", @"avatarLarge", @"avatarURL", @"avatarUrl",
                                        @"avatarUri", @"headImageUrl", @"avatar", @"avatarForKVO", @"liveCustomServiceConAvatar" ];
    NSString *url = DKMsgURLString(DKMsgSafeValue(model, modelKeys), 0);
    if (url.length) return url;
    url = DKMsgURLString(DKMsgSafeValue(element, modelKeys), 0);
    if (url.length) return url;
    if (peer) {
        url = DKMsgURLString(DKMsgSafeValue(peer, modelKeys), 0);
        if (url.length) return url;
    }
    return nil;
}

static NSArray *DKMsgFlatten(id value) {
    if (![value isKindOfClass:NSArray.class]) return @[];
    NSMutableArray *out = [NSMutableArray array];
    for (id item in (NSArray *)value) {
        if ([item isKindOfClass:NSArray.class]) [out addObjectsFromArray:item];
        else if (item && item != NSNull.null) [out addObject:item];
    }
    return out;
}

static NSArray *DKMsgRawModels(UIViewController *vc, UITableView *table) {
    NSMutableArray *holders = [NSMutableArray array];
    if (vc) [holders addObject:vc];
    id controller = DKMsgSafeValue(vc, @[@"chatListDataController", @"dataController", @"listDataController",
                                         @"chatDataSource", @"chatListDataSource", @"viewModel", @"dataManager"]);
    if (controller) [holders addObject:controller];
    if (table.dataSource) [holders addObject:table.dataSource];
    if (table.delegate) [holders addObject:table.delegate];
    NSArray<NSString *> *keys = @[@"chatList", @"chatArray", @"cellViewModels", @"viewModels", @"dataArray", @"models",
                                  @"chats", @"sectionDataArray", @"allChats", @"conversations", @"recentChats", @"dataList", @"items"];
    for (id holder in holders) {
        for (NSString *key in keys) {
            id value = DKMsgSafeValue(holder, @[key]);
            NSArray *flat = DKMsgFlatten(value);
            if (flat.count) return flat;
        }
    }
    // 兜底：只取当前可见单元格对应的会话模型。
    NSMutableArray *visible = [NSMutableArray array];
    for (UITableViewCell *cell in table.visibleCells) {
        id viewModel = DKMsgSafeValue(cell, @[@"cellViewModel", @"viewModel"]);
        id chat = viewModel ? (DKMsgSafeValue(viewModel, @[@"chat", @"model"]) ?: viewModel) : nil;
        if (chat) [visible addObject:chat];
    }
    return visible;
}

static NSString *DKMsgFormatDate(NSDate *date) {
    if (![date isKindOfClass:NSDate.class]) return @"";
    NSCalendar *calendar = NSCalendar.currentCalendar;
    if ([calendar isDateInToday:date]) {
        static NSDateFormatter *timeFormatter;
        static dispatch_once_t once;
        dispatch_once(&once, ^{
            timeFormatter = [NSDateFormatter new];
            timeFormatter.locale = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
            timeFormatter.timeZone = NSTimeZone.localTimeZone;
            timeFormatter.dateFormat = @"HH:mm";
        });
        return [timeFormatter stringFromDate:date];
    }
    if ([calendar isDateInYesterday:date]) return @"昨天";
    static NSDateFormatter *dayFormatter, *fullFormatter;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        dayFormatter = [NSDateFormatter new];
        dayFormatter.locale = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
        dayFormatter.timeZone = NSTimeZone.localTimeZone;
        dayFormatter.dateFormat = @"MM-dd";
        fullFormatter = [NSDateFormatter new];
        fullFormatter.locale = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
        fullFormatter.timeZone = NSTimeZone.localTimeZone;
        fullFormatter.dateFormat = @"yyyy-MM-dd";
    });
    NSInteger year = [calendar component:NSCalendarUnitYear fromDate:date];
    NSInteger nowYear = [calendar component:NSCalendarUnitYear fromDate:[NSDate date]];
    return [year == nowYear ? dayFormatter : fullFormatter stringFromDate:date];
}

static DKMessageSkinItem *DKMsgConvertModel(id element, NSUInteger index) {
    if (!element) return nil;
    id chat = DKMsgSafeValue(element, @[@"chat", @"model"]);
    id model = chat ?: element;
    if (DKMsgBoolValue(model, @[@"isDeleted", @"deleted", @"isHidden", @"isHide", @"isRemoved", @"shouldHide"], NO)) return nil;
    if (model != element && DKMsgBoolValue(element, @[@"isDeleted", @"deleted", @"isHidden", @"isHide", @"isRemoved", @"shouldHide"], NO)) return nil;

    DKMessageSkinItem *item = [DKMessageSkinItem new];
    NSString *identifier = DKMsgStringValue(model, @[@"sessionId", @"trackSameChatIdentifier", @"groupID", @"identifier", @"conversationId"]);
    if (!identifier.length) identifier = DKMsgStringValue(element, @[@"identifier", @"sessionId"]);
    if (!identifier.length) identifier = [NSString stringWithFormat:@"chat_%lu", (unsigned long)index];
    item.identifier = identifier;

    id peer = DKMsgSafeValue(model, @[@"peerUser", @"user", @"chatUser", @"peerIMUser"]);
    NSString *title = DKMsgStringValue(model, @[@"name", @"groupName", @"nameForKVO", @"nickname", @"liveCustomServiceConName", @"displayName"]);
    if (!title.length && peer) title = DKMsgStringValue(peer, @[@"nickname", @"uniqueId", @"shortId"]);
    if (!title.length) title = DKMsgStringValue(element, @[@"title", @"name", @"nickname"]);
    item.title = title.length ? title : @"抖音会话";

    NSString *subtitle = DKMsgStringValue(model, @[@"displayText", @"displayAttributedText", @"hintOptDisplayText", @"dsMessageHint",
                                                    @"lastMessage", @"subtitle", @"previewText", @"messageText", @"content"]);
    if (!subtitle.length) subtitle = DKMsgStringValue(element, @[@"subtitle", @"displayText", @"lastMessage"]);
    item.subtitle = subtitle ?: @"";

    item.avatarURL = DKMsgAvatarURL(model, element, peer) ?: @"";
    item.placeholderText = item.title;

    id updateDate = DKMsgSafeValue(model, @[@"updateDate", @"lastMessageTime", @"updateTime", @"lastTime"]);
    if ([updateDate isKindOfClass:NSDate.class]) {
        item.timeText = DKMsgFormatDate(updateDate);
    } else if ([updateDate respondsToSelector:@selector(doubleValue)] && [updateDate doubleValue] > 0) {
        double seconds = [updateDate doubleValue];
        if (seconds > 1e11) seconds /= 1000.0;
        item.timeText = DKMsgFormatDate([NSDate dateWithTimeIntervalSince1970:seconds]);
    } else {
        item.timeText = @"";
    }

    NSInteger unread = DKMsgIntegerValue(model, @[@"unreadCount", @"realUnreadCount", @"chatCellDisplayUnreadCount", @"unread"], 0);
    if (unread <= 0) unread = DKMsgIntegerValue(element, @[@"unreadCount"], 0);
    item.unreadCount = MAX(0, unread);
    NSInteger dotUnread = DKMsgIntegerValue(model, @[@"dotUnreadCount", @"chatCellDisplayDotUnreadCount"], 0);
    item.hasUnreadDot = dotUnread > 0 || DKMsgBoolValue(model, @[@"hasUnreadDot", @"showUnreadDot"], NO);

    item.isPinned = DKMsgBoolValue(model, @[@"stickOnTop", @"isPinned", @"isStick", @"stick", @"isTop", @"pinned"], NO)
        || DKMsgBoolValue(element, @[@"isPinned", @"stickOnTop"], NO);
    item.isMuted = DKMsgBoolValue(model, @[@"isMute", @"mute", @"isMuted", @"shouldMute"], NO)
        || DKMsgBoolValue(element, @[@"isMute", @"isMuted"], NO);

    NSInteger type = DKMsgIntegerValue(model, @[@"type", @"conversationType"], 0);
    NSInteger participants = DKMsgIntegerValue(model, @[@"participantsCount", @"memberCount"], 0);
    // 抖音 41.5 实测：单聊 type=0 / participantsCount=2，群聊 type=100 / participantsCount>=3，
    // 旧判定 participants > 1 会把所有单聊都算成群聊。
    BOOL isGroup = (type == 2 || type == 100) || (participants > 2)
        || DKMsgBoolValue(model, @[@"isGroup", @"isGroupChat", @"isFansGroup", @"isLiveFansGroupOrContentCreatorFansGroup"], NO)
        || DKMsgBoolValue(element, @[@"isGroup", @"isGroupChat"], NO);

    BOOL isOfficialModel = [NSStringFromClass([model class]) containsString:@"OfficialChat"];
    BOOL isOfficial = isOfficialModel || type == 1000
        || DKMsgBoolValue(model, @[@"isOfficialAccount", @"shouldBeConsideredAsNoticeWhenSorting", @"isEcomBox",
                                    @"isEcomBoxSession", @"isHiHiBox", @"isHiHiBoxSession", @"isAuthorService",
                                    @"isFormatAssistant", @"isAIAssistantInIM", @"isOfficial"], NO);
    NSInteger boxType = DKMsgIntegerValue(model, @[@"boxType"], 0);
    NSString *roleTag = DKMsgStringValue(model, @[@"officialRoleTag"]);
    BOOL isSystem = isOfficial || boxType > 0 || roleTag.length > 0 || type == 1003
        || [item.title containsString:@"系统通知"] || [item.title containsString:@"服务通知"]
        || [item.title containsString:@"购物消息"] || [item.title containsString:@"团购消息"]
        || [item.title containsString:@"豆包"] || [item.title containsString:@"官方"] || [item.title containsString:@"助手"];
    item.category = isSystem ? 2 : (isGroup ? 1 : 0);
    item.nativeIndexPath = [NSIndexPath indexPathForRow:(NSInteger)index inSection:0];
    item.nativeModel = model;
    return item;
}

static DKMessageSkinSection *DKMsgMakeSection(NSString *identifier, NSString *title, NSString *symbol, NSArray *items) {
    DKMessageSkinSection *section = [DKMessageSkinSection new];
    section.identifier = identifier;
    section.title = title;
    section.symbolName = symbol;
    section.items = items;
    return section;
}

static NSArray<DKMessageSkinSection *> *DKMsgBuildSections(NSArray<DKMessageSkinItem *> *items) {
    NSMutableArray<DKMessageSkinItem *> *pinned = [NSMutableArray array];
    NSMutableArray<DKMessageSkinItem *> *friends = [NSMutableArray array];
    NSMutableArray<DKMessageSkinItem *> *groups = [NSMutableArray array];
    NSMutableArray<DKMessageSkinItem *> *system = [NSMutableArray array];
    for (DKMessageSkinItem *item in items) {
        if (item.isPinned) [pinned addObject:item];
        else if (item.category == 2) [system addObject:item];
        else if (item.category == 1) [groups addObject:item];
        else [friends addObject:item];
    }
    return @[
        DKMsgMakeSection(@"pinned", @"置顶会话", @"pin.fill", pinned),
        DKMsgMakeSection(@"friends", @"好友消息", @"person.fill", friends),
        DKMsgMakeSection(@"groups", @"群聊消息", @"person.2.fill", groups),
        DKMsgMakeSection(@"system", @"系统通知", @"bell.fill", system),
    ];
}

#pragma mark - 原生视图定位

static UITableView *DKMsgSkinFindTable(UIViewController *vc) {
    if (!vc.isViewLoaded) return nil;
    id candidate = DKMsgSafeValue(vc, @[@"tableView"]);
    if ([candidate isKindOfClass:UITableView.class]) return (UITableView *)candidate;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:vc.view];
    UITableView *fallback = nil;
    NSUInteger visited = 0;
    while (queue.count && visited < 500) {
        UIView *view = queue.firstObject;
        [queue removeObjectAtIndex:0];
        visited++;
        if ([view isKindOfClass:UITableView.class]) {
            NSString *className = NSStringFromClass(view.class);
            if ([className containsString:@"ChatTab"] || [className containsString:@"Message"]) return (UITableView *)view;
            if (!fallback) fallback = (UITableView *)view;
        }
        [queue addObjectsFromArray:view.subviews];
    }
    return fallback;
}

static UIView *DKMsgSkinFindNavBar(UIViewController *vc) {
    if (!vc) return nil;
    // 消息页的 AWENavigationBar 挂在祖先控制器（AWEIMMessageTabViewController）的 view 上，不在列表控制器 view 内。
    UIView *ancestor = vc.isViewLoaded ? vc.view.superview : nil;
    for (NSUInteger depth = 0; ancestor && depth < 8; depth++, ancestor = ancestor.superview) {
        for (UIView *subview in ancestor.subviews) {
            NSString *className = NSStringFromClass(subview.class);
            if ([className containsString:@"NavigationBar"] && CGRectGetHeight(subview.bounds) >= 40.0
                && !subview.hidden && subview.alpha > 0.01) return subview;
        }
    }
    UINavigationBar *bar = vc.navigationController.navigationBar;
    if (bar && bar.window && !bar.hidden && bar.alpha > 0.01) return bar;
    if (!vc.isViewLoaded) return nil;
    for (UIView *view in vc.view.subviews) {
        NSString *className = NSStringFromClass(view.class);
        if ([className containsString:@"NavigationBar"]) return view;
    }
    return nil;
}

static void DKMsgSkinHideNativeChrome(UIViewController *vc, DKMessageSkinState *state) {
    NSMutableArray<UIView *> *queue = [NSMutableArray array];
    if (vc.isViewLoaded) [queue addObject:vc.view];
    UIView *navBar = DKMsgSkinFindNavBar(vc);
    if (navBar && navBar != vc.view && navBar.superview != vc.view) [queue addObject:navBar];
    NSUInteger visited = 0;
    while (queue.count && visited < 800) {
        UIView *view = queue.firstObject;
        [queue removeObjectAtIndex:0];
        visited++;
        if (view == state.backdrop || view == state.skinView || view == state.capsule) continue;
        BOOL target = NO;
        if ([view isKindOfClass:UILabel.class] && [((UILabel *)view).text isEqualToString:@"消息"]) target = YES;
        if (target && !view.hidden) {
            view.hidden = YES;
            [state.hiddenViews addObject:view];
        }
        if (view.subviews.count) [queue addObjectsFromArray:view.subviews];
    }
}

static void DKMessageSkinLayout(id vcObject) {
    UIViewController *vc = (UIViewController *)vcObject;
    DKMessageSkinState *state = objc_getAssociatedObject(vc, &kDKMsgSkinStateKey);
    if (!state || !state.active || !vc.isViewLoaded) return;
    UIView *root = vc.view;
    CGRect bounds = root.bounds;
    state.backdrop.frame = bounds;
    if (state.navBackdrop && state.navBackdropHost) state.navBackdrop.frame = state.navBackdropHost.bounds;
    DKMsgSkinHideNativeChrome(vc, state);
    if (state.table) {
        state.table.alpha = 0.0;
        state.table.userInteractionEnabled = NO;
    }
    UIView *navBar = DKMsgSkinFindNavBar(vc);
    UIView *insOverlay = nil;
    if (navBar) {
        for (UIView *sub in navBar.subviews) {
            NSString *subClass = NSStringFromClass(sub.class);
            if (sub.tag == 918273 || [subClass containsString:@"DKInsMessagesNavOverlay"]) {
                insOverlay = sub;
                break;
            }
        }
    }
    if (navBar) {
        if (state.styledNavBar != navBar) {
            if (state.styledNavBar && state.styledNavBarBgSaved) {
                state.styledNavBar.backgroundColor = [state.styledNavBarSavedBg isKindOfClass:UIColor.class]
                    ? (UIColor *)state.styledNavBarSavedBg : nil;
            }
            state.styledNavBar = navBar;
            state.styledNavBarSavedBg = navBar.backgroundColor ?: [NSNull null];
            state.styledNavBarBgSaved = YES;
        }
        // 顶栏保持透明，让后面的壁纸透出来；INS 消息页覆盖层本身也改为透明底色。
        if (navBar.backgroundColor != nil && ![navBar.backgroundColor isEqual:UIColor.clearColor]) {
            navBar.backgroundColor = UIColor.clearColor;
        }
    }
    CGRect navRect = navBar ? [navBar convertRect:navBar.bounds toView:root] : CGRectZero;
    // 消息列表控制器的 view 通常已位于导航栏下方；找到祖先导航栏时按转换后的底边裁剪，找不到则从 0 开始。
    CGFloat navBottom = navBar ? MAX(0.0, CGRectGetMaxY(navRect)) : 0.0;
    if (insOverlay && !insOverlay.hidden) {
        // INS 搜索胶囊伸到导航栏下方，内容需要从覆盖层底边开始，避免筛选胶囊被它压住。
        CGRect overlayRect = [insOverlay convertRect:insOverlay.bounds toView:root];
        navBottom = MAX(navBottom, CGRectGetMaxY(overlayRect));
    }
    state.skinView.frame = CGRectMake(0.0, navBottom, CGRectGetWidth(bounds), MAX(0.0, CGRectGetHeight(bounds) - navBottom));
    if (state.capsule) {
        CGFloat capsuleW = 78.0;
        CGFloat capsuleH = 36.0;
        state.capsule.alpha = 1.0;
        // 有 INS 透明覆盖层时用原生 INS 标题/搜索/新建按钮，不再叠自己的「消息」胶囊；关闭 INS 消息页时用胶囊兜底。
        BOOL hasInsHeader = insOverlay && !insOverlay.hidden;
        state.capsule.hidden = hasInsHeader;
        if (!hasInsHeader) {
            if (navBar) {
                if (state.capsule.superview != navBar) [navBar addSubview:state.capsule];
                CGFloat barHeight = CGRectGetHeight(navBar.bounds);
                CGFloat y = MAX(0.0, barHeight - 44.0) + (44.0 - capsuleH) * 0.5;
                state.capsule.frame = CGRectMake((CGRectGetWidth(navBar.bounds) - capsuleW) * 0.5, y, capsuleW, capsuleH);
                [navBar bringSubviewToFront:state.capsule];
            } else {
                if (state.capsule.superview != root) [root addSubview:state.capsule];
                CGFloat centerY = root.safeAreaInsets.top + 22.0;
                state.capsule.frame = CGRectMake((CGRectGetWidth(bounds) - capsuleW) * 0.5, centerY - capsuleH * 0.5, capsuleW, capsuleH);
                [root bringSubviewToFront:state.capsule];
            }
        }
    }
}

static void DKMsgSkinOpenItem(UIViewController *vc, DKMessageSkinItem *item) {
    DKMessageSkinState *state = objc_getAssociatedObject(vc, &kDKMsgSkinStateKey);
    UITableView *table = state.table ?: DKMsgSkinFindTable(vc);
    NSIndexPath *indexPath = item.nativeIndexPath;
    if (!table || !indexPath) return;
    if (indexPath.section >= [table numberOfSections] || indexPath.row >= [table numberOfRowsInSection:indexPath.section]) return;
    [table selectRowAtIndexPath:indexPath animated:NO scrollPosition:UITableViewScrollPositionNone];
    id<UITableViewDelegate> delegate = table.delegate;
    if ([delegate respondsToSelector:@selector(tableView:didSelectRowAtIndexPath:)]) {
        [delegate tableView:table didSelectRowAtIndexPath:indexPath];
    }
    [table deselectRowAtIndexPath:indexPath animated:NO];
}

static NSString *gDKMsgSkinLastLongPress;
static void DKMsgSkinTriggerNativeLongPress(UIViewController *vc, DKMessageSkinItem *item, CGPoint pointInWindow) {
    if (!vc || !item) return;
    DKMessageSkinState *state = objc_getAssociatedObject(vc, &kDKMsgSkinStateKey);
    UITableView *table = state.table ?: DKMsgSkinFindTable(vc);
    NSIndexPath *indexPath = item.nativeIndexPath;
    SEL sel = NSSelectorFromString(@"cellLongPressPopupGestureDidTrigeredWithIndexPath:cell:point:chat:");
    id delegate = nil;
    @try { delegate = [vc valueForKey:@"delegate"]; } @catch (NSException *exception) {}
    if (!delegate || ![delegate respondsToSelector:sel]) {
        for (UIViewController *parent = vc.parentViewController; parent; parent = parent.parentViewController) {
            if ([parent respondsToSelector:sel]) { delegate = parent; break; }
        }
    }
    UITableViewCell *cell = nil;
    if (table && indexPath) {
        @try { cell = [table cellForRowAtIndexPath:indexPath]; } @catch (NSException *exception) {}
    }
    CGPoint point = pointInWindow;
    if (cell && cell.window) {
        point = [cell convertPoint:pointInWindow fromView:cell.window];
    }
    BOOL invoked = NO;
    if (delegate && [delegate respondsToSelector:sel]) {
        NSMethodSignature *sig = [delegate methodSignatureForSelector:sel];
        if (sig) {
            NSInvocation *inv = [NSInvocation invocationWithMethodSignature:sig];
            inv.target = delegate;
            inv.selector = sel;
            __unsafe_unretained NSIndexPath *argIndexPath = indexPath ?: [NSIndexPath indexPathForRow:0 inSection:0];
            __unsafe_unretained id argCell = cell;
            CGPoint argPoint = point;
            __unsafe_unretained id argChat = item.nativeModel;
            [inv setArgument:&argIndexPath atIndex:2];
            [inv setArgument:&argCell atIndex:3];
            [inv setArgument:&argPoint atIndex:4];
            [inv setArgument:&argChat atIndex:5];
            [inv invoke];
            invoked = YES;
        }
    }
    if (!invoked && cell && [vc respondsToSelector:NSSelectorFromString(@"__didLongPressTableViewCell:")]) {
        @try {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
            [vc performSelector:NSSelectorFromString(@"__didLongPressTableViewCell:") withObject:cell];
#pragma clang diagnostic pop
            invoked = YES;
        } @catch (NSException *exception) {}
    }
    gDKMsgSkinLastLongPress = [NSString stringWithFormat:@"%@ delegate=%@ 响应=%d cell=%@ 模型=%@ 已触发=%d",
        item.title ?: @"-", delegate ? NSStringFromClass([delegate class]) : @"无",
        delegate && [delegate respondsToSelector:sel] ? 1 : 0,
        cell ? @"有" : @"无", item.nativeModel ? NSStringFromClass([item.nativeModel class]) : @"无", invoked ? 1 : 0];
}

#pragma mark - 套用 / 还原

static void DKMsgSkinDetach(UIViewController *vc, DKMessageSkinState *state) {
    if (state.table) {
        state.table.alpha = state.tableAlpha;
        state.table.hidden = state.tableHidden;
        state.table.userInteractionEnabled = state.tableUserInteraction;
    }
    for (UIView *view in state.hiddenViews) view.hidden = NO;
    if (state.styledNavBar && state.styledNavBarBgSaved) {
        state.styledNavBar.backgroundColor = [state.styledNavBarSavedBg isKindOfClass:UIColor.class]
            ? (UIColor *)state.styledNavBarSavedBg : nil;
        state.styledNavBar = nil;
        state.styledNavBarSavedBg = nil;
        state.styledNavBarBgSaved = NO;
    }
    [state.backdrop removeFromSuperview];
    [state.navBackdrop removeFromSuperview];
    [state.skinView removeFromSuperview];
    [state.capsule removeFromSuperview];
    objc_setAssociatedObject(vc, &kDKMsgSkinStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void DKMsgSkinSyncVC(UIViewController *vc) {
    if (!vc || !vc.isViewLoaded) return;
    BOOL wanted = DKPrefBool(DKKeyMessageSkinEnabled);
    DKMessageSkinState *state = objc_getAssociatedObject(vc, &kDKMsgSkinStateKey);
    if (!wanted) {
        if (state) DKMsgSkinDetach(vc, state);
        return;
    }
    UITableView *table = DKMsgSkinFindTable(vc);
    if (!table) return;
    if (!state) {
        state = [DKMessageSkinState new];
        state.vc = vc;
        state.hiddenViews = [NSMutableArray array];
        objc_setAssociatedObject(vc, &kDKMsgSkinStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!state.active) {
        state.table = table;
        state.tableAlpha = table.alpha;
        state.tableHidden = table.hidden;
        state.tableUserInteraction = table.userInteractionEnabled;
        state.active = YES;
    }
    if (!state.backdrop) {
        state.backdrop = [[DKMessageSkinBackdropView alloc] initWithFrame:vc.view.bounds];
        state.backdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [vc.view insertSubview:state.backdrop atIndex:0];
    }
    // 导航栏位于祖先控制器 view 上：在其底部再垫一层同款壁纸，让透明顶栏透出壁纸而不是页面底色。
    UIView *navBar = DKMsgSkinFindNavBar(vc);
    UIView *navHost = navBar.superview;
    if (navHost && navHost != vc.view) {
        if (!state.navBackdrop || state.navBackdropHost != navHost) {
            [state.navBackdrop removeFromSuperview];
            state.navBackdrop = [[DKMessageSkinBackdropView alloc] initWithFrame:navHost.bounds];
            state.navBackdrop.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
            [navHost insertSubview:state.navBackdrop atIndex:0];
            state.navBackdropHost = navHost;
        }
    }
    if (!state.skinView) {
        state.skinView = [[DKMessageSkinView alloc] initWithFrame:CGRectZero];
        state.skinView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        __weak UIViewController *weakVC = vc;
        state.skinView.onSelectItem = ^(DKMessageSkinItem *item) {
            __strong UIViewController *strongVC = weakVC;
            if (strongVC) DKMsgSkinOpenItem(strongVC, item);
        };
        state.skinView.onLongPressItem = ^(DKMessageSkinItem *item, CGPoint pointInWindow) {
            __strong UIViewController *strongVC = weakVC;
            if (strongVC) DKMsgSkinTriggerNativeLongPress(strongVC, item, pointInWindow);
        };
        [vc.view addSubview:state.skinView];
    }
    if (!state.capsule) {
        state.capsule = [[DKMessageSkinCapsuleView alloc] initWithFrame:CGRectZero];
        state.capsule.userInteractionEnabled = NO;
        [vc.view addSubview:state.capsule];
    }
    table.alpha = 0.0;
    table.userInteractionEnabled = NO;

    NSString *wallpaperPath = DKMessageSkinWallpaperPath();
    UIImage *wallpaper = wallpaperPath ? [UIImage imageWithContentsOfFile:wallpaperPath] : nil;
    if (wallpaper) {
        [state.backdrop setWallpaperImage:wallpaper];
        [state.navBackdrop setWallpaperImage:wallpaper];
    } else if (!wallpaperPath.length) {
        [state.backdrop setWallpaperImage:nil];
        [state.navBackdrop setWallpaperImage:nil];
    }
    CGFloat dimAlpha = DKPrefFraction(DKKeyMessageSkinDim, 35);
    state.backdrop.dimAlpha = dimAlpha;
    state.navBackdrop.dimAlpha = dimAlpha;
    [state.backdrop refreshAppearance];
    [state.navBackdrop refreshAppearance];
    [state.capsule refreshAppearance];
    [state.skinView refreshAppearance];

    DKMsgSkinHideNativeChrome(vc, state);
    DKMessageSkinLayout(vc);

    NSArray *rawModels = DKMsgRawModels(vc, table);
    NSMutableArray<DKMessageSkinItem *> *items = [NSMutableArray array];
    NSUInteger index = 0;
    for (id model in rawModels) {
        DKMessageSkinItem *item = DKMsgConvertModel(model, index);
        if (item) [items addObject:item];
        index++;
    }
    [state.skinView reloadWithSections:DKMsgBuildSections(items)];
}

static void DKMessageSkinSyncAll(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKMessageSkinSyncAll(); });
        return;
    }
    if (!gDKMsgSkinVCs) gDKMsgSkinVCs = [NSHashTable weakObjectsHashTable];
    for (UIViewController *vc in gDKMsgSkinVCs.allObjects) DKMsgSkinSyncVC(vc);
}

static void DKMessageSkinScheduleSync(id vcObject) {
    UIViewController *vc = (UIViewController *)vcObject;
    if (!vc) return;
    if (!gDKMsgSkinVCs) gDKMsgSkinVCs = [NSHashTable weakObjectsHashTable];
    [gDKMsgSkinVCs addObject:vc];
    __weak UIViewController *weakVC = vc;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.12 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        __strong UIViewController *strongVC = weakVC;
        if (strongVC) DKMsgSkinSyncVC(strongVC);
    });
}

void DKMessageSkinRefresh(void) {
    DKMessageSkinSyncAll();
}

NSString *DKMessageSkinStatus(void) {
    if (!NSThread.isMainThread) return @"（非主线程，未采集）\n";
    NSMutableString *out = [NSMutableString string];
    NSArray<UIViewController *> *vcs = gDKMsgSkinVCs.allObjects ?: @[];
    [out appendFormat:@"消息页美化：开启=%d 壁纸=%@ 页面数=%lu\n",
        DKPrefBool(DKKeyMessageSkinEnabled), DKMessageSkinHasWallpaper() ? @"有" : @"无", (unsigned long)vcs.count];
    for (UIViewController *vc in vcs) {
        UITableView *table = DKMsgSkinFindTable(vc);
        NSArray *rawModels = DKMsgRawModels(vc, table);
        DKMessageSkinState *state = objc_getAssociatedObject(vc, &kDKMsgSkinStateKey);
        UIView *probeNav = DKMsgSkinFindNavBar(vc);
        UIView *probeOverlay = nil;
        for (UIView *sub in probeNav.subviews) {
            NSString *subClass = NSStringFromClass(sub.class);
            if (sub.tag == 918273 || [subClass containsString:@"DKInsMessagesNavOverlay"]) { probeOverlay = sub; break; }
        }
        CGFloat barBgAlpha = probeNav.backgroundColor ? CGColorGetAlpha(probeNav.backgroundColor.CGColor) : -1.0;
        [out appendFormat:@"  VC=%@ 导航栏=%@ 覆盖=%@ INS覆盖=%d 栏底透明=%.2f 胶囊隐藏=%d 原生会话=%lu 皮肤=%@\n",
            NSStringFromClass(vc.class), probeNav ? NSStringFromClass(probeNav.class) : @"无",
            state.capsule.superview ? NSStringFromClass(state.capsule.superview.class) : @"未挂载",
            probeOverlay ? 1 : 0, barBgAlpha, state.capsule.hidden ? 1 : 0,
            (unsigned long)rawModels.count, state.active ? @"已套用" : @"未套用"];
        NSUInteger index = 0;
        for (id element in rawModels) {
            if (index >= 8) break;
            id chat = DKMsgSafeValue(element, @[@"chat", @"model"]);
            id model = chat ?: element;
            DKMessageSkinItem *item = DKMsgConvertModel(element, index);
            [out appendFormat:@"    [%lu] %@ 模型=%@ 标题=%@ 类型=%ld 人数=%ld 群ID=%@ 群名=%@ 群标志=%d 分类=%ld 置顶=%d 未读=%ld 头像=%@\n",
                (unsigned long)index, item ? @"OK" : @"跳过", NSStringFromClass([model class]), item.title ?: @"-",
                (long)DKMsgIntegerValue(model, @[@"type", @"conversationType"], 0),
                (long)DKMsgIntegerValue(model, @[@"participantsCount", @"memberCount"], 0),
                DKMsgStringValue(model, @[@"groupID"]) ?: @"-", DKMsgStringValue(model, @[@"groupName"]) ?: @"-",
                DKMsgBoolValue(model, @[@"isGroup", @"isGroupChat", @"isFansGroup", @"isLiveFansGroupOrContentCreatorFansGroup"], NO),
                (long)(item.category), item.isPinned, (long)item.unreadCount, item.avatarURL.length ? @"有" : @"无"];
            index++;
        }
    }
    if (gDKMsgSkinLastLongPress.length) {
        [out appendFormat:@"  最近长按：%@\n", gDKMsgSkinLastLongPress];
    }
    extern NSString *DKMsgMenuGlassStatus(void);
    [out appendFormat:@"  %@\n", DKMsgMenuGlassStatus()];
    return [out stringByAppendingString:@"\n"];
}

#pragma mark - Hook

%group DKMsgSkinListHooks
%hook AWEIMChatListViewController

- (void)viewDidLoad {
    %orig;
    DKMessageSkinScheduleSync(self);
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    DKMessageSkinScheduleSync(self);
}

- (void)viewDidLayoutSubviews {
    %orig;
    DKMessageSkinLayout(self);
}

%end
%end

%group DKMsgSkinTableHooks
%hook AWEIMChatTabTableView

- (void)reloadData {
    %orig;
    dispatch_async(dispatch_get_main_queue(), ^{ DKMessageSkinSyncAll(); });
}

%end
%end

%ctor {
    %init;
    if (NSClassFromString(@"AWEIMChatListViewController")) %init(DKMsgSkinListHooks);
    if (NSClassFromString(@"AWEIMChatTabTableView")) %init(DKMsgSkinTableHooks);
    [NSNotificationCenter.defaultCenter addObserverForName:DKMessageSkinDidChangeNotification
                                                    object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(__unused NSNotification *note) {
        DKMessageSkinSyncAll();
    }];
}
