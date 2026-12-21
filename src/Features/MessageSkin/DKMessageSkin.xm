//
//  DKMessageSkin.xm
//  DYKiller / Dye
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
    NSString *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES).firstObject;
    return caches ? [caches stringByAppendingPathComponent:@"DYKiller/message-skin-wallpaper.jpg"] : nil;
}

NSString *DKMessageSkinWallpaperPath(void) {
    NSString *path = DKMsgSkinWallpaperFilePath();
    return path.length && [NSFileManager.defaultManager fileExistsAtPath:path] ? path : nil;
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
        } @catch (__unused NSException *exception) {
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

    NSString *avatar = DKMsgStringValue(model, @[@"avatarURL", @"avatarUrl", @"avatarThumbURL", @"avatarThumbUrl", @"avatarUri",
                                                 @"headImageUrl", @"avatar"]);
    if (!avatar.length && peer) {
        avatar = DKMsgStringValue(peer, @[@"avatarURL", @"avatarUrl", @"avatarThumbURL", @"avatarThumbUrl", @"avatarUri", @"headImageUrl", @"avatarThumb"]);
    }
    item.avatarURL = avatar ?: @"";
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
    NSString *groupTag = DKMsgStringValue(model, @[@"groupID", @"groupName"]);
    BOOL isGroup = (type == 2) || (participants > 1) || groupTag.length > 0;

    BOOL isOfficial = DKMsgBoolValue(model, @[@"isOfficialAccount", @"shouldBeConsideredAsNoticeWhenSorting", @"isEcomBox",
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
    UINavigationBar *bar = vc.navigationController.navigationBar;
    if (bar) return bar;
    if (!vc.isViewLoaded) return nil;
    for (UIView *view in vc.view.subviews) {
        NSString *className = NSStringFromClass(view.class);
        if ([className containsString:@"NavigationBar"]) return view;
    }
    return nil;
}

static void DKMsgSkinHideNativeChrome(UIViewController *vc, DKMessageSkinState *state) {
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:vc.view];
    NSUInteger visited = 0;
    while (queue.count && visited < 600) {
        UIView *view = queue.firstObject;
        [queue removeObjectAtIndex:0];
        visited++;
        if (view == state.backdrop || view == state.skinView || view == state.capsule) continue;
        BOOL target = NO;
        if ([view isKindOfClass:UILabel.class] && [((UILabel *)view).text isEqualToString:@"消息"]) target = YES;
        if (view.tag == 918273) target = YES; // Instagram 消息页的导航栏覆盖层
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
    DKMsgSkinHideNativeChrome(vc, state);
    if (state.table) {
        state.table.alpha = 0.0;
        state.table.userInteractionEnabled = NO;
    }
    UIView *navBar = DKMsgSkinFindNavBar(vc);
    CGRect navRect = navBar ? [navBar convertRect:navBar.bounds toView:root] : CGRectZero;
    CGFloat navBottom = navBar ? CGRectGetMaxY(navRect) : (root.safeAreaInsets.top + 44.0);
    if (navBottom <= 0.0) navBottom = root.safeAreaInsets.top + 44.0;
    state.skinView.frame = CGRectMake(0.0, navBottom, CGRectGetWidth(bounds), MAX(0.0, CGRectGetHeight(bounds) - navBottom));
    if (state.capsule) {
        CGFloat capsuleW = 78.0;
        CGFloat capsuleH = 36.0;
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

#pragma mark - 套用 / 还原

static void DKMsgSkinDetach(UIViewController *vc, DKMessageSkinState *state) {
    if (state.table) {
        state.table.alpha = state.tableAlpha;
        state.table.hidden = state.tableHidden;
        state.table.userInteractionEnabled = state.tableUserInteraction;
    }
    for (UIView *view in state.hiddenViews) view.hidden = NO;
    [state.backdrop removeFromSuperview];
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
    if (!state.skinView) {
        state.skinView = [[DKMessageSkinView alloc] initWithFrame:CGRectZero];
        state.skinView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        __weak UIViewController *weakVC = vc;
        state.skinView.onSelectItem = ^(DKMessageSkinItem *item) {
            __strong UIViewController *strongVC = weakVC;
            if (strongVC) DKMsgSkinOpenItem(strongVC, item);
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
    [state.backdrop setWallpaperImage:wallpaper];
    state.backdrop.dimAlpha = DKPrefFraction(DKKeyMessageSkinDim, 35);
    [state.backdrop refreshAppearance];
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
