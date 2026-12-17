//
//  DKInsMoreMenuProbe.m
//  DYKiller / ins7probe
//
//  更多菜单探针实现：只读记录原生菜单结构。
//  绝不隐藏原生 sheet、绝不覆盖自绘菜单、绝不拦截任何点击。
//

#import "DKInsMoreMenuProbe.h"
#import <objc/runtime.h>

static NSString *const kDKProbeLogDefaultsKey = @"DYKillerInsMoreMenuProbeLog";
static NSString *gDKProbeLog = nil;
static __weak UIView *gDKProbeLastRoot = nil;
static NSMutableSet<NSString *> *gDKProbeSeenEntries = nil;

static NSString *DKProbeNorm(NSString *text) {
    if (![text isKindOfClass:NSString.class]) return @"";
    return [[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
        stringByReplacingOccurrencesOfString:@" " withString:@""];
}

// 抖音号打码：只留后 2 位
static NSString *DKProbeMaskDouyinID(NSString *text) {
    NSRange r = [text rangeOfString:@"抖音号"];
    if (r.location == NSNotFound) return text;
    NSString *tail = [text substringFromIndex:NSMaxRange(r)];
    tail = [tail stringByTrimmingCharactersInSet:
        [NSCharacterSet characterSetWithCharactersInString:@":： \t"]];
    NSString *suffix = tail.length >= 2 ? [tail substringFromIndex:tail.length - 2] : @"";
    return [NSString stringWithFormat:@"抖音号: ***%@", suffix];
}

static BOOL DKProbeIsMenuTitle(NSString *norm) {
    static NSArray<NSString *> *keys = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        keys = @[ @"举报", @"拉黑", @"不让", @"分享名片", @"联系客服",
                  @"发私信", @"设置备注", @"加朋友", @"关注", @"复制抖音号" ];
    });
    for (NSString *k in keys) if ([norm containsString:k]) return YES;
    return NO;
}

static void DKProbeCollectLabels(UIView *root, NSMutableArray<UILabel *> *out) {
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    while (queue.count > 0) {
        UIView *cur = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if ([cur isKindOfClass:UILabel.class] && ((UILabel *)cur).text.length > 0)
            [out addObject:(UILabel *)cur];
        if (queue.count < 600) [queue addObjectsFromArray:cur.subviews];
    }
}

static NSString *DKProbeFrameStr(UIView *v) {
    CGRect f = v.frame;
    return [NSString stringWithFormat:@"(%.0f,%.0f,%.0f,%.0f)",
            f.origin.x, f.origin.y, f.size.width, f.size.height];
}

static void DKProbeDumpTree(UIView *v, NSInteger depth, NSInteger *budget,
                            NSMutableString *out) {
    if (*budget <= 0) return;
    (*budget)--;
    NSMutableString *indent = [NSMutableString string];
    for (NSInteger i = 0; i < depth; i++) [indent appendString:@"  "];
    NSString *extra = @"";
    if ([v isKindOfClass:UILabel.class]) {
        NSString *t = ((UILabel *)v).text ?: @"";
        if ([t containsString:@"抖音号"]) t = DKProbeMaskDouyinID(t);
        else if (t.length > 24) t = [[t substringToIndex:24] stringByAppendingString:@"…"];
        extra = [NSString stringWithFormat:@" text=\"%@\"", t];
    } else if ([v isKindOfClass:UIButton.class]) {
        extra = [NSString stringWithFormat:@" title=\"%@\"",
                 [(UIButton *)v titleForState:UIControlStateNormal] ?: @""];
    }
    [out appendFormat:@"%@%@ frame=%@ alpha=%.2f hidden=%d interact=%d%@\n",
         indent, NSStringFromClass(v.class), DKProbeFrameStr(v),
         v.alpha, v.hidden, v.userInteractionEnabled, extra];
    if (depth >= 12) {
        if (v.subviews.count > 0)
            [out appendFormat:@"%@  …(%lu subviews 省略,深度上限)\n",
                 indent, (unsigned long)v.subviews.count];
        return;
    }
    for (UIView *sub in v.subviews) DKProbeDumpTree(sub, depth + 1, budget, out);
}

