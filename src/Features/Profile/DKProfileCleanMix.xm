#import "DKProfileClean.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DKViewAdjust.h"
#import <objc/message.h>
#import <objc/runtime.h>

@interface AWEProfileMixCollectionView : UICollectionView @end
@interface AWEProfileMixViewController : UIViewController @end
@interface AWEProfileMixCollectionViewCell : UICollectionViewCell
@property (nonatomic, strong) AWEProfileMixViewController *mixViewController;
@end
@interface AWEProfileMixItemCollectionViewCell : UICollectionViewCell
@property (nonatomic, readonly) UILabel *titleLabel;
@end
@interface AWEProfileMixScrollTailView : UIView @end
@interface AWEBaseListViewController : UIViewController
- (UICollectionView *)collectionView;
@end
@interface AWEDCFeedListViewController : AWEBaseListViewController
- (void)clearSectionViewModelsHeight;
@end
@interface AWEUserWorkViewController : UIViewController
- (void)updateLayout;
@end

@interface UIViewController (DKAWEListKitMixClean)
- (CGSize)awelistkit_sizeForItemAtSectionIndex:(NSInteger)sectionIndex itemIndex:(NSInteger)itemIndex;
- (UIEdgeInsets)awelistkit_insetAtSectionIndex:(NSInteger)sectionIndex;
- (CGFloat)awelistkit_minimumInteritemSpacingAtSectionIndex:(NSInteger)sectionIndex;
- (CGFloat)awelistkit_minimumColumnSpacingAtSectionIndex:(NSInteger)sectionIndex;
- (CGFloat)awelistkit_waterfallHeightForHeaderAtSectionIndex:(NSInteger)sectionIndex;
- (CGFloat)awelistkit_waterfallHeightForFooterAtSectionIndex:(NSInteger)sectionIndex;
- (void)awe_performUpdatesAnimated:(BOOL)animated sync:(BOOL)sync completion:(id)completion;
@end

static char kDKMixHiddenPaths, kDKMixEmpty, kDKMixEmptyPath, kDKMixRelayoutPending, kDKMixCellCollapsed;
static char kDKMixLayoutInstalled, kDKMixLayoutReading;
static NSHashTable<UICollectionView *> *gMixLists, *gCollapsedWorkLists;
static NSHashTable<AWEProfileMixCollectionViewCell *> *gMixCells;
static NSMutableSet<Class> *gHookedOuterDelegateClasses;
static NSMutableDictionary<NSString *, NSValue *> *gOrigOuterSizeIMPs;

// 探针计数：awelistkit_sizeForItemAtSectionIndex 被问了多少次、命中清空多少次；入口是否被识别到。
static NSInteger gDKMixSizeQueries, gDKMixSizeHits, gDKMixMixCellSeen;
static BOOL gDKMixListKitHooked;

static AWEProfileMixCollectionViewCell *DKMixParentCell(UIView *view) {
    Class cellCls = %c(AWEProfileMixCollectionViewCell);
    for (UIView *v = view; v; v = v.superview) {
        if (cellCls && [v isKindOfClass:cellCls]) return (AWEProfileMixCollectionViewCell *)v;
    }
    return nil;
}

static UICollectionView *DKMixParentList(UIView *mix) {
    UIView *start = (UIView *)DKMixParentCell(mix) ?: mix;
    for (UIView *v = start.superview; v; v = v.superview) {
        if ([v isKindOfClass:UICollectionView.class] && v != mix) return (UICollectionView *)v;
    }
    return nil;
}

static id DKMixEnclosingController(UIView *view, Class targetCls) {
    if (!view || !targetCls) return nil;
    for (UIResponder *r = view; r; r = r.nextResponder) {
        if ([r isKindOfClass:targetCls]) return r;
    }
    return nil;
}

