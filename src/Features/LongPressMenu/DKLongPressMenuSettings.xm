//
//  DKLongPressMenuSettings.xm
//  长按菜单：设置入口 —— 「作品长按菜单」「评论长按菜单」两个子页入口（与「播放页精简」一样只有标题），
//  子页含宫格排列与按目录逐项的移除开关。
//

#import "DouyinHeaders.h"
#import "DKKeys.h"
#import "DKLongPressMenu.h"
#import "DKSettings.h"

/// INS 更多菜单操作项目录登记（DKInstagramMoreSheetView.m）。
#ifdef __cplusplus
extern "C"
#endif
void DKInsMoreSheetCatalogRecord(void);

static NSArray<NSString *> *DKColumnOptions(void) {
    return @[ @"每行 1 个", @"每行 2 个", @"每行 3 个", @"每行 4 个" ];
}

static NSString *DKMenuName(DKLongPressMenuKind kind) {
    if (kind == DKLongPressMenuInsSheet) return @"INS 更多菜单移除项";
    return kind == DKLongPressMenuComment ? @"评论长按菜单" : @"普通长按面板";
}

static NSString *DKColumnsKey(DKLongPressMenuKind kind) {
    if (kind == DKLongPressMenuInsSheet) return nil;
    return kind == DKLongPressMenuComment ? DKKeyCommentMenuColumns : DKKeyFeedMenuColumns;
}

static NSString *DKSummary(NSInteger columns, NSInteger hidden, BOOL brief) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    if (columns > 1) [parts addObject:[NSString stringWithFormat:@"每行 %ld 个", (long)columns]];
    if (hidden > 0) [parts addObject:[NSString stringWithFormat:@"已移除 %ld 项", (long)hidden]];
    if (parts.count == 0) return brief ? @"未调整" : @"原生列表，未移除";
    return [parts componentsJoinedByString:@" · "];
}

// 按目录里记下的文案列出被移除的项；目录外的标识原样列出。
static NSString *DKHiddenNames(DKLongPressMenuKind kind, NSArray<NSString *> *itemIDs) {
    NSMutableDictionary<NSString *, NSString *> *titles = [NSMutableDictionary dictionary];
    for (NSDictionary *entry in DKLongPressMenuCatalog(kind)) {
        titles[entry[DKLongPressMenuFieldID]] = entry[DKLongPressMenuFieldTitle];
    }
    NSMutableArray<NSString *> *names = [NSMutableArray arrayWithCapacity:itemIDs.count];
    for (NSString *itemID in itemIDs) [names addObject:titles[itemID] ?: itemID];
    return [names componentsJoinedByString:@"、"];
}

static NSString *DKColumnsInfo(DKLongPressMenuKind kind) {
    if (kind == DKLongPressMenuComment) {
        return @"把评论长按菜单的每个分组排成每行多个：每行 1 个为抖音原生列表；每行 2 个保持「图标在左、文字在右」；"
               @"每行 3–4 个为「图标在上、文字在下」。移除部分菜单项后，分组内剩余项自动依次补位。下次打开菜单时生效。";
    }
    return @"把视频与图文长按菜单的单按钮排成每行多个：每行 1 个为抖音原生列表；每行 2 个保持「图标在左、文字在右」；"
           @"每行 3–4 个为「图标在上、文字在下」。每行 2–4 个时，所有单按钮按原顺序集中在上方宫格区，"
           @"倍速、带开关或设置入口的整行项（如弹幕、自动连播）按原顺序排在最下方。"
           @"移除部分菜单项后，剩余项自动依次补位。下次打开菜单时生效。";
}

static NSString *DKRowInfo(DKLongPressMenuKind kind, NSString *title) {
    return [NSString stringWithFormat:@"开启后从%@移除「%@」，下次打开菜单时生效。", DKMenuName(kind), title];
}