static NSString *DKProbeGestureDesc(UIGestureRecognizer *g) {
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    @try {
        NSArray *targets = [g valueForKey:@"_targets"];
        for (id t in targets) {
            id target = nil; SEL action = NULL;
            @try { target = [t valueForKey:@"_target"]; } @catch (__unused NSException *e) {}
            @try {
                NSValue *v = [t valueForKey:@"_action"];
                if ([v isKindOfClass:NSValue.class]) [v getValue:&action];
            } @catch (__unused NSException *e) {}
            [parts addObject:[NSString stringWithFormat:@"%@->%@",
                              target ? NSStringFromClass([target class]) : @"?",
                              action ? NSStringFromSelector(action) : @"?"]];
        }
    } @catch (__unused NSException *e) {}
    return [NSString stringWithFormat:@"%@ enabled=%d targets=[%@]",
            NSStringFromClass(g.class), g.enabled,
            [parts componentsJoinedByString:@", "]];
}

static NSString *DKProbeLabelsInside(UIView *v) {
    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
    DKProbeCollectLabels(v, labels);
    NSMutableArray<NSString *> *texts = [NSMutableArray array];
    for (UILabel *l in labels) {
        NSString *t = l.text ?: @"";
        if ([t containsString:@"抖音号"]) t = DKProbeMaskDouyinID(t);
        [texts addObject:t];
    }
    return [texts componentsJoinedByString:@"|"];
}

static void DKProbeDumpClickables(UIView *root, NSMutableString *out) {
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    NSInteger found = 0;
    while (queue.count > 0 && found < 80) {
        UIView *cur = queue.firstObject;
        [queue removeObjectAtIndex:0];
        [queue addObjectsFromArray:cur.subviews];
        BOOL isControl = [cur isKindOfClass:UIControl.class];
        BOOL isCell = [cur isKindOfClass:UICollectionViewCell.class] ||
                      [cur isKindOfClass:UITableViewCell.class];
        NSMutableArray<UIGestureRecognizer *> *taps = [NSMutableArray array];
        for (UIGestureRecognizer *g in cur.gestureRecognizers)
            if ([g isKindOfClass:UITapGestureRecognizer.class]) [taps addObject:g];
        if (!isControl && !isCell && taps.count == 0) continue;
        found++;
        [out appendFormat:@"- %@ frame=%@ alpha=%.2f hidden=%d interact=%d labels=\"%@\"\n",
             NSStringFromClass(cur.class), DKProbeFrameStr(cur), cur.alpha,
             cur.hidden, cur.userInteractionEnabled, DKProbeLabelsInside(cur)];
        if (isControl) {
            UIControl *c = (UIControl *)cur;
            [out appendFormat:@"  control enabled=%d selected=%d highlighted=%d\n",
                 c.enabled, c.selected, c.highlighted];
            for (id target in c.allTargets) {
                NSArray<NSString *> *actions =
                    [c actionsForTarget:target forControlEvent:UIControlEventAllEvents];
                [out appendFormat:@"  target %@ actions=%@\n",
                     NSStringFromClass([target class]), actions];
            }
            if (c.allTargets.count == 0) [out appendString:@"  target (无)\n"];
        }
        if (isCell) {
            for (UIView *anc = cur.superview; anc; anc = anc.superview) {
                if ([anc isKindOfClass:UICollectionView.class]) {
                    UICollectionView *cv = (UICollectionView *)anc;
                    NSIndexPath *ip = [cv indexPathForCell:(UICollectionViewCell *)cur];
                    [out appendFormat:@"  collectionCell indexPath=%@ cv=%@ delegate=%@ dataSource=%@\n",
                         ip, NSStringFromClass(cv.class),
                         cv.delegate ? NSStringFromClass([cv.delegate class]) : @"(nil)",
                         cv.dataSource ? NSStringFromClass([cv.dataSource class]) : @"(nil)"];
                    break;
                }
                if ([anc isKindOfClass:UITableView.class]) {
                    UITableView *tv = (UITableView *)anc;
                    NSIndexPath *ip = [tv indexPathForCell:(UITableViewCell *)cur];
                    [out appendFormat:@"  tableCell indexPath=%@ tv=%@ delegate=%@ dataSource=%@\n",
                         ip, NSStringFromClass(tv.class),
                         tv.delegate ? NSStringFromClass([tv.delegate class]) : @"(nil)",
                         tv.dataSource ? NSStringFromClass([tv.dataSource class]) : @"(nil)"];
                    break;
                }
            }
        }
        for (UIGestureRecognizer *g in taps)
            [out appendFormat:@"  tapGesture %@\n", DKProbeGestureDesc(g)];
    }
    if (found == 0) [out appendString:@"(未发现 UIControl/cell/tap 手势)\n"];
}