static void DKMixApplyCellCollapsed(AWEProfileMixCollectionViewCell *mixCell, UICollectionView *mix, BOOL collapsed) {
    if (mixCell) {
        [gMixCells addObject:mixCell];
        objc_setAssociatedObject(mixCell, &kDKMixCellCollapsed, collapsed ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        mixCell.clipsToBounds = collapsed;
        DKAdjustFade(mixCell.contentView, collapsed ? 0.0 : 1.0,
                     collapsed ? CGSizeZero : mixCell.contentView.bounds.size);
        AWEProfileMixViewController *mixVC = [mixCell respondsToSelector:@selector(mixViewController)] ? mixCell.mixViewController : nil;
        if (mixVC) {
            objc_setAssociatedObject(mixVC, &kDKMixEmpty, collapsed ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            @try {
                id ds = [mixVC valueForKey:@"dataSource"];
                if (ds) objc_setAssociatedObject(ds, &kDKMixEmpty, collapsed ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            } @catch (__unused NSException *e) {
            }
        }
    }
    Class tailCls = %c(AWEProfileMixScrollTailView);
    if (mix && tailCls) {
        for (UIView *sub in mix.subviews) {
            if ([sub isKindOfClass:tailCls]) DKAdjustAlpha(sub, collapsed ? 0.0 : 1.0);
        }
    }
}

static CGSize (*DKOrigOuterSizeForItemIMP(Class cls))(id, SEL, UICollectionView *, UICollectionViewLayout *, NSIndexPath *) {
    if (!cls) return NULL;
    NSValue *val = gOrigOuterSizeIMPs[NSStringFromClass(cls)];
    return val ? (CGSize (*)(id, SEL, UICollectionView *, UICollectionViewLayout *, NSIndexPath *))[val pointerValue] : NULL;
}

static CGSize DKMixSwizzledOuterSizeForItem(id self, SEL _cmd, UICollectionView *cv,
                                            UICollectionViewLayout *layout, NSIndexPath *indexPath) {
    if (cv && [objc_getAssociatedObject(cv, &kDKMixEmpty) boolValue]) {
        NSIndexPath *emptyPath = objc_getAssociatedObject(cv, &kDKMixEmptyPath);
        if (emptyPath && indexPath && emptyPath.section == indexPath.section && emptyPath.item == indexPath.item) {
            return CGSizeMake(CGRectGetWidth(cv.bounds), 0.0);
        }
        if (indexPath && [cv cellForItemAtIndexPath:indexPath] &&
            [NSStringFromClass([cv cellForItemAtIndexPath:indexPath].class) isEqualToString:@"AWEProfileMixCollectionViewCell"]) {
            return CGSizeMake(CGRectGetWidth(cv.bounds), 0.0);
        }
    }
    CGSize (*orig)(id, SEL, UICollectionView *, UICollectionViewLayout *, NSIndexPath *) =
        DKOrigOuterSizeForItemIMP(object_getClass(self));
    if (orig) return orig(self, _cmd, cv, layout, indexPath);
    return CGSizeZero;
}

static void DKMixEnsureOuterDelegateHooked(UICollectionView *list) {
    id delegate = list.delegate;
    if (!delegate) return;
    SEL sel = @selector(collectionView:layout:sizeForItemAtIndexPath:);
    if (![delegate respondsToSelector:sel]) return;
    Class cls = object_getClass(delegate);
    if (!cls || [gHookedOuterDelegateClasses containsObject:cls]) return;
    Method m = class_getInstanceMethod(cls, sel);
    if (!m) return;
    [gHookedOuterDelegateClasses addObject:cls];
    IMP origIMP = method_getImplementation(m);
    if (origIMP == (IMP)DKMixSwizzledOuterSizeForItem) return;
    gOrigOuterSizeIMPs[NSStringFromClass(cls)] = [NSValue valueWithPointer:(void *)origIMP];
    class_replaceMethod(cls, sel, (IMP)DKMixSwizzledOuterSizeForItem, method_getTypeEncoding(m));
}

static inline double DKMixRemainingHeight(double listWidth, double slotWidth, double slotHeight) {
    return listWidth > 0 && slotWidth >= listWidth - 1 && slotHeight > 0 ? slotHeight : 0;
}

static inline double DKMixAdjustedY(double y, double slotY, double height) {
    return y >= slotY + height - 0.5 ? y - height : y;
}

// 作品页（AWEUserWorkViewController 里的 AWEDCFeedListViewController）是 AWEListKit 列表：
// 父列表的代理是列表适配器，没有 collectionView:layout:sizeForItemAtIndexPath:，所以旧的高度 hook 从未生效。
// AWEListKit 改问列表控制器 awelistkit_sizeForItemAtSectionIndex:itemIndex:，下方 DKMixListKitSizing 与这里配套：
// 入口项在 AWEListKit 里是一个分区（section = 入口所在分区的 section，item 恒为 0），尺寸归零后由 AWEListKit 自己
// 重排后续分区。
static void DKMixScheduleOuterRelayout(UICollectionView *list) {
    if (!list || objc_getAssociatedObject(list, &kDKMixRelayoutPending)) return;
    objc_setAssociatedObject(list, &kDKMixRelayoutPending, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UICollectionView *weakList = list;
    dispatch_async(dispatch_get_main_queue(), ^{
        UICollectionView *current = weakList;
        if (!current) return;
        objc_setAssociatedObject(current, &kDKMixRelayoutPending, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [UIView performWithoutAnimation:^{
            // 先清 AWEListKit 的高度缓存，再走它自己的同步更新让所有分区按新尺寸重算。
            AWEDCFeedListViewController *dcVC = DKMixEnclosingController(current, %c(AWEDCFeedListViewController));
            if (dcVC && [dcVC respondsToSelector:@selector(clearSectionViewModelsHeight)]) {
                [dcVC clearSectionViewModelsHeight];
            }
            [current.collectionViewLayout invalidateLayout];
            if (dcVC && [dcVC respondsToSelector:@selector(awe_performUpdatesAnimated:sync:completion:)]) {
                [dcVC awe_performUpdatesAnimated:NO sync:YES completion:nil];
            }
            AWEUserWorkViewController *workVC = DKMixEnclosingController(current, %c(AWEUserWorkViewController));
            if (workVC && [workVC respondsToSelector:@selector(updateLayout)]) {
                [workVC updateLayout];
            }
            [current setNeedsLayout];
            [current layoutIfNeeded];
        }];
    });
}

// 作品瀑布流会复用分区高度，即使内层入口都已归零，外层仍可能保留原始占位。
// 只读原生 layout 的结果，复制受影响的属性。原生已收起时不再减第二次。
static UICollectionViewLayoutAttributes *DKMixCompactAttribute(UICollectionViewLayoutAttributes *attr,
                                                               NSIndexPath *path, CGRect slot) {
    if (!attr) return nil;
    CGRect frame = attr.frame;
    if (attr.representedElementCategory == UICollectionElementCategoryCell && [attr.indexPath isEqual:path]) {
        frame.size.height = 0;
    } else {
        CGFloat y = DKMixAdjustedY(frame.origin.y, slot.origin.y, slot.size.height);
        if (y == frame.origin.y) return attr;
        frame.origin.y = y;
    }
    UICollectionViewLayoutAttributes *copy = [attr copy];
    copy.frame = frame;
    return copy;
}

// 挂在作品列表实际使用的自定义 layout 上，不替换共享 delegate 的方法。
// 使用原 IMP 取未调整的占位，避免布局回调再向 collectionView 索取 cell。
static void DKMixInstallLayout(UICollectionViewLayout *layout) {
    Class cls = object_getClass(layout);
    if (!cls || [NSBundle bundleForClass:cls] == [NSBundle bundleForClass:UICollectionViewLayout.class]) return;
    for (Class c = cls; c; c = class_getSuperclass(c)) {
        if (objc_getAssociatedObject(c, &kDKMixLayoutInstalled)) return;
    }
    SEL item = @selector(layoutAttributesForItemAtIndexPath:);
    SEL elements = @selector(layoutAttributesForElementsInRect:);
    SEL size = @selector(collectionViewContentSize);
    Method im = class_getInstanceMethod(cls, item);
    Method em = class_getInstanceMethod(cls, elements);
    Method sm = class_getInstanceMethod(cls, size);
    if (!im || !em || !sm) return;
    UICollectionViewLayoutAttributes *(*rawItem)(id, SEL, NSIndexPath *) =
        (UICollectionViewLayoutAttributes *(*)(id, SEL, NSIndexPath *))method_getImplementation(im);
    NSArray *(*rawElements)(id, SEL, CGRect) = (NSArray *(*)(id, SEL, CGRect))method_getImplementation(em);
    CGSize (*rawSize)(id, SEL) = (CGSize (*)(id, SEL))method_getImplementation(sm);

    CGRect (^slotForLayout)(UICollectionViewLayout *, NSIndexPath *) = ^CGRect(UICollectionViewLayout *l, NSIndexPath *path) {
        UICollectionView *cv = l.collectionView;
        if (!path || path.section >= cv.numberOfSections || path.item >= [cv numberOfItemsInSection:path.section]) return CGRectZero;
        CGRect frame = [rawItem(l, item, path) frame];
        frame.size.height = DKMixRemainingHeight(CGRectGetWidth(cv.bounds), frame.size.width, frame.size.height);
        return frame;
    };
    class_replaceMethod(cls, item, imp_implementationWithBlock(^UICollectionViewLayoutAttributes *(UICollectionViewLayout *l, NSIndexPath *ip) {
        NSIndexPath *path = objc_getAssociatedObject(l, &kDKMixEmptyPath);
        if (!path || objc_getAssociatedObject(l, &kDKMixLayoutReading)) return rawItem(l, item, ip);
        objc_setAssociatedObject(l, &kDKMixLayoutReading, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        CGRect slot = slotForLayout(l, path);
        UICollectionViewLayoutAttributes *attr = rawItem(l, item, ip);
        objc_setAssociatedObject(l, &kDKMixLayoutReading, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return slot.size.height > 0 ? DKMixCompactAttribute(attr, path, slot) : attr;
    }), method_getTypeEncoding(im));
    class_replaceMethod(cls, elements, imp_implementationWithBlock(^NSArray *(UICollectionViewLayout *l, CGRect rect) {
        NSIndexPath *path = objc_getAssociatedObject(l, &kDKMixEmptyPath);
        if (!path || objc_getAssociatedObject(l, &kDKMixLayoutReading)) return rawElements(l, elements, rect);
        objc_setAssociatedObject(l, &kDKMixLayoutReading, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        CGRect slot = slotForLayout(l, path);
        CGRect query = CGRectUnion(rect, CGRectOffset(rect, 0, slot.size.height));
        NSArray *attrs = rawElements(l, elements, query);
        objc_setAssociatedObject(l, &kDKMixLayoutReading, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (slot.size.height <= 0) return attrs;
        NSMutableArray *result = [NSMutableArray arrayWithCapacity:attrs.count];
        for (UICollectionViewLayoutAttributes *attr in attrs) {
            [result addObject:DKMixCompactAttribute(attr, path, slot)];
        }
        return result;
    }), method_getTypeEncoding(em));
    class_replaceMethod(cls, size, imp_implementationWithBlock(^CGSize(UICollectionViewLayout *l) {
        NSIndexPath *path = objc_getAssociatedObject(l, &kDKMixEmptyPath);
        if (!path || objc_getAssociatedObject(l, &kDKMixLayoutReading)) return rawSize(l, size);
        objc_setAssociatedObject(l, &kDKMixLayoutReading, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        CGSize value = rawSize(l, size);
        CGRect slot = slotForLayout(l, path);
        objc_setAssociatedObject(l, &kDKMixLayoutReading, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        value.height = MAX(0, value.height - slot.size.height);
        return value;
    }), method_getTypeEncoding(sm));
    objc_setAssociatedObject(cls, &kDKMixLayoutInstalled, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void DKMixUpdateItemClassification(UICollectionView *mix,
                                          AWEProfileMixItemCollectionViewCell *cell,
                                          NSIndexPath *path,
                                          NSMutableSet *hidden,
                                          BOOL hidePrivate,
                                          BOOL hideManager) {
    if (!cell || !path || ![cell isKindOfClass:%c(AWEProfileMixItemCollectionViewCell)]) return;
    NSString *title = cell.titleLabel.text ?: cell.accessibilityLabel;
    BOOL remove = (hidePrivate && [title isEqualToString:@"私密作品"])
               || (hideManager && [title isEqualToString:@"合集管理"]);
    if (remove) [hidden addObject:path];
    else [hidden removeObject:path];
    DKAdjustAlpha(cell, remove ? 0.0 : 1.0);
}

// 原生和 INS 共用作品分页。只识别两个管理入口，其他合集、日常等条目不参与折叠。
static void DKMixSync(UICollectionView *mix) {
    [gMixLists addObject:mix];
    BOOL hidePrivate = DKPrefBool(DKKeyProfileHidePrivateWorks);
    BOOL hideManager = DKPrefBool(DKKeyProfileHideMixManager);
    NSSet *previous = objc_getAssociatedObject(mix, &kDKMixHiddenPaths);
    if (!hidePrivate && !hideManager && !previous) return;
    NSMutableSet *hidden = previous.mutableCopy ?: [NSMutableSet set];
    NSInteger secCount = mix.numberOfSections;
    NSInteger itemCount = secCount == 1 ? [mix numberOfItemsInSection:0] : 0;
    for (NSIndexPath *p in previous) {
        if (secCount != 1 || p.section != 0 || p.item < 0 || p.item >= itemCount) {
            [hidden removeObject:p];
        }
    }
    for (UIView *sub in mix.subviews) {
        if (![sub isKindOfClass:%c(AWEProfileMixItemCollectionViewCell)]) continue;
        AWEProfileMixItemCollectionViewCell *cell = (AWEProfileMixItemCollectionViewCell *)sub;
        NSIndexPath *path = [mix indexPathForCell:cell];
        if (!path) continue;
        DKMixUpdateItemClassification(mix, cell, path, hidden, hidePrivate, hideManager);
    }
    if (![hidden isEqualToSet:previous] && (previous || hidden.count)) {
        objc_setAssociatedObject(mix, &kDKMixHiddenPaths, hidden.count ? hidden : nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
        [mix.collectionViewLayout invalidateLayout];
    }
    AWEProfileMixCollectionViewCell *mixCell = DKMixParentCell(mix);
    if (mixCell) gDKMixMixCellSeen++;
    UICollectionView *list = DKMixParentList(mix);
    BOOL empty = hidden.count && secCount == 1 && itemCount > 0 && itemCount == (NSInteger)hidden.count;
    DKMixApplyCellCollapsed(mixCell, mix, empty);
    if (list) {
        DKMixEnsureOuterDelegateHooked(list);
        NSIndexPath *mixPath = mixCell ? [list indexPathForCell:mixCell] : nil;
        NSIndexPath *oldPath = objc_getAssociatedObject(list, &kDKMixEmptyPath);
        if (empty && !mixPath) return; // 外层刚开始构建，待 layoutSubviews 绑定真实 indexPath。
        if (empty != (oldPath != nil) || (empty && (![oldPath isEqual:mixPath] ||
            !objc_getAssociatedObject(list.collectionViewLayout, &kDKMixEmptyPath)))) {
            if (empty) DKMixInstallLayout(list.collectionViewLayout);
            objc_setAssociatedObject(list, &kDKMixEmptyPath, empty ? mixPath : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(list.collectionViewLayout, &kDKMixEmptyPath, empty ? mixPath : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (empty) [gCollapsedWorkLists addObject:list];
            objc_setAssociatedObject(list, &kDKMixEmpty, empty ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [list.collectionViewLayout invalidateLayout];
            DKMixScheduleOuterRelayout(list);
        }
    }
}

void DKProfileMixRefresh(void) {
    // 行高归零时内层列表可能已离开父视图，单独恢复作品列表的高度。
    for (AWEProfileMixCollectionViewCell *mixCell in gMixCells.allObjects) {
        DKMixApplyCellCollapsed(mixCell, nil, NO);
    }
    for (UICollectionView *list in gCollapsedWorkLists.allObjects) {
        objc_setAssociatedObject(list, &kDKMixEmpty, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(list, &kDKMixEmptyPath, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(list.collectionViewLayout, &kDKMixEmptyPath, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [list.collectionViewLayout invalidateLayout];
        DKMixScheduleOuterRelayout(list);
    }
    [gCollapsedWorkLists removeAllObjects];
    for (UICollectionView *mix in gMixLists.allObjects) {
        objc_setAssociatedObject(mix, &kDKMixHiddenPaths, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        for (UIView *sub in mix.subviews) {
            if ([sub isKindOfClass:UICollectionViewCell.class]) DKAdjustAlpha(sub, 1.0);
        }
        DKMixApplyCellCollapsed(DKMixParentCell(mix), mix, NO);
        [mix.collectionViewLayout invalidateLayout];
        [mix setNeedsLayout];
        // 开关状态变了：立刻按新开关重新分类一遍（不再等下一次 layoutSubviews）。
        DKMixSync(mix);
    }
}

/// 探针：作品分页入口（私密作品 / 合集管理）的识别与折叠状态。
NSString *DKProfileMixStatus(void) {
    NSMutableString *out = [NSMutableString string];
    [out appendFormat:@"入口隐藏=私密作品:%d 合集管理:%d 内层列表=%lu 已折叠=%lu\n",
        DKPrefBool(DKKeyProfileHidePrivateWorks), DKPrefBool(DKKeyProfileHideMixManager),
        (unsigned long)gMixLists.allObjects.count, (unsigned long)gCollapsedWorkLists.allObjects.count];
    Class baseCls = NSClassFromString(@"AWEBaseListViewController");
    BOOL hooked = baseCls && [baseCls instancesRespondToSelector:@selector(awelistkit_sizeForItemAtSectionIndex:itemIndex:)];
    [out appendFormat:@"  AWEListKit尺寸: 类存在=%d 选择器=%d hook已装=%d 问尺寸=%ld 命中清空=%ld 见入口格=%ld\n",
        baseCls != nil, hooked, gDKMixListKitHooked, (long)gDKMixSizeQueries, (long)gDKMixSizeHits, (long)gDKMixMixCellSeen];
    for (UICollectionView *mix in gMixLists.allObjects) {
        if (!mix.window) continue;
        NSSet *hidden = objc_getAssociatedObject(mix, &kDKMixHiddenPaths);
        NSMutableArray<NSString *> *items = [NSMutableArray array];
        for (UIView *sub in mix.subviews) {
            if (![sub isKindOfClass:%c(AWEProfileMixItemCollectionViewCell)]) continue;
            AWEProfileMixItemCollectionViewCell *cell = (AWEProfileMixItemCollectionViewCell *)sub;
            NSIndexPath *p = [mix indexPathForCell:cell];
            NSString *title = cell.titleLabel.text ?: cell.accessibilityLabel ?: @"?";
            [items addObject:[NSString stringWithFormat:@"%ld:%@ w=%.0f a=%.2f%@", (long)(p ? p.item : -1), title,
                CGRectGetWidth(cell.bounds), cell.alpha, [hidden containsObject:p] ? @"(隐)" : @""]];
        }
        UICollectionView *list = DKMixParentList(mix);
        NSIndexPath *emptyPath = list ? objc_getAssociatedObject(list, &kDKMixEmptyPath) : nil;
        [out appendFormat:@"  mix 节=%ld 项=%ld 已隐=%lu 折叠=%d 父=%@ 入口项=%@ 内容尺寸=%@ 项[%@]\n",
            (long)mix.numberOfSections, (long)(mix.numberOfSections == 1 ? [mix numberOfItemsInSection:0] : 0),
            (unsigned long)hidden.count, [objc_getAssociatedObject(list, &kDKMixEmpty) boolValue],
            NSStringFromClass(list.class), emptyPath ? [NSString stringWithFormat:@"%@/%@", @(emptyPath.section), @(emptyPath.item)] : @"无",
            NSStringFromCGSize(mix.contentSize), [items componentsJoinedByString:@", "]];
        if (list) {
            Class layoutCls = object_getClass(list.collectionViewLayout);
            BOOL installed = layoutCls != nil && objc_getAssociatedObject(layoutCls, &kDKMixLayoutInstalled) != nil;
            NSIndexPath *layoutPath = objc_getAssociatedObject(list.collectionViewLayout, &kDKMixEmptyPath);
            [out appendFormat:@"    layout=%@ 已装=%d layout入口=%@\n",
                NSStringFromClass(layoutCls), installed,
                layoutPath ? [NSString stringWithFormat:@"%@/%@", @(layoutPath.section), @(layoutPath.item)] : @"无"];
        }
    }
    return out;
}

%hook AWEProfileMixCollectionView
- (void)layoutSubviews {
    %orig;
    DKMixSync(self);
}
- (void)reloadData {
    %orig;
    DKMixSync(self);
}
%end

%hook AWEProfileMixItemCollectionViewCell
- (void)prepareForReuse {
    DKAdjustAlpha(self, 1.0);
    %orig;
}
%end

%hook AWEProfileMixCollectionViewCell
+ (CGSize)itemSizeWithCollectionView:(UICollectionView *)list {
    CGSize size = %orig;
    if (list && objc_getAssociatedObject(list, &kDKMixEmpty)) size.height = 0;
    return size;
}
+ (CGSize)itemSizeWithCollectionView:(UICollectionView *)list mixDataSource:(id)source {
    CGSize size = %orig;
    if ((list && objc_getAssociatedObject(list, &kDKMixEmpty))
        || (source && objc_getAssociatedObject(source, &kDKMixEmpty))) {
        size.height = 0;
    }
    return size;
}
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if ([objc_getAssociatedObject(self, &kDKMixCellCollapsed) boolValue]) return nil;
    return %orig;
}
- (void)prepareForReuse {
    DKMixApplyCellCollapsed(self, nil, NO);
    %orig;
}
%end

%group DKMixItemSize
%hook AWEProfileMixViewController
- (CGSize)collectionView:(UICollectionView *)list layout:(UICollectionViewLayout *)layout sizeForItemAtIndexPath:(NSIndexPath *)path {
    NSSet *hidden = objc_getAssociatedObject(list, &kDKMixHiddenPaths);
    if ([hidden containsObject:path]) return CGSizeZero;
    CGSize size = %orig;
    if (hidden.count == 1 && list.numberOfSections == 1 && [list numberOfItemsInSection:0] == 2)
        size.width = MAX(size.width, CGRectGetWidth(list.bounds) - 38.0);
    return size;
}
%end
%end

%group DKMixDataSource
%hook AWEProfileMixViewController
- (UICollectionViewCell *)collectionView:(UICollectionView *)mix cellForItemAtIndexPath:(NSIndexPath *)path {
    UICollectionViewCell *cell = %orig;
    if ([cell isKindOfClass:%c(AWEProfileMixItemCollectionViewCell)]) {
        BOOL hidePrivate = DKPrefBool(DKKeyProfileHidePrivateWorks);
        BOOL hideManager = DKPrefBool(DKKeyProfileHideMixManager);
        if (hidePrivate || hideManager) {
            NSSet *previous = objc_getAssociatedObject(mix, &kDKMixHiddenPaths);
            NSMutableSet *hidden = previous.mutableCopy ?: [NSMutableSet set];
            DKMixUpdateItemClassification(mix, (AWEProfileMixItemCollectionViewCell *)cell, path, hidden, hidePrivate, hideManager);
            if (![hidden isEqualToSet:previous] && (previous || hidden.count)) {
                objc_setAssociatedObject(mix, &kDKMixHiddenPaths, hidden.count ? hidden : nil, OBJC_ASSOCIATION_COPY_NONATOMIC);
                [mix.collectionViewLayout invalidateLayout];
            }
        }
    }
    return cell;
}
%end
%end

// 作品列表（AWEListKit）里入口项所在的「分区」：入口格子挂在哪个分区就是哪个。
// 优先用入口项 indexPath 的 section；取不到时在可见 cell 里找 AWEProfileMixCollectionViewCell。
static NSInteger DKMixEntrySectionInListVC(AWEBaseListViewController *vc, UICollectionView *list) {
    if (!list) return NSNotFound;
    NSIndexPath *emptyPath = objc_getAssociatedObject(list, &kDKMixEmptyPath);
    if (emptyPath) return emptyPath.section;
    for (UICollectionViewCell *cell in list.visibleCells) {
        if ([NSStringFromClass(cell.class) isEqualToString:@"AWEProfileMixCollectionViewCell"]) {
            NSIndexPath *p = [list indexPathForCell:cell];
            if (p) return p.section;
        }
    }
    return NSNotFound;
}

static BOOL DKMixIsCollapsedSectionInListVC(AWEBaseListViewController *vc, NSInteger section, NSInteger itemOrNegOne) {
    UICollectionView *list = [vc respondsToSelector:@selector(collectionView)] ? vc.collectionView : nil;
    if (!list || ![objc_getAssociatedObject(list, &kDKMixEmpty) boolValue]) return NO;
    NSInteger entrySection = DKMixEntrySectionInListVC(vc, list);
    if (entrySection == NSNotFound || section != entrySection) return NO;
    // 入口分区只有 1 项（item 0）；itemOrNegOne < 0 是在问分区级属性（间距等）。
    return itemOrNegOne < 0 || itemOrNegOne == 0;
}

%group DKMixListKitSizing
%hook AWEBaseListViewController
- (CGSize)awelistkit_sizeForItemAtSectionIndex:(NSInteger)sectionIndex itemIndex:(NSInteger)itemIndex {
    gDKMixSizeQueries++;
    if (DKMixIsCollapsedSectionInListVC(self, sectionIndex, itemIndex)) {
        gDKMixSizeHits++;
        return CGSizeMake(CGRectGetWidth(self.collectionView.bounds), 0.0);
    }
    return %orig;
}
- (CGFloat)awelistkit_minimumInteritemSpacingAtSectionIndex:(NSInteger)sectionIndex {
    if (DKMixIsCollapsedSectionInListVC(self, sectionIndex, -1)) return 0.0;
    return %orig;
}
- (CGFloat)awelistkit_minimumColumnSpacingAtSectionIndex:(NSInteger)sectionIndex {
    if (DKMixIsCollapsedSectionInListVC(self, sectionIndex, -1)) return 0.0;
    return %orig;
}
%end
%end

%group DKMixDCFeedInsetSizing
%hook AWEDCFeedListViewController
- (UIEdgeInsets)awelistkit_insetAtSectionIndex:(NSInteger)sectionIndex {
    if (DKMixIsCollapsedSectionInListVC(self, sectionIndex, -1)) return UIEdgeInsetsZero;
    return %orig;
}
%end
%end

%ctor {
    gMixLists = [NSHashTable weakObjectsHashTable];
    gCollapsedWorkLists = [NSHashTable weakObjectsHashTable];
    gMixCells = [NSHashTable weakObjectsHashTable];
    gHookedOuterDelegateClasses = [NSMutableSet set];
    gOrigOuterSizeIMPs = [NSMutableDictionary dictionary];
    %init;
    Class cls = NSClassFromString(@"AWEProfileMixViewController");
    if ([cls instancesRespondToSelector:@selector(collectionView:layout:sizeForItemAtIndexPath:)]) {
        %init(DKMixItemSize);
    }
    if ([cls instancesRespondToSelector:@selector(collectionView:cellForItemAtIndexPath:)]) {
        %init(DKMixDataSource);
    }
    Class baseListCls = NSClassFromString(@"AWEBaseListViewController");
    if ([baseListCls instancesRespondToSelector:@selector(awelistkit_sizeForItemAtSectionIndex:itemIndex:)]) {
        %init(DKMixListKitSizing);
        gDKMixListKitHooked = YES;
    }
    Class dcFeedCls = NSClassFromString(@"AWEDCFeedListViewController");
    if ([dcFeedCls instancesRespondToSelector:@selector(awelistkit_insetAtSectionIndex:)]) {
        %init(DKMixDCFeedInsetSizing);
    }
}