static void DKOpenMenuPage(DKLongPressMenuKind kind, UIViewController *presenter) {
    NSMutableArray<AWESettingSectionModel *> *sections = [NSMutableArray array];
    if (DKColumnsKey(kind)) {
        AWESettingItemModel *columns = DKSettingsWithInfo(DKMakeChoice(DKColumnsKey(kind), @"宫格排列", DKColumnOptions()),
                                                          DKColumnsInfo(kind));
        [sections addObject:DKSettingsMakeSection(@"排列", nil, @[ columns ])];
    }

    NSMutableArray<AWESettingItemModel *> *rows = [NSMutableArray array];
    if (kind == DKLongPressMenuInsSheet) {
        // INS 更多菜单是插件面板：目录固定为面板全部操作项。
        DKInsMoreSheetCatalogRecord();
    }
    for (NSDictionary *entry in DKLongPressMenuCatalog(kind)) {
        NSString *itemID = entry[DKLongPressMenuFieldID];
        NSString *title = entry[DKLongPressMenuFieldTitle] ?: itemID;
        [rows addObject:DKMakeSwitch(DKLongPressMenuHideKey(kind, itemID), title, DKRowInfo(kind, title))];
    }

    NSString *source = kind == DKLongPressMenuComment ? @"长按一次评论" : @"长按一次视频或图文";
    NSString *note = nil;
    if (!rows.count) {
        note = [NSString stringWithFormat:@"尚未收录菜单项：先%@，再回到这里勾选要移除的项。", source];
    } else if (kind == DKLongPressMenuComment) {
        note = @"「移除菜单项」列出打开过的评论长按菜单里出现的项，新出现的项会自动补进来。勾选后下次打开菜单生效。";
    } else if (kind == DKLongPressMenuFeed) {
        note = @"「移除菜单项」列出打开过的抖音原生长按面板里出现的原生项（按顺序），新出现的项会自动补进来；勾选后下次打开面板生效，整组移除时该组不显示。";
    } else {
        note = @"「移除菜单项」列出 INS 更多菜单的全部操作项（去听音乐 / 拍同款 / 合拍和拼接 / 听抖音 / 保存视频 / 播放与更多选项 / 不感兴趣 / 举报）。勾选后下次打开菜单生效；整组移除时不显示空卡片。";
    }
    if (rows.count) [sections addObject:DKSettingsMakeSection(@"移除菜单项", nil, rows)];
    DKSettingsPushNotedSections(presenter, DKMenuName(kind), note, sections);
}

static void DKRegisterMenu(DKLongPressMenuKind kind, NSString *key, NSString *hidePrefix) {
    DKSettingsRegister(key, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeAction(key, DKMenuName(kind), nil,
                                                 ^(__unused AWESettingItemModel *it, UIViewController *presenter) {
            DKOpenMenuPage(kind, presenter);
        });
        NSMutableArray<DKSettingsValue *> *values = [NSMutableArray array];
        NSString *columnsKey = DKColumnsKey(kind);
        if (columnsKey) [values addObject:[DKSettingsValue integerWithKey:columnsKey minimum:0 maximum:3]];
        [values addObject:[DKSettingsValue idSetWithPrefix:hidePrefix]];
        DKSettingsWithValues(item, values,
            ^NSString *(NSArray *values, BOOL brief) {
                NSInteger index = columnsKey ? (values[0] == NSNull.null ? 0 : [values[0] integerValue]) : 0;
                id idsValue = columnsKey ? values[1] : values[0];
                NSArray<NSString *> *itemIDs = [idsValue isKindOfClass:NSArray.class] ? idsValue : @[];
                if (brief || itemIDs.count == 0) return DKSummary(index + 1, (NSInteger)itemIDs.count, brief);
                NSString *head = index > 0 ? [NSString stringWithFormat:@"每行 %ld 个 · ", (long)index + 1] : @"";
                return [head stringByAppendingFormat:@"移除 %@", DKHiddenNames(kind, itemIDs)];
            });
        return item;
    });
}

%ctor {
    DKRegisterMenu(DKLongPressMenuComment, DKKeyCommentMenu, DKKeyCommentMenuHidePrefix);
    // 普通长按面板（抖音原生面板）：只列「移除菜单项」，不含宫格排列（test3 保持原生布局）。
    DKRegisterMenu(DKLongPressMenuFeed, DKKeyFeedMenu, DKKeyFeedMenuHidePrefix);
    // INS「=」更多菜单（插件面板）：只列移除项，无宫格排列。
    DKRegisterMenu(DKLongPressMenuInsSheet, DKKeyInsMoreSheetMenu, DKKeyInsMoreSheetHidePrefix);
}