BOOL DKInsMoreMenuProbeScan(UIView *root, NSString *entry,
                            UIViewController *presented,
                            UIViewController *presenter) {
    if (!root) return NO;   // willAppear 时可能尚无 window，照样记录时机
    NSMutableArray<UILabel *> *labels = [NSMutableArray array];
    DKProbeCollectLabels(root, labels);
    NSMutableSet<NSString *> *matched = [NSMutableSet set];
    for (UILabel *l in labels) {
        NSString *norm = DKProbeNorm(l.text);
        if (DKProbeIsMenuTitle(norm)) [matched addObject:norm];
    }
    if (matched.count < 3) return NO;

    // 同一 root 同一入口只记一次（layout 高频触发防刷屏）；新 root 重新开始一份日志
    if (gDKProbeLastRoot != root) {
        gDKProbeLastRoot = root;
        gDKProbeSeenEntries = [NSMutableSet set];
        gDKProbeLog = nil;
    }
    if ([gDKProbeSeenEntries containsObject:entry]) return YES;
    [gDKProbeSeenEntries addObject:entry];

    NSDateFormatter *fmt = [[NSDateFormatter alloc] init];
    fmt.dateFormat = @"yyyy-MM-dd HH:mm:ss";
    NSMutableString *out = [NSMutableString string];
    if (!gDKProbeLog) {
        [out appendFormat:@"[DYKiller 更多菜单探针] 版本=0.7.7-ins11 时间=%@\n",
             [fmt stringFromDate:[NSDate date]]];
    }
    [out appendFormat:@"\n=== 入口 %@ 时间=%@ ===\n", entry, [fmt stringFromDate:[NSDate date]]];
    [out appendFormat:@"root 类=%@ frame=%@ window=%@\n",
         NSStringFromClass(root.class), DKProbeFrameStr(root),
         root.window ? NSStringFromClass(root.window.class) : @"(nil)"];
    if (presented || presenter) {
        [out appendFormat:@"呈现路径 presenter=%@ presented=%@ presentedStyle=%ld\n",
             presenter ? NSStringFromClass(presenter.class) : @"(nil)",
             presented ? NSStringFromClass(presented.class) : @"(nil)",
             (long)(presented ? presented.modalPresentationStyle : -1)];
    }
    // 响应链上的 VC
    NSMutableArray<NSString *> *chain = [NSMutableArray array];
    for (UIResponder *r = root; r; r = r.nextResponder) {
        if ([r isKindOfClass:UIViewController.class])
            [chain addObject:NSStringFromClass(r.class)];
        if (chain.count >= 6) break;
    }
    [out appendFormat:@"响应链 VC: %@\n", [chain componentsJoinedByString:@" -> "]];
    [out appendFormat:@"命中菜单文字(%lu): %@\n",
         (unsigned long)matched.count,
         [[matched.allObjects sortedArrayUsingSelector:@selector(compare:)]
             componentsJoinedByString:@", "]];

    [out appendString:@"\n--- 顶部标签（昵称/抖音号，只记结构）---\n"];
    for (UILabel *l in labels) {
        NSString *t = l.text ?: @"";
        if ([t containsString:@"抖音号"]) {
            [out appendFormat:@"%@ frame=%@ text=\"%@\"\n",
                 NSStringFromClass(l.class), DKProbeFrameStr(l), DKProbeMaskDouyinID(t)];
        }
    }

    [out appendString:@"\n--- 可点击元素 ---\n"];
    DKProbeDumpClickables(root, out);

    [out appendString:@"\n--- 视图树（深度<=12，节点<=600）---\n"];
    NSInteger budget = 600;
    DKProbeDumpTree(root, 0, &budget, out);
    if (budget <= 0) [out appendString:@"…(节点上限截断)\n"];

    gDKProbeLog = gDKProbeLog ? [gDKProbeLog stringByAppendingString:out] : [out copy];
    [[NSUserDefaults standardUserDefaults] setObject:gDKProbeLog forKey:kDKProbeLogDefaultsKey];
    NSLog(@"[DYKiller ins7probe] more-menu probe entry=%@ matched=%lu logLines=%lu",
          entry, (unsigned long)matched.count,
          (unsigned long)[gDKProbeLog componentsSeparatedByString:@"\n"].count);
    return YES;
}

static void DKProbeToast(UIViewController *presenter, NSString *text) {
    UIWindow *window = presenter.viewIfLoaded.window;
    if (!window) {
        for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
            if (![scene isKindOfClass:UIWindowScene.class]) continue;
            for (UIWindow *w in ((UIWindowScene *)scene).windows)
                if (w.isKeyWindow) { window = w; break; }
            if (window) break;
        }
    }
    if (!window) return;
    UILabel *toast = [[UILabel alloc] init];
    toast.text = text;
    toast.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightMedium];
    toast.textColor = UIColor.whiteColor;
    toast.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.84];
    toast.textAlignment = NSTextAlignmentCenter;
    toast.numberOfLines = 2;
    toast.layer.cornerRadius = 16.0;
    toast.layer.masksToBounds = YES;
    toast.alpha = 0.0;
    CGSize sz = [toast sizeThatFits:CGSizeMake(300.0, 60.0)];
    CGFloat w = ceil(sz.width) + 28.0;
    CGFloat h = ceil(sz.height) + 16.0;
    toast.frame = CGRectMake((CGRectGetWidth(window.bounds) - w) * 0.5,
                             CGRectGetHeight(window.bounds) * 0.5 - h * 0.5, w, h);
    [window addSubview:toast];
    [UIView animateWithDuration:0.18 animations:^{ toast.alpha = 1.0; } completion:^(__unused BOOL f) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.8 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            [UIView animateWithDuration:0.22 animations:^{ toast.alpha = 0.0; }
                             completion:^(__unused BOOL d) { [toast removeFromSuperview]; }];
        });
    }];
}

void DKInsMoreMenuProbeCopyLog(UIViewController *presenter) {
    NSString *log = gDKProbeLog ?:
        [[NSUserDefaults standardUserDefaults] stringForKey:kDKProbeLogDefaultsKey];
    if (log.length == 0) {
        DKProbeToast(presenter, @"暂无探针日志，请先去他人主页点一次「···」");
        return;
    }
    UIPasteboard.generalPasteboard.string = log;
    NSUInteger lines = [log componentsSeparatedByString:@"\n"].count;
    DKProbeToast(presenter,
        [NSString stringWithFormat:@"探针日志已复制（%lu 行）", (unsigned long)lines]);
}
