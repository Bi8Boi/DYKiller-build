//
//  DKInstagramProfileHooks.xm
//  DYKiller / DYveil
//
//  Instagram 风格个人主页（我的 AWEUserHomeViewControllerV2 & 作者主页 AWEUserDetailViewControllerV2）：
//   - 顶部导航替换为 Instagram 风格（本人：+ / 用户名▾ / DYveil 设置 + ≡；作者：< / 用户名 / 搜索 + •••）；
//   - 主页头部卡替换为 Instagram 风格（84pt 圆形头像 + 共享便签气泡 + 姓名 + 三列数据 + 简介 + 圆角双按钮），
//     并同步调整 headerHeight / headerViewHeight，消除抖音原生背景横幅、功能区和服务卡片杂乱占位；
//   - 所有按钮全部真实桥接至抖音原生主页操作（发布/编辑资料/分享主页/侧边栏/关注/私信/粉丝关注列表）以及 DYveil 设置；
//   - 作品标签栏（AWERLSegmentItemView）切换为 Instagram 纯图标风格；
//   - 严格限定仅在开启 Instagram风 + 个人主页子开关时生效，关闭后即时无损还原。
//

#import "DKInstagramPalette.h"
#import "DKInstagramSystemThemeSync.h"
#import "DKInstagramProfileViews.h"
#import "DKInstagramAuthorView.h"
#import "DKProfileClean.h"
#import "DKProfilePublishInfo.h"
#import <arpa/inet.h>
#import "DKInstagramNoteComposer.h"
#import "DKInstagramRuntimeBridge.h"
#import "DKInstagramStyle.h"
#import "DKContextSearchRouter.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DouyinHeaders.h"

#import <objc/message.h>
#import <objc/runtime.h>

@interface AWERLTabListViewController : UIViewController
@end

@interface AWERLPageViewController : UIViewController
@end

@interface AWEUserHomeViewControllerV2 : UIViewController
@end

@interface AWEUserDetailViewControllerV2 : UIViewController
@end

@interface AWEProfileHeaderContainerViewController : UIViewController
@end

@interface AWEProfileNavigationPlatformV2DualContainerView : UIView
@end

@interface AWEProfileNormalBannerView : UIView
@end

@interface AWERLSegmentView : UIView
@end

@interface AWERLSegmentItemView : UIView
@end

@interface AWERLTabListTopView : UIView
@end

@interface AWEProfileHeaderMyProfileViewController : UIViewController
@end

@interface AWEProfileSocialStatisticViewV2 : UIView
@end

static char kDKInsProfNavOverlayKey;
static char kDKInsProfHeaderOverlayKey;
static char kDKInsProfHeaderRenderSigKey;
static char kDKInsProfSavedAlphaKey;
static char kDKInsProfSavedSegFrameKey;
static char kDKInsProfSavedScrollStateKey;
static char kDKInsProfSavedSubCenterKey;
static BOOL gDKInsUpdatingProfileHeader = NO;
static char kDKInsProfSavedBgKey;
static char kDKInsProfBannerAlphaKey;
static char kDKInsProfTabIconKey;
static char kDKInsProfTabSelectedKey;
static char kDKInsProfTabRenderSigKey;
static NSInteger gDKInsProfLastTabOrderActive = -1;
static char kDKInsProfSegHairlineKey;
static char kDKInsProfSegUnderlineKey;

static NSHashTable<UIViewController *> *gDKInsProfileVCs = nil;
static NSHashTable<AWEProfileHeaderContainerViewController *> *gDKInsProfileHeaders = nil;
static NSHashTable<UIView *> *gDKInsProfileNavViews = nil;
static NSMapTable<UIView *, UIViewController *> *gDKInsProfileNavOwners;
static NSMapTable<UIViewController *, UIView *> *gDKInsProfileOwnerNavContainers;
static NSHashTable<AWEProfileNormalBannerView *> *gDKInsProfileBanners = nil;
static NSHashTable<UIView *> *gDKInsProfileSegmentViews = nil;
static NSHashTable<UIView *> *gDKInsProfileTabItems = nil;
static NSHashTable<UIView *> *gDKInsProfileTabTopViews = nil;

#pragma mark - 真实用户信息抽取与原生路由

static id DKInsProfSafeVal(id obj, NSString *key) {
    if (!obj || !key.length) return nil;
    @try { return [obj valueForKey:key]; } @catch (__unused NSException *e) { return nil; }
}

static NSString *DKInsProfFirstURL(id urlModel) {
    if (!urlModel) return nil;
    NSString *fallback = nil;
    for (NSString *k in @[ @"originURLList", @"URLList", @"urlList" ]) {
        id arr = DKInsProfSafeVal(urlModel, k);
        if (![arr isKindOfClass:NSArray.class]) continue;
        for (id s in (NSArray *)arr) {
            if (![s isKindOfClass:NSString.class] || ![(NSString *)s hasPrefix:@"http"]) continue;
            NSString *urlStr = (NSString *)s;
            if (!fallback) fallback = urlStr;
            NSString *lower = urlStr.lowercaseString;
            if ([lower containsString:@".jpeg"] || [lower containsString:@".jpg"] || [lower containsString:@".png"]) {
                return urlStr;
            }
            if (![lower containsString:@".webp"] && ![lower containsString:@".heic"] && ![lower containsString:@".avif"]) {
                return urlStr;
            }
        }
    }
    return fallback;
}

static NSString *DKInsProfBestAvatarURLFromUser(id user) {
    if (!user) return nil;
    for (NSString *key in @[ @"avatarLarger", @"avatarMedium", @"avatarThumb", @"avatar168FromThumbnail", @"avatar300FromThumbnail" ]) {
        NSString *u = DKInsProfFirstURL(DKInsProfSafeVal(user, key));
        if (u.length) return u;
    }
    return nil;
}

static NSArray<NSString *> *DKInsProfAllAvatarURLsFromUser(id user) {
    if (!user) return @[];
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (NSString *key in @[ @"avatarLarger", @"avatarMedium", @"avatarThumb",
                             @"avatar168FromThumbnail", @"avatar300FromThumbnail" ]) {
        id urlModel = DKInsProfSafeVal(user, key);
        if (!urlModel) continue;
        if ([urlModel isKindOfClass:NSString.class]) {
            if ([(NSString *)urlModel hasPrefix:@"http"] && ![out containsObject:urlModel]) [out addObject:urlModel];
            continue;
        }
        for (NSString *listKey in @[ @"originURLList", @"URLList", @"urlList" ]) {
            id arr = DKInsProfSafeVal(urlModel, listKey);
            if (![arr isKindOfClass:NSArray.class]) continue;
            for (id item in (NSArray *)arr) {
                if ([item isKindOfClass:NSString.class] && [(NSString *)item hasPrefix:@"http"]
                    && ![out containsObject:item]) {
                    [out addObject:item];
                }
            }
        }
    }
    return [out copy];
}

static void DKInsProfStoreNativeAvatarImage(UIImage *image, id user) {
    if (!image || !user) return;
    NSArray<NSString *> *urls = DKInsProfAllAvatarURLsFromUser(user);
    NSString *uid = DKInsProfSafeVal(user, @"userID");
    if (![uid isKindOfClass:NSString.class] || ![(NSString *)uid length]) {
        id v = DKInsProfSafeVal(user, @"uid");
        uid = [v isKindOfClass:NSString.class] ? v : nil;
    }
    DKInsStoreAvatarImageForCandidates(image, urls, uid);
}

static NSInteger DKInsProfScoreUserCandidate(id user) {
    if (!user) return -1;
    NSInteger score = 1;
    NSString *nick = DKInsProfSafeVal(user, @"nickname");
    if ([nick isKindOfClass:NSString.class] && nick.length > 0) score += 4;
    NSString *sig = DKInsProfSafeVal(user, @"signature");
    if ([sig isKindOfClass:NSString.class] && sig.length > 0) score += 2;
    if (DKInsProfBestAvatarURLFromUser(user).length > 0) score += 8;
    NSArray<NSString *> *countKeys = @[ @"awemeCount", @"followerCount", @"followingCount" ];
    for (NSString *key in countKeys) {
        id count = DKInsProfSafeVal(user, key);
        if ([count respondsToSelector:@selector(longLongValue)] && [count longLongValue] > 0) score += 8;
    }
    NSString *uid = DKInsProfSafeVal(user, @"uniqueID") ?: DKInsProfSafeVal(user, @"shortID");
    if ([uid isKindOfClass:NSString.class] && uid.length > 0 && ![uid isEqualToString:@"0"]) score += 4;
    return score;
}

static BOOL DKInsProfVCIsSelf(UIViewController *vc) {
    if (!vc) return NO;
    NSString *cls = NSStringFromClass([vc class]);
    return [cls containsString:@"AWEUserHome"];
}

static void DKInsProfConsiderUser(id candidate, id *bestUser, NSInteger *bestScore) {
    if (!candidate) return;
    NSInteger s = DKInsProfScoreUserCandidate(candidate);
    if (s > *bestScore) {
        *bestScore = s;
        *bestUser = candidate;
    }
}

static id DKInsProfInvokeObjectGetter(id target, NSString *selName) {
    if (!target || !selName.length) return nil;
    SEL sel = NSSelectorFromString(selName);
    if (![target respondsToSelector:sel]) return nil;
    NSMethodSignature *sig = [target methodSignatureForSelector:sel];
    if (!sig || sig.numberOfArguments != 2 || strcmp(sig.methodReturnType, "@") != 0) return nil;
    @try {
        return ((id (*)(id, SEL))objc_msgSend)(target, sel);
    } @catch (__unused NSException *e) {
        return nil;
    }
}

static void DKInsProfConsiderHeaderTree(UIViewController *hdr, id *bestUser, NSInteger *bestScore) {
    if (![hdr isKindOfClass:UIViewController.class]) return;
    DKInsProfConsiderUser(DKInsProfSafeVal(hdr, @"user"), bestUser, bestScore);
    DKInsProfConsiderUser(DKInsProfSafeVal(hdr, @"userModel"), bestUser, bestScore);
    DKInsProfConsiderUser(DKInsProfSafeVal(DKInsProfSafeVal(hdr, @"context"), @"user"), bestUser, bestScore);
    for (UIViewController *child in hdr.childViewControllers) {
        DKInsProfConsiderUser(DKInsProfSafeVal(child, @"user"), bestUser, bestScore);
        DKInsProfConsiderUser(DKInsProfSafeVal(child, @"userModel"), bestUser, bestScore);
        DKInsProfConsiderUser(DKInsProfSafeVal(DKInsProfSafeVal(child, @"context"), @"user"), bestUser, bestScore);
    }
}

static id DKInsProfUserForVCWithHeader(UIViewController *vc, UIViewController *headerVC) {
    id best = nil;
    NSInteger bestScore = -1;
    if (headerVC) {
        DKInsProfConsiderHeaderTree(headerVC, &best, &bestScore);
    }
    if (vc) {
        NSArray<NSString *> *keys = DKInsProfVCIsSelf(vc) ? @[ @"user", @"userModel", @"currentUser" ]
                                                          : @[ @"user", @"userModel" ];
        for (NSString *k in keys) {
            DKInsProfConsiderUser(DKInsProfSafeVal(vc, k), &best, &bestScore);
        }
        for (NSString *ctxKey in @[ @"context", @"profileContext", @"detailContext" ]) {
            id ctx = DKInsProfSafeVal(vc, ctxKey);
            if (ctx) {
                DKInsProfConsiderUser(DKInsProfSafeVal(ctx, @"user"), &best, &bestScore);
                DKInsProfConsiderUser(DKInsProfSafeVal(ctx, @"userModel"), &best, &bestScore);
            }
        }
        DKInsProfConsiderUser(DKInsProfInvokeObjectGetter(vc, @"getUserModel"), &best, &bestScore);
        DKInsProfConsiderUser(DKInsProfInvokeObjectGetter(vc, @"userForTabVC"), &best, &bestScore);
        id tabHelper = DKInsProfSafeVal(vc, @"tabHelper");
        if (tabHelper) DKInsProfConsiderUser(DKInsProfSafeVal(tabHelper, @"user"), &best, &bestScore);
        id hdr = DKInsProfSafeVal(vc, @"profileHeaderVC") ?: DKInsProfSafeVal(vc, @"headerViewController");
        if ([hdr isKindOfClass:UIViewController.class] && hdr != headerVC) {
            DKInsProfConsiderHeaderTree((UIViewController *)hdr, &best, &bestScore);
        }
    }
    if (!best && vc && DKInsProfVCIsSelf(vc)) {
        @try {
            Class svcCls = NSClassFromString(@"AWEUserService");
            if (svcCls && [svcCls respondsToSelector:NSSelectorFromString(@"sharedService")]) {
                id svc = ((id (*)(id, SEL))objc_msgSend)(svcCls, NSSelectorFromString(@"sharedService"));
                id imp = DKInsProfSafeVal(svc, @"serviceImp") ?: svc;
                best = DKInsProfSafeVal(imp, @"currentLoginUser") ?: DKInsProfSafeVal(imp, @"currentUser");
            }
        } @catch (__unused NSException *e) {}
    }
    return best;
}

static id DKInsProfUserForVC(UIViewController *vc) {
    return DKInsProfUserForVCWithHeader(vc, nil);
}

static UIView *DKInsProfFindSubviewByClassNameMaxDepth(UIView *root, NSString *classNameSubstr, NSUInteger maxDepth) {
    if (!root || !classNameSubstr.length) return nil;
    if ([root isKindOfClass:DKInstagramProfileNavBarView.class]
        || [root isKindOfClass:DKInstagramProfileHeaderView.class]) {
        return nil;
    }
    if ([NSStringFromClass(root.class) containsString:classNameSubstr]) {
        return root;
    }
    if (maxDepth == 0) return nil;
    for (UIView *sub in root.subviews) {
        UIView *hit = DKInsProfFindSubviewByClassNameMaxDepth(sub, classNameSubstr, maxDepth - 1);
        if (hit) return hit;
    }
    return nil;
}

static UIImage *DKInsProfExtractNativeAvatarImage(UIView *headerRoot) {
    if (!headerRoot) return nil;
    UIView *avatarRoot = DKInsProfFindSubviewByClassNameMaxDepth(headerRoot, @"AWEProfileHeaderAvatar", 4)
        ?: DKInsProfFindSubviewByClassNameMaxDepth(headerRoot, @"AWEUserAvatarView", 4);
    if (!avatarRoot) return nil;
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:avatarRoot];
    while (q.count > 0) {
        UIView *cur = q.firstObject;
        [q removeObjectAtIndex:0];
        if ([cur isKindOfClass:UIImageView.class]) {
            UIImage *im = ((UIImageView *)cur).image;
            if (im && im.size.width >= 36.0 && im.size.height >= 36.0
                && CGRectGetWidth(cur.bounds) >= 48.0) {
                return im;
            }
        }
        if (cur.subviews.count > 0) [q addObjectsFromArray:cur.subviews];
    }
    return nil;
}

static NSString *DKInsCleanDouyinIDString(id rawObj) {
    if (![rawObj isKindOfClass:NSString.class]) return nil;
    NSCharacterSet *trimSet = [NSCharacterSet characterSetWithCharactersInString:@":：，, \t\r\n\uFFFC"];
    NSString *s = [(NSString *)rawObj stringByTrimmingCharactersInSet:trimSet];
    if (s.length == 0 || [s isEqualToString:@"0"]) return nil;
    return s;
}

static NSString *DKInsExtractDouyinIDFromUser(id user) {
    if (!user) return nil;
    SEL dispSel = NSSelectorFromString(@"displayID");
    if ([user respondsToSelector:dispSel]) {
        @try {
            id disp = ((id (*)(id, SEL))objc_msgSend)(user, dispSel);
            NSString *clean = DKInsCleanDouyinIDString(disp);
            if (clean.length) return clean;
        } @catch (__unused NSException *e) {}
    }
    for (NSString *key in @[ @"uniqueID", @"shortID" ]) {
        NSString *clean = DKInsCleanDouyinIDString(DKInsProfSafeVal(user, key));
        if (clean.length) return clean;
    }
    return nil;
}

static DKInsProfileSnapshot *DKInsProfBuildSnapshotWithHeader(UIViewController *vc, UIViewController *headerVC, UIView *headerRoot) {
    DKInsProfileSnapshot *snap = [DKInsProfileSnapshot new];
    snap.isSelfProfile = DKInsProfVCIsSelf(vc);
    id user = DKInsProfUserForVCWithHeader(vc, headerVC);
    if (!user) {
        snap.displayName = snap.isSelfProfile ? @"我的主页" : @"用户";
        snap.handleText = snap.displayName;
        return snap;
    }
    NSString *nick = DKInsProfSafeVal(user, @"nickname");
    NSString *uid = DKInsExtractDouyinIDFromUser(user);
    snap.displayName = ([nick isKindOfClass:NSString.class] && nick.length) ? nick : @"抖音用户";
    snap.handleText = uid.length ? uid : snap.displayName;

    NSString *sig = DKInsProfSafeVal(user, @"signature");
    snap.bioText = ([sig isKindOfClass:NSString.class]) ? [sig stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
    snap.metaPillText = nil;

    snap.avatarURL = DKInsProfBestAvatarURLFromUser(user);
    snap.avatarImage = DKInsProfExtractNativeAvatarImage(headerRoot);
    if (snap.avatarImage) DKInsProfStoreNativeAvatarImage(snap.avatarImage, user);

    snap.postCount = [DKInsProfSafeVal(user, @"awemeCount") longLongValue];
    snap.followerCount = [DKInsProfSafeVal(user, @"followerCount") longLongValue];
    snap.followingCount = [DKInsProfSafeVal(user, @"followingCount") longLongValue];
    snap.followStatus = [DKInsProfSafeVal(user, @"followStatus") integerValue];

    // 从评论区首次点进他人主页时，入口传入的占位 user 常只有昵称/头像而三项计数为 0，
    // 待原生 AWEProfileSocialStatisticViewV2 与作品分栏拿到真实计数文本时立即补齐，杜绝停留在 0/0/0。
    if ((snap.followerCount <= 0 || snap.followingCount <= 0) && headerRoot) {
        UIView *statView = DKInsProfFindSubviewByClassNameMaxDepth(headerRoot, @"AWEProfileSocialStatisticView", 7);
        if (statView) {
            for (UIView *sub in statView.subviews) {
                if (![sub isKindOfClass:UIControl.class]) continue;
                NSString *kindText = nil;
                NSString *numText = nil;
                for (UIView *child in sub.subviews) {
                    if (![child isKindOfClass:UILabel.class]) continue;
                    NSString *t = [((UILabel *)child).text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                    if (!t.length) continue;
                    if ([t containsString:@"粉丝"] || [t containsString:@"关注"] || [t containsString:@"获赞"]) {
                        kindText = t;
                    } else {
                        numText = t;
                    }
                }
                if (kindText && numText.length) {
                    NSScanner *sc = [NSScanner scannerWithString:[numText stringByReplacingOccurrencesOfString:@"," withString:@""]];
                    double val = 0.0;
                    if ([sc scanDouble:&val] && isfinite(val) && val > 0.0) {
                        NSString *rest = [[numText substringFromIndex:sc.scanLocation] lowercaseString];
                        if ([rest containsString:@"亿"]) val *= 100000000.0;
                        else if ([rest containsString:@"万"] || [rest containsString:@"w"]) val *= 10000.0;
                        long long parsed = llround(val);
                        if (parsed > 0) {
                            if ([kindText containsString:@"粉丝"] && snap.followerCount <= 0) snap.followerCount = parsed;
                            else if ([kindText containsString:@"关注"] && snap.followingCount <= 0) snap.followingCount = parsed;
                        }
                    }
                }
            }
        }
    }
    if (snap.postCount <= 0 && vc.isViewLoaded) {
        UIView *seg = DKInsProfFindSubviewByClassNameMaxDepth(vc.view, @"AWERLSegmentView", 8);
        if (seg) {
            NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:seg];
            while (q.count > 0 && snap.postCount <= 0) {
                UIView *cur = q.firstObject;
                [q removeObjectAtIndex:0];
                if ([cur isKindOfClass:UILabel.class]) {
                    NSString *t = [((UILabel *)cur).text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
                    if ([t hasPrefix:@"作品"]) {
                        NSString *tail = [[t substringFromIndex:2] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
                        NSScanner *sc = [NSScanner scannerWithString:[tail stringByReplacingOccurrencesOfString:@"," withString:@""]];
                        double val = 0.0;
                        if (tail.length && [sc scanDouble:&val] && isfinite(val) && val > 0.0) {
                            NSString *rest = [[tail substringFromIndex:sc.scanLocation] lowercaseString];
                            if ([rest containsString:@"亿"]) val *= 100000000.0;
                            else if ([rest containsString:@"万"] || [rest containsString:@"w"]) val *= 10000.0;
                            snap.postCount = llround(val);
                        }
                    }
                }
                if (cur.subviews.count > 0) [q addObjectsFromArray:cur.subviews];
            }
        }
    }
    return snap;
}

static void DKInsProfOpenURL(NSString *urlStr) {
    if (!urlStr.length) return;
    Class routerCls = NSClassFromString(@"AWERouter");
    SEL sel = NSSelectorFromString(@"transferToURLString:");
    if (routerCls && [routerCls respondsToSelector:sel]) {
        @try { ((void (*)(id, SEL, NSString *))objc_msgSend)(routerCls, sel, urlStr); } @catch (__unused NSException *e) {}
    }
}

static UIView *DKInsProfFindSubviewByClassName(UIView *root, NSString *classNameSubstr) {
    return DKInsProfFindSubviewByClassNameMaxDepth(root, classNameSubstr, 9);
}

static BOOL DKInsProfInvokeTapUpward(UIView *view) {
    if (!view) return NO;
    if (DKInsInvokeNativeTapOnView(view)) return YES;
    UIView *anc = view.superview;
    for (int depth = 0; depth < 3 && anc; depth++, anc = anc.superview) {
        if ([anc isKindOfClass:DKInstagramProfileNavBarView.class]
            || [anc isKindOfClass:DKInstagramProfileHeaderView.class]) break;
        if ([anc isKindOfClass:UIControl.class]) {
            UIControl *ctrl = (UIControl *)anc;
            if (ctrl.allTargets.count > 0) {
                [ctrl sendActionsForControlEvents:UIControlEventTouchUpInside];
                return YES;
            }
        }
        for (UIGestureRecognizer *gr in anc.gestureRecognizers) {
            if ([gr isKindOfClass:UITapGestureRecognizer.class]
                && ((UITapGestureRecognizer *)gr).numberOfTapsRequired <= 1) {
                if (DKInsInvokeNativeTapOnView(anc)) return YES;
            }
        }
    }
    return NO;
}

static BOOL DKInsProfTriggerNativeButtonInTree(UIView *root, NSArray<NSString *> *keywords) {
    if (!root || keywords.count == 0) return NO;
    NSMutableArray<UIView *> *controls = [NSMutableArray array];
    NSMutableArray<UIView *> *others = [NSMutableArray array];
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:root];
    while (q.count > 0) {
        UIView *cur = q.firstObject;
        [q removeObjectAtIndex:0];
        if ([cur isKindOfClass:DKInstagramProfileNavBarView.class]
            || [cur isKindOfClass:DKInstagramProfileHeaderView.class]) continue;

        NSString *cls = NSStringFromClass(cur.class);
        NSString *a11y = cur.accessibilityLabel ?: @"";
        NSString *title = [cur isKindOfClass:UIButton.class] ? ([(UIButton *)cur currentTitle] ?: @"") : @"";
        NSString *lblText = [cur isKindOfClass:UILabel.class] ? ([(UILabel *)cur text] ?: @"") : @"";
        BOOL hit = NO;
        for (NSString *kw in keywords) {
            if ([cls containsString:kw]
                || [a11y containsString:kw]
                || [title containsString:kw]
                || [lblText containsString:kw]) {
                hit = YES;
                break;
            }
        }
        if (hit) {
            if ([cur isKindOfClass:UIControl.class] && ((UIControl *)cur).allTargets.count > 0) {
                [controls addObject:cur];
            } else {
                [others addObject:cur];
            }
        }
        if (cur.subviews.count > 0) [q addObjectsFromArray:cur.subviews];
    }
    for (UIView *c in controls) {
        if (DKInsProfInvokeTapUpward(c)) return YES;
    }
    for (UIView *v in others) {
        if (DKInsProfInvokeTapUpward(v)) return YES;
    }
    return NO;
}

static BOOL DKInsProfTriggerSocialStatistic(UIViewController *headerVC,
                                            UIViewController *ownerVC,
                                            NSString *labelKeyword,
                                            long long itemTag) {
    UIView *searchRoot = headerVC.viewIfLoaded ?: ownerVC.viewIfLoaded;
    if (!searchRoot) return NO;

    // 1. 优先命中抖音 41.x 真实 AWEProfileSocialStatisticViewV2 内对应 UIControl（tag=1 粉丝 / tag=2 关注）
    UIView *statView = DKInsProfFindSubviewByClassName(searchRoot, @"AWEProfileSocialStatisticView");
    if (statView) {
        UIControl *matchedByText = nil;
        UIControl *matchedByTag = nil;
        for (UIView *sub in statView.subviews) {
            if (![sub isKindOfClass:UIControl.class]) continue;
            UIControl *ctrl = (UIControl *)sub;
            if (ctrl.tag == itemTag && !matchedByTag) {
                matchedByTag = ctrl;
            }
            if (labelKeyword.length) {
                for (UIView *child in ctrl.subviews) {
                    if ([child isKindOfClass:UILabel.class]) {
                        NSString *t = ((UILabel *)child).text ?: @"";
                        if ([t containsString:labelKeyword]) {
                            matchedByText = ctrl;
                            break;
                        }
                    }
                }
            }
        }
        UIControl *targetCtrl = matchedByText ?: matchedByTag;
        if (targetCtrl) {
            if (targetCtrl.allTargets.count > 0) {
                [targetCtrl sendActionsForControlEvents:UIControlEventTouchUpInside];
                return YES;
            }
            SEL tapSel = NSSelectorFromString(@"p_handleTap:");
            if ([statView respondsToSelector:tapSel]) {
                @try {
                    ((void (*)(id, SEL, id))objc_msgSend)(statView, tapSel, targetCtrl);
                    return YES;
                } @catch (__unused NSException *e) {}
            }
        }
    }

    // 2. 次选：直接调用 AWEProfileHeaderSocialStatisticCollectionViewCellV2.handleClickWithItemId:
    UIView *statCell = DKInsProfFindSubviewByClassName(searchRoot, @"AWEProfileHeaderSocialStatisticCollectionViewCell");
    SEL cellClickSel = NSSelectorFromString(@"handleClickWithItemId:");
    if (statCell && [statCell respondsToSelector:cellClickSel]) {
        @try {
            ((void (*)(id, SEL, long long))objc_msgSend)(statCell, cellClickSel, itemTag);
            return YES;
        } @catch (__unused NSException *e) {}
    }

    // 3. 第三级：直接调用 headerVC 或子控制器 AWEProfileHeaderMyProfileViewController 的 relationBtnClickedWithTag:
    SEL relSel = NSSelectorFromString(@"relationBtnClickedWithTag:");
    NSMutableArray<UIViewController *> *vcs = [NSMutableArray array];
    if (headerVC) {
        [vcs addObject:headerVC];
        [vcs addObjectsFromArray:headerVC.childViewControllers];
    }
    if (ownerVC) {
        [vcs addObject:ownerVC];
        [vcs addObjectsFromArray:ownerVC.childViewControllers];
    }
    for (UIViewController *vc in vcs) {
        if ([vc respondsToSelector:relSel]) {
            @try {
                ((void (*)(id, SEL, long long))objc_msgSend)(vc, relSel, itemTag);
                return YES;
            } @catch (__unused NSException *e) {}
        }
    }
    return NO;
}

static BOOL DKInsProfTriggerHomeShortcutEdit(UIViewController *headerVC, UIViewController *ownerVC) {
    UIView *root = headerVC.viewIfLoaded ?: ownerVC.viewIfLoaded;
    UIView *shortcut = DKInsProfFindSubviewByClassName(root, @"AWEProfileHeaderHomeShortcutView");
    if (shortcut) {
        id editBtn = DKInsProfSafeVal(shortcut, @"editButton");
        if ([editBtn isKindOfClass:UIControl.class] && ((UIControl *)editBtn).allTargets.count > 0) {
            [(UIControl *)editBtn sendActionsForControlEvents:UIControlEventTouchUpInside];
            return YES;
        }
        SEL editSel = NSSelectorFromString(@"editProfile:");
        if ([shortcut respondsToSelector:editSel]) {
            @try {
                ((void (*)(id, SEL, id))objc_msgSend)(shortcut, editSel, editBtn);
                return YES;
            } @catch (__unused NSException *e) {}
        }
        id blockObj = DKInsProfSafeVal(shortcut, @"editButtonClicked");
        if (blockObj) {
            @try {
                ((void (^)(void))blockObj)();
                return YES;
            } @catch (__unused NSException *e) {}
        }
    }
    return DKInsProfTriggerNativeButtonInTree(root, @[ @"编辑主页", @"编辑资料", @"EditProfile" ]);
}

static BOOL DKInsProfTriggerShareSelfProfile(UIViewController *headerVC, UIViewController *ownerVC) {
    UIView *root = headerVC.viewIfLoaded ?: ownerVC.viewIfLoaded;
    // 1. 抖音 41.x 个人主页「我的二维码 / 分享名片」原生直通入口（AWEProfileHeaderNameLabelContainerView.qrcodeIconTapped）
    UIView *nameContainer = DKInsProfFindSubviewByClassName(root, @"AWEProfileHeaderNameLabelContainerView");
    SEL qrSel = NSSelectorFromString(@"qrcodeIconTapped");
    if (nameContainer && [nameContainer respondsToSelector:qrSel]) {
        @try {
            ((void (*)(id, SEL))objc_msgSend)(nameContainer, qrSel);
            return YES;
        } @catch (__unused NSException *e) {}
    }
    // 2. 次选：命中姓名区的「我的二维码」或「分享主页」控件
    if (DKInsProfTriggerNativeButtonInTree(root, @[ @"我的二维码", @"分享主页", @"QRCode", @"Share" ])) {
        return YES;
    }
    if (ownerVC.viewIfLoaded && DKInsProfTriggerNativeButtonInTree(ownerVC.viewIfLoaded, @[ @"我的二维码", @"分享主页", @"分享", @"Share" ])) {
        return YES;
    }
    // 3. 兜底：使用 AWEShareService 分享当前用户或打开二维码名片路由
    id user = DKInsProfUserForVC(ownerVC);
    Class shareSvc = NSClassFromString(@"AWEShareService");
    if (shareSvc && user && [shareSvc respondsToSelector:NSSelectorFromString(@"sharedInstance")]) {
        @try {
            id svc = ((id (*)(id, SEL))objc_msgSend)(shareSvc, NSSelectorFromString(@"sharedInstance"));
            for (NSString *selName in @[ @"showPanelWithUser:onViewController:", @"showPanelWithUser:extraLogInfo:onViewController:" ]) {
                SEL s = NSSelectorFromString(selName);
                if (svc && [svc respondsToSelector:s]) {
                    if ([selName containsString:@"extraLogInfo"]) {
                        ((void (*)(id, SEL, id, id, id))objc_msgSend)(svc, s, user, nil, ownerVC);
                    } else {
                        ((void (*)(id, SEL, id, id))objc_msgSend)(svc, s, user, ownerVC);
                    }
                    return YES;
                }
            }
        } @catch (__unused NSException *e) {}
    }
    DKInsProfOpenURL(@"snssdk1128://qrcode");
    return YES;
}

static BOOL DKInsProfTriggerAddFriends(UIViewController *headerVC, UIViewController *ownerVC) {
    // 1. 抖音 41.x 顶栏 AWEProfileNavigationButton (a11y='添加好友')
    if (ownerVC.viewIfLoaded && DKInsProfTriggerNativeButtonInTree(ownerVC.viewIfLoaded, @[ @"添加好友", @"添加朋友", @"AddFriend" ])) {
        return YES;
    }
    // 2. 次选：AWEProfileHeaderHomeShortcutView.addFriend: / addFriendButtonClicked
    UIView *shortcut = DKInsProfFindSubviewByClassName(headerVC.viewIfLoaded ?: ownerVC.viewIfLoaded, @"AWEProfileHeaderHomeShortcutView");
    if (shortcut) {
        SEL addSel = NSSelectorFromString(@"addFriend:");
        if ([shortcut respondsToSelector:addSel]) {
            @try {
                ((void (*)(id, SEL, id))objc_msgSend)(shortcut, addSel, nil);
                return YES;
            } @catch (__unused NSException *e) {}
        }
        id blockObj = DKInsProfSafeVal(shortcut, @"addFriendButtonClicked");
        if (blockObj) {
            @try {
                ((void (^)(void))blockObj)();
                return YES;
            } @catch (__unused NSException *e) {}
        }
    }
    DKInsProfOpenURL(@"snssdk1128://user/add_friends");
    return YES;
}

static BOOL DKInsProfTriggerSwitchAccount(UIViewController *ownerVC) {
    UIView *root = ownerVC.viewIfLoaded;
    UIView *nameContainer = DKInsProfFindSubviewByClassName(root, @"AWEProfileHeaderNameLabelContainerView");
    if (nameContainer) {
        id switchBtn = DKInsProfSafeVal(nameContainer, @"switchAccountButton");
        if ([switchBtn isKindOfClass:UIControl.class] && ((UIControl *)switchBtn).allTargets.count > 0) {
            [(UIControl *)switchBtn sendActionsForControlEvents:UIControlEventTouchUpInside];
            return YES;
        }
        for (NSString *selName in @[ @"switchAccountButtonTapped", @"showQuickSwitchAccountPanel" ]) {
            SEL sel = NSSelectorFromString(selName);
            if ([nameContainer respondsToSelector:sel]) {
                @try {
                    ((void (*)(id, SEL))objc_msgSend)(nameContainer, sel);
                    return YES;
                } @catch (__unused NSException *e) {}
            }
        }
    }
    return DKInsProfTriggerNativeButtonInTree(root, @[ @"切换账号", @"SwitchAccount" ]);
}

static BOOL DKInsProfTriggerSideBarMenu(UIView *nav, UIViewController *ownerVC) {
    UIView *sideBar = DKInsProfFindSubviewByClassName(nav ?: ownerVC.viewIfLoaded, @"AWELeftSideBarEntranceView");
    SEL tapSel = NSSelectorFromString(@"leftSideBarEntranceViewTapped:");
    if (sideBar && [sideBar respondsToSelector:tapSel]) {
        @try {
            ((void (*)(id, SEL, id))objc_msgSend)(sideBar, tapSel, nil);
            return YES;
        } @catch (__unused NSException *e) {}
    }
    if (nav && DKInsProfTriggerNativeButtonInTree(nav, @[ @"菜单", @"侧边栏", @"SideBar", @"Menu", @"更多" ])) {
        return YES;
    }
    return DKInsProfTriggerNativeButtonInTree(ownerVC.viewIfLoaded, @[ @"菜单", @"侧边栏", @"SideBar" ]);
}

static void DKInsProfScrollToPostsSection(UIViewController *ownerVC) {
    if (!ownerVC) return;
    // 1. 切换分栏控制器到第 0 栏（作品）
    id tabList = DKInsProfSafeVal(ownerVC, @"tabListViewController");
    SEL scrollIdxSel = NSSelectorFromString(@"scrollToItemAtIndex:animated:");
    if (tabList && [tabList respondsToSelector:scrollIdxSel]) {
        @try {
            ((void (*)(id, SEL, long long, BOOL))objc_msgSend)(tabList, scrollIdxSel, 0, YES);
        } @catch (__unused NSException *e) {}
    }
    UIView *seg = DKInsProfFindSubviewByClassName(ownerVC.viewIfLoaded, @"AWERLSegmentView");
    SEL segIdxSel = NSSelectorFromString(@"setSelectedIndex:animated:");
    if (seg && [seg respondsToSelector:segIdxSel]) {
        @try {
            ((void (*)(id, SEL, long long, BOOL))objc_msgSend)(seg, segIdxSel, 0, YES);
        } @catch (__unused NSException *e) {}
    }
    // 2. 平滑滚到作品列表区域（若已滚到下方则回到顶部，否则轻滑定位到作品栏）
    id curScroll = nil;
    SEL curScrollSel = NSSelectorFromString(@"currentScrollView");
    if ([ownerVC respondsToSelector:curScrollSel]) {
        @try { curScroll = ((id (*)(id, SEL))objc_msgSend)(ownerVC, curScrollSel); } @catch (__unused NSException *e) {}
    }
    if ([curScroll isKindOfClass:UIScrollView.class]) {
        UIScrollView *sv = (UIScrollView *)curScroll;
        CGFloat topY = -sv.adjustedContentInset.top;
        CGFloat targetY = (sv.contentOffset.y > topY + 28.0) ? topY : MIN(sv.contentSize.height - CGRectGetHeight(sv.bounds), topY + 180.0);
        if (targetY < topY) targetY = topY;
        [sv setContentOffset:CGPointMake(sv.contentOffset.x, targetY) animated:YES];
    }
}

static BOOL DKInsProfIsOwnerProfileVC(id candidate) {
    if (![candidate isKindOfClass:UIViewController.class]) return NO;
    NSString *cls = NSStringFromClass([candidate class]);
    return [cls containsString:@"AWEUserHomeViewController"] || [cls containsString:@"AWEUserDetailViewController"];
}

static UIViewController *DKInsProfOwningVCForView(UIView *view) {
    for (UIResponder *r = view; r; r = r.nextResponder) {
        if (DKInsProfIsOwnerProfileVC(r)) {
            return (UIViewController *)r;
        }
        if ([r isKindOfClass:UIViewController.class]) {
            for (UIViewController *p = ((UIViewController *)r).parentViewController; p; p = p.parentViewController) {
                if (DKInsProfIsOwnerProfileVC(p)) return p;
            }
        }
    }
    return nil;
}

static UIViewController *DKInsProfResolveHeaderOwnerVC(UIViewController *headerVC) {
    if (!headerVC) return nil;
    if (headerVC.isViewLoaded) {
        UIViewController *byView = DKInsProfOwningVCForView(headerVC.view);
        if (byView) return byView;
    }
    for (UIViewController *p = headerVC.parentViewController; p; p = p.parentViewController) {
        if (DKInsProfIsOwnerProfileVC(p)) return p;
    }
    id delegate = DKInsProfSafeVal(headerVC, @"delegate");
    if (DKInsProfIsOwnerProfileVC(delegate)) return (UIViewController *)delegate;
    if ([delegate isKindOfClass:UIViewController.class]) {
        for (UIViewController *p = ((UIViewController *)delegate).parentViewController; p; p = p.parentViewController) {
            if (DKInsProfIsOwnerProfileVC(p)) return p;
        }
    }
    for (NSString *vcKey in @[ @"viewController", @"containerViewController", @"targetViewController", @"hostViewController" ]) {
        id cand = DKInsProfSafeVal(delegate, vcKey) ?: DKInsProfSafeVal(headerVC, vcKey);
        if (DKInsProfIsOwnerProfileVC(cand)) return (UIViewController *)cand;
    }
    return nil;
}

#pragma mark - 顶栏与头部视图同步及无损恢复

static void DKInsProfRestoreHiddenSiblings(UIView *container, UIView *skipOverlay) {
    for (UIView *sub in container.subviews) {
        if (sub == skipOverlay) continue;
        NSNumber *saved = objc_getAssociatedObject(sub, &kDKInsProfSavedAlphaKey);
        if (saved) {
            sub.alpha = saved.doubleValue;
            objc_setAssociatedObject(sub, &kDKInsProfSavedAlphaKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
}

static void DKInsProfHideNativeSiblings(UIView *container, UIView *skipOverlay) {
    for (UIView *sub in container.subviews) {
        if (sub == skipOverlay) continue;
        if (sub.alpha > 0.001 || !objc_getAssociatedObject(sub, &kDKInsProfSavedAlphaKey)) {
            objc_setAssociatedObject(sub, &kDKInsProfSavedAlphaKey, @(sub.alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (sub.alpha > 0.001) sub.alpha = 0.0;
    }
}

static void DKInsProfSaveAndSetBg(UIView *v, UIColor *bg) {
    if (!v) return;
    if (!objc_getAssociatedObject(v, &kDKInsProfSavedBgKey)) {
        objc_setAssociatedObject(v, &kDKInsProfSavedBgKey,
                                 v.backgroundColor ?: [NSNull null],
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (![v.backgroundColor isEqual:bg]) v.backgroundColor = bg;
}

static void DKInsProfRestoreBg(UIView *v) {
    if (!v) return;
    id saved = objc_getAssociatedObject(v, &kDKInsProfSavedBgKey);
    if (saved) {
        v.backgroundColor = [saved isKindOfClass:UIColor.class] ? (UIColor *)saved : nil;
        objc_setAssociatedObject(v, &kDKInsProfSavedBgKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static char kDKInsProfScrollOwnedKey;
static char kDKInsProfCellRowStyledKey;
static char kDKInsProfCellSavedBgKey;
static char kDKInsProfCellAppliedBgKey;
static char kDKInsProfCellSavedTextKey;
static char kDKInsProfCellAppliedTextKey;
static char kDKInsProfSavedGradColorsKey;
static char kDKInsProfAppliedGradColorsKey;
static char kDKInsProfSavedGradAlphaKey;
static char kDKInsProfNativeIconOrigImgKey;
static char kDKInsProfNativeIconAppliedImgKey;
static char kDKInsProfNativeIconAnalyzedKey;
static char kDKInsProfNativeIconDarkCacheKey;
static NSHashTable<UIScrollView *> *gDKInsProfileScrollViews = nil;

static BOOL DKProfileSurfaceThemeActive(void) {
    return DKInstagramProfileUIActive() || !DKAppearanceFollowsDouyin();
}

static UIColor *DKProfileEffectivePageBackground(BOOL dark) {
    if (!dark) return UIColor.whiteColor;
    return DKInstagramProfileUIActive() ? DKInsPageBackground(YES) : DKInsRGBColor(0x161616);
}

static UIColor *DKProfileEffectiveElevatedDarkFill(void) {
    return DKInstagramProfileUIActive() ? DKInsDarkControlColor() : DKInsRGBColor(0x26262A);
}

static BOOL DKProfImageIsDarkMonochromeIcon(UIImage *image) {
    if (!image || !image.CGImage) return NO;
    NSNumber *cached = objc_getAssociatedObject(image, &kDKInsProfNativeIconAnalyzedKey);
    if (cached) return cached.boolValue;

    const size_t side = 16;
    uint8_t rgba[16 * 16 * 4];
    memset(rgba, 0, sizeof(rgba));
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    CGContextRef ctx = CGBitmapContextCreate(rgba, side, side, 8, side * 4, cs,
                                             kCGImageAlphaPremultipliedLast | kCGBitmapByteOrder32Big);
    CGColorSpaceRelease(cs);
    if (!ctx) return NO;
    CGContextDrawImage(ctx, CGRectMake(0, 0, side, side), image.CGImage);
    CGContextRelease(ctx);

    NSUInteger opaqueCount = 0;
    NSUInteger darkNeutralCount = 0;
    for (size_t i = 0; i < side * side; i++) {
        uint8_t a = rgba[i * 4 + 3];
        if (a < 28) continue;
        opaqueCount++;
        CGFloat af = (CGFloat)a / 255.0;
        CGFloat r = MIN(1.0, ((CGFloat)rgba[i * 4 + 0] / 255.0) / af);
        CGFloat g = MIN(1.0, ((CGFloat)rgba[i * 4 + 1] / 255.0) / af);
        CGFloat b = MIN(1.0, ((CGFloat)rgba[i * 4 + 2] / 255.0) / af);
        CGFloat mx = MAX(r, MAX(g, b));
        CGFloat mn = MIN(r, MIN(g, b));
        if (mx <= 0.40 && (mx - mn) <= 0.14) darkNeutralCount++;
    }
    BOOL isDarkMono = (opaqueCount >= 3 && ((double)darkNeutralCount / (double)opaqueCount) >= 0.80);
    objc_setAssociatedObject(image, &kDKInsProfNativeIconAnalyzedKey, @(isDarkMono), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return isDarkMono;
}

static UIImage *DKProfWhiteMonochromeIcon(UIImage *orig) {
    if (!orig) return nil;
    UIImage *cached = objc_getAssociatedObject(orig, &kDKInsProfNativeIconDarkCacheKey);
    if (cached) return cached;
    CGSize sz = orig.size;
    if (sz.width <= 0.5 || sz.height <= 0.5) return nil;
    UIGraphicsImageRendererFormat *fmt = [UIGraphicsImageRendererFormat defaultFormat];
    fmt.scale = orig.scale > 0 ? orig.scale : UIScreen.mainScreen.scale;
    fmt.opaque = NO;
    UIImage *tmpl = [orig imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    UIImage *whiteImg = [[[UIGraphicsImageRenderer alloc] initWithSize:sz format:fmt]
        imageWithActions:^(__unused UIGraphicsImageRendererContext *rendererContext) {
            [[UIColor colorWithWhite:1.0 alpha:0.92] set];
            [tmpl drawInRect:CGRectMake(0.0, 0.0, sz.width, sz.height)];
        }];
    whiteImg = [whiteImg imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal];
    if (whiteImg) {
        objc_setAssociatedObject(whiteImg, &kDKInsProfNativeIconAnalyzedKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(orig, &kDKInsProfNativeIconDarkCacheKey, whiteImg, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return whiteImg;
}

static void DKInsProfSyncGradientView(UIView *gradView, BOOL active, BOOL dark, BOOL hideInInsMode) {
    if (!gradView) return;
    CALayer *rawLayer = gradView.layer;
    CAGradientLayer *gradLayer = [rawLayer isKindOfClass:CAGradientLayer.class] ? (CAGradientLayer *)rawLayer : nil;
    SEL gradLayerSel = NSSelectorFromString(@"gradientLayer");
    if (!gradLayer && [gradView respondsToSelector:gradLayerSel]) {
        id gl = ((id (*)(id, SEL))objc_msgSend)(gradView, gradLayerSel);
        if ([gl isKindOfClass:CAGradientLayer.class]) gradLayer = (CAGradientLayer *)gl;
    }

    NSNumber *savedAlpha = objc_getAssociatedObject(gradView, &kDKInsProfSavedGradAlphaKey);
    if (active && hideInInsMode && DKInstagramProfileUIActive()) {
        if (!savedAlpha) {
            objc_setAssociatedObject(gradView, &kDKInsProfSavedGradAlphaKey, @(gradView.alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (gradView.alpha > 0.001) gradView.alpha = 0.0;
    } else if (savedAlpha) {
        gradView.alpha = savedAlpha.doubleValue;
        objc_setAssociatedObject(gradView, &kDKInsProfSavedGradAlphaKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    if (!gradLayer) return;
    NSArray *currentColors = gradLayer.colors;
    NSArray *appliedColors = objc_getAssociatedObject(gradView, &kDKInsProfAppliedGradColorsKey);
    BOOL stillOurs = (appliedColors && currentColors && [currentColors isEqualToArray:appliedColors]);
    NSArray *origColors = stillOurs ? objc_getAssociatedObject(gradView, &kDKInsProfSavedGradColorsKey) : currentColors;

    NSArray *targetColors = nil;
    if (active && dark && [origColors isKindOfClass:NSArray.class] && origColors.count > 0) {
        BOOL hasBrightNeutralStop = NO;
        NSMutableArray *mapped = [NSMutableArray arrayWithCapacity:origColors.count];
        UIColor *darkBg = DKProfileEffectivePageBackground(YES);
        CGFloat dr = 0, dg = 0, db = 0, da = 1;
        [darkBg getRed:&dr green:&dg blue:&db alpha:&da];
        for (id item in origColors) {
            if (!item || CFGetTypeID((__bridge CFTypeRef)item) != CGColorGetTypeID()) {
                [mapped addObject:item];
                continue;
            }
            UIColor *col = [UIColor colorWithCGColor:(__bridge CGColorRef)item];
            CGFloat r = 0, g = 0, b = 0, a = 0;
            if ([col getRed:&r green:&g blue:&b alpha:&a]) {
                CGFloat mx = MAX(r, MAX(g, b)), mn = MIN(r, MIN(g, b));
                if (mn >= 0.70 && (mx - mn) <= 0.12) {
                    if (a >= 0.20) hasBrightNeutralStop = YES;
                    UIColor *rep = [UIColor colorWithRed:dr green:dg blue:db alpha:a];
                    [mapped addObject:(__bridge id)rep.CGColor];
                    continue;
                }
            }
            [mapped addObject:item];
        }
        if (hasBrightNeutralStop) targetColors = [mapped copy];
    }

    if (targetColors) {
        if (!currentColors || ![currentColors isEqualToArray:targetColors]) {
            objc_setAssociatedObject(gradView, &kDKInsProfSavedGradColorsKey, origColors, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(gradView, &kDKInsProfAppliedGradColorsKey, targetColors, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            gradLayer.colors = targetColors;
        }
    } else if (appliedColors) {
        if (stillOurs && origColors) gradLayer.colors = origColors;
        objc_setAssociatedObject(gradView, &kDKInsProfSavedGradColorsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(gradView, &kDKInsProfAppliedGradColorsKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void DKInsProfSyncRowSurfaceView(UIView *view, BOOL active, BOOL dark, BOOL selectedSurface) {
    if (!view) return;
    UIColor *current = view.backgroundColor;
    UIColor *previous = objc_getAssociatedObject(view, &kDKInsProfCellAppliedBgKey);
    BOOL stillApplied = (previous && current && [current isEqual:previous]);
    UIColor *native = stillApplied ? objc_getAssociatedObject(view, &kDKInsProfCellSavedBgKey) : current;
    if ([native isKindOfClass:NSNull.class]) native = nil;

    BOOL insActive = DKInstagramProfileUIActive();
    UIColor *pageBg = DKProfileEffectivePageBackground(dark);
    UIColor *elevatedDark = DKProfileEffectiveElevatedDarkFill();
    UIColor *target = nil;
    if (active && [view isKindOfClass:UIScrollView.class]
        && (!native || [native isEqual:UIColor.clearColor])) {
        target = pageBg;
    } else if (active && native) {
        CGFloat r = 0, g = 0, b = 0, a = 0;
        UIColor *resolved = [native resolvedColorWithTraitCollection:view.traitCollection];
        if ([resolved getRed:&r green:&g blue:&b alpha:&a] && a >= 0.45) {
            CGFloat lightest = MAX(r, MAX(g, b));
            CGFloat darkest = MIN(r, MIN(g, b));
            if (lightest - darkest <= 0.11) {
                BOOL nativeDark = dark && (!insActive || DKInsUsesNativeDarkPalette());
                if (dark && darkest >= 0.70) {
                    BOOL isPillOrCard = (!insActive && view.layer.cornerRadius >= 3.5 && CGRectGetHeight(view.bounds) <= 84.0);
                    UIColor *fill = (selectedSurface || isPillOrCard) ? elevatedDark : pageBg;
                    target = (a >= 0.96) ? fill : [fill colorWithAlphaComponent:a];
                } else if (dark && !nativeDark && lightest <= 0.22) {
                    UIColor *fill = selectedSurface ? elevatedDark : pageBg;
                    target = (a >= 0.96) ? fill : [fill colorWithAlphaComponent:a];
                } else if (!dark && lightest <= 0.22) {
                    UIColor *fill = selectedSurface ? [UIColor colorWithWhite:0.93 alpha:1.0] : pageBg;
                    target = (a >= 0.96) ? fill : [fill colorWithAlphaComponent:a];
                }
            }
        }
    }

    if (target) {
        if (!current || ![current isEqual:target]) {
            objc_setAssociatedObject(view, &kDKInsProfCellSavedBgKey, native ?: [NSNull null], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(view, &kDKInsProfCellAppliedBgKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            view.backgroundColor = target;
        }
    } else if (previous) {
        if (stillApplied) view.backgroundColor = native;
        objc_setAssociatedObject(view, &kDKInsProfCellSavedBgKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(view, &kDKInsProfCellAppliedBgKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void DKInsProfSyncRowLabelsRecursive(UIView *root, BOOL active, BOOL dark, int depth) {
    if (!root || depth > 4) return;
    if ([root isKindOfClass:UIImageView.class] || [root isKindOfClass:UIButton.class]) return;
    if (depth > 0 && root.layer.cornerRadius >= 4.0 && root.backgroundColor) {
        CGFloat r = 0, g = 0, b = 0, a = 0;
        if ([[root.backgroundColor resolvedColorWithTraitCollection:root.traitCollection] getRed:&r green:&g blue:&b alpha:&a]
            && a >= 0.35 && CGRectGetWidth(root.bounds) < 180.0) {
            return;
        }
    }

    SEL getColorSel = @selector(textColor);
    SEL setColorSel = @selector(setTextColor:);
    if ([root isKindOfClass:UILabel.class]
        || ([NSStringFromClass(root.class) containsString:@"YYLabel"]
            && [root respondsToSelector:getColorSel]
            && [root respondsToSelector:setColorSel])) {
        UIColor *current = ((UIColor *(*)(id, SEL))objc_msgSend)(root, getColorSel);
        UIColor *previous = objc_getAssociatedObject(root, &kDKInsProfCellAppliedTextKey);
        BOOL stillApplied = (previous && current && [current isEqual:previous]);
        UIColor *native = stillApplied ? objc_getAssociatedObject(root, &kDKInsProfCellSavedTextKey) : current;
        UIColor *target = nil;
        if (active && dark && [native isKindOfClass:UIColor.class]) {
            CGFloat r = 0, g = 0, b = 0, a = 0;
            UIColor *resolved = [native resolvedColorWithTraitCollection:root.traitCollection];
            if ([resolved getRed:&r green:&g blue:&b alpha:&a] && a >= 0.28) {
                CGFloat mx = MAX(r, MAX(g, b));
                CGFloat mn = MIN(r, MIN(g, b));
                if (mx <= 0.30 && (mx - mn) <= 0.11) {
                    target = (a >= 0.72)
                        ? [UIColor colorWithWhite:1.0 alpha:MAX(0.92, a)]
                        : [DKInsDarkSecondaryInk() colorWithAlphaComponent:MAX(0.70, a)];
                }
            }
        }
        if (target) {
            if (!current || ![current isEqual:target]) {
                objc_setAssociatedObject(root, &kDKInsProfCellSavedTextKey, native, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                objc_setAssociatedObject(root, &kDKInsProfCellAppliedTextKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                ((void (*)(id, SEL, UIColor *))objc_msgSend)(root, setColorSel, target);
            }
        } else if (previous) {
            if (stillApplied && [native isKindOfClass:UIColor.class]) {
                ((void (*)(id, SEL, UIColor *))objc_msgSend)(root, setColorSel, native);
            }
            objc_setAssociatedObject(root, &kDKInsProfCellSavedTextKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(root, &kDKInsProfCellAppliedTextKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }

    for (UIView *sub in root.subviews) {
        DKInsProfSyncRowLabelsRecursive(sub, active, dark, depth + 1);
    }
}

static void DKInsProfSyncListCellSurface(UIView *cell, UIView *contentView, UIView *bgView, UIView *selBgView, BOOL active, BOOL dark) {
    if (!NSThread.isMainThread || !cell || DKInsIsNativeSystemThemeSyncing()) return;
    DKInsSyncNativeSystemThemeWithOptions(cell, active, NO);
    if (!active && !objc_getAssociatedObject(cell, &kDKInsProfCellRowStyledKey)) return;

    DKInsProfSyncRowSurfaceView(cell, active, dark, NO);
    if (contentView) DKInsProfSyncRowSurfaceView(contentView, active, dark, NO);
    if (bgView) DKInsProfSyncRowSurfaceView(bgView, active, dark, NO);
    if (selBgView) DKInsProfSyncRowSurfaceView(selBgView, active, dark, YES);

    if (contentView) {
        CGFloat cw = CGRectGetWidth(contentView.bounds);
        CGFloat ch = CGRectGetHeight(contentView.bounds);
        for (UIView *sub in contentView.subviews) {
            if ([sub isKindOfClass:UIImageView.class] || [sub isKindOfClass:UIControl.class]) continue;
            if (cw > 40.0 && ch > 28.0
                && CGRectGetWidth(sub.frame) >= cw * 0.85
                && CGRectGetHeight(sub.frame) >= ch * 0.85
                && sub.layer.cornerRadius < 6.0) {
                DKInsProfSyncRowSurfaceView(sub, active, dark, NO);
            }
        }
        DKInsProfSyncRowLabelsRecursive(contentView, active, dark, 0);
    }
    objc_setAssociatedObject(cell, &kDKInsProfCellRowStyledKey, active ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL DKInsProfScrollIsOwned(UIScrollView *scroll) {
    if (!scroll) return NO;
    NSNumber *cached = objc_getAssociatedObject(scroll, &kDKInsProfScrollOwnedKey);
    if (cached) return cached.boolValue;
    if (!scroll.window) return NO;
    BOOL owned = (DKInsProfOwningVCForView(scroll) != nil);
    objc_setAssociatedObject(scroll, &kDKInsProfScrollOwnedKey, @(owned), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (owned) {
        if (!gDKInsProfileScrollViews) gDKInsProfileScrollViews = [NSHashTable weakObjectsHashTable];
        [gDKInsProfileScrollViews addObject:scroll];
    }
    return owned;
}

static void DKInsProfSyncNativeHeaderDarkSubtree(UIView *root, BOOL active, BOOL dark, int depth) {
    if (!root || depth > 9) return;
    NSString *cls = NSStringFromClass(root.class);
    // 顶部横幅封面（Avatar / BannerBGCover）自带暗色图片遮罩与亮色文案，保持原生视觉不动。
    if ([cls containsString:@"AWEProfileNormalBannerView"]
        || [cls containsString:@"AWEProfileBannerBGCover"]
        || [cls containsString:@"AWEProfileVideoPreview"]
        || [cls containsString:@"AWEProfileAvatarCollectionViewCell"]
        || [cls containsString:@"AWEProfileHeaderNameAreaSectionCell"]
        || [cls containsString:@"AWEProfileNavigationPlatform"]) {
        return;
    }

    // 头部透明承载容器（y=0..501 跨越顶部 0..237 横幅封面区，底部 237..542 由 AWEProfileHeaderTopCornerBGView 承载 #161616 圆角底板）：
    // 绝不能被 UIScrollView 规则刷成不透明 #161616，否则会在封面下半部盖出深灰色块！
    BOOL isTransparentHeaderHost = ([cls containsString:@"AWEProfileHeaderContainerView"]
        || [cls containsString:@"AWEProfileHeaderMyProfileView"]
        || [cls containsString:@"AWEProfileHeaderOtherProfileView"]
        || [cls containsString:@"AWEProfileHeaderDetailView"]
        || [cls containsString:@"AWEProfileHeaderCollectionView"]
        || [cls containsString:@"AWEProfileHeaderProvidedServiceCollectionView"]
        || [cls containsString:@"AWEProfileHeaderSeparator"]
        || [cls containsString:@"AWEProfileHeaderTopCornerSeparator"]
        || [cls containsString:@"AWEProfileHeaderRemindBannerCell"]);
    if (isTransparentHeaderHost) {
        if (objc_getAssociatedObject(root, &kDKInsProfCellAppliedBgKey)) {
            DKInsProfSyncRowSurfaceView(root, NO, NO, NO);
        }
        DKInsProfRestoreBg(root);
        for (UIView *sub in root.subviews) {
            DKInsProfSyncNativeHeaderDarkSubtree(sub, active, dark, depth + 1);
        }
        return;
    }

    if ([cls containsString:@"AWEGradientView"]) {
        DKInsProfSyncGradientView(root, active, dark, NO);
    } else if ([cls containsString:@"AWEProfileHeaderTopCornerBGView"]) {
        DKInsProfSyncRowSurfaceView(root, active, dark, NO);
        UIView *colorful = [DKInsProfSafeVal(root, @"colorfulView") isKindOfClass:UIView.class]
            ? (UIView *)DKInsProfSafeVal(root, @"colorfulView") : nil;
        if (colorful) DKInsProfSyncRowSurfaceView(colorful, active, dark, NO);
    } else if ([cls containsString:@"AWEProfileHeaderRemindBannerBGView"]) {
        DKInsProfSyncRowSurfaceView(root, active, dark, NO);
        UIView *cv = [DKInsProfSafeVal(root, @"colorView") isKindOfClass:UIView.class]
            ? (UIView *)DKInsProfSafeVal(root, @"colorView") : nil;
        if (cv) DKInsProfSyncRowSurfaceView(cv, active, dark, NO);
    } else if ([cls containsString:@"ComposeView"]) {
        DKInsSyncNativeSystemThemeWithOptions(root, active, NO);
    }

    // 分段指示横条（如原生「作品 ▼」下方 88x2 黑色指示条）在暗色下反色为亮白
    if (root.subviews.count == 0 && CGRectGetHeight(root.bounds) >= 1.2 && CGRectGetHeight(root.bounds) <= 3.5
        && CGRectGetWidth(root.bounds) >= 16.0 && CGRectGetWidth(root.bounds) <= 140.0) {
        UIColor *cur = root.backgroundColor;
        UIColor *prev = objc_getAssociatedObject(root, &kDKInsProfCellAppliedBgKey);
        BOOL still = (prev && cur && [cur isEqual:prev]);
        UIColor *orig = still ? objc_getAssociatedObject(root, &kDKInsProfCellSavedBgKey) : cur;
        if ([orig isKindOfClass:NSNull.class]) orig = nil;
        UIColor *want = nil;
        if (active && dark && orig) {
            CGFloat r = 0, g = 0, b = 0, a = 0;
            if ([[orig resolvedColorWithTraitCollection:root.traitCollection] getRed:&r green:&g blue:&b alpha:&a] && a >= 0.5) {
                CGFloat mx = MAX(r, MAX(g, b)), mn = MIN(r, MIN(g, b));
                if (mx <= 0.30 && (mx - mn) <= 0.11) want = [UIColor colorWithWhite:1.0 alpha:a];
            }
        }
        if (want) {
            if (!cur || ![cur isEqual:want]) {
                objc_setAssociatedObject(root, &kDKInsProfCellSavedBgKey, orig ?: [NSNull null], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                objc_setAssociatedObject(root, &kDKInsProfCellAppliedBgKey, want, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                root.backgroundColor = want;
            }
        } else if (prev) {
            if (still) root.backgroundColor = orig;
            objc_setAssociatedObject(root, &kDKInsProfCellSavedBgKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(root, &kDKInsProfCellAppliedBgKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    } else if (![root isKindOfClass:UIImageView.class] && ![root isKindOfClass:UILabel.class]) {
        // 保留粉色「去发布」等彩色胶囊底色，仅将中性白色/浅灰底板与标签胶囊（编辑主页、广东·深圳、暖心兄弟卡片）转为暗色
        DKInsProfSyncRowSurfaceView(root, active, dark, NO);
    }

    if ([root isKindOfClass:UIButton.class]) {
        UIButton *btn = (UIButton *)root;
        UIColor *curTitle = [btn titleColorForState:UIControlStateNormal];
        UIColor *prevTitle = objc_getAssociatedObject(btn, &kDKInsProfCellAppliedTextKey);
        BOOL stillTitle = (prevTitle && curTitle && [curTitle isEqual:prevTitle]);
        UIColor *origTitle = stillTitle ? objc_getAssociatedObject(btn, &kDKInsProfCellSavedTextKey) : curTitle;
        UIColor *wantTitle = nil;
        if (active && dark && [origTitle isKindOfClass:UIColor.class]) {
            CGFloat r = 0, g = 0, b = 0, a = 0;
            if ([[origTitle resolvedColorWithTraitCollection:btn.traitCollection] getRed:&r green:&g blue:&b alpha:&a] && a >= 0.25) {
                CGFloat mx = MAX(r, MAX(g, b)), mn = MIN(r, MIN(g, b));
                if (mx <= 0.36 && (mx - mn) <= 0.12) {
                    wantTitle = (a >= 0.72) ? [UIColor colorWithWhite:1.0 alpha:0.94]
                                            : [UIColor colorWithWhite:1.0 alpha:0.65];
                }
            }
        }
        if (wantTitle) {
            if (!curTitle || ![curTitle isEqual:wantTitle]) {
                objc_setAssociatedObject(btn, &kDKInsProfCellSavedTextKey, origTitle, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                objc_setAssociatedObject(btn, &kDKInsProfCellAppliedTextKey, wantTitle, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                [btn setTitleColor:wantTitle forState:UIControlStateNormal];
            }
        } else if (prevTitle) {
            if (stillTitle && [origTitle isKindOfClass:UIColor.class]) {
                [btn setTitleColor:origTitle forState:UIControlStateNormal];
            }
            objc_setAssociatedObject(btn, &kDKInsProfCellSavedTextKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(btn, &kDKInsProfCellAppliedTextKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    } else if ([root isKindOfClass:UILabel.class]
               || ([cls containsString:@"YYLabel"]
                   && [root respondsToSelector:@selector(textColor)]
                   && [root respondsToSelector:@selector(setTextColor:)])) {
        // 跳过彩色底胶囊内的标签（如粉色「去发布」按钮内文字）
        BOOL insideColoredChip = NO;
        for (UIView *anc = root.superview; anc && anc != root.window; anc = anc.superview) {
            if (anc.layer.cornerRadius >= 3.0 && anc.backgroundColor) {
                CGFloat r = 0, g = 0, b = 0, a = 0;
                if ([[anc.backgroundColor resolvedColorWithTraitCollection:anc.traitCollection] getRed:&r green:&g blue:&b alpha:&a]
                    && a >= 0.10 && (MAX(r, MAX(g, b)) - MIN(r, MIN(g, b))) > 0.18) {
                    insideColoredChip = YES;
                    break;
                }
            }
            if (CGRectGetWidth(anc.bounds) > 220.0) break;
        }
        if (!insideColoredChip) {
            UIColor *current = ((UIColor *(*)(id, SEL))objc_msgSend)(root, @selector(textColor));
            UIColor *previous = objc_getAssociatedObject(root, &kDKInsProfCellAppliedTextKey);
            BOOL stillApplied = (previous && current && [current isEqual:previous]);
            UIColor *native = stillApplied ? objc_getAssociatedObject(root, &kDKInsProfCellSavedTextKey) : current;
            UIColor *target = nil;
            if (active && dark && [native isKindOfClass:UIColor.class]) {
                CGFloat r = 0, g = 0, b = 0, a = 0;
                if ([[native resolvedColorWithTraitCollection:root.traitCollection] getRed:&r green:&g blue:&b alpha:&a] && a >= 0.22) {
                    CGFloat mx = MAX(r, MAX(g, b)), mn = MIN(r, MIN(g, b));
                    if (mx <= 0.42 && (mx - mn) <= 0.12) {
                        target = (a >= 0.72 && mx <= 0.24)
                            ? [UIColor colorWithWhite:1.0 alpha:0.94]
                            : [UIColor colorWithWhite:1.0 alpha:0.62];
                    }
                }
            }
            if (target) {
                if (!current || ![current isEqual:target]) {
                    objc_setAssociatedObject(root, &kDKInsProfCellSavedTextKey, native, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    objc_setAssociatedObject(root, &kDKInsProfCellAppliedTextKey, target, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    ((void (*)(id, SEL, UIColor *))objc_msgSend)(root, @selector(setTextColor:), target);
                }
            } else if (previous) {
                if (stillApplied && [native isKindOfClass:UIColor.class]) {
                    ((void (*)(id, SEL, UIColor *))objc_msgSend)(root, @selector(setTextColor:), native);
                }
                objc_setAssociatedObject(root, &kDKInsProfCellSavedTextKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                objc_setAssociatedObject(root, &kDKInsProfCellAppliedTextKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
    } else if ([root isKindOfClass:UIImageView.class]) {
        UIImageView *iv = (UIImageView *)root;
        CGSize sz = iv.bounds.size;
        BOOL isSmallIcon = (sz.width > 1.0 && sz.width <= 30.0 && sz.height > 1.0 && sz.height <= 30.0 && iv.layer.cornerRadius < 5.0);
        UIImage *curImg = iv.image;
        UIImage *prevImg = objc_getAssociatedObject(iv, &kDKInsProfNativeIconAppliedImgKey);
        BOOL stillImg = (prevImg && curImg == prevImg);
        UIImage *origImg = stillImg ? objc_getAssociatedObject(iv, &kDKInsProfNativeIconOrigImgKey) : curImg;
        UIImage *wantImg = nil;
        if (active && dark && isSmallIcon && origImg && DKProfImageIsDarkMonochromeIcon(origImg)) {
            wantImg = DKProfWhiteMonochromeIcon(origImg);
        }
        if (wantImg) {
            if (curImg != wantImg) {
                objc_setAssociatedObject(iv, &kDKInsProfNativeIconOrigImgKey, origImg, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                objc_setAssociatedObject(iv, &kDKInsProfNativeIconAppliedImgKey, wantImg, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                iv.image = wantImg;
            }
        } else if (prevImg) {
            if (stillImg && origImg) iv.image = origImg;
            objc_setAssociatedObject(iv, &kDKInsProfNativeIconOrigImgKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            objc_setAssociatedObject(iv, &kDKInsProfNativeIconAppliedImgKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }

    for (UIView *sub in root.subviews) {
        DKInsProfSyncNativeHeaderDarkSubtree(sub, active, dark, depth + 1);
    }
}

static void DKInsProfSuppressNoMoreFooter(UIView *footer) {
    if (!footer) return;
    UIScrollView *parentScroll = [footer.superview isKindOfClass:UIScrollView.class] ? (UIScrollView *)footer.superview : nil;
    BOOL isProfileFooter = (parentScroll && DKInsProfScrollIsOwned(parentScroll))
        || (DKInsProfOwningVCForView(footer) != nil);
    if (!isProfileFooter) return;

    SEL hideSel = NSSelectorFromString(@"setHideNoMoreText:");
    if ([footer respondsToSelector:hideSel]) {
        ((void (*)(id, SEL, BOOL))objc_msgSend)(footer, hideSel, YES);
    }
    UIView *lbl = [DKInsProfSafeVal(footer, @"label") isKindOfClass:UIView.class]
        ? (UIView *)DKInsProfSafeVal(footer, @"label") : nil;
    if (lbl) {
        lbl.hidden = YES;
        lbl.alpha = 0.0;
    }
    UIView *btn = [DKInsProfSafeVal(footer, @"button") isKindOfClass:UIView.class]
        ? (UIView *)DKInsProfSafeVal(footer, @"button") : nil;
    if (btn) {
        btn.hidden = YES;
        btn.alpha = 0.0;
    }
    for (UIView *sub in footer.subviews) {
        NSString *sCls = NSStringFromClass(sub.class);
        if ([sCls containsString:@"Loading"]) continue;
        if ([sub isKindOfClass:UIButton.class] || [sub isKindOfClass:UILabel.class] || [sCls containsString:@"YYLabel"]) {
            sub.hidden = YES;
            sub.alpha = 0.0;
        }
    }
}

static void DKInsProfSyncOwnedScrollView(UIScrollView *scroll) {
    if (!NSThread.isMainThread || !scroll || DKInsIsNativeSystemThemeSyncing()) return;
    BOOL owned = DKInsProfScrollIsOwned(scroll);
    if (!owned && !objc_getAssociatedObject(scroll, &kDKInsProfCellAppliedBgKey)) return;
    BOOL active = owned && DKProfileSurfaceThemeActive();
    BOOL dark = active && (DKInsPageInterfaceStyle(scroll) == UIUserInterfaceStyleDark);
    DKInsSyncNativeSystemThemeWithOptions(scroll, active, NO);

    if ([scroll isKindOfClass:UITableView.class]) {
        UITableView *tv = (UITableView *)scroll;
        DKInsProfSyncRowSurfaceView(tv, active, dark, NO);
        if (tv.backgroundView) DKInsProfSyncRowSurfaceView(tv.backgroundView, active, dark, NO);
        for (UITableViewCell *cell in tv.visibleCells) {
            DKInsProfSyncListCellSurface(cell, cell.contentView, cell.backgroundView, cell.selectedBackgroundView, active, dark);
        }
    } else if ([scroll isKindOfClass:UICollectionView.class]) {
        for (UIView *anc = scroll; anc; anc = anc.superview) {
            if ([NSStringFromClass(anc.class) containsString:@"AWEProfileNormalBannerView"]) {
                if (objc_getAssociatedObject(scroll, &kDKInsProfCellAppliedBgKey)) {
                    DKInsProfSyncRowSurfaceView(scroll, NO, NO, NO);
                }
                return;
            }
        }
        UICollectionView *cv = (UICollectionView *)scroll;
        NSString *cvCls = NSStringFromClass(cv.class);
        if ([cvCls containsString:@"AWEProfileHeaderCollectionView"]
            || [cvCls containsString:@"AWEProfileHeaderProvidedServiceCollectionView"]) {
            if (!DKInstagramProfileUIActive()) {
                DKInsProfSyncNativeHeaderDarkSubtree(cv, active, dark, 0);
            }
            return;
        }
        DKInsProfSyncRowSurfaceView(cv, active, dark, NO);
        if (cv.backgroundView) DKInsProfSyncRowSurfaceView(cv.backgroundView, active, dark, NO);
        CGFloat cvW = CGRectGetWidth(cv.bounds);
        for (UIView *sub in cv.subviews) {
            NSString *subCls = NSStringFromClass(sub.class);
            if ([subCls containsString:@"AWEGradientView"]) {
                // 根治图三暗色下作品网格顶部 440x160 白色渐变层（AWEDCFeedListViewController._topGradientView）露白块问题！
                DKInsProfSyncGradientView(sub, active, dark, YES);
            } else if ([subCls containsString:@"AWEFeedRefreshFooter"]) {
                // 移除图四个人主页作品列表底部「暂时没有更多了」提示小字（保留上拉加载 loadingView）
                DKInsProfSuppressNoMoreFooter(sub);
            }
        }
        for (UICollectionViewCell *cell in cv.visibleCells) {
            BOOL isWorkCard = [NSStringFromClass(cell.class) containsString:@"AWEUserWorkCollectionViewComponentCell"];
            if (isWorkCard) {
                if (!DKInstagramProfileUIActive()) {
                    DKInsProfSyncNativeHeaderDarkSubtree(cell.contentView ?: cell, active, dark, 1);
                }
                continue;
            }
            BOOL isFullRowListCell = (cvW > 80.0
                && CGRectGetWidth(cell.bounds) >= cvW * 0.75
                && CGRectGetHeight(cell.bounds) >= 44.0);
            if (isFullRowListCell || objc_getAssociatedObject(cell, &kDKInsProfCellRowStyledKey)) {
                DKInsProfSyncListCellSurface(cell, cell.contentView, cell.backgroundView, cell.selectedBackgroundView,
                                             active && isFullRowListCell, dark);
            }
        }
    }
}

static void DKInsProfSyncChildVCSubtree(UIViewController *vc, BOOL active, BOOL dark, int depth) {
    if (!vc || depth > 5) return;
    NSString *vcCls = NSStringFromClass(vc.class);
    if ([vcCls containsString:@"AWEProfileVideoPreview"] || [vcCls containsString:@"AWEDPlayer"] || [vcCls containsString:@"AWEPlayVideo"]) {
        return;
    }
    if (vc.isViewLoaded) {
        UIView *v = vc.view;
        NSString *vCls = NSStringFromClass(v.class);
        BOOL isHeaderOverlayVC = ([vcCls containsString:@"AWEProfileHeader"] || [vCls containsString:@"AWEProfileHeader"]);
        DKInsSyncNativeSystemThemeWithOptions(v, active, NO);
        if (isHeaderOverlayVC && !DKInstagramProfileUIActive()) {
            if (objc_getAssociatedObject(v, &kDKInsProfCellAppliedBgKey)) {
                DKInsProfSyncRowSurfaceView(v, NO, NO, NO);
            }
            DKInsProfRestoreBg(v);
        } else {
            DKInsProfSyncRowSurfaceView(v, active, dark, NO);
        }
        UIView *topGrad = [DKInsProfSafeVal(vc, @"topGradientView") isKindOfClass:UIView.class]
            ? (UIView *)DKInsProfSafeVal(vc, @"topGradientView") : nil;
        if (topGrad) DKInsProfSyncGradientView(topGrad, active, dark, YES);
        UIView *wfGrad = [DKInsProfSafeVal(vc, @"waterFallGradientView") isKindOfClass:UIView.class]
            ? (UIView *)DKInsProfSafeVal(vc, @"waterFallGradientView") : nil;
        if (wfGrad) DKInsProfSyncGradientView(wfGrad, active, dark, YES);
        if ([v isKindOfClass:UIScrollView.class]) {
            objc_setAssociatedObject(v, &kDKInsProfScrollOwnedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            if (!gDKInsProfileScrollViews) gDKInsProfileScrollViews = [NSHashTable weakObjectsHashTable];
            [gDKInsProfileScrollViews addObject:(UIScrollView *)v];
            DKInsProfSyncOwnedScrollView((UIScrollView *)v);
        }
        for (UIView *sub in v.subviews) {
            if ([NSStringFromClass(sub.class) containsString:@"AWEGradientView"]) {
                DKInsProfSyncGradientView(sub, active, dark, YES);
            }
            if ([sub isKindOfClass:UIScrollView.class]) {
                objc_setAssociatedObject(sub, &kDKInsProfScrollOwnedKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                if (!gDKInsProfileScrollViews) gDKInsProfileScrollViews = [NSHashTable weakObjectsHashTable];
                [gDKInsProfileScrollViews addObject:(UIScrollView *)sub];
                DKInsProfSyncOwnedScrollView((UIScrollView *)sub);
            }
        }
    }
    for (UIViewController *child in vc.childViewControllers) {
        DKInsProfSyncChildVCSubtree(child, active, dark, depth + 1);
    }
    id addedVCs = DKInsProfSafeVal(vc, @"addedViewControllers");
    if ([addedVCs isKindOfClass:NSArray.class]) {
        for (id item in (NSArray *)addedVCs) {
            if ([item isKindOfClass:UIViewController.class]) {
                DKInsProfSyncChildVCSubtree((UIViewController *)item, active, dark, depth + 1);
            }
        }
    } else if ([addedVCs isKindOfClass:NSDictionary.class]) {
        for (id item in [(NSDictionary *)addedVCs allValues]) {
            if ([item isKindOfClass:UIViewController.class]) {
                DKInsProfSyncChildVCSubtree((UIViewController *)item, active, dark, depth + 1);
            }
        }
    }
    id selectedVC = DKInsProfSafeVal(vc, @"selectedItemViewController");
    if ([selectedVC isKindOfClass:UIViewController.class]) {
        DKInsProfSyncChildVCSubtree((UIViewController *)selectedVC, active, dark, depth + 1);
    }
}

static void DKInsProfSyncPageBackground(UIViewController *controller, BOOL syncChildren) {
    UIView *root = controller.viewIfLoaded;
    if (!root) return;
    BOOL insActive = DKInstagramProfileUIActive();
    BOOL themeActive = DKProfileSurfaceThemeActive();
    DKInsSyncNativeSystemTheme(root, themeActive);
    BOOL dark = DKInsPageInterfaceStyle(root) == UIUserInterfaceStyleDark;
    if (themeActive) {
        DKInsProfSaveAndSetBg(root, DKProfileEffectivePageBackground(dark));
    } else {
        DKInsProfRestoreBg(root);
    }
    if (!insActive) {
        id hdrObj = DKInsProfSafeVal(controller, @"profileHeaderVC") ?: DKInsProfSafeVal(controller, @"headerViewController");
        if ([hdrObj isKindOfClass:UIViewController.class] && ((UIViewController *)hdrObj).isViewLoaded) {
            DKInsProfSyncNativeHeaderDarkSubtree(((UIViewController *)hdrObj).view, themeActive, dark, 0);
        }
    }
    if (!syncChildren) return;
    for (UIViewController *child in controller.childViewControllers) {
        DKInsProfSyncChildVCSubtree(child, themeActive, dark, 1);
    }
    id tabListVC = DKInsProfSafeVal(controller, @"tabListViewController");
    if ([tabListVC isKindOfClass:UIViewController.class]) {
        DKInsProfSyncChildVCSubtree((UIViewController *)tabListVC, themeActive, dark, 1);
    }
}

static BOOL DKInsProfSuppressBanner(AWEProfileNormalBannerView *banner) {
    return DKInstagramProfileUIActive() && banner.window
        && (DKInsProfOwningVCForView(banner) != nil);
}

static void DKInsProfRestoreBanner(AWEProfileNormalBannerView *banner) {
    if (!banner) return;
    NSNumber *alpha = objc_getAssociatedObject(banner, &kDKInsProfBannerAlphaKey);
    NSNumber *sibAlpha = objc_getAssociatedObject(banner, &kDKInsProfSavedAlphaKey);
    if (alpha || sibAlpha) {
        double restored = alpha ? alpha.doubleValue : sibAlpha.doubleValue;
        if (restored <= 0.001) restored = 1.0;
        objc_setAssociatedObject(banner, &kDKInsProfBannerAlphaKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(banner, &kDKInsProfSavedAlphaKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        banner.alpha = restored;
    } else if (!DKInstagramProfileUIActive() && !banner.hidden && banner.alpha <= 0.001) {
        banner.alpha = 1.0;
    }
    DKInsProfRestoreBg(banner.superview);
}

static void DKInsProfSyncBanner(AWEProfileNormalBannerView *banner) {
    if (!DKInsProfSuppressBanner(banner)) {
        DKInsProfRestoreBanner(banner);
        return;
    }

    // 原生动态封面与自绘资料头部各自布局，下拉时会露出封面及其宿主底色。
    if (!objc_getAssociatedObject(banner, &kDKInsProfBannerAlphaKey)) {
        if (!gDKInsProfileBanners) gDKInsProfileBanners = [NSHashTable weakObjectsHashTable];
        [gDKInsProfileBanners addObject:banner];
        NSNumber *sibAlpha = objc_getAssociatedObject(banner, &kDKInsProfSavedAlphaKey);
        double origAlpha = sibAlpha ? sibAlpha.doubleValue : banner.alpha;
        if (origAlpha <= 0.001) origAlpha = 1.0;
        objc_setAssociatedObject(banner, &kDKInsProfBannerAlphaKey, @(origAlpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (banner.alpha != 0.0) banner.alpha = 0.0;
    BOOL dark = DKInsPageInterfaceStyle(banner) == UIUserInterfaceStyleDark;
    UIColor *bg = DKInsPageBackground(dark);
    if (![banner.superview.backgroundColor isEqual:bg]) DKInsProfSaveAndSetBg(banner.superview, bg);
}

static void DKInsProfRequestStatusBarUpdate(UIViewController *vc) {
    for (UIViewController *cur = vc; cur; cur = cur.parentViewController) {
        [cur setNeedsStatusBarAppearanceUpdate];
    }
}

static NSString *DKInsPublicProfileValue(NSString *text, NSString *prefix) {
    NSString *value = [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (![value hasPrefix:prefix]) return nil;
    return [[value substringFromIndex:prefix.length] stringByTrimmingCharactersInSet:
            [NSCharacterSet characterSetWithCharactersInString:@":：，, \t\r\n"]];
}

static NSString *DKInsPublicIPLocation(NSString *text) {
    for (NSString *prefix in @[ @"IP属地", @"IP 属地", @"IP：", @"IP:" ]) {
        NSString *value = DKInsPublicProfileValue(text, prefix);
        if (value) return value;
    }
    return nil;
}

static NSString *DKInsPublicGenderText(NSString *text) {
    NSString *value = DKInsPublicProfileValue(text, @"性别") ?: text;
    value = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (!value.length) return nil;
    NSString *first = [value substringToIndex:1];
    if (![first isEqualToString:@"男"] && ![first isEqualToString:@"女"]) return nil;
    NSString *suffix = [value substringFromIndex:1];
    if (!suffix.length || [suffix isEqualToString:@"性"] || [suffix isEqualToString:@"生"]
        || [@" ·・，、0123456789" rangeOfString:[suffix substringToIndex:1]].location != NSNotFound) {
        return first;
    }
    return nil;
}

static id DKInsProfileTagField(id model, NSString *key) {
    return [model respondsToSelector:NSSelectorFromString(key)] ? DKInsProfSafeVal(model, key) : nil;
}

static NSString *DKInsGenderFromPublicTagIcon(id model) {
    for (NSString *key in @[ @"iconName", @"imageName" ]) {
        id icon = DKInsProfileTagField(model, key);
        if (![icon isKindOfClass:NSString.class]) continue;
        NSString *name = [(NSString *)icon lastPathComponent].stringByDeletingPathExtension.lowercaseString;
        NSArray<NSString *> *parts = [name componentsSeparatedByCharactersInSet:
            [NSCharacterSet characterSetWithCharactersInString:@"_.-"]];
        if ([parts containsObject:@"female"]) return @"女";
        if ([parts containsObject:@"male"]) return @"男";
    }
    return nil;
}

static void DKInsShowPublicProfile(UIViewController *owner, UIView *anchor) {
    if (!DKInstagramProfileUIActive() || !owner || !anchor.window || DKInsProfVCIsSelf(owner)) return;
    UIViewController *profileHeader = DKInsProfSafeVal(owner, @"profileHeaderVC");
    UIView *headerRoot = [profileHeader isKindOfClass:UIViewController.class] ? profileHeader.viewIfLoaded : nil;
    if (!headerRoot.window) {
        for (UIViewController *header in gDKInsProfileHeaders.allObjects) {
            if (header.viewIfLoaded.window == anchor.window && DKInsProfOwningVCForView(header.viewIfLoaded) == owner) {
                profileHeader = header;
                headerRoot = header.viewIfLoaded;
                break;
            }
        }
    }

    UIView *tagCell = DKInsProfFindSubviewByClassName(headerRoot, @"AWEProfileHeaderTagAreaCell");
    NSString *gender = nil, *location = nil;
    id publicTags = DKInsProfileTagField(tagCell, @"tagListArray");
    if ([publicTags isKindOfClass:NSArray.class]) {
        for (id tag in (NSArray *)publicTags) {
            for (NSString *key in @[ @"text", @"labelText", @"title", @"accessibilityLabel" ]) {
                id value = DKInsProfileTagField(tag, key);
                if (![value isKindOfClass:NSString.class]) continue;
                if (!location.length) location = DKInsPublicIPLocation(value);
                if (!gender.length) gender = DKInsPublicGenderText(value);
            }
            if (!gender.length) gender = DKInsGenderFromPublicTagIcon(tag);
        }
    }

    // AWEMe renders its public location as a native UIButton title, e.g. “IP：…”.
    NSMutableArray<UIView *> *views = [NSMutableArray array];
    if (tagCell) [views addObject:tagCell];
    while (views.count && (!gender.length || !location.length)) {
        UIView *view = views.lastObject;
        [views removeLastObject];
        UIButton *button = [view isKindOfClass:UIButton.class] ? (UIButton *)view : nil;
        UILabel *label = [view isKindOfClass:UILabel.class] ? (UILabel *)view : nil;
        NSString *title = button.currentAttributedTitle.string ?: button.currentTitle ?: label.text;
        for (NSString *value in @[ title ?: @"", view.accessibilityLabel ?: @"" ]) {
            if (!location.length) {
                location = DKInsPublicIPLocation(value);
                if (location && !location.length) location = view.accessibilityValue;
            }
            if (!gender.length) gender = DKInsPublicGenderText(value);
        }
        if (!gender.length && [NSStringFromClass(view.class) containsString:@"AWEProfileBaseTagView"]) {
            gender = DKInsGenderFromPublicTagIcon(DKInsProfileTagField(view, @"model"));
        }
        [views addObjectsFromArray:view.subviews];
    }

    // Read the model delivered to this native profile, keeping any hidden gender private.
    id user = DKInsProfileTagField(profileHeader, @"user") ?: DKInsProfUserForVC(owner);
    NSString *douyinID = DKInsExtractDouyinIDFromUser(user);
    if (!douyinID.length && headerRoot) {
        UIView *nameArea = DKInsProfFindSubviewByClassNameMaxDepth(headerRoot, @"AWEProfileHeaderNameArea", 5)
            ?: DKInsProfFindSubviewByClassNameMaxDepth(headerRoot, @"AWEProfileHeaderIdContentView", 6)
            ?: headerRoot;
        NSMutableArray<UIView *> *idViews = [NSMutableArray arrayWithObject:nameArea];
        while (idViews.count && !douyinID.length) {
            UIView *v = idViews.lastObject;
            [idViews removeLastObject];
            if ([v isKindOfClass:DKInstagramProfileHeaderView.class]) continue;
            NSString *txt = nil;
            if ([v isKindOfClass:UILabel.class]) {
                txt = ((UILabel *)v).text ?: ((UILabel *)v).attributedText.string;
            } else if ([v isKindOfClass:UIButton.class]) {
                txt = ((UIButton *)v).currentTitle ?: ((UIButton *)v).currentAttributedTitle.string;
            }
            for (NSString *cand in @[ txt ?: @"", v.accessibilityLabel ?: @"" ]) {
                NSString *parsed = DKInsPublicProfileValue(cand, @"抖音号");
                NSString *clean = DKInsCleanDouyinIDString(parsed);
                if (clean.length) {
                    douyinID = clean;
                    break;
                }
            }
            if (v.subviews.count) [idViews addObjectsFromArray:v.subviews];
        }
    }
    if (!location.length) {
        id publicRegion = DKInsProfileTagField(user, @"ipAttribution");
        if ([publicRegion isKindOfClass:NSString.class]) location = DKInsPublicIPLocation(publicRegion) ?: publicRegion;
    }
    if (!gender.length) {
        id visible = DKInsProfileTagField(user, @"showGender") ?: DKInsProfileTagField(user, @"genderVisible");
        if ([visible isKindOfClass:NSNumber.class] && [visible boolValue]) {
            id value = DKInsProfileTagField(user, @"gender");
            if ([value isKindOfClass:NSNumber.class]) {
                NSInteger kind = [value integerValue];
                if (kind == 1) gender = @"男";
                else if (kind == 2) gender = @"女";
            } else if ([value isKindOfClass:NSString.class]) {
                gender = DKInsPublicGenderText(value);
            }
        }
    }
    location = [location stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (location.length) {
        struct in6_addr address;
        if (inet_pton(AF_INET, location.UTF8String, &address) == 1
            || inet_pton(AF_INET6, location.UTF8String, &address) == 1) location = nil;
    }
    NSString *workLocation = DKProfileLatestVisibleWorkLocation(owner.viewIfLoaded);
    DKInstagramPresentProfileInfo(anchor, owner, douyinID, gender, location, workLocation);
}

static UIViewController *DKInsProfileNavOwner(UIView *nav) {
    return nav ? ([gDKInsProfileNavOwners objectForKey:nav] ?: DKInsProfOwningVCForView(nav)) : nil;
}

static void DKInsSyncProfileNavContainer(UIView *nav) {
    if (!nav) return;
    if (!gDKInsProfileNavViews) gDKInsProfileNavViews = [NSHashTable weakObjectsHashTable];
    [gDKInsProfileNavViews addObject:nav];

    BOOL active = DKInstagramProfileUIActive();
    DKInstagramProfileNavBarView *overlay = objc_getAssociatedObject(nav, &kDKInsProfNavOverlayKey);
    if (!active) {
        if (overlay) {
            [overlay removeFromSuperview];
            objc_setAssociatedObject(nav, &kDKInsProfNavOverlayKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        DKInsProfRestoreHiddenSiblings(nav, nil);
        DKInsProfRestoreBg(nav);
        return;
    }

    UIViewController *ownerVC = DKInsProfileNavOwner(nav);
    if (!ownerVC || !nav.window || nav.window != ownerVC.viewIfLoaded.window || CGRectIsEmpty(nav.bounds)) return;
    BOOL isSelf = DKInsProfVCIsSelf(ownerVC);
    id user = DKInsProfUserForVC(ownerVC);
    id handle = DKInsProfSafeVal(user, @"uniqueID");
    id nick = DKInsProfSafeVal(user, @"nickname");
    NSString *title = [handle isKindOfClass:NSString.class] && [handle length] ? handle :
                      ([nick isKindOfClass:NSString.class] && [nick length] ? nick : (isSelf ? @"我的主页" : @"用户"));
    DKInsProfHideNativeSiblings(nav, overlay);

    UIUserInterfaceStyle style = DKInsPageInterfaceStyle(nav);
    BOOL dark = style == UIUserInterfaceStyleDark;
    DKInsProfSaveAndSetBg(nav, DKInsPageBackground(dark));
    nav.clipsToBounds = NO;

    BOOL firstLayout = !overlay;
    if (firstLayout) {
        overlay = [[DKInstagramProfileNavBarView alloc] initWithFrame:nav.bounds];
        objc_setAssociatedObject(nav, &kDKInsProfNavOverlayKey, overlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BOOL styleChanged = overlay.overrideUserInterfaceStyle != style;
    if (styleChanged) overlay.overrideUserInterfaceStyle = style;
    if (overlay.superview != nav) [nav addSubview:overlay];
    else if (nav.subviews.lastObject != overlay) [nav bringSubviewToFront:overlay];
    if (!CGRectEqualToRect(overlay.frame, nav.bounds)) overlay.frame = nav.bounds;

    overlay.isSelfProfile = isSelf;
    overlay.titleText = title;
    if (firstLayout || styleChanged) {
        [overlay refreshTheme];
        DKInsProfRequestStatusBarUpdate(ownerVC);
    }
    if (!firstLayout) return;

    __weak UIView *weakNav = nav;
    __weak DKInstagramProfileNavBarView *weakOverlay = overlay;
    overlay.onTapLeading = ^{
        [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
        if (weakOverlay.isSelfProfile) {
            DKInsRouteTriggerPublish();
        } else {
            UIViewController *vc = DKInsProfileNavOwner(weakNav);
            if (vc.navigationController.viewControllers.count > 1) {
                [vc.navigationController popViewControllerAnimated:YES];
            } else {
                [vc dismissViewControllerAnimated:YES completion:nil];
            }
        }
    };
    overlay.onTapTitle = ^{
        [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
        if (weakOverlay.isSelfProfile) DKInsProfTriggerSwitchAccount(DKInsProfileNavOwner(weakNav));
        else DKInsShowPublicProfile(DKInsProfileNavOwner(weakNav), weakOverlay.titleAnchor);
    };
    overlay.onTapSecondaryTrailing = ^{
        [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
        UIViewController *vc = DKInsProfileNavOwner(weakNav);
        if (vc) DKSettingsOpenMain(vc);
    };
    overlay.onTapTrailing = ^{
        [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
        if (weakOverlay.isSelfProfile) {
            DKInsProfTriggerSideBarMenu(weakNav, DKInsProfileNavOwner(weakNav));
        } else {
            DKInsProfTriggerNativeButtonInTree(weakNav, @[ @"More", @"Share", @"更多", @"分享" ]);
        }
    };
}

// On a search push the native banner can collapse before the compact
// header has reported its real height. Preserve the list once touched.
static char kDKSearchProfileEntryKey;
static char kDKSearchProfilePanKey;
static void DKInsAlignSearchProfileEntry(UIViewController *owner, UIView *top) {
    if (!owner || ![objc_getAssociatedObject(owner, &kDKSearchProfileEntryKey) boolValue]
        || !top.window || ![top.superview isKindOfClass:UICollectionView.class]) return;
    UIScrollView *list = (UIScrollView *)top.superview;
    if (list.tracking || list.dragging || list.decelerating) {
        objc_setAssociatedObject(owner, &kDKSearchProfileEntryKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    UIPanGestureRecognizer *pan = list.panGestureRecognizer;
    if (pan && !objc_getAssociatedObject(pan, &kDKSearchProfilePanKey)) {
        [pan addTarget:owner action:@selector(dk_endSearchProfileEntry:)];
        objc_setAssociatedObject(pan, &kDKSearchProfilePanKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    // The tab list owns both header and segment, e.g. 322 + 40 = 362.
    // Its negative origin already includes the navigation safe area.
    CGFloat y = CGRectGetMinY(top.frame);
    if (y >= 0 || fabs(CGRectGetMaxY(top.frame)) > 0.5 || list.contentOffset.y <= y + 0.5) return;
    [list setContentOffset:CGPointMake(list.contentOffset.x, y) animated:NO];
}

static CGFloat DKInsEstimateProfileHeaderHeightForUser(id user, BOOL isSelf, CGFloat width) {
    CGFloat w = MAX(300.0, width);
    CGFloat topPad = isSelf ? 38.0 : 12.0;
    CGFloat y = topPad + 82.0 + 18.0;
    NSString *sig = [DKInsProfSafeVal(user, @"signature") isKindOfClass:NSString.class]
        ? [(NSString *)DKInsProfSafeVal(user, @"signature") stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
        : @"";
    if (sig.length > 0) {
        UIFont *bioFont = [UIFont systemFontOfSize:13.5 weight:UIFontWeightRegular];
        CGRect rect = [sig boundingRectWithSize:CGSizeMake(w - 32.0, 82.0)
                                        options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
                                     attributes:@{ NSFontAttributeName: bioFont }
                                        context:nil];
        y += ceil(MIN(82.0, CGRectGetHeight(rect))) + 10.0;
    }
    y += 33.0 + 12.0;
    return ceil(y);
}

static CGFloat DKInsEstimateProfileHeaderHeight(UIViewController *ownerVC, CGFloat width) {
    return DKInsEstimateProfileHeaderHeightForUser(DKInsProfUserForVC(ownerVC), DKInsProfVCIsSelf(ownerVC), width);
}

static void DKInsSyncProfileOwnerNavigation(UIViewController *owner);

static void DKInsSyncProfileHeaderVC(AWEProfileHeaderContainerViewController *headerVC) {
    if (!headerVC || !headerVC.isViewLoaded) return;
    UIViewController *ownerVC = DKInsProfResolveHeaderOwnerVC(headerVC);
    if (!ownerVC) return;

    if (!gDKInsProfileVCs) gDKInsProfileVCs = [NSHashTable weakObjectsHashTable];
    [gDKInsProfileVCs addObject:ownerVC];

    BOOL active = DKInstagramProfileUIActive();
    UIView *root = headerVC.view;
    DKInstagramProfileHeaderView *insHeader = objc_getAssociatedObject(headerVC, &kDKInsProfHeaderOverlayKey);

    if (!active) {
        if (insHeader) {
            [insHeader removeFromSuperview];
            objc_setAssociatedObject(headerVC, &kDKInsProfHeaderOverlayKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        objc_setAssociatedObject(headerVC, &kDKInsProfHeaderRenderSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DKInsProfRestoreHiddenSiblings(root, nil);
        BOOL nativeThemeActive = !DKAppearanceFollowsDouyin();
        BOOL dark = DKInsPageInterfaceStyle(root) == UIUserInterfaceStyleDark;
        DKInsSyncNativeSystemTheme(root, nativeThemeActive);
        // 原生模式下 headerVC.view（y=0..501）覆盖顶部横幅封面区（y=0..237），必须保持透明，由 TopCornerBGView 提供下方 #161616 底板
        DKInsProfRestoreBg(root);
        if (objc_getAssociatedObject(root, &kDKInsProfCellAppliedBgKey)) {
            DKInsProfSyncRowSurfaceView(root, NO, NO, NO);
        }
        DKInsProfSyncNativeHeaderDarkSubtree(root, nativeThemeActive, dark, 0);
        DKInsProfRequestStatusBarUpdate(ownerVC);
        return;
    }

    DKInsProfileSnapshot *snap = DKInsProfBuildSnapshotWithHeader(ownerVC, headerVC, root);
    DKInsProfHideNativeSiblings(root, insHeader);

    BOOL firstCreate = (insHeader == nil);
    if (firstCreate) {
        insHeader = [[DKInstagramProfileHeaderView alloc] initWithFrame:CGRectZero];
        objc_setAssociatedObject(headerVC, &kDKInsProfHeaderOverlayKey, insHeader, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (insHeader.superview != root) [root addSubview:insHeader];
    else if (root.subviews.lastObject != insHeader) [root bringSubviewToFront:insHeader];

    CGFloat topSafe = root.safeAreaInsets.top;
    if (topSafe < 20.0 && root.window) topSafe = root.window.safeAreaInsets.top;
    CGFloat navOffset = topSafe + 44.0;
    CGFloat w = CGRectGetWidth(root.bounds);
    UIUserInterfaceStyle style = DKInsPageInterfaceStyle(root);
    BOOL styleChanged = (insHeader.overrideUserInterfaceStyle != style);
    if (styleChanged) insHeader.overrideUserInterfaceStyle = style;

    NSString *noteSig = snap.isSelfProfile ? (DKInstagramReadSelfNote() ?: @"") : @"";
    NSString *avatarImageSig = snap.avatarImage ? [NSString stringWithFormat:@"%p", snap.avatarImage] : @"";
    NSString *renderSig = [NSString stringWithFormat:@"%d|%@|%@|%@|%@|%@|%lld|%lld|%lld|%ld|%ld|%d|%d|%d|%d|%d|%ld|%@",
        snap.isSelfProfile ? 1 : 0,
        snap.displayName ?: @"",
        snap.handleText ?: @"",
        snap.bioText ?: @"",
        snap.avatarURL ?: @"",
        avatarImageSig,
        snap.postCount,
        snap.followerCount,
        snap.followingCount,
        (long)snap.followStatus,
        (long)style,
        DKPrefBool(DKKeyInsProfileHideAvatarPlus) ? 1 : 0,
        DKPrefBool(DKKeyInsProfileHideNoteBubble) ? 1 : 0,
        DKPrefBool(DKKeyInsProfileHideHeaderName) ? 1 : 0,
        DKPrefBool(DKKeyInsProfileHideAddFriendBtn) ? 1 : 0,
        DKPrefBool(DKKeyInsProfileHideOtherAddFriendBtn) ? 1 : 0,
        (long)DKPrefInteger(DKKeyInsProfileFollowBtnColor),
        noteSig];
    CGFloat previousHeaderHeight = firstCreate ? 0.0 : [insHeader preferredHeightForWidth:w];
    NSString *prevRenderSig = objc_getAssociatedObject(headerVC, &kDKInsProfHeaderRenderSigKey);
    if (firstCreate || styleChanged || ![renderSig isEqualToString:prevRenderSig]) {
        objc_setAssociatedObject(headerVC, &kDKInsProfHeaderRenderSigKey, renderSig, OBJC_ASSOCIATION_COPY_NONATOMIC);
        [insHeader applySnapshot:snap];
        DKInsProfRequestStatusBarUpdate(ownerVC);
    }

    CGFloat headerH = [insHeader preferredHeightForWidth:w];
    CGRect desired = CGRectMake(0.0, navOffset, w, MAX(headerH, CGRectGetHeight(root.bounds) - navOffset));
    if (!CGRectEqualToRect(insHeader.frame, desired)) {
        insHeader.frame = desired;
    }
    if ([root.superview isKindOfClass:NSClassFromString(@"AWERLTabListTopView")]) {
        DKInsAlignSearchProfileEntry(ownerVC, root.superview);
    }
    BOOL dark = style == UIUserInterfaceStyleDark;
    DKInsProfSaveAndSetBg(root, DKInsPageBackground(dark));
    CGFloat expectedContainerH = navOffset + headerH;
    BOOL containerMismatch = (CGRectGetHeight(root.bounds) > 20.0
                              && fabs(CGRectGetHeight(root.bounds) - expectedContainerH) > 0.5);
    if (!gDKInsUpdatingProfileHeader
        && ((!firstCreate && fabs(previousHeaderHeight - headerH) > 0.5) || containerMismatch)) {
        gDKInsUpdatingProfileHeader = YES;
        @try {
            for (UIViewController *p = headerVC.parentViewController; p; p = p.parentViewController) {
                SEL updSel = NSSelectorFromString(@"updateHeader");
                if ([p respondsToSelector:updSel]) {
                    @try { ((void (*)(id, SEL))objc_msgSend)(p, updSel); } @catch (__unused NSException *e) {}
                    break;
                }
            }
        } @finally {
            gDKInsUpdatingProfileHeader = NO;
        }
        CGRect refreshedDesired = CGRectMake(0.0, navOffset, CGRectGetWidth(root.bounds),
                                             MAX(headerH, CGRectGetHeight(root.bounds) - navOffset));
        if (!CGRectEqualToRect(insHeader.frame, refreshedDesired)) {
            insHeader.frame = refreshedDesired;
        }
    }

    if (!firstCreate) return;

    __weak UIViewController *weakOwner = ownerVC;
    __weak AWEProfileHeaderContainerViewController *weakHeaderVC = headerVC;
    __weak DKInstagramProfileHeaderView *weakInsHeader = insHeader;

    insHeader.onTapAvatar = ^{
        [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
        UIViewController *curOwner = weakOwner;
        BOOL isSelfNow = DKInsProfVCIsSelf(curOwner);
        if (!isSelfNow && DKInstagramProfileUIActive()) {
            DKInsShowPublicProfile(curOwner, weakInsHeader.avatarAnchor);
            return;
        }
        if (!DKInsProfTriggerNativeButtonInTree(weakHeaderVC.viewIfLoaded, @[ @"头像", @"Avatar", @"发日常" ])) {
            if (isSelfNow) DKInsRouteTriggerPublish();
        }
    };
    insHeader.onTapNote = ^{
        [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
        UIWindow *win = weakInsHeader.window;
        if (!win) return;
        DKInstagramPresentNoteComposer(win, nil, ^(__unused NSString *text) {
            objc_setAssociatedObject(weakHeaderVC, &kDKInsProfHeaderRenderSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [weakInsHeader refreshThemeAndNote];
        });
    };
    insHeader.onTapPosts = ^{
        [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
        DKInsProfScrollToPostsSection(weakOwner);
    };
    insHeader.onTapFollowers = ^{
        [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
        id curUser = DKInsProfUserForVC(weakOwner);
        NSString *uid = [DKInsProfSafeVal(curUser, @"userID") isKindOfClass:NSString.class] ? DKInsProfSafeVal(curUser, @"userID") : nil;
        if (!DKInsProfTriggerSocialStatistic(weakHeaderVC, weakOwner, @"粉丝", 1)
            && !DKInsProfTriggerNativeButtonInTree(weakHeaderVC.viewIfLoaded, @[ @"粉丝", @"Follower" ])
            && uid.length) {
            DKInsProfOpenURL([NSString stringWithFormat:@"snssdk1128://user/follower/list?user_id=%@", uid]);
        }
    };
    insHeader.onTapFollowing = ^{
        [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
        id curUser = DKInsProfUserForVC(weakOwner);
        NSString *uid = [DKInsProfSafeVal(curUser, @"userID") isKindOfClass:NSString.class] ? DKInsProfSafeVal(curUser, @"userID") : nil;
        if (!DKInsProfTriggerSocialStatistic(weakHeaderVC, weakOwner, @"关注", 2)
            && !DKInsProfTriggerNativeButtonInTree(weakHeaderVC.viewIfLoaded, @[ @"关注", @"Following" ])
            && uid.length) {
            DKInsProfOpenURL([NSString stringWithFormat:@"snssdk1128://user/following/list?user_id=%@", uid]);
        }
    };
    insHeader.onTapPrimaryButton = ^{
        [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
        UIViewController *curOwner = weakOwner;
        if (DKInsProfVCIsSelf(curOwner)) {
            if (!DKInsProfTriggerHomeShortcutEdit(weakHeaderVC, curOwner)) {
                DKInsProfOpenURL(@"snssdk1128://user/profile/edit");
            }
        } else {
            id curUser = DKInsProfUserForVC(curOwner);
            NSString *uid = [DKInsProfSafeVal(curUser, @"userID") isKindOfClass:NSString.class] ? DKInsProfSafeVal(curUser, @"userID") : nil;
            NSString *sec = [DKInsProfSafeVal(curUser, @"secUserID") isKindOfClass:NSString.class] ? DKInsProfSafeVal(curUser, @"secUserID") : nil;
            DKInsProfileSnapshot *curSnap = DKInsProfBuildSnapshotWithHeader(curOwner, weakHeaderVC, weakHeaderVC.viewIfLoaded);
            if (!DKInsProfTriggerNativeButtonInTree(weakHeaderVC.viewIfLoaded, @[ @"关注", @"Follow" ]) && uid.length) {
                Class relCls = NSClassFromString(@"AWEConcernRelation");
                Class ctxCls = NSClassFromString(@"AWEUserRelationContext");
                if (relCls && ctxCls) {
                    @try {
                        id ctx = [[ctxCls alloc] init];
                        [ctx setValue:uid forKey:@"userID"];
                        if (sec.length) [ctx setValue:sec forKey:@"secUserID"];
                        SEL sel = (curSnap.followStatus > 0)
                            ? NSSelectorFromString(@"unfollowWithContext:completion:")
                            : NSSelectorFromString(@"followWithContext:completion:");
                        if ([relCls respondsToSelector:sel]) {
                            ((void (*)(id, SEL, id, id))objc_msgSend)(relCls, sel, ctx, ^(NSInteger st, NSError *e) {
                                (void)st; (void)e;
                                dispatch_async(dispatch_get_main_queue(), ^{
                                    objc_setAssociatedObject(weakHeaderVC, &kDKInsProfHeaderRenderSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                                    DKInsSyncProfileHeaderVC(weakHeaderVC);
                                });
                            });
                        }
                    } @catch (__unused NSException *e) {}
                }
            }
            curSnap.followStatus = (curSnap.followStatus > 0) ? 0 : 1;
            objc_setAssociatedObject(weakHeaderVC, &kDKInsProfHeaderRenderSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [weakInsHeader applySnapshot:curSnap];
        }
    };
    insHeader.onTapSecondaryButton = ^{
        [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
        UIViewController *curOwner = weakOwner;
        if (DKInsProfVCIsSelf(curOwner)) {
            DKInsProfTriggerShareSelfProfile(weakHeaderVC, curOwner);
        } else {
            id curUser = DKInsProfUserForVC(curOwner);
            NSString *uid = [DKInsProfSafeVal(curUser, @"userID") isKindOfClass:NSString.class] ? DKInsProfSafeVal(curUser, @"userID") : nil;
            if (!DKInsProfTriggerNativeButtonInTree(weakHeaderVC.viewIfLoaded, @[ @"发私信", @"私信", @"Message", @"Chat" ]) && uid.length) {
                DKInsProfOpenURL([NSString stringWithFormat:@"snssdk1128://chat?uid=%@", uid]);
            }
        }
    };
    insHeader.onTapAccessoryButton = ^{
        [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
        UIViewController *curOwner = weakOwner;
        if (DKInsProfVCIsSelf(curOwner)) {
            DKInsProfTriggerAddFriends(weakHeaderVC, curOwner);
        } else {
            DKInsProfTriggerNativeButtonInTree(weakHeaderVC.viewIfLoaded ?: curOwner.viewIfLoaded,
                                               @[ @"推荐", @"添加好友", @"添加朋友", @"Recommend", @"AddFriend" ]);
        }
    };
}

static void DKInsSyncProfileSegmentView(UIView *segView);

static UIView *DKInsFindAncestorSegmentView(UIView *v) {
    Class segCls = NSClassFromString(@"AWERLSegmentView");
    for (UIView *cur = v.superview; cur; cur = cur.superview) {
        if (segCls && [cur isKindOfClass:segCls]) return cur;
        if ([NSStringFromClass(cur.class) containsString:@"AWERLSegmentView"]) return cur;
    }
    return nil;
}

static BOOL DKInsSegmentItemIsSelected(UIView *itemView, UILabel *titleLabel, BOOL dark) {
    if (!itemView) return NO;
    // 1. 直接查视图或控制器的选中属性
    if ([itemView respondsToSelector:@selector(isSelected)]) {
        @try {
            if ([(id)itemView isSelected]) return YES;
        } @catch (__unused NSException *e) {}
    }
    id selVal = DKInsProfSafeVal(itemView, @"selected") ?: DKInsProfSafeVal(itemView, @"isSelected");
    if ([selVal respondsToSelector:@selector(boolValue)] && [selVal boolValue]) return YES;

    // 2. 借助父级 AWERLSegmentView 原生指示条中心横坐标精确判定当前激活项
    UIView *seg = DKInsFindAncestorSegmentView(itemView);
    if (seg) {
        UIView *hairline = objc_getAssociatedObject(seg, &kDKInsProfSegHairlineKey);
        UIView *underline = objc_getAssociatedObject(seg, &kDKInsProfSegUnderlineKey);
        CGRect itemInSeg = [itemView convertRect:itemView.bounds toView:seg];
        NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:seg];
        while (q.count > 0) {
            UIView *cur = q.firstObject;
            [q removeObjectAtIndex:0];
            if (cur == hairline || cur == underline || cur == itemView) continue;
            if ([NSStringFromClass(cur.class) containsString:@"SegmentItem"]) continue;
            CGFloat cw = CGRectGetWidth(cur.bounds);
            CGFloat ch = CGRectGetHeight(cur.bounds);
            if (cw >= 8.0 && cw <= 96.0 && ch >= 1.0 && ch <= 5.5 && cur.subviews.count == 0) {
                CGRect indInSeg = [cur convertRect:cur.bounds toView:seg];
                if (CGRectGetMidY(indInSeg) > CGRectGetHeight(seg.bounds) * 0.60) {
                    CGFloat indMidX = CGRectGetMidX(indInSeg);
                    if (indMidX >= CGRectGetMinX(itemInSeg) - 2.0 && indMidX <= CGRectGetMaxX(itemInSeg) + 2.0) {
                        return YES;
                    }
                    return NO;
                }
            }
            if (cur.subviews.count > 0) [q addObjectsFromArray:cur.subviews];
        }
    }

    // 3. 兜底按标题字体加粗与颜色对比度判定
    if (titleLabel) {
        UIFontDescriptorSymbolicTraits traits = titleLabel.font.fontDescriptor.symbolicTraits;
        if ((traits & UIFontDescriptorTraitBold) != 0) return YES;
        NSString *fn = titleLabel.font.fontName ?: @"";
        if ([fn containsString:@"Medium"] || [fn containsString:@"Semibold"] || [fn containsString:@"Bold"]) {
            return YES;
        }
        CGFloat r = 0, g = 0, b = 0, a = 1.0;
        if ([titleLabel.textColor getRed:&r green:&g blue:&b alpha:&a]) {
            CGFloat lum = 0.299 * r + 0.587 * g + 0.114 * b;
            return dark ? (lum > 0.72 && a > 0.72) : (lum < 0.30 && a > 0.72);
        }
        CGFloat w = 0;
        if ([titleLabel.textColor getWhite:&w alpha:&a]) {
            return dark ? (w > 0.72 && a > 0.72) : (w < 0.30 && a > 0.72);
        }
    }
    return NO;
}

static NSArray<UIView *> *DKInsProfileOrderedItemsInSegment(UIView *segView);
static void DKInsCenterHiddenSegmentItemAnchors(UIView *itemView, UIView *skipOverlay);
static void DKInsRestoreHiddenSegmentItemAnchors(UIView *itemView);

static CGFloat DKInsSegmentUnderlineWidthForColumn(CGFloat columnWidth) {
    if (columnWidth <= 0.0) return 44.0;
    return MIN(72.0, MAX(42.0, round(columnWidth * 0.44)));
}

static void DKInsCenterHiddenSegmentItemAnchors(UIView *itemView, UIView *skipOverlay) {
    if (!itemView) return;
    CGFloat itemW = CGRectGetWidth(itemView.bounds);
    if (itemW <= 12.0) return;
    CGFloat midX = itemW * 0.5;
    for (UIView *sub in itemView.subviews) {
        if (sub == skipOverlay) continue;
        if (!objc_getAssociatedObject(sub, &kDKInsProfSavedSubCenterKey)) {
            objc_setAssociatedObject(sub, &kDKInsProfSavedSubCenterKey,
                                     [NSValue valueWithCGPoint:sub.center],
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (fabs(sub.center.x - midX) > 0.25) {
            sub.center = CGPointMake(midX, sub.center.y);
        }
        if (![sub isKindOfClass:UILabel.class] && ![sub isKindOfClass:UIImageView.class] && sub.subviews.count > 0) {
            CGFloat innerMidX = CGRectGetWidth(sub.bounds) * 0.5;
            if (innerMidX > 4.0) {
                for (UIView *grand in sub.subviews) {
                    if (!objc_getAssociatedObject(grand, &kDKInsProfSavedSubCenterKey)) {
                        objc_setAssociatedObject(grand, &kDKInsProfSavedSubCenterKey,
                                                 [NSValue valueWithCGPoint:grand.center],
                                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                    }
                    if (fabs(grand.center.x - innerMidX) > 0.25) {
                        grand.center = CGPointMake(innerMidX, grand.center.y);
                    }
                }
            }
        }
    }
}

static void DKInsRestoreHiddenSegmentItemAnchors(UIView *itemView) {
    if (!itemView) return;
    for (UIView *sub in itemView.subviews) {
        NSValue *savedC = objc_getAssociatedObject(sub, &kDKInsProfSavedSubCenterKey);
        if (savedC) {
            sub.center = savedC.CGPointValue;
            objc_setAssociatedObject(sub, &kDKInsProfSavedSubCenterKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        for (UIView *grand in sub.subviews) {
            NSValue *savedGC = objc_getAssociatedObject(grand, &kDKInsProfSavedSubCenterKey);
            if (savedGC) {
                grand.center = savedGC.CGPointValue;
                objc_setAssociatedObject(grand, &kDKInsProfSavedSubCenterKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
    }
}

static void DKInsSyncProfileSegmentView(UIView *segView) {
    if (!segView) return;
    if (!DKInsProfOwningVCForView(segView)) return;
    if (!gDKInsProfileSegmentViews) gDKInsProfileSegmentViews = [NSHashTable weakObjectsHashTable];
    [gDKInsProfileSegmentViews addObject:segView];

    BOOL active = DKInstagramProfileUIActive();
    UIView *hairline = objc_getAssociatedObject(segView, &kDKInsProfSegHairlineKey);
    UIView *underline = objc_getAssociatedObject(segView, &kDKInsProfSegUnderlineKey);

    if (!active) {
        if (hairline) {
            [hairline removeFromSuperview];
            objc_setAssociatedObject(segView, &kDKInsProfSegHairlineKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (underline) {
            [underline removeFromSuperview];
            objc_setAssociatedObject(segView, &kDKInsProfSegUnderlineKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        DKInsProfRestoreBg(segView);
        NSMutableArray<UIView *> *q = [NSMutableArray arrayWithObject:segView];
        while (q.count > 0) {
            UIView *cur = q.firstObject;
            [q removeObjectAtIndex:0];
            NSValue *savedFrame = objc_getAssociatedObject(cur, &kDKInsProfSavedSegFrameKey);
            if (savedFrame) {
                cur.frame = savedFrame.CGRectValue;
                objc_setAssociatedObject(cur, &kDKInsProfSavedSegFrameKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            if ([cur isKindOfClass:UIScrollView.class]) {
                NSDictionary *scrollSnap = objc_getAssociatedObject(cur, &kDKInsProfSavedScrollStateKey);
                if (scrollSnap) {
                    UIScrollView *sv = (UIScrollView *)cur;
                    sv.contentInset = [scrollSnap[@"inset"] UIEdgeInsetsValue];
                    sv.contentSize = [scrollSnap[@"size"] CGSizeValue];
                    sv.scrollEnabled = [scrollSnap[@"scrollEnabled"] boolValue];
                    objc_setAssociatedObject(cur, &kDKInsProfSavedScrollStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
            }
            if ([NSStringFromClass(cur.class) containsString:@"SegmentItem"]) continue;
            DKInsProfRestoreBg(cur);
            NSNumber *savedA = objc_getAssociatedObject(cur, &kDKInsProfSavedAlphaKey);
            if (savedA) {
                cur.alpha = savedA.doubleValue;
                objc_setAssociatedObject(cur, &kDKInsProfSavedAlphaKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            if (cur.subviews.count > 0) [q addObjectsFromArray:cur.subviews];
        }
        BOOL nativeThemeActive = !DKAppearanceFollowsDouyin();
        BOOL dark = DKInsPageInterfaceStyle(segView) == UIUserInterfaceStyleDark;
        DKInsProfSyncNativeHeaderDarkSubtree(segView, nativeThemeActive, dark, 0);
        return;
    }

    BOOL dark = DKInsPageInterfaceStyle(segView) == UIUserInterfaceStyleDark;
    UIColor *bg = DKInsPageBackground(dark);
    UIColor *ink = dark ? UIColor.whiteColor : [UIColor colorWithWhite:0.06 alpha:1.0];
    DKInsProfSaveAndSetBg(segView, bg);

    CGFloat w = CGRectGetWidth(segView.bounds);
    CGFloat h = CGRectGetHeight(segView.bounds);

    // 1. 将 1~6 个可见分段项沿全宽均分排布（多栏等宽对称）；例外：他人主页只有一个
    //    「作品」栏时图标左靠齐（0.7.7-ins3 用户指定，左边距与 INS 版式一致）。
    //    并同步居中隐藏子标签锚点，确保点击弹出「最新 / 最热」DUXPopover 时三角箭头精确对准图标正中心。
    NSArray<UIView *> *orderedItems = DKInsProfileOrderedItemsInSegment(segView);
    if (w > 80.0 && h > 16.0 && orderedItems.count >= 1 && orderedItems.count <= 6) {
        UIView *commonParent = orderedItems.firstObject.superview;
        if ([commonParent isKindOfClass:UIScrollView.class] && [commonParent isDescendantOfView:segView]) {
            UIScrollView *sv = (UIScrollView *)commonParent;
            if (!objc_getAssociatedObject(sv, &kDKInsProfSavedSegFrameKey)) {
                objc_setAssociatedObject(sv, &kDKInsProfSavedSegFrameKey,
                                         [NSValue valueWithCGRect:sv.frame],
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            if (!objc_getAssociatedObject(sv, &kDKInsProfSavedScrollStateKey)) {
                objc_setAssociatedObject(sv, &kDKInsProfSavedScrollStateKey, @{
                    @"inset": [NSValue valueWithUIEdgeInsets:sv.contentInset],
                    @"size": [NSValue valueWithCGSize:sv.contentSize],
                    @"scrollEnabled": @(sv.scrollEnabled),
                }, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            CGRect targetSVFrame = [segView convertRect:segView.bounds toView:sv.superview];
            if (!CGRectEqualToRect(sv.frame, targetSVFrame)) sv.frame = targetSVFrame;
            if (!UIEdgeInsetsEqualToEdgeInsets(sv.contentInset, UIEdgeInsetsZero)) sv.contentInset = UIEdgeInsetsZero;
            if (!CGPointEqualToPoint(sv.contentOffset, CGPointZero)) sv.contentOffset = CGPointZero;
            CGSize targetContentSize = CGSizeMake(w, h);
            if (!CGSizeEqualToSize(sv.contentSize, targetContentSize)) sv.contentSize = targetContentSize;
            if (sv.scrollEnabled) sv.scrollEnabled = NO;
        }

        CGFloat colW = w / (CGFloat)orderedItems.count;
        // 他人主页单栏：左靠齐，栏宽取多栏等分宽（约 1/4 屏宽），图标中心落在左边距内。
        UIViewController *segOwner = DKInsProfOwningVCForView(segView);
        BOOL singleOtherLeft = (orderedItems.count == 1 && segOwner && !DKInsProfVCIsSelf(segOwner));
        if (singleOtherLeft) colW = MIN(w, MAX(88.0, round(w / 4.0)));
        CGFloat scale = MAX(1.0, segView.traitCollection.displayScale);
        for (NSUInteger i = 0; i < orderedItems.count; i++) {
            UIView *item = orderedItems[i];
            if (!item.superview) continue;
            if (!objc_getAssociatedObject(item, &kDKInsProfSavedSegFrameKey)) {
                objc_setAssociatedObject(item, &kDKInsProfSavedSegFrameKey,
                                         [NSValue valueWithCGRect:item.frame],
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            CGFloat x0 = round((colW * (CGFloat)i) * scale) / scale;
            CGFloat x1 = (i + 1 == orderedItems.count && !singleOtherLeft) ? w : (round((colW * (CGFloat)(i + 1)) * scale) / scale);
            CGRect inSeg = CGRectMake(x0, 0.0, MAX(24.0, x1 - x0), h);
            CGRect inParent = [segView convertRect:inSeg toView:item.superview];
            if (!CGRectEqualToRect(item.frame, inParent)) {
                item.frame = inParent;
            }
            UIImageView *iconOverlay = objc_getAssociatedObject(item, &kDKInsProfTabIconKey);
            if (iconOverlay && !CGRectEqualToRect(iconOverlay.frame, item.bounds)) {
                iconOverlay.frame = item.bounds;
            }
            DKInsCenterHiddenSegmentItemAnchors(item, iconOverlay);
        }
    }

    // 2. 清除抖音原生深色底条与细线，仅保留透明容器与 SegmentItem
    Class itemCls = NSClassFromString(@"AWERLSegmentItemView");
    UIView *selectedItem = nil;
    UIView *firstItem = orderedItems.firstObject;
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithArray:segView.subviews];
    while (q.count > 0) {
        UIView *cur = q.firstObject;
        [q removeObjectAtIndex:0];
        if (cur == hairline || cur == underline) continue;
        if ((itemCls && [cur isKindOfClass:itemCls]) || [NSStringFromClass(cur.class) containsString:@"SegmentItem"]) {
            if (!firstItem) firstItem = cur;
            if ([objc_getAssociatedObject(cur, &kDKInsProfTabSelectedKey) boolValue]) {
                selectedItem = cur;
            }
            continue;
        }
        CGFloat cw = CGRectGetWidth(cur.bounds);
        CGFloat ch = CGRectGetHeight(cur.bounds);
        BOOL isThinLine = (cw >= 8.0 && ch >= 0.5 && ch <= 5.5 && cur.subviews.count == 0);
        if (isThinLine) {
            if (!objc_getAssociatedObject(cur, &kDKInsProfSavedAlphaKey)) {
                objc_setAssociatedObject(cur, &kDKInsProfSavedAlphaKey, @(cur.alpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            if (cur.alpha > 0.001) cur.alpha = 0.0;
        } else {
            DKInsProfSaveAndSetBg(cur, UIColor.clearColor);
        }
        if (cur.subviews.count > 0) [q addObjectsFromArray:cur.subviews];
    }

    if (!hairline) {
        hairline = [[UIView alloc] initWithFrame:CGRectZero];
        hairline.userInteractionEnabled = NO;
        objc_setAssociatedObject(segView, &kDKInsProfSegHairlineKey, hairline, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (hairline.superview != segView) [segView addSubview:hairline];
    hairline.backgroundColor = dark ? [UIColor colorWithWhite:1.0 alpha:0.12] : [UIColor colorWithWhite:0.0 alpha:0.08];
    hairline.frame = CGRectMake(0.0, MAX(0.0, h - 0.5), w, 0.5);

    if (!underline) {
        underline = [[UIView alloc] initWithFrame:CGRectZero];
        underline.userInteractionEnabled = NO;
        underline.layer.cornerRadius = 1.0;
        objc_setAssociatedObject(segView, &kDKInsProfSegUnderlineKey, underline, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (underline.superview != segView) [segView addSubview:underline];
    else [segView bringSubviewToFront:underline];
    underline.backgroundColor = ink;

    NSValue *liveUnderlineVal = objc_getAssociatedObject(segView, @selector(dk_insLiveUnderlineRect));
    if (liveUnderlineVal) {
        CGRect liveRect = liveUnderlineVal.CGRectValue;
        liveRect.origin.y = MAX(0.0, h - 2.0);
        underline.frame = liveRect;
        underline.hidden = NO;
    } else {
        UIView *target = selectedItem ?: firstItem;
        if (target && CGRectGetWidth(target.bounds) > 8.0) {
            CGRect r = [target convertRect:target.bounds toView:segView];
            CGFloat lineW = DKInsSegmentUnderlineWidthForColumn(CGRectGetWidth(r));
            underline.frame = CGRectMake(round(CGRectGetMidX(r) - lineW * 0.5), MAX(0.0, h - 2.0), lineW, 2.0);
            underline.hidden = NO;
        } else {
            underline.hidden = YES;
        }
    }
}

static void DKInsSyncProfileSegmentItem(UIView *itemView) {
    if (!itemView) return;
    if (!DKInsProfOwningVCForView(itemView)) return;
    if (!gDKInsProfileTabItems) gDKInsProfileTabItems = [NSHashTable weakObjectsHashTable];
    [gDKInsProfileTabItems addObject:itemView];

    BOOL active = DKInstagramProfileUIActive();
    UIImageView *iconOverlay = objc_getAssociatedObject(itemView, &kDKInsProfTabIconKey);
    if (!active) {
        if (iconOverlay) {
            [iconOverlay removeFromSuperview];
            objc_setAssociatedObject(itemView, &kDKInsProfTabIconKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        objc_setAssociatedObject(itemView, &kDKInsProfTabSelectedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        objc_setAssociatedObject(itemView, &kDKInsProfTabRenderSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DKInsRestoreHiddenSegmentItemAnchors(itemView);
        DKInsProfRestoreHiddenSiblings(itemView, nil);
        DKInsProfRestoreBg(itemView);
        return;
    }

    // 采集原标签文字（作品 / 喜欢 / 收藏 / 私密 / 推荐）用于映射对应 Instagram 矢量图标
    NSString *title = @"";
    UILabel *bestLabel = nil;
    for (UIView *sub in itemView.subviews) {
        if (sub == iconOverlay) continue;
        if ([sub isKindOfClass:UILabel.class]) {
            UILabel *l = (UILabel *)sub;
            if (l.text.length > title.length) {
                title = l.text;
                bestLabel = l;
            }
        }
    }
    if (!title.length) return;

    BOOL dark = DKInsPageInterfaceStyle(itemView) == UIUserInterfaceStyleDark;
    BOOL selected = DKInsSegmentItemIsSelected(itemView, bestLabel, dark);
    objc_setAssociatedObject(itemView, &kDKInsProfTabSelectedKey, @(selected), OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    DKInsProfSaveAndSetBg(itemView, UIColor.clearColor);
    DKInsProfHideNativeSiblings(itemView, iconOverlay);
    if (!iconOverlay) {
        iconOverlay = [[UIImageView alloc] initWithFrame:CGRectZero];
        iconOverlay.contentMode = UIViewContentModeCenter;
        iconOverlay.userInteractionEnabled = NO;
        objc_setAssociatedObject(itemView, &kDKInsProfTabIconKey, iconOverlay, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (iconOverlay.superview != itemView) [itemView addSubview:iconOverlay];
    if (!CGRectEqualToRect(iconOverlay.frame, itemView.bounds)) {
        iconOverlay.frame = itemView.bounds;
    }
    DKInsCenterHiddenSegmentItemAnchors(itemView, iconOverlay);
    NSString *sig = [NSString stringWithFormat:@"%@|%d|%d", title, selected ? 1 : 0, dark ? 1 : 0];
    NSString *prevSig = objc_getAssociatedObject(itemView, &kDKInsProfTabRenderSigKey);
    if (![sig isEqualToString:prevSig] || !iconOverlay.image) {
        objc_setAssociatedObject(itemView, &kDKInsProfTabRenderSigKey, sig, OBJC_ASSOCIATION_COPY_NONATOMIC);
        iconOverlay.image = DKInstagramProfileTabIconForTitle(title, selected, dark);
        UIView *seg = DKInsFindAncestorSegmentView(itemView);
        if (seg && !objc_getAssociatedObject(seg, @selector(dk_insLiveUnderlineRect))) {
            DKInsSyncProfileSegmentView(seg);
        }
    }
}

static NSArray<UIView *> *DKInsProfileOrderedItemsInSegment(UIView *segView) {
    if (!segView) return @[];
    id rawItems = DKInsProfSafeVal(segView, @"itemViews");
    if ([rawItems isKindOfClass:NSArray.class] && [(NSArray *)rawItems count] > 0) {
        NSMutableArray<UIView *> *valid = [NSMutableArray arrayWithCapacity:[(NSArray *)rawItems count]];
        for (id obj in (NSArray *)rawItems) {
            if ([obj isKindOfClass:UIView.class] && !((UIView *)obj).hidden) [valid addObject:(UIView *)obj];
        }
        if (valid.count > 0) return valid;
    }
    Class itemCls = NSClassFromString(@"AWERLSegmentItemView");
    NSMutableArray<UIView *> *found = [NSMutableArray array];
    NSMutableArray<UIView *> *q = [NSMutableArray arrayWithArray:segView.subviews];
    while (q.count > 0) {
        UIView *cur = q.firstObject;
        [q removeObjectAtIndex:0];
        if ((itemCls && [cur isKindOfClass:itemCls]) || [NSStringFromClass(cur.class) containsString:@"SegmentItem"]) {
            if (!cur.hidden && CGRectGetWidth(cur.bounds) > 4.0) [found addObject:cur];
            continue;
        }
        if (cur.subviews.count > 0) [q addObjectsFromArray:cur.subviews];
    }
    [found sortUsingComparator:^NSComparisonResult(UIView *a, UIView *b) {
        CGFloat ax = CGRectGetMinX([a convertRect:a.bounds toView:segView]);
        CGFloat bx = CGRectGetMinX([b convertRect:b.bounds toView:segView]);
        return ax < bx ? NSOrderedAscending : (ax > bx ? NSOrderedDescending : NSOrderedSame);
    }];
    return found;
}

static void DKInsApplySegmentItemForcedSelection(UIView *itemView, BOOL selected, BOOL dark) {
    if (!itemView) return;
    NSNumber *curSel = objc_getAssociatedObject(itemView, &kDKInsProfTabSelectedKey);
    UIImageView *iconOverlay = objc_getAssociatedObject(itemView, &kDKInsProfTabIconKey);
    if (!iconOverlay) {
        DKInsSyncProfileSegmentItem(itemView);
        iconOverlay = objc_getAssociatedObject(itemView, &kDKInsProfTabIconKey);
        if (!iconOverlay) return;
    }
    if (curSel && curSel.boolValue == selected && iconOverlay.image) return;
    NSString *title = @"";
    for (UIView *sub in itemView.subviews) {
        if (sub == iconOverlay) continue;
        if ([sub isKindOfClass:UILabel.class]) {
            NSString *t = ((UILabel *)sub).text;
            if (t.length > title.length) title = t;
        }
    }
    if (!title.length) return;
    objc_setAssociatedObject(itemView, &kDKInsProfTabSelectedKey, @(selected), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    NSString *sig = [NSString stringWithFormat:@"%@|%d|%d", title, selected ? 1 : 0, dark ? 1 : 0];
    objc_setAssociatedObject(itemView, &kDKInsProfTabRenderSigKey, sig, OBJC_ASSOCIATION_COPY_NONATOMIC);
    iconOverlay.image = DKInstagramProfileTabIconForTitle(title, selected, dark);
}

static void DKInsUpdateProfileSegmentLiveProgress(UIView *segView, NSInteger leftIdx, NSInteger rightIdx, CGFloat percent, BOOL settled) {
    if (!segView || !DKInstagramProfileUIActive() || !DKInsProfOwningVCForView(segView)) return;
    NSArray<UIView *> *items = DKInsProfileOrderedItemsInSegment(segView);
    NSInteger count = (NSInteger)items.count;
    if (count <= 0) return;
    UIView *underline = objc_getAssociatedObject(segView, &kDKInsProfSegUnderlineKey);
    if (!underline) {
        DKInsSyncProfileSegmentView(segView);
        underline = objc_getAssociatedObject(segView, &kDKInsProfSegUnderlineKey);
        if (!underline) return;
    }
    leftIdx = MAX(0, MIN(count - 1, leftIdx));
    rightIdx = MAX(0, MIN(count - 1, rightIdx));
    CGFloat t = fmax(0.0, fmin(1.0, percent));
    UIView *leftView = items[(NSUInteger)leftIdx];
    UIView *rightView = items[(NSUInteger)rightIdx];
    if (CGRectGetWidth(leftView.bounds) <= 4.0 || CGRectGetWidth(rightView.bounds) <= 4.0) return;

    CGRect lr = [leftView convertRect:leftView.bounds toView:segView];
    CGRect rr = [rightView convertRect:rightView.bounds toView:segView];
    CGFloat lw = DKInsSegmentUnderlineWidthForColumn(CGRectGetWidth(lr));
    CGFloat rw = DKInsSegmentUnderlineWidthForColumn(CGRectGetWidth(rr));
    CGFloat lineW = lw + (rw - lw) * t;
    CGFloat midX = CGRectGetMidX(lr) + (CGRectGetMidX(rr) - CGRectGetMidX(lr)) * t;
    CGFloat h = CGRectGetHeight(segView.bounds);
    CGFloat scale = MAX(1.0, segView.traitCollection.displayScale);
    CGFloat alignedX = round((midX - lineW * 0.5) * scale) / scale;
    CGRect targetRect = CGRectMake(alignedX, MAX(0.0, h - 2.0), lineW, 2.0);

    if (settled || (leftIdx == rightIdx) || t <= 0.001 || t >= 0.999) {
        objc_setAssociatedObject(segView, @selector(dk_insLiveUnderlineRect), nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    } else {
        objc_setAssociatedObject(segView, @selector(dk_insLiveUnderlineRect),
                                 [NSValue valueWithCGRect:targetRect], OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }

    BOOL dark = DKInsPageInterfaceStyle(segView) == UIUserInterfaceStyleDark;
    NSInteger activeIdx = (t >= 0.5) ? rightIdx : leftIdx;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    underline.hidden = NO;
    if (!CGRectEqualToRect(underline.frame, targetRect)) {
        underline.frame = targetRect;
    }
    for (NSInteger i = 0; i < count; i++) {
        DKInsApplySegmentItemForcedSelection(items[(NSUInteger)i], i == activeIdx, dark);
    }
    [CATransaction commit];
}

static void DKInsUpdateProfileSegmentContinuousProgress(UIView *segView, CGFloat continuousProgress, BOOL settled) {
    if (!segView || !isfinite(continuousProgress)) return;
    CGFloat clamped = fmax(0.0, continuousProgress);
    NSInteger leftIdx = (NSInteger)floor(clamped);
    NSInteger rightIdx = (NSInteger)ceil(clamped);
    CGFloat frac = clamped - (CGFloat)leftIdx;
    DKInsUpdateProfileSegmentLiveProgress(segView, leftIdx, rightIdx, frac, settled);
}

void DKInstagramProfileSyncNavigation(UIView *container) {
    if (container && (DKInstagramProfileUIActive() || objc_getAssociatedObject(container, &kDKInsProfNavOverlayKey))) {
        DKInsSyncProfileNavContainer(container);
    }
}

static void DKInsSyncProfileOwnerNavigation(UIViewController *owner) {
    if (!DKInstagramProfileUIActive() || !owner.viewIfLoaded.window) return;
    UIView *root = owner.viewIfLoaded;
    UIView *container = [gDKInsProfileOwnerNavContainers objectForKey:owner];
    if (container && (![container isDescendantOfView:root] || container.window != root.window)) {
        container = nil;
    }
    if (!container) {
        Class dualClass = NSClassFromString(@"AWEProfileNavigationPlatformV2DualContainerView");
        for (UIView *subview in root.subviews) {
            if ([subview isKindOfClass:dualClass]) {
                container = subview;
                break;
            }
        }
    }
    if (!container) {
        id component = DKInsProfSafeVal(owner, @"navigationComponent");
        id legacy = DKInsProfSafeVal(component, @"navigationContainerView");
        container = [legacy isKindOfClass:UIView.class] ? legacy :
            DKInsProfFindSubviewByClassNameMaxDepth(root, @"AWEProfileNavigationContainerView", 2);
    }
    if (!container) return;
    if (!gDKInsProfileOwnerNavContainers) gDKInsProfileOwnerNavContainers = [NSMapTable weakToWeakObjectsMapTable];
    [gDKInsProfileOwnerNavContainers setObject:container forKey:owner];
    if (!gDKInsProfileNavOwners) gDKInsProfileNavOwners = [NSMapTable weakToWeakObjectsMapTable];
    [gDKInsProfileNavOwners setObject:owner forKey:container];
    DKInsSyncProfileNavContainer(container);
}

static void DKInsProfSyncOwnerVC(UIViewController *owner) {
    if (!owner || !owner.isViewLoaded) return;
    if (!gDKInsProfileVCs) gDKInsProfileVCs = [NSHashTable weakObjectsHashTable];
    [gDKInsProfileVCs addObject:owner];
    DKInsProfSyncPageBackground(owner, YES);
    DKInsSyncProfileOwnerNavigation(owner);
    DKInsProfRequestStatusBarUpdate(owner);
    id hdr = DKInsProfSafeVal(owner, @"profileHeaderVC") ?: DKInsProfSafeVal(owner, @"headerViewController");
    if ([hdr isKindOfClass:NSClassFromString(@"AWEProfileHeaderContainerViewController")]) {
        DKInsSyncProfileHeaderVC((AWEProfileHeaderContainerViewController *)hdr);
    }
}

static void DKInsSyncAuthorDetailBottomImmersion(UIViewController *detailVC);

void DKInstagramProfileRefresh(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKInstagramProfileRefresh(); });
        return;
    }
    NSInteger curActive = DKInstagramProfileUIActive() ? 1 : 0;
    if (gDKInsProfLastTabOrderActive != curActive) {
        BOOL shouldRebuildTabs = (gDKInsProfLastTabOrderActive != -1);
        gDKInsProfLastTabOrderActive = curActive;
        if (shouldRebuildTabs) {
            DKProfileCleanTabsRefresh();
        }
    }
    for (UIView *nav in gDKInsProfileNavViews.allObjects) {
        DKInsSyncProfileNavContainer(nav);
    }
    for (AWEProfileNormalBannerView *banner in gDKInsProfileBanners.allObjects) {
        DKInsProfSyncBanner(banner);
    }
    for (UIView *item in gDKInsProfileTabItems.allObjects) {
        DKInsSyncProfileSegmentItem(item);
    }
    for (UIView *seg in gDKInsProfileSegmentViews.allObjects) {
        DKInsSyncProfileSegmentView(seg);
    }
    for (UIView *topView in gDKInsProfileTabTopViews.allObjects) {
        [topView setNeedsLayout];
    }
    for (UIViewController *vc in gDKInsProfileVCs.allObjects) {
        DKInsProfSyncPageBackground(vc, YES);
        DKInsSyncProfileOwnerNavigation(vc);
        DKInsSyncAuthorDetailBottomImmersion(vc);
        DKInsProfRequestStatusBarUpdate(vc);
    }
    for (AWEProfileHeaderContainerViewController *header in gDKInsProfileHeaders.allObjects) {
        objc_setAssociatedObject(header, &kDKInsProfHeaderRenderSigKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DKInsSyncProfileHeaderVC(header);
    }
    for (UIScrollView *scroll in gDKInsProfileScrollViews.allObjects) {
        DKInsProfSyncOwnedScrollView(scroll);
    }
}

static void DKInsScheduleProfileThemeRefresh(void) {
    if (DKInsIsNativeSystemThemeSyncing()) return;
    static BOOL sDKInsProfThemePending = NO;
    if (sDKInsProfThemePending) return;
    sDKInsProfThemePending = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        sDKInsProfThemePending = NO;
        if (!DKProfileSurfaceThemeActive()) return;
        [UIView performWithoutAnimation:^{
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            DKInstagramProfileRefresh();
            if (DKInstagramStyleEnabled()) DKInstagramDockRefresh();
            [CATransaction commit];
        }];
    });
}

#pragma mark - Hooks（严格按 DKInstagramProfileUIActive() 隔离，关闭即时还原）

%hook AWEProfileNavigationContainerView

- (void)layoutSubviews {
    %orig;
    DKInstagramProfileSyncNavigation(self);
}

- (void)didMoveToWindow {
    %orig;
    if (self.window) DKInstagramProfileSyncNavigation(self);
}

%end

%group DKInsProfilePlatformNavigationHooks
%hook AWEProfileNavigationPlatformV2DualContainerView

- (void)layoutSubviews {
    %orig;
    DKInstagramProfileSyncNavigation(self);
}

- (void)didMoveToWindow {
    %orig;
    if (self.window) DKInstagramProfileSyncNavigation(self);
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    DKInstagramProfileNavBarView *overlay = objc_getAssociatedObject(self, &kDKInsProfNavOverlayKey);
    if (DKInstagramProfileUIActive() && overlay.superview == self && self.userInteractionEnabled
        && !self.hidden && self.alpha > 0.01 && CGRectContainsPoint(self.bounds, point)) {
        UIView *hit = [overlay hitTest:[overlay convertPoint:point fromView:self] withEvent:event];
        if (hit) return hit;
    }
    return %orig;
}

%end
%end

static void DKInsProfHandleHeaderUserUpdated(AWEProfileHeaderContainerViewController *headerVC) {
    if (!DKInstagramProfileUIActive()) return;
    // 配置入口可能互相调用。在原生配置完成后统一提交头部更新。
    static char pendingUpdateKey;
    if (objc_getAssociatedObject(headerVC, &pendingUpdateKey)) return;
    objc_setAssociatedObject(headerVC, &pendingUpdateKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak AWEProfileHeaderContainerViewController *weakHeader = headerVC;
    dispatch_async(dispatch_get_main_queue(), ^{
        AWEProfileHeaderContainerViewController *header = weakHeader;
        if (!header) return;
        objc_setAssociatedObject(header, &pendingUpdateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!header.viewIfLoaded.window || !DKInstagramProfileUIActive()) return;
        DKInsSyncProfileHeaderVC(header);
        UIViewController *owner = DKInsProfResolveHeaderOwnerVC(header);
        if (owner) DKInsSyncProfileOwnerNavigation(owner);
    });
}

%group DKInsProfileHeaderHooks
%hook AWEProfileHeaderContainerViewController

- (void)configWithUser:(id)user {
    %orig;
    DKInsProfHandleHeaderUserUpdated(self);
}

- (void)configWithUser:(id)user isLogSent:(BOOL)sent {
    %orig;
    DKInsProfHandleHeaderUserUpdated(self);
}

- (void)configWithUser:(id)user isLogSent:(BOOL)sent useCache:(BOOL)cache {
    %orig;
    DKInsProfHandleHeaderUserUpdated(self);
}

- (void)configWithUser:(id)user useCache:(BOOL)cache {
    %orig;
    DKInsProfHandleHeaderUserUpdated(self);
}

- (void)setUser:(id)user {
    %orig;
    DKInsProfHandleHeaderUserUpdated(self);
}

- (void)viewDidLoad {
    %orig;
    if (!gDKInsProfileHeaders) gDKInsProfileHeaders = [NSHashTable weakObjectsHashTable];
    [gDKInsProfileHeaders addObject:self];
    if (DKProfileSurfaceThemeActive()) {
        DKInsSyncProfileHeaderVC(self);
    }
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    if (!gDKInsProfileHeaders) gDKInsProfileHeaders = [NSHashTable weakObjectsHashTable];
    [gDKInsProfileHeaders addObject:self];
    if (DKProfileSurfaceThemeActive() || objc_getAssociatedObject(self, &kDKInsProfHeaderOverlayKey)) {
        DKInsSyncProfileHeaderVC(self);
    }
}

- (void)viewDidLayoutSubviews {
    %orig;
    // Douyin nests the header inside its works list, below the profile controller.
    if (!gDKInsProfileHeaders) gDKInsProfileHeaders = [NSHashTable weakObjectsHashTable];
    [gDKInsProfileHeaders addObject:self];
    if (DKProfileSurfaceThemeActive() || objc_getAssociatedObject(self, &kDKInsProfHeaderOverlayKey)) {
        DKInsSyncProfileHeaderVC(self);
    }
}

- (double)headerViewHeight {
    double orig = %orig;
    if (!DKInstagramProfileUIActive()) return orig;
    UIViewController *owner = DKInsProfResolveHeaderOwnerVC(self);
    BOOL isSelf = NO;
    id user = nil;
    if (owner) {
        isSelf = DKInsProfVCIsSelf(owner);
        user = DKInsProfUserForVCWithHeader(owner, self);
    } else {
        id ctx = DKInsProfSafeVal(self, @"context") ?: DKInsProfSafeVal(self, @"profileContext");
        if (ctx && [ctx respondsToSelector:@selector(isCurrentUser)]) {
            isSelf = ((BOOL (*)(id, SEL))objc_msgSend)(ctx, @selector(isCurrentUser));
        }
        user = DKInsProfSafeVal(self, @"user")
            ?: DKInsProfSafeVal(self, @"userModel")
            ?: DKInsProfSafeVal(ctx, @"user");
        if (!user && !ctx) return orig;
    }
    DKInstagramProfileHeaderView *insHeader = objc_getAssociatedObject(self, &kDKInsProfHeaderOverlayKey);
    CGFloat w = self.isViewLoaded ? CGRectGetWidth(self.view.bounds) : CGRectGetWidth(UIScreen.mainScreen.bounds);
    if (w < 200.0) w = CGRectGetWidth(UIScreen.mainScreen.bounds);
    CGFloat topSafe = self.isViewLoaded ? self.view.safeAreaInsets.top : 54.0;
    if (topSafe < 20.0 && self.viewIfLoaded.window) topSafe = self.viewIfLoaded.window.safeAreaInsets.top;
    if (topSafe < 20.0) topSafe = 54.0;
    CGFloat h = insHeader ? [insHeader preferredHeightForWidth:w] : DKInsEstimateProfileHeaderHeightForUser(user, isSelf, w);
    return topSafe + 44.0 + h;
}

%end
%end

%group DKInsProfileBannerHooks
%hook AWEProfileNormalBannerView

- (void)willMoveToSuperview:(UIView *)newSuperview {
    if (newSuperview != self.superview) DKInsProfRestoreBanner(self);
    %orig;
}

- (void)didMoveToWindow {
    %orig;
    if (self.window && DKInsProfOwningVCForView(self) != nil) {
        if (!gDKInsProfileBanners) gDKInsProfileBanners = [NSHashTable weakObjectsHashTable];
        [gDKInsProfileBanners addObject:self];
    }
    DKInsProfSyncBanner(self);
}

- (void)layoutSubviews {
    %orig;
    DKInsProfSyncBanner(self);
}

- (BOOL)canBecomeFullScreen {
    if (DKInsProfSuppressBanner(self)) return NO;
    return %orig;
}

- (void)dynamicCoverEnterFullScreenWithEnterMethod:(id)method {
    if (!DKInsProfSuppressBanner(self)) %orig;
}

- (void)scrollViewBeginDraging {
    if (!DKInsProfSuppressBanner(self)) %orig;
}

%end
%end

%group DKInsProfileBannerScrollHooks
%hook AWEProfileNormalBannerView

- (void)scrollViewDidScrollWithOffset:(CGPoint)offset {
    if (!DKInsProfSuppressBanner(self)) %orig;
}

- (void)scrollViewDidEndDragingWithOffset:(CGPoint)offset {
    if (!DKInsProfSuppressBanner(self)) %orig;
}

%end
%end

%group DKInsProfileHomeHooks
%hook AWEUserHomeViewControllerV2

- (void)awe_themeReload {
    %orig;
    if (!DKInsIsNativeSystemThemeSyncing() && self.viewIfLoaded.window && DKProfileSurfaceThemeActive()) {
        DKInsScheduleProfileThemeRefresh();
    }
}

- (void)viewWillAppear:(BOOL)animated {
    %orig;
    if (!gDKInsProfileVCs) gDKInsProfileVCs = [NSHashTable weakObjectsHashTable];
    [gDKInsProfileVCs addObject:self];
    if (DKProfileSurfaceThemeActive()) {
        DKInsProfSyncPageBackground(self, YES);
        DKInsProfRequestStatusBarUpdate(self);
    }
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (DKInstagramProfileUIActive()) {
        DKInsProfSyncOwnerVC(self);
    } else if (DKProfileSurfaceThemeActive()) {
        DKInsProfSyncPageBackground(self, YES);
    }
}

- (void)viewDidLayoutSubviews {
    %orig;
    DKInsProfSyncPageBackground(self, NO);
    DKInsSyncProfileOwnerNavigation(self);
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    if (!DKInstagramProfileUIActive()) {
        if (!DKAppearanceFollowsDouyin() && DKInsPageInterfaceStyle(self.viewIfLoaded) == UIUserInterfaceStyleDark) {
            return UIStatusBarStyleLightContent;
        }
        return %orig;
    }
    BOOL dark = DKInsPageInterfaceStyle(self.viewIfLoaded) == UIUserInterfaceStyleDark;
    return dark ? UIStatusBarStyleLightContent : UIStatusBarStyleDarkContent;
}

- (UIViewController *)childViewControllerForStatusBarStyle {
    if (DKInstagramProfileUIActive()) return nil;
    return %orig;
}

%end
%end

static void DKInsSyncProfileTabListContainers(UIViewController *tabListVC);
static void DKInsSyncAuthorDetailBottomImmersion(UIViewController *detailVC);

static char kDKInsProfSavedBottomConstKey;
static char kDKInsProfAppliedSafeBottomKey;
static char kDKInsProfAddedBottomInsetKey;
static NSHashTable<NSLayoutConstraint *> *gDKInsModifiedBottomConstraints = nil;
static NSHashTable<UIView *> *gDKInsClearedBottomFillerViews = nil;
static BOOL gDKInsImmersionSyncing = NO;

static BOOL DKInsViewHasInteractiveDescendants(UIView *root, int depth) {
    if (!root || depth > 4 || root.isHidden || root.alpha <= 0.02) return NO;
    if ([root isKindOfClass:UIControl.class]) return YES;
    if ([root isKindOfClass:UILabel.class] && [((UILabel *)root).text length] > 0) return YES;
    for (UIView *sub in root.subviews) {
        if (DKInsViewHasInteractiveDescendants(sub, depth + 1)) return YES;
    }
    return NO;
}

static BOOL DKInsDetailHasInteractiveBottomBar(UIViewController *detailVC) {
    UIView *root = detailVC.viewIfLoaded;
    if (!root) return NO;
    CGFloat rootH = CGRectGetHeight(root.bounds);
    CGFloat rootW = CGRectGetWidth(root.bounds);
    if (rootH < 320.0 || rootW < 180.0) return NO;
    id tlObj = DKInsProfSafeVal(detailVC, @"tabListViewController");
    UIView *tlView = [tlObj isKindOfClass:UIViewController.class] ? ((UIViewController *)tlObj).viewIfLoaded : nil;
    for (UIView *sub in root.subviews) {
        if (!sub || sub.isHidden || sub.alpha <= 0.02) continue;
        if (sub == tlView || (tlView && ([sub isDescendantOfView:tlView] || [tlView isDescendantOfView:sub]))) continue;
        if ([sub isKindOfClass:UIScrollView.class]
            || [sub isKindOfClass:DKInstagramProfileNavBarView.class]
            || [NSStringFromClass(sub.class) containsString:@"Navigation"]
            || [NSStringFromClass(sub.class) containsString:@"Banner"]) {
            continue;
        }
        CGRect f = sub.frame;
        if (CGRectGetWidth(f) >= rootW * 0.65
            && CGRectGetHeight(f) >= 36.0 && CGRectGetHeight(f) <= 120.0
            && CGRectGetMinY(f) >= rootH - 130.0
            && sub.userInteractionEnabled
            && DKInsViewHasInteractiveDescendants(sub, 0)) {
            return YES;
        }
    }
    return NO;
}

static BOOL DKInsViewHasVerticalScrollAncestorBeforeRoot(UIView *view, UIView *stopRoot) {
    for (UIView *anc = view.superview; anc && anc != stopRoot; anc = anc.superview) {
        if ([anc isKindOfClass:UIScrollView.class]) {
            UIScrollView *sv = (UIScrollView *)anc;
            if (!sv.isPagingEnabled) return YES;
        }
    }
    return NO;
}

static void DKInsClearEmptyBottomSafeAreaFillers(UIView *host, BOOL active) {
    if (!host) return;
    CGFloat hostW = CGRectGetWidth(host.bounds);
    CGFloat hostH = CGRectGetHeight(host.bounds);
    if (hostW < 180.0 || hostH < 240.0) return;
    for (UIView *sub in host.subviews) {
        if (!sub || [sub isKindOfClass:UIScrollView.class]
            || [sub isKindOfClass:UIControl.class]
            || [sub isKindOfClass:UIImageView.class]
            || [sub isKindOfClass:UILabel.class]
            || sub.subviews.count > 0) {
            continue;
        }
        NSString *cls = NSStringFromClass(sub.class);
        if ([cls containsString:@"Segment"] || [cls containsString:@"Navigation"]) continue;
        CGRect f = sub.frame;
        if (CGRectGetWidth(f) >= hostW * 0.85
            && CGRectGetHeight(f) >= 1.0 && CGRectGetHeight(f) <= 96.0
            && fabs(CGRectGetMaxY(f) - hostH) <= 2.0) {
            if (active) {
                if (!gDKInsClearedBottomFillerViews) gDKInsClearedBottomFillerViews = [NSHashTable weakObjectsHashTable];
                [gDKInsClearedBottomFillerViews addObject:sub];
                DKInsProfSaveAndSetBg(sub, UIColor.clearColor);
            } else {
                DKInsProfRestoreBg(sub);
            }
        }
    }
}

static void DKInsExtendContainerViewToDetailBottom(UIView *view, UIView *detailRoot, CGFloat winSafeBottom, BOOL active) {
    if (!view || !view.superview || !detailRoot || view == detailRoot) return;
    if (DKInsViewHasVerticalScrollAncestorBeforeRoot(view, detailRoot)) return;
    CGFloat detailH = CGRectGetHeight(detailRoot.bounds);
    if (detailH < 320.0) return;

    // 1. 若父视图通过 Auto Layout 底部常量（如 -34 / -49 / -83）内缩该容器，先无损归零常量
    for (NSLayoutConstraint *c in view.superview.constraints) {
        BOOL viewFirst = (c.firstItem == view && (c.secondItem == view.superview || [NSStringFromClass([c.secondItem class]) containsString:@"LayoutGuide"]));
        BOOL superFirst = (c.secondItem == view && (c.firstItem == view.superview || [NSStringFromClass([c.firstItem class]) containsString:@"LayoutGuide"]));
        if (!viewFirst && !superFirst) continue;
        if (c.firstAttribute != NSLayoutAttributeBottom || c.secondAttribute != NSLayoutAttributeBottom) continue;

        NSNumber *saved = objc_getAssociatedObject(c, &kDKInsProfSavedBottomConstKey);
        if (active) {
            BOOL shrinksBottom = (viewFirst && c.constant < -0.5 && c.constant >= -100.0)
                || (superFirst && c.constant > 0.5 && c.constant <= 100.0);
            if (shrinksBottom && !saved) {
                saved = @(c.constant);
                objc_setAssociatedObject(c, &kDKInsProfSavedBottomConstKey, saved, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                if (!gDKInsModifiedBottomConstraints) gDKInsModifiedBottomConstraints = [NSHashTable weakObjectsHashTable];
                [gDKInsModifiedBottomConstraints addObject:c];
            }
            if (saved && fabs(c.constant) > 0.01) {
                c.constant = 0.0;
            }
        } else if (saved) {
            if (fabs(c.constant - saved.doubleValue) > 0.01) {
                c.constant = saved.doubleValue;
            }
            objc_setAssociatedObject(c, &kDKInsProfSavedBottomConstKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }

    // 2. 兼容宿主手写 CGRectMake(..., screenH - safeBottom) 的容器与作品网格 UICollectionView，直通铺满至屏幕底边
    if (active) {
        CGRect inDetail = [view.superview convertRect:view.frame toView:detailRoot];
        CGFloat gap = detailH - CGRectGetMaxY(inDetail);
        if (gap > 0.5 && gap <= 100.0 && CGRectGetHeight(inDetail) > 180.0) {
            CGRect f = view.frame;
            f.size.height += gap;
            view.frame = f;
            if ([view isKindOfClass:UIScrollView.class]) {
                UIScrollView *sv = (UIScrollView *)view;
                if (sv.isPagingEnabled && sv.contentSize.height > 180.0 && sv.contentSize.height < CGRectGetHeight(f) - 0.5) {
                    sv.contentSize = CGSizeMake(sv.contentSize.width, CGRectGetHeight(f));
                }
            }
            if ([view isKindOfClass:UICollectionView.class]) {
                [[(UICollectionView *)view collectionViewLayout] invalidateLayout];
            }
        }
    }

    // 3. 纵向作品列表延伸至屏幕底边后补齐底部滚动留白，确保滑到最底部时末行仍可越过 Home Indicator，同时上方视频无缝铺满底边
    if ([view isKindOfClass:UIScrollView.class] && !((UIScrollView *)view).isPagingEnabled) {
        UIScrollView *sv = (UIScrollView *)view;
        NSNumber *addedNum = objc_getAssociatedObject(sv, &kDKInsProfAddedBottomInsetKey);
        CGFloat prevAdded = addedNum ? addedNum.doubleValue : 0.0;
        if (active && winSafeBottom > 1.0) {
            CGRect inDetailNow = [sv.superview convertRect:sv.frame toView:detailRoot];
            BOOL reachesBottom = (fabs(detailH - CGRectGetMaxY(inDetailNow)) <= 2.0);
            if (reachesBottom) {
                CGFloat baseAdjustedBottom = sv.adjustedContentInset.bottom - prevAdded;
                CGFloat wantAdd = (baseAdjustedBottom < winSafeBottom - 1.0) ? (winSafeBottom - MAX(0.0, baseAdjustedBottom)) : 0.0;
                if (fabs(wantAdd - prevAdded) > 0.5) {
                    UIEdgeInsets ins = sv.contentInset;
                    ins.bottom = MAX(0.0, ins.bottom - prevAdded + wantAdd);
                    sv.contentInset = ins;
                    objc_setAssociatedObject(sv, &kDKInsProfAddedBottomInsetKey,
                                             (wantAdd > 0.1) ? @(wantAdd) : nil,
                                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
                }
            }
        } else if (!active && prevAdded > 0.1) {
            UIEdgeInsets ins = sv.contentInset;
            ins.bottom = MAX(0.0, ins.bottom - prevAdded);
            sv.contentInset = ins;
            objc_setAssociatedObject(sv, &kDKInsProfAddedBottomInsetKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
}

static void DKInsExtendAncestorChainToDetailBottom(UIView *leaf, UIView *detailRoot, CGFloat winSafeBottom, BOOL active) {
    if (!leaf || !detailRoot || leaf == detailRoot || ![leaf isDescendantOfView:detailRoot]) return;
    NSMutableArray<UIView *> *chain = [NSMutableArray array];
    for (UIView *cur = leaf; cur && cur != detailRoot; cur = cur.superview) {
        [chain insertObject:cur atIndex:0];
    }
    for (UIView *node in chain) {
        DKInsClearEmptyBottomSafeAreaFillers(node, active);
        DKInsExtendContainerViewToDetailBottom(node, detailRoot, winSafeBottom, active);
    }
}

static void DKInsExtendScrollSubtreeToDetailBottom(UIView *node,
                                                   UIView *detailRoot,
                                                   CGFloat winSafeBottom,
                                                   BOOL active,
                                                   int depth) {
    if (!node || !detailRoot || depth > 4 || node.isHidden) return;
    if (node != detailRoot) {
        DKInsClearEmptyBottomSafeAreaFillers(node, active);
        DKInsExtendContainerViewToDetailBottom(node, detailRoot, winSafeBottom, active);
    }
    if ([node isKindOfClass:UIScrollView.class] && !((UIScrollView *)node).isPagingEnabled) {
        // 抵达纵向作品网格列表后即止步，不深入 cell 内部视图
        return;
    }
    if (depth == 4) return;
    for (UIView *sub in node.subviews) {
        if (!sub || sub.isHidden || CGRectGetHeight(sub.bounds) <= 180.0) continue;
        DKInsExtendScrollSubtreeToDetailBottom(sub, detailRoot, winSafeBottom, active, depth + 1);
    }
}

static void DKInsSyncVCZeroBottomSafeArea(UIViewController *vc, BOOL active) {
    if (!vc || !vc.isViewLoaded) return;
    BOOL hadApplied = [objc_getAssociatedObject(vc, &kDKInsProfAppliedSafeBottomKey) boolValue];
    if (!active && !hadApplied) return;
    UIEdgeInsets add = vc.additionalSafeAreaInsets;
    CGFloat sysBottom = vc.view.safeAreaInsets.bottom - add.bottom;
    CGFloat targetBottom = active ? (-MAX(0.0, sysBottom)) : 0.0;
    if (fabs(add.bottom - targetBottom) > 0.5) {
        add.bottom = targetBottom;
        vc.additionalSafeAreaInsets = add;
    }
    objc_setAssociatedObject(vc, &kDKInsProfAppliedSafeBottomKey, active ? @YES : nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

/// 消除左滑进出他人主页时底部 34pt/49pt/83pt 安全区或转场底栏让位导致的视频下方白色色块。
static void DKInsSyncAuthorDetailBottomImmersion(UIViewController *detailVC) {
    if (!NSThread.isMainThread || gDKInsImmersionSyncing || !detailVC || !detailVC.isViewLoaded) return;
    if (DKInsProfVCIsSelf(detailVC) || !DKInsProfIsOwnerProfileVC(detailVC)) return;

    BOOL active = DKInstagramProfileUIActive() && !DKInsDetailHasInteractiveBottomBar(detailVC);
    UIView *root = detailVC.view;
    CGFloat winBottom = root.window ? root.window.safeAreaInsets.bottom : 0.0;
    if (winBottom <= 0.0 && CGRectGetHeight(UIScreen.mainScreen.bounds) >= 800.0) winBottom = 34.0;

    gDKInsImmersionSyncing = YES;
    @try {
        // 1. 抑制交互式 push/pop 转场期间宿主解隐 UITabBar 引发的 detailVC safeAreaInsets.bottom 突增（34pt -> 83pt）
        BOOL hadDetailApplied = [objc_getAssociatedObject(detailVC, &kDKInsProfAppliedSafeBottomKey) boolValue];
        if (active || hadDetailApplied) {
            UIEdgeInsets dAdd = detailVC.additionalSafeAreaInsets;
            CGFloat dSysBottom = root.safeAreaInsets.bottom - dAdd.bottom;
            CGFloat wantDetailBottom = (active && dSysBottom > winBottom + 0.5) ? (winBottom - dSysBottom) : 0.0;
            if (fabs(dAdd.bottom - wantDetailBottom) > 0.5) {
                dAdd.bottom = wantDetailBottom;
                detailVC.additionalSafeAreaInsets = dAdd;
            }
            objc_setAssociatedObject(detailVC, &kDKInsProfAppliedSafeBottomKey,
                                     (active && fabs(wantDetailBottom) > 0.1) ? @YES : nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }

        DKInsClearEmptyBottomSafeAreaFillers(root, active);

        id tlObj = DKInsProfSafeVal(detailVC, @"tabListViewController");
        UIViewController *tabListVC = [tlObj isKindOfClass:UIViewController.class] ? (UIViewController *)tlObj : nil;
        if (!tabListVC) {
            for (UIViewController *child in detailVC.childViewControllers) {
                if ([NSStringFromClass(child.class) containsString:@"AWERLTabListViewController"]) {
                    tabListVC = child;
                    break;
                }
            }
        }
        if (tabListVC && tabListVC.isViewLoaded) {
            // 2. 归零分页容器与子作品页的底部安全区内缩，并贯通中间包装容器至屏幕最底边
            DKInsSyncVCZeroBottomSafeArea(tabListVC, active);
            DKInsExtendAncestorChainToDetailBottom(tabListVC.view, root, winBottom, active);

            NSMutableArray<UIViewController *> *pageCandidates = [NSMutableArray arrayWithArray:tabListVC.childViewControllers];
            id explicitPageVC = DKInsProfSafeVal(tabListVC, @"pageViewController");
            if ([explicitPageVC isKindOfClass:UIViewController.class] && ![pageCandidates containsObject:explicitPageVC]) {
                [pageCandidates addObject:(UIViewController *)explicitPageVC];
            }

            for (UIViewController *pvc in pageCandidates) {
                if (!pvc.isViewLoaded) continue;
                DKInsSyncVCZeroBottomSafeArea(pvc, active);
                DKInsExtendAncestorChainToDetailBottom(pvc.view, root, winBottom, active);
                DKInsExtendScrollSubtreeToDetailBottom(pvc.view, root, winBottom, active, 0);

                NSMutableArray<UIViewController *> *tabChildren = [NSMutableArray arrayWithArray:pvc.childViewControllers];
                id selChild = DKInsProfSafeVal(pvc, @"selectedItemViewController");
                if ([selChild isKindOfClass:UIViewController.class] && ![tabChildren containsObject:selChild]) {
                    [tabChildren addObject:(UIViewController *)selChild];
                }
                id added = DKInsProfSafeVal(pvc, @"addedViewControllers");
                if ([added isKindOfClass:NSArray.class]) {
                    for (id item in (NSArray *)added) {
                        if ([item isKindOfClass:UIViewController.class] && ![tabChildren containsObject:item]) {
                            [tabChildren addObject:(UIViewController *)item];
                        }
                    }
                } else if ([added isKindOfClass:NSDictionary.class]) {
                    for (id item in [(NSDictionary *)added allValues]) {
                        if ([item isKindOfClass:UIViewController.class] && ![tabChildren containsObject:item]) {
                            [tabChildren addObject:(UIViewController *)item];
                        }
                    }
                }

                for (UIViewController *workVC in tabChildren) {
                    if (!workVC.isViewLoaded) continue;
                    DKInsSyncVCZeroBottomSafeArea(workVC, active);
                    DKInsExtendAncestorChainToDetailBottom(workVC.view, root, winBottom, active);
                    DKInsExtendScrollSubtreeToDetailBottom(workVC.view, root, winBottom, active, 0);
                }
            }
        }
    } @finally {
        gDKInsImmersionSyncing = NO;
    }
}

static void DKInsProfSyncFirstEntry(UIViewController *detailVC) {
    if (!detailVC.viewIfLoaded.window || !DKInstagramProfileUIActive()) return;
    id header = DKInsProfSafeVal(detailVC, @"profileHeaderVC") ?: DKInsProfSafeVal(detailVC, @"headerViewController");
    if ([header isKindOfClass:NSClassFromString(@"AWEProfileHeaderContainerViewController")]) {
        DKInsSyncProfileHeaderVC(header);
    }
    for (AWEProfileHeaderContainerViewController *candidate in gDKInsProfileHeaders.allObjects) {
        if (candidate != header && DKInsProfResolveHeaderOwnerVC(candidate) == detailVC) {
            DKInsSyncProfileHeaderVC(candidate);
        }
    }
    DKInsSyncProfileOwnerNavigation(detailVC);
    id tabs = DKInsProfSafeVal(detailVC, @"tabListViewController");
    if ([tabs isKindOfClass:UIViewController.class]) DKInsSyncProfileTabListContainers(tabs);
    DKInsSyncAuthorDetailBottomImmersion(detailVC);
    DKProfileEnsureVisibleWorkCoversInView(detailVC.viewIfLoaded);
}

%group DKInsProfileDetailHooks
%hook AWEUserDetailViewControllerV2

%new
- (void)dk_endSearchProfileEntry:(UIPanGestureRecognizer *)pan {
    if (pan.state != UIGestureRecognizerStateBegan) return;
    objc_setAssociatedObject(self, &kDKSearchProfileEntryKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [pan removeTarget:self action:@selector(dk_endSearchProfileEntry:)];
    objc_setAssociatedObject(pan, &kDKSearchProfilePanKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void)awe_themeReload {
    %orig;
    if (!DKInsIsNativeSystemThemeSyncing() && self.viewIfLoaded.window && DKProfileSurfaceThemeActive()) {
        DKInsScheduleProfileThemeRefresh();
    }
}

- (void)viewSafeAreaInsetsDidChange {
    %orig;
    if (DKInstagramProfileUIActive() || objc_getAssociatedObject(self, &kDKInsProfAppliedSafeBottomKey)) {
        DKInsSyncAuthorDetailBottomImmersion(self);
    }
}

- (void)viewWillAppear:(BOOL)animated {
    if (!objc_getAssociatedObject(self, &kDKSearchProfileEntryKey)) {
        NSArray *stack = self.navigationController.viewControllers;
        NSUInteger index = [stack indexOfObjectIdenticalTo:self];
        BOOL fromSearch = stack && index != NSNotFound && index > 0
            && [stack[index - 1] isKindOfClass:NSClassFromString(@"AWESearchViewController")];
        objc_setAssociatedObject(self, &kDKSearchProfileEntryKey, @(fromSearch), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    %orig;
    if (!gDKInsProfileVCs) gDKInsProfileVCs = [NSHashTable weakObjectsHashTable];
    [gDKInsProfileVCs addObject:self];
    if (DKInstagramProfileUIActive()) {
        DKInsProfSyncPageBackground(self, YES);
        DKInsSyncAuthorDetailBottomImmersion(self);
        DKProfileEnsureVisibleWorkCoversInView(self.viewIfLoaded);
        DKInsProfRequestStatusBarUpdate(self);
    } else if (DKProfileSurfaceThemeActive()) {
        DKInsProfSyncPageBackground(self, YES);
        DKInsProfRequestStatusBarUpdate(self);
    }
}

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (DKInstagramProfileUIActive()) {
        DKInsProfSyncOwnerVC(self);
        DKInsSyncAuthorDetailBottomImmersion(self);
        DKProfileEnsureVisibleWorkCoversInView(self.viewIfLoaded);
        if ([objc_getAssociatedObject(self, &kDKSearchProfileEntryKey) boolValue]) {
            DKInsProfSyncFirstEntry(self);
            // The user data and its final header height can arrive after appearance.
        }
    } else if (DKProfileSurfaceThemeActive()) {
        DKInsProfSyncPageBackground(self, YES);
    }
}

- (void)viewWillDisappear:(BOOL)animated {
    objc_setAssociatedObject(self, &kDKSearchProfileEntryKey, @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    %orig;
    if (DKInstagramProfileUIActive()) {
        DKInsSyncAuthorDetailBottomImmersion(self);
    }
}

- (void)viewDidLayoutSubviews {
    %orig;
    DKInsProfSyncPageBackground(self, NO);
    DKInsSyncProfileOwnerNavigation(self);
    if (DKInstagramProfileUIActive() || objc_getAssociatedObject(self, &kDKInsProfAppliedSafeBottomKey)) {
        DKInsSyncAuthorDetailBottomImmersion(self);
    }
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    if (!DKInstagramProfileUIActive()) {
        if (!DKAppearanceFollowsDouyin() && DKInsPageInterfaceStyle(self.viewIfLoaded) == UIUserInterfaceStyleDark) {
            return UIStatusBarStyleLightContent;
        }
        return %orig;
    }
    BOOL dark = DKInsPageInterfaceStyle(self.viewIfLoaded) == UIUserInterfaceStyleDark;
    return dark ? UIStatusBarStyleLightContent : UIStatusBarStyleDarkContent;
}

- (UIViewController *)childViewControllerForStatusBarStyle {
    if (DKInstagramProfileUIActive()) return nil;
    return %orig;
}

%end
%end

%group DKInsProfileSegmentViewHooks
%hook AWERLSegmentView

- (void)layoutSubviews {
    %orig;
    if (DKProfileSurfaceThemeActive() || objc_getAssociatedObject(self, &kDKInsProfSegHairlineKey)) {
        DKInsSyncProfileSegmentView(self);
    }
}

- (void)didMoveToWindow {
    %orig;
    if (self.window && (DKProfileSurfaceThemeActive() || objc_getAssociatedObject(self, &kDKInsProfSegHairlineKey))) {
        DKInsSyncProfileSegmentView(self);
    }
}

%end
%end

%group DKInsProfileSegmentRealtimeHooks
%hook AWERLSegmentView

- (void)__updateIndicator:(long long)left right:(long long)right percent:(double)percent {
    %orig;
    if (DKInstagramProfileUIActive()) {
        DKInsUpdateProfileSegmentLiveProgress(self, (NSInteger)left, (NSInteger)right, (CGFloat)percent, NO);
    }
}

- (void)__updateIndicatorToIndex:(long long)index animated:(BOOL)animated {
    %orig;
    if (DKInstagramProfileUIActive()) {
        DKInsUpdateProfileSegmentLiveProgress(self, (NSInteger)index, (NSInteger)index, 0.0, YES);
    }
}

- (void)updateScrollProgress:(double)progress {
    %orig;
    if (DKInstagramProfileUIActive()) {
        DKInsUpdateProfileSegmentContinuousProgress(self, (CGFloat)progress, NO);
    }
}

- (void)setSelectedIndex:(long long)selectedIndex {
    %orig;
    if (DKInstagramProfileUIActive()) {
        DKInsUpdateProfileSegmentLiveProgress(self, (NSInteger)selectedIndex, (NSInteger)selectedIndex, 0.0, YES);
    }
}

- (void)setSelectedIndex:(long long)selectedIndex animated:(BOOL)animated {
    %orig;
    if (DKInstagramProfileUIActive()) {
        DKInsUpdateProfileSegmentLiveProgress(self, (NSInteger)selectedIndex, (NSInteger)selectedIndex, 0.0, YES);
    }
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    %orig;
    if (!DKInstagramProfileUIActive() || !scrollView || scrollView == DKInsProfSafeVal(self, @"scrollView")) return;
    CGFloat pageW = CGRectGetWidth(scrollView.bounds);
    if (pageW > 40.0) {
        DKInsUpdateProfileSegmentContinuousProgress(self, scrollView.contentOffset.x / pageW, NO);
    }
}

%end
%end

static UIView *DKInsResolveSegmentViewForPageVC(UIViewController *pageVC) {
    if (!pageVC || !pageVC.isViewLoaded) return nil;
    NSHashTable<UIView *> *cache = objc_getAssociatedObject(pageVC, @selector(dk_insCachedSegmentView));
    UIView *cached = cache.anyObject;
    if (cached.window && cached.window == pageVC.view.window) return cached;
    for (UIViewController *p = pageVC.parentViewController; p; p = p.parentViewController) {
        if (!p.isViewLoaded) continue;
        UIView *found = DKInsProfFindSubviewByClassNameMaxDepth(p.view, @"AWERLSegmentView", 6);
        if (found) {
            cache = [NSHashTable weakObjectsHashTable];
            [cache addObject:found];
            objc_setAssociatedObject(pageVC, @selector(dk_insCachedSegmentView), cache, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            return found;
        }
    }
    return nil;
}

%group DKInsProfilePageScrollHooks
%hook AWERLPageViewController

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
    %orig;
    if (!DKInstagramProfileUIActive() || !scrollView) return;
    CGFloat pageW = CGRectGetWidth(scrollView.bounds);
    if (pageW <= 40.0) return;
    UIView *seg = DKInsResolveSegmentViewForPageVC(self);
    if (seg) {
        BOOL settled = !scrollView.dragging && !scrollView.decelerating;
        DKInsUpdateProfileSegmentContinuousProgress(seg, scrollView.contentOffset.x / pageW, settled);
    }
}

- (void)scrollViewDidEndDecelerating:(UIScrollView *)scrollView {
    %orig;
    if (!DKInstagramProfileUIActive() || !scrollView) return;
    CGFloat pageW = CGRectGetWidth(scrollView.bounds);
    UIView *seg = (pageW > 40.0) ? DKInsResolveSegmentViewForPageVC(self) : nil;
    if (seg) DKInsUpdateProfileSegmentContinuousProgress(seg, round(scrollView.contentOffset.x / pageW), YES);
}

- (void)scrollViewDidEndScrollingAnimation:(UIScrollView *)scrollView {
    %orig;
    if (!DKInstagramProfileUIActive() || !scrollView) return;
    CGFloat pageW = CGRectGetWidth(scrollView.bounds);
    UIView *seg = (pageW > 40.0) ? DKInsResolveSegmentViewForPageVC(self) : nil;
    if (seg) DKInsUpdateProfileSegmentContinuousProgress(seg, round(scrollView.contentOffset.x / pageW), YES);
}

%end
%end

static void DKInsSyncProfileTabListTopView(UIView *topView) {
    if (!topView) return;
    UIViewController *owner = DKInsProfOwningVCForView(topView);
    if (!owner && !objc_getAssociatedObject(topView, &kDKInsProfSavedBgKey)) return;
    if (!gDKInsProfileTabTopViews) gDKInsProfileTabTopViews = [NSHashTable weakObjectsHashTable];
    [gDKInsProfileTabTopViews addObject:topView];

    BOOL active = DKInstagramProfileUIActive() && (owner != nil);
    if (active) DKInsAlignSearchProfileEntry(owner, topView);
    BOOL dark = DKInsPageInterfaceStyle(topView) == UIUserInterfaceStyleDark;
    UIColor *bg = DKInsPageBackground(dark);
    UIView *contentView = [DKInsProfSafeVal(topView, @"contentView") isKindOfClass:UIView.class]
        ? (UIView *)DKInsProfSafeVal(topView, @"contentView") : nil;
    UIView *bannerContainer = [DKInsProfSafeVal(topView, @"bannerContainerView") isKindOfClass:UIView.class]
        ? (UIView *)DKInsProfSafeVal(topView, @"bannerContainerView") : nil;

    if (!active) {
        if (bannerContainer) {
            NSNumber *savedAlpha = objc_getAssociatedObject(bannerContainer, &kDKInsProfSavedAlphaKey);
            if (savedAlpha) {
                bannerContainer.alpha = savedAlpha.doubleValue > 0.001 ? savedAlpha.doubleValue : 1.0;
                objc_setAssociatedObject(bannerContainer, &kDKInsProfSavedAlphaKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            } else if (!bannerContainer.hidden && bannerContainer.alpha <= 0.001) {
                bannerContainer.alpha = 1.0;
            }
            DKInsProfRestoreHiddenSiblings(bannerContainer, nil);
            for (UIView *sub in bannerContainer.subviews) {
                if ([NSStringFromClass(sub.class) containsString:@"AWEProfileNormalBannerView"]) {
                    DKInsProfRestoreBanner((AWEProfileNormalBannerView *)sub);
                }
            }
            DKInsProfRestoreBg(bannerContainer);
        }
        // 原生模式下 topView 与 contentView（y=0..541）必须恢复透明，避免遮挡 bannerContainer 内的顶部封面图/视频或露灰底
        if (contentView) DKInsProfRestoreBg(contentView);
        for (UIView *sub in topView.subviews) {
            if ([NSStringFromClass(sub.class) containsString:@"AWERLSegmentView"]) continue;
            DKInsProfRestoreBg(sub);
        }
        DKInsProfRestoreBg(topView);
        return;
    }

    // 根除从评论区首次进入他人主页时关注按钮下方出现的 40pt #E2E2E2 浅灰横条（AWERLTabListTopView.bannerContainerView 占位底色）。
    DKInsProfSaveAndSetBg(topView, bg);
    if (contentView) DKInsProfSaveAndSetBg(contentView, bg);
    if (bannerContainer) {
        DKInsProfSaveAndSetBg(bannerContainer, bg);
        if (bannerContainer.alpha > 0.001 || !objc_getAssociatedObject(bannerContainer, &kDKInsProfSavedAlphaKey)) {
            double origContainerAlpha = bannerContainer.alpha > 0.001 ? bannerContainer.alpha : 1.0;
            objc_setAssociatedObject(bannerContainer, &kDKInsProfSavedAlphaKey, @(origContainerAlpha), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (bannerContainer.alpha > 0.001) bannerContainer.alpha = 0.0;
    }
    for (UIView *sub in topView.subviews) {
        if (sub == bannerContainer || sub == contentView) continue;
        if ([NSStringFromClass(sub.class) containsString:@"AWERLSegmentView"]) continue;
        DKInsProfSaveAndSetBg(sub, bg);
    }
}

static void DKInsSyncProfileTabListContainers(UIViewController *tabListVC) {
    if (!tabListVC || !tabListVC.isViewLoaded) return;
    UIViewController *owner = DKInsProfOwningVCForView(tabListVC.view);
    if (!owner) return;
    BOOL insActive = DKInstagramProfileUIActive();
    BOOL themeActive = DKProfileSurfaceThemeActive();
    BOOL dark = DKInsPageInterfaceStyle(tabListVC.view) == UIUserInterfaceStyleDark;
    UIColor *bg = DKProfileEffectivePageBackground(dark);
    for (NSString *key in @[ @"topView", @"tabListTopView", @"topContainerView", @"topBackgroundView", @"segmentPlaceholderView" ]) {
        UIView *v = DKInsProfSafeVal(tabListVC, key);
        if (![v isKindOfClass:UIView.class]) continue;
        if ([NSStringFromClass(v.class) containsString:@"AWERLTabListTopView"]) {
            DKInsSyncProfileTabListTopView(v);
            continue;
        }
        BOOL isSegPlaceholder = [key isEqualToString:@"segmentPlaceholderView"];
        if (insActive || (themeActive && isSegPlaceholder)) {
            DKInsProfSaveAndSetBg(v, bg);
            if (insActive && isSegPlaceholder) {
                DKInsProfHideNativeSiblings(v, nil);
            } else if (isSegPlaceholder) {
                DKInsProfRestoreHiddenSiblings(v, nil);
            }
        } else {
            if (isSegPlaceholder) {
                DKInsProfRestoreHiddenSiblings(v, nil);
            }
            DKInsProfRestoreBg(v);
        }
    }
    UIView *foundTop = DKInsProfFindSubviewByClassNameMaxDepth(tabListVC.view, @"AWERLTabListTopView", 4);
    if (foundTop) DKInsSyncProfileTabListTopView(foundTop);
    DKInsProfSyncChildVCSubtree(tabListVC, themeActive, dark, 1);
    DKInsSyncAuthorDetailBottomImmersion(owner);
    if (insActive) DKProfileEnsureVisibleWorkCoversInView(tabListVC.view);
}

%group DKInsProfileTabListHooks
%hook AWERLTabListViewController

- (void)viewDidLayoutSubviews {
    %orig;
    DKInsSyncProfileTabListContainers(self);
}

- (void)reloadData {
    %orig;
    DKInsSyncProfileTabListContainers(self);
}

- (void)reloadDataWithDefaultIndex:(long long)idx segmentHidden:(BOOL)hidden {
    %orig;
    DKInsSyncProfileTabListContainers(self);
}

%end
%end

%group DKInsProfileTabListChildPageHooks
%hook AWERLTabListViewController

- (void)pageViewController:(id)pageVC didAddViewController:(UIViewController *)childVC atIndex:(long long)idx {
    %orig;
    if (!DKProfileSurfaceThemeActive() || !self.isViewLoaded) return;
    UIViewController *owner = DKInsProfOwningVCForView(self.view);
    if (!owner) return;
    BOOL dark = DKInsPageInterfaceStyle(self.view) == UIUserInterfaceStyleDark;
    DKInsProfSyncChildVCSubtree(childVC, YES, dark, 1);
    DKInsSyncAuthorDetailBottomImmersion(owner);
    if (DKInstagramProfileUIActive() && childVC.isViewLoaded) DKProfileEnsureVisibleWorkCoversInView(childVC.view);
}

- (void)pageViewController:(id)pageVC didSelectIndex:(long long)idx hasRedDotWhenSwitched:(BOOL)redDot actionType:(unsigned long long)actionType {
    %orig;
    if (!DKProfileSurfaceThemeActive() || !self.isViewLoaded || !DKInsProfOwningVCForView(self.view)) return;
    DKInsSyncProfileTabListContainers(self);
}

- (void)replaceViewController:(UIViewController *)childVC atIndex:(long long)idx {
    %orig;
    if (!DKProfileSurfaceThemeActive() || !self.isViewLoaded) return;
    UIViewController *owner = DKInsProfOwningVCForView(self.view);
    if (!owner) return;
    BOOL dark = DKInsPageInterfaceStyle(self.view) == UIUserInterfaceStyleDark;
    DKInsProfSyncChildVCSubtree(childVC, YES, dark, 1);
    DKInsSyncAuthorDetailBottomImmersion(owner);
    if (DKInstagramProfileUIActive() && childVC.isViewLoaded) DKProfileEnsureVisibleWorkCoversInView(childVC.view);
}

%end
%end

@interface DKProfDCFeedHookTarget : UIViewController
@property (nonatomic, readonly) UICollectionView *collectionView;
@property (nonatomic, strong) UIView *topGradientView;
- (id)collectionViewBackgroundColor;
- (id)currentTopGradientViewColor;
- (id)currentContainerViewBackgroundColor;
@end

%group DKInsProfileDCFeedColorHooks
%hook DKProfDCFeedHookTarget
- (id)collectionViewBackgroundColor {
    UIViewController *vc = (UIViewController *)self;
    if (DKProfileSurfaceThemeActive() && DKInsProfOwningVCForView(vc.viewIfLoaded)) {
        return DKProfileEffectivePageBackground(DKInsPageInterfaceStyle(vc.viewIfLoaded) == UIUserInterfaceStyleDark);
    }
    return %orig;
}
- (id)currentTopGradientViewColor {
    UIViewController *vc = (UIViewController *)self;
    if (DKProfileSurfaceThemeActive() && DKInsProfOwningVCForView(vc.viewIfLoaded)) {
        if (DKInstagramProfileUIActive()) return UIColor.clearColor;
        return DKProfileEffectivePageBackground(DKInsPageInterfaceStyle(vc.viewIfLoaded) == UIUserInterfaceStyleDark);
    }
    return %orig;
}
- (id)currentContainerViewBackgroundColor {
    UIViewController *vc = (UIViewController *)self;
    if (DKProfileSurfaceThemeActive() && DKInsProfOwningVCForView(vc.viewIfLoaded)) {
        return DKProfileEffectivePageBackground(DKInsPageInterfaceStyle(vc.viewIfLoaded) == UIUserInterfaceStyleDark);
    }
    return %orig;
}
- (void)viewDidLayoutSubviews {
    %orig;
    UIViewController *vc = (UIViewController *)self;
    if (!vc.isViewLoaded || !DKInsProfOwningVCForView(vc.view)) return;
    BOOL active = DKProfileSurfaceThemeActive();
    BOOL dark = active && (DKInsPageInterfaceStyle(vc.view) == UIUserInterfaceStyleDark);
    UIView *grad = [DKInsProfSafeVal(vc, @"topGradientView") isKindOfClass:UIView.class]
        ? (UIView *)DKInsProfSafeVal(vc, @"topGradientView") : nil;
    if (grad) DKInsProfSyncGradientView(grad, active, dark, YES);
}
%end
%end

@interface DKProfPostWorkHookTarget : UIViewController
@property (nonatomic, strong) UIView *waterFallGradientView;
- (void)updateBackgroundColor;
@end

%group DKInsProfilePostWorkBgHooks
%hook DKProfPostWorkHookTarget
- (void)updateBackgroundColor {
    %orig;
    UIViewController *vc = (UIViewController *)self;
    if (!vc.isViewLoaded || !DKInsProfOwningVCForView(vc.view)) return;
    BOOL active = DKProfileSurfaceThemeActive();
    BOOL dark = active && (DKInsPageInterfaceStyle(vc.view) == UIUserInterfaceStyleDark);
    DKInsProfSyncRowSurfaceView(vc.view, active, dark, NO);
    UIView *wfGrad = [DKInsProfSafeVal(vc, @"waterFallGradientView") isKindOfClass:UIView.class]
        ? (UIView *)DKInsProfSafeVal(vc, @"waterFallGradientView") : nil;
    if (wfGrad) DKInsProfSyncGradientView(wfGrad, active, dark, YES);
}
- (void)viewDidLayoutSubviews {
    %orig;
    UIViewController *vc = (UIViewController *)self;
    if (!vc.isViewLoaded || !DKInsProfOwningVCForView(vc.view)) return;
    BOOL active = DKProfileSurfaceThemeActive();
    BOOL dark = active && (DKInsPageInterfaceStyle(vc.view) == UIUserInterfaceStyleDark);
    UIView *wfGrad = [DKInsProfSafeVal(vc, @"waterFallGradientView") isKindOfClass:UIView.class]
        ? (UIView *)DKInsProfSafeVal(vc, @"waterFallGradientView") : nil;
    if (wfGrad) DKInsProfSyncGradientView(wfGrad, active, dark, YES);
}
%end
%end

%group DKInsProfileListDarkSurfaceHooks

%hook UITableView
- (void)didMoveToWindow {
    %orig;
    if (!DKInstagramProfileUIActive()) return;
    objc_setAssociatedObject(self, &kDKInsProfScrollOwnedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (self.window && DKInsProfScrollIsOwned(self)) {
        DKInsProfSyncOwnedScrollView(self);
    }
}
- (void)layoutSubviews {
    %orig;
    if (!DKInstagramProfileUIActive()) return;
    NSNumber *owned = objc_getAssociatedObject(self, &kDKInsProfScrollOwnedKey);
    if (!owned && self.window && DKProfileSurfaceThemeActive() && DKInsProfScrollIsOwned(self)) {
        DKInsProfSyncOwnedScrollView(self);
    }
}
%end

%hook UICollectionView
- (void)didMoveToWindow {
    %orig;
    if (!DKInstagramProfileUIActive()) return;
    objc_setAssociatedObject(self, &kDKInsProfScrollOwnedKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (self.window && DKInsProfScrollIsOwned(self)) {
        DKInsProfSyncOwnedScrollView(self);
        UIViewController *owner = DKInsProfOwningVCForView(self);
        if (owner && !DKInsProfVCIsSelf(owner)) {
            DKInsSyncAuthorDetailBottomImmersion(owner);
        }
    }
}
- (void)layoutSubviews {
    %orig;
    if (!DKInstagramProfileUIActive()) return;
    NSNumber *owned = objc_getAssociatedObject(self, &kDKInsProfScrollOwnedKey);
    BOOL isOwned = owned ? owned.boolValue : (self.window && DKProfileSurfaceThemeActive() && DKInsProfScrollIsOwned(self));
    if (isOwned && DKProfileSurfaceThemeActive()) {
        DKInsProfSyncOwnedScrollView(self);
    }
    if (isOwned && !gDKInsImmersionSyncing && !self.isPagingEnabled && self.window
        && DKInstagramProfileUIActive() && CGRectGetHeight(self.bounds) > 180.0 && self.superview) {
        UIViewController *owner = DKInsProfOwningVCForView(self);
        if (owner && !DKInsProfVCIsSelf(owner) && owner.isViewLoaded) {
            UIView *detailRoot = owner.view;
            if (!DKInsViewHasVerticalScrollAncestorBeforeRoot(self, detailRoot)) {
                CGRect inDetail = [self.superview convertRect:self.frame toView:detailRoot];
                CGFloat gap = CGRectGetHeight(detailRoot.bounds) - CGRectGetMaxY(inDetail);
                if (gap > 0.5 && gap <= 100.0) {
                    DKInsSyncAuthorDetailBottomImmersion(owner);
                }
            }
        }
    }
}
%end

%hook UITableViewCell
- (void)prepareForReuse {
    if (objc_getAssociatedObject(self, &kDKInsProfCellRowStyledKey)) {
        DKInsProfSyncListCellSurface(self, self.contentView, self.backgroundView, self.selectedBackgroundView, NO, NO);
    }
    %orig;
}
- (void)layoutSubviews {
    %orig;
    UIView *parent = self.superview;
    while (parent && ![parent isKindOfClass:UITableView.class]) parent = parent.superview;
    if (!parent) return;
    NSNumber *owned = objc_getAssociatedObject(parent, &kDKInsProfScrollOwnedKey);
    BOOL isOwned = owned ? owned.boolValue : (parent.window && DKInstagramProfileUIActive() && DKInsProfScrollIsOwned((UIScrollView *)parent));
    if (isOwned || objc_getAssociatedObject(self, &kDKInsProfCellRowStyledKey)) {
        BOOL active = isOwned && DKInstagramProfileUIActive();
        BOOL dark = active && (DKInsPageInterfaceStyle(self) == UIUserInterfaceStyleDark);
        DKInsProfSyncListCellSurface(self, self.contentView, self.backgroundView, self.selectedBackgroundView, active, dark);
    }
}
%end

%hook UICollectionViewCell
- (void)prepareForReuse {
    if (objc_getAssociatedObject(self, &kDKInsProfCellRowStyledKey)) {
        DKInsProfSyncListCellSurface(self, self.contentView, self.backgroundView, self.selectedBackgroundView, NO, NO);
    }
    %orig;
}
- (void)layoutSubviews {
    %orig;
    UIView *parent = self.superview;
    if (![parent isKindOfClass:UICollectionView.class]) return;
    NSNumber *owned = objc_getAssociatedObject(parent, &kDKInsProfScrollOwnedKey);
    BOOL isOwned = owned ? owned.boolValue : (parent.window && DKInstagramProfileUIActive() && DKInsProfScrollIsOwned((UIScrollView *)parent));
    if (!isOwned && !objc_getAssociatedObject(self, &kDKInsProfCellRowStyledKey)) return;
    CGFloat cvW = CGRectGetWidth(parent.bounds);
    BOOL isFullRowListCell = (cvW > 80.0
        && CGRectGetWidth(self.bounds) >= cvW * 0.75
        && CGRectGetHeight(self.bounds) >= 44.0);
    if (isFullRowListCell || objc_getAssociatedObject(self, &kDKInsProfCellRowStyledKey)) {
        BOOL active = isOwned && isFullRowListCell && DKInstagramProfileUIActive();
        BOOL dark = active && (DKInsPageInterfaceStyle(self) == UIUserInterfaceStyleDark);
        DKInsProfSyncListCellSurface(self, self.contentView, self.backgroundView, self.selectedBackgroundView, active, dark);
    }
}
%end

%end

%group DKInsProfileTabTopViewHooks
%hook AWERLTabListTopView

- (void)layoutSubviews {
    %orig;
    if (DKInstagramProfileUIActive() || objc_getAssociatedObject(self, &kDKInsProfSavedBgKey)) {
        DKInsSyncProfileTabListTopView(self);
    }
}

- (void)didMoveToWindow {
    %orig;
    if (self.window && (DKInstagramProfileUIActive() || objc_getAssociatedObject(self, &kDKInsProfSavedBgKey))) {
        DKInsSyncProfileTabListTopView(self);
    }
}

- (void)didAddSubview:(UIView *)subview {
    %orig;
    if (DKInstagramProfileUIActive()) {
        DKInsSyncProfileTabListTopView(self);
    }
}

%end
%end

static AWEProfileHeaderContainerViewController *DKInsProfEnclosingHeaderContainerVC(UIResponder *start) {
    Class hdrCls = NSClassFromString(@"AWEProfileHeaderContainerViewController");
    if (!hdrCls) return nil;
    for (UIResponder *r = start; r; r = r.nextResponder) {
        if ([r isKindOfClass:hdrCls]) return (AWEProfileHeaderContainerViewController *)r;
        if ([r isKindOfClass:UIViewController.class]) {
            for (UIViewController *p = ((UIViewController *)r).parentViewController; p; p = p.parentViewController) {
                if ([p isKindOfClass:hdrCls]) return (AWEProfileHeaderContainerViewController *)p;
            }
        }
    }
    return nil;
}

%group DKInsProfileInnerHeaderChildHooks
%hook AWEProfileHeaderMyProfileViewController

- (void)configWithContext:(id)ctx user:(id)user useCache:(BOOL)cache {
    %orig;
    AWEProfileHeaderContainerViewController *hdr = DKInsProfEnclosingHeaderContainerVC(self);
    if (hdr) DKInsProfHandleHeaderUserUpdated(hdr);
}

%end
%end

%group DKInsProfileSocialStatHooks
%hook AWEProfileSocialStatisticViewV2

- (void)applyCountTexts:(id)texts {
    %orig;
    if (!DKInstagramProfileUIActive()) return;
    AWEProfileHeaderContainerViewController *hdr = DKInsProfEnclosingHeaderContainerVC(self);
    if (hdr) DKInsProfHandleHeaderUserUpdated(hdr);
}

- (void)setupWithItems:(id)items style:(long long)style initialCountTexts:(id)texts skipCountTextRefreshOnReuse:(BOOL)skip {
    %orig;
    if (!DKInstagramProfileUIActive()) return;
    AWEProfileHeaderContainerViewController *hdr = DKInsProfEnclosingHeaderContainerVC(self);
    if (hdr) DKInsProfHandleHeaderUserUpdated(hdr);
}

%end
%end

%group DKInsProfileDetailRefreshUserHooks
%hook AWEUserDetailViewControllerV2

- (void)p_refreshWithUser:(id)user shouldRefreshTab:(BOOL)refreshTab {
    %orig;
    if (!DKInstagramProfileUIActive()) return;
    DKInsProfSyncOwnerVC(self);
    DKInsProfSyncFirstEntry(self);
}

%end
%end

%group DKInsProfileSegmentHooks
%hook AWERLSegmentItemView

- (void)setSelected:(BOOL)selected {
    %orig;
    if (DKInstagramProfileUIActive()) {
        UIView *seg = DKInsFindAncestorSegmentView(self);
        if (!seg || !objc_getAssociatedObject(seg, @selector(dk_insLiveUnderlineRect))) {
            DKInsSyncProfileSegmentItem(self);
        }
    }
}

- (void)layoutSubviews {
    %orig;
    if (DKInstagramProfileUIActive() || objc_getAssociatedObject(self, &kDKInsProfTabIconKey)) {
        UIView *seg = DKInsFindAncestorSegmentView(self);
        if (seg && objc_getAssociatedObject(seg, @selector(dk_insLiveUnderlineRect))) {
            UIImageView *iconOverlay = objc_getAssociatedObject(self, &kDKInsProfTabIconKey);
            if (iconOverlay && !CGRectEqualToRect(iconOverlay.frame, self.bounds)) {
                iconOverlay.frame = self.bounds;
            }
            DKInsCenterHiddenSegmentItemAnchors(self, iconOverlay);
            return;
        }
        DKInsSyncProfileSegmentItem(self);
    }
}

%end
%end

#pragma mark - 主页右上角「更多」菜单（0.7.7-ins3，用户截图样式与内容）
//
// 他人主页：内容与顺序固定为截图 9 项（举报/拉黑/不让她看/分享名片/发私信/
// 设置备注/加朋友/关注/复制抖音号），样式为毛玻璃圆角卡片 + 左侧线性图标，
// 举报红色。实现方式是重排/过滤抖音原生菜单行并换样式，点击仍走原生行，
// 不自建假按钮；原生菜单缺失的项不虚构（无行可点即不出现）。
// 自己主页：原生项套同一样式，不重排不过滤。

static char kDKInsMoreMenuBlurKey;
static char kDKInsMoreMenuIconKey;
static char kDKInsMoreMenuStyledKey;
static BOOL gDKInsMoreMenuStyling = NO;

static NSString *DKInsMoreMenuNormTitle(NSString *text) {
    if (![text isKindOfClass:NSString.class]) return @"";
    return [[text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet]
        stringByReplacingOccurrencesOfString:@" " withString:@""];
}

// 返回截图顺序下标（-1 = 非目标项）与对应线性图标名
static NSInteger DKInsMoreMenuOrderForTitle(NSString *title, NSString **iconName) {
    struct { NSString *key; NSString *icon; } items[] = {
        { @"举报", @"exclamationmark.circle" },
        { @"拉黑", @"nosign" },
        { @"不让", @"eye.slash" },          // 不让他看 / 不让她看
        { @"分享名片", @"paperplane" },
        { @"发私信", @"bubble.left" },
        { @"设置备注", @"info.circle" },
        { @"加朋友", @"info.circle" },
        { @"关注", @"info.circle" },
        { @"复制抖音号", @"link" },
    };
    for (NSInteger i = 0; i < 9; i++) {
        if ([title containsString:items[i].key]) {
            if (iconName) *iconName = items[i].icon;
            return i;
        }
    }
    return -1;
}

static UIView *DKInsMoreMenuRowForLabel(UILabel *label, UIView *root) {
    UIView *row = label.superview;
    for (UIView *cur = label.superview; cur && cur != root; cur = cur.superview) {
        CGFloat h = CGRectGetHeight(cur.bounds);
        CGFloat w = CGRectGetWidth(cur.bounds);
        if (h >= 36.0 && h <= 84.0 && w >= 140.0) { row = cur; break; }
        if (h > 84.0) break;
    }
    return row;
}


// ins8 正式菜单（探针实证后重写，2026-12-17 探针日志）：
// 原生菜单 = AWEProfileMoreMenuViewController（presenter=AWEUserDetailViewControllerV2，
// style=5 自定义呈现）。菜单项全部在内层 UICollectionView 的 cell 里：
// 横排容器 AWEProfileMenuHorizontalContainerCell（分享名片/联系客服/发私信/举报/拉黑）
// + 竖排容器 AWEProfileMenuVerticalContainerCell（设置备注/不让她看/加朋友/关注），
// 内层 collectionView 的 delegate 就是容器 cell 本身。转发 = 对内层 cv 调
// delegate collectionView:didSelectItemAtIndexPath:（探针证明的路径，不猜）。
// 禁用态：加朋友 cell 内容 alpha=0.34 + 副标题「由于对方的隐私设置，暂时无法添加」。
// 渲染：菜单项/顺序/禁用态全部读原生（顺序按用户参考图重排，未知项保留原生相对序），
// 图标用用户截图提取的素材（base64 内嵌，联系客服与设置备注同为 ⓘ 素材），
// 卡片按参考图实测：宽=屏宽42.6%、右距60pt、顶109pt、行高56pt、图标19pt、字号17。
// 防闪：present 前先把原生 VC 的 view alpha 置 0，呈现完成再扫项建自绘卡；
// 扫不到（<3项）立即恢复原生菜单，不留空白。
static char kDKInsMoreMenuOverlayKey;

static NSDictionary<NSString *, NSString *> *DKInsMenuIconB64(void) {
    static NSDictionary *d = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        d = @{ @"举报": @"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",
        @"拉黑": @"iVBORw0KGgoAAAANSUhEUgAAAEYAAABGCAYAAABxLuKEAAAFg0lEQVR4nO2c22tdRRSHv1MfvOANquKlWk1sijZa6wWKxKYWscFaTWJtg/p/FLU+WKFvQqElXlqvL7ZJek6iFREpiCAqolSI1caqmF7EInjBJLZKlg9zoiGZNZe9Z+9T4XywX2bWrFn7l5k1s+fsnYqI0GQ+CxodwJlKUxiFpjAKTWEUmsIoNEKYXuAl4BAgnusQsAt4pPQoRaToqyIiW0XkD8nPhIhsq/ssNO5KgfuYFcAAcH1B/r8GHgM+K8J5EcK0AB8Cl6d2rDAOdAFfpXSaOscMAd9SnigA12By0VBKp6lGzA2Y4GI4AnwKfA6crF9nAQuBy4DlwErip+JNwGhkm/kkSFSPBybO0yKyS0TaMvSxTET6A/sREXki733lFeXlgCBPiMjavIHOurpE5MeAfl9rlDD7PYFNiUhHQkHmXqtFZNoTw4GyhdntCWhngYLMvXxT7PWyhNnsCWR3iaLMXPd4Ynoq1mfsqrQUs7Hy0QvUMq0G2VkI/Oyobwe+DHUWK8w0UAm0fZjEe4sAKpgYXfVBxGzw3ohxDAwCGyLsUyCYkaOxJ9xT2Jxb7Ji/viW7O3E+Cbk6HPEsC/ER2tFPSif99fqeM1CcF5RYfkglzM1KB1Nz7Po84mxogDinlViWpxBmVHG+xmLb6xHnwZKFWaXEcdjXNmRVshkcBxYp9n2YRK3xEFD1Z79knAQutZQvwH5v/1a62KqUP+poswfY6Kjfh9nnlEWfUr7N1cg3YqaAc2ztAgLqwT0yNmKW9DKw3eRvwMVaA9+IsYmyPTCYGmbaaAx46lOy01J2kbOFIwFtUhJXS2QC9C3lPSUk4SVK371aG9eI6VDKvwv9M9WpYaaVRhVYH+kzlm+U8vu0Bi5h7rWUhTxA2hjGnXDfBB7I6DuU7y1lKzVjlzBtlrKPo8P5D1/OGcE9svJywFJ2o2Yc+ytB7IH3XKq4xalS3MixTSd1dY0V5kikvY0q7mk1AnQn6Gcux2OMY4WZiLTX8CXkGuk3gb/HGMcKE3Me42MY982n3iH/GWMcK8yFkfY+argPs1KKY3teUokV5spI+xD24X+2SrFDviTGOFaYWyPtQxnEnXCHyD9ybosxdglj28x1xsUSxQj+kZNnn3OXpeygZuwS5n1L2eLIYGLxjZwq2Q/Yr7OUfaQZu4TZr5RfFRVOPL4d8KCn3sYSpfxdtYXnqdRGv6dNqmut9jheZ12Er+2Kj8xHm5PAuZbylPsZF+sxD5ga3ZgR5sN2kxPA+VoD36qkHf8VmYRn8xbuaTOM//FBi/VZV6Osh+HHgKt9DROyDj3ngXvknACusJQ7R33IPsa2bC/CvvwVxdv4R06XpXw1dlHGvD0GJK52JXGdKikJz758v1vNPao8pdh5f6YNDeio0sGOBogTeoa8Q6k/GtJPaDAtjkCKfJ0sqzjPOepaUwqDiOx1dHZeA8TxTSsbtVD/sS8OacZCYz7Y8P2oN5tpzHvEQcTezFKlvIIRx/0jVnpqhB+D2g73VWKFGQOedNT/CqyK9JmXEeBFj81mzKv84WSc367kJmLeAC8r12gvCM3waha/eQKqeQKaFJHOAgW5U/QXg2aoZvWfN7iQV+aPicjdCQXprPv08UqeflIEuiUgyBmeF5FrM/TRKua44+/Afrbkva9Un+W0RCc388vgJ5jPcsaBX4CzgQswzze3A3egr4Q2pjGrT2ws80j9hdte3Oe2RTIAbErlrIhP/9qAdzCjqAzGgTUkGCWzKWK3Oga0Yr40y/raSAgHgVswB/RJRYFit/GjmE8CK8DTmGPSvEwCz9R9rgC+SODTSpGfF2usB+7HvLTTjv7H+Qs4DHwAvIc5jCqNRgjzv6D5vx0UmsIoNIVRaAqj0BRG4R9xTKbWjoK8+wAAAABJRU5ErkJggg==",
        @"不让": @"iVBORw0KGgoAAAANSUhEUgAAAEgAAABACAYAAAC5vjEqAAAE1ElEQVR4nO2bT4hVVRzHP1MmWVFTGGYmCG2yYmobFlHhRpppGnWo/DsG0aJAKgOJaNfGgjRQKjMnbaKcZnKmPwaBi1y4CCaVVo2GibSoDG2moRz5tjhv6PW695zfuffOzH2P94ELzjvn9+d+z5977jnXFkk0Seey2U6g7DQFCtAUKEBToACxAl0zLVmUGKtAbcCfwB+AgDXTllHJaDE+5seAq2t+exLYU3hGJcPSg1r5vzgA7wIbi0ymjFh7kK/SRqC3kGxKiHUOWucp2wusz59KObEKtB94xlPei1/EusU6xKZ4CnjLU74G6MuVUcmIFQhgA25YpfEE8GHWhMpGlpV0L/6nVx8NtE7K+qrRC/R4yvcDj2f0XSryvIvtxQ23NPqAx3L4LwVZ5qBa1gL7POXdwIG8QWaLIgQC2IRbWaeRJNJi4HbgRuA64PrK7+eBc8BZ4CfgVBEJZqUogcAtFn0r6qPATcCSjP5PAh8AnwIjGX1EU6RA4F5gdxfp0MNxYAf+npubojfMzuCGyEzQhmsMAceAZdMRpCiBNgOTwFe4+WSmaQOOAOP4X4miyTvEXgC2FZRL0WwGtud1klWgTcDbwOV5E4hgApiXwW410J81aOwQWwKcxk2MVnFORsZI4zegBXiQuBs+AIySdT9dkvV6R3aOS1peZdsdYetjd01OD0j6LsL+VdnvF0kmgdoknTcmMCxpQYKPeQbb7ZKWSnopUC8px1ZJ7xtz/L1SvxCBXjEGHZQ01+Nnh9FPR5XNSEqdXYGc+42xng/4CQp0whDke0kLDYFi6ArYXTTEu1a2oXck5Ms3SY8Hpq8NwB3Az5kmv3Q+ATor/96aUD7H4OMCcDfwcKDeMuASsCi1RkDBsQTVDxlasPq6OaX1dgZad4Wku1LK5kfmcCgQS5LWJ9mGHvNJrRW79rmU8vtOYJXH7nPSdy7/iszBUn9u4q8e1Y8GFF8b0YJJvFwp6zC0bi3WuJ0GX3/LM4/6nH9rcH5M0i2GRCcDN9puiJVkl3a1GvMPTtKhQFuNCX8W8PNmit1IVR1La6viyxfrI6OfZwN+TAIh6TZJE8ag/ZJuSPAxJ2C3RW5B+oYhRlqP2WfM8ZwiJnnrWEZumW/lhNxrQLX9ngh7H+1VPu9X3KvG67Lfb7RASFos6VTkDR2UdG/F/nSkbRqjkfXPSrpKkeJIyrzd0YPb7rAs2qoZJ/lTmuliErdXnvmkN+uO4nvAFcCLkXYzKc4WXI65jsHzbrluw+3RPIf7Cm22uQg8jcvptSIcFn2qcR+wC/eONpP8ijt7O1y046JPNb4B7sS1YA/wQ8H+05gPXDkdjovuQWksxZ2ZdQK3ZvQxCvwC3OOp0wEMZ/SfyEwJlMQinHAL+O/R8wXc0fOZyvVjjV0XbkskjUJFmk2B8rAa+NhTvhIYKCJQvQoE8Ch+EbqAwbxB6vn/agwCj3jKB3Ai5qKeBQIYwi/CANCeJ0C9CwTuc5huT/kQbk7KRD3PQbWswv8l2wrgy1injdCDpujHTcxpfIF/zkqkkXrQFCvxn90vB762OmtEgSC8mGyxOmpUgcA9vYZSyswCNdIcVMsw/57QVjMR46SRBQI4CDxU9fcYsDDGQSMPsUJo9B6Um6ZAAZoCBWgKFKApUIB/AAXvl5Reh+MUAAAAAElFTkSuQmCC",
        @"分享名片": @"iVBORw0KGgoAAAANSUhEUgAAAEQAAABCCAYAAADuSnCvAAAE0ElEQVR4nO2aW4hVVRjHf2ewBqLBETODoofJLopUU9EVpttLBWEPloGBFeGE0EPUOHbBNMmwmgeh20tRD2MRgjA9hRYUKGJ2YUCT7N7UpNg4RqQ45L+HfQaPe9a319r77HP2djp/WMyc777+59t7nb3WrkiihZNoK7qAsqFFSAwtQmJoERJDi5AY/i+ErADGAFXHg5ZhZRovu7cB64AbDX0ncCQunG4dMhN4m6gLPsYmA+BRl3C6ELIS+BMYBx4K9NnlEp7Ol8wdwFrg2oz+FZdwRuZyisECoI+Em2IgnrEUp0uHPA/0A2fmFM/ZHVDuDrmX6Ju8Iue4W5KUZeuQ+cAa4L4G5jgLOGopy7DKVIhujgL2kp6MEylsPyeBDCiWkKXA90QTWp3S9zDRUruDdHN4wmshqZmjW9JHyo7XJc2uxvoipe9ESI3NIOFsSS+lLL4W2yX1xGL+liHOIyH1NpKIhyX9kaFwSTosabkRdyzB73iCLqjuvEm4TtIn4fOegg2SOozYHR7fcUnrDd1A6BzyIGGWpLfSzDqGbZJu8uS4wBNjpGp30NAHz6ceIlYkFODDt5KWBubp8cT6pmrXbei3pZhTakJ6JO1MMfE4BiRVUuS73xPv0xrb3YbNRSnyBRFyvqR308w6hi2SLk9TVHX0eeIO1ti2GzYjSpk3STlHyXf0JOxT+CXhGq964m+M2W8y7BalzZ2kTIt/JK1W9G1lJQJJH3ry9KeoNXV+S/FYCANVDElamCW5Y2z35Frm8HnWsF2VpQZLcXMAEbV4MUvy2NjjyXGL4WchUx1JymE/D1MwLOmuDIUc8MTtMvzuMewHDfu6CEFSr6SjQVRMxRuKfrT5chxLiDEhqTPBd9TwOzcgbyZCJsdlkjYHU3EqRuR+sJrr8RuTNCOhpvmG33DgnOoipHYsk/RTCBMOvC9pgaQrPXajAXVYz0zXp5zPKaOeLcRzgBeA5VkDGPgSuNpj0wb865D/DXTUk7yeHbNDQC/RFuBi4Ot6CqliK34yAF4z5E/WW0Dem8xnEJ2n9mfwHQQeCLS1ijaPF0KR957qBLCKqLBbgc8C/QYIJ+NxQ74x0D8RzTqG6CM6Y5lp6K8CvgqMdQxod8jbsDsnGM3adX+Z6PWDJYZ+XWCcO3GTsZUcyIBiDqoOAbNdtQT47iU6zIpjIbCnnqImUcS5zIAh7/X4XYqbjF/JiQwo7ijTlfQAcF6CzxBwt0O+BPggj6KgOEJ2ADc45F3Aj4ZPw5baWhR1lPm0IV9jyNcb8rRHoF4Uefp/Ave365I1pTug2MPuDYZ8ceyz9c7YO/mVchJFdkgn0Sl+HPuBS2o+jwGzHHZzgYN5F1Vkh4wD+xzyi4E51f9vx03GLhpABhT/wsxzhnxl9e9aQ5/l4TEIZXilyiqgC/jBIT9CdLk1BEV3CMAmQz5syPsaVQiUo0MuBH5OYZ/7UluLMnTIL8BooO0rjSwEytEhED3YvRlg1w4cb2QhZSEE/PsZQ8CiRhdRhktmEkMefd0byCEoU4dcQ/RirQvfEf1gazjK1CG7gb8M3VPNKqJMhIB7FZkANjergDJdMpPYD8yr+dxNPodgQSgjIRCtJvOA94Dfm5m4rIQUhrLdQwpHi5AYWoTE0CIkhv8AACEl2LlTXf0AAAAASUVORK5CYII=",
        @"发私信": @"iVBORw0KGgoAAAANSUhEUgAAAEUAAABECAYAAADX0fiMAAAENElEQVR4nO2bSWgUQRSGvxmTiEYlaCJB3NCIqKAXD67gQT2IYC6CF/Gi4IYoggQRL+IGornoQU+KoHEBI4qYIHhyvxhRI+4KBpeYKG4xmvZQE53EftVd3dPTNZn5YEh4Va/mzd+vu15XVyccx6FAT5JxB2AjBVFcKIjiQkEUF4riDiCNBP8OUrKXPZH6vxPoijqQTIiSAJYBi4CZwPgMjGnCc+AmcA2oA96FHTARYkqeBZwFKsMGkWHeAGuB+qADBBFlLHAVGBP0S7NEO7AQuG3qaHqhXYVKV9sFASgDbgE1po4mmXICde3IReqBar+d/YqyA9jmo99dVLo2A61AG/A79elM/f373ahMTfJvdkmmtQEUp/VPAiXAEFQWDAImA5OAKT5iqwU2+egHjuN4feY4eu47jlPlY5yoP7Mdx3noEWu1n7H8ZIquw2zUVGgTS4BzmvaEpg3wvtDuFuwOKrVtEwTU9WOEpr3WawCvTJEax6FmIZuZAVwX2vqhqYx1mbJOsO/DfkEAbgBHhLYtOkddplxHqf2fj/+4YidJzxmvmyZgms5Jwk2Qi4ZBxU0X0OBin6pzMq1o6wz728AlwV4uOUiiSMWQjbONF3cEu/HpI93bPDUKxw4eCnZx2pZEEVMrB2kV7MMlB0mUYeFjsR7xN0qiDIgoEJsQJxmpoSSiQGyiWGrI59V8sQiVRMkHscRF+3z48RLGmZLX5LMo4p1wPosSaD2lr2OcKZE/r7WATqlBEqUjokBswrii/RZRIDbxVWqQRBEd+hDigZdE+RBRIHEwSLB/lBwkUZ4J9gqjcOxggmB/KTlIojQJ9nkm0ViC2wI8yCtyxnXKfMP+NjBXsL+WHHTPfZqBiW4+hkHFjdsPfIJ8Wmkz5ahg32ASUcxsF+yXdU5BnyXnQraUA++FtjLgk+TodU05JdhzYcqWHsecRyMI+NvJJHX4iNoZKd5DxMQo1MxSKrRXAm91A/iZfbYK9qHAT+CAjzGyQX/gMPAKWZA9eAgC/ve8NQALPPo8SPVrAh6h9qY9AH6gbjDTd0sXoZ4YlKMOTDs9by36pf72PmglwODU2KWoGWQ6amPzaI/4GlFbSD0x2R35GKjy29kynmGwE9ykeJsAnDEOJ34uYrg13rSiXQqsN/SJkxpgsalTkOXIg6g6ZVcA32yxHxXj3iDOYV5Y6GYn8gyVLdqAK6gXKE6GHSysKBWEf5XkAnAaVRAWA79S9oGoKT+dDtTi0GfgO/CCCJZOw7zvUwm0BPT9gjrfD4b4/sgImillqJQ1pQVYQ4h3cbJBkEwZirw7SOIesBL1qon1BMkUE4dGYDXy8qaVmGbKRp/9jgMryNGHaqZ1itfzoH2o+mA5OSoIZO702YwqmPoEQS60CeAYMBI4RG7eD2nJREXb58jnrRgiBVFcKIjiQkEUFwqiuPAHJo2v56Dtqi8AAAAASUVORK5CYII=",
        @"设置备注": @"iVBORw0KGgoAAAANSUhEUgAAAEYAAABGCAYAAABxLuKEAAAFbklEQVR4nO2cW4hVVRjHfzNjpVGZEhoNE6Ip2dDVKBnUxrQrZPTQDaLsJaK3oIey6EYgERQRYaZm9JAFgVhRU2AXLGp6qJSprJzJaTTtocuY4kw18/WwztRwzvrWZe+19znB+cF++dZa3/rW/6xZe+11mRYRoUktrfUOoFFpCqPQFEahKYxCUxiFsoVpAW4CXgB2AeJ4xoFvKnlvLDlOEJGin2kislZEDkt+hkXkERFpKzrulgLnMRcCW4AzCvL/LXA78EkRzosQ5kzgY2BmascK+4FLgP6UTlOPMW9ixoWyRAFoB/YAb6V0mqrHnA98HlmmH/isUu5n4FfgWOAkYFbF50XAvAyxfBlZppYEA9VDgQPnqIg8LyILM9TRKSLPBdYjInJv3nblFWVzQJCDInJV3kAnPVeKyI8B9b5YL2F6PIGNicjKhIJUPytE5C9PDO+ULcxGT0AbCxSk+lnnieWlsoS5zxNIkb1Ee5Z7Ynog1mfsW6kT6FPS/gY6gIN5XwgZmY2Z07Qp6ecBO0OdxQozjvnesdFWSa8nU4GjjnQt9hpiJnjbHI5nUn9RAEaAGY70V0MdhQpzFrBKSVsO/BZaYQn8DnQraTdg2uIlVJjtin098EGgjzL5ENispL0d4iBkjOnCfBRWMwZMCakkgD7MwA4wQPxngMYo5jOjGu9nQ0iPWafYuwPKhjDAf6IAzAV+SOT7CsX+sq9gSI+xZRgE5vgKBnAicMiRdjhBHfuB0yz2Vuxt+zfRxaOKfXVYTF6mOtKOSVTHasW+1lXI12OOAMdX2YS06zgjwHEWe/CcIwBbI4eBk7UCvgZWiwL6mJOV6qVPwcygU/KMxTbdVcAlzM2K/YngcMLYh+kdi4FFlZj2Ja5jvWK/TivgEmaxYt8bGk0kvcSvAobylWK/WivgEmaFxbY3JppI7gLuLtD/HotN+/GdE7ROi+396HDCmDw4PknagXeCHdSOZ7Y2AvFvF61L5mGTxaZN5/Ngi139AWKFGYzMH8K5Fts5BdQzFJM5VpjhyPwh/GmxjRZQz5GYzLHCpJqN+nwWcdhgJCZzbACuRaCs2Ba4ihh822MyxwozOzJ/I3FKTOZYYc6OzN9IRA3oLmF2W2xL42JpKLosNnX64RJmh8WWamWtHsy32D7SMruEeUOxp/7yLQObKAA9WoEswqwJDqdxuEexb9MK+AZf20TrzuBwGoc7LLYxcixtPq7Yl4RGlJGUE8mVij3X0mYrRtlqhoDTw+Ly8ilwcZWtF8eSQCQHgFMtdueWsq/HjAPfWewd1DYmK7ZZrrYxH8sy7KL04dlSDpngXa/Y1VddJLYum0qY9xT7Lb6CIcLswr5yNwXYEFDeh21f6UACvxuwCzxEyHGQwIM08xyHcrpyHvq53OIz7+GjpY54gw5HxlS2xVHZtJwNuU3Mqc4REbk1p69Zjji3hvpJeXCoiKWCLIyhDxGFHBwCfWoNZhA9IdJfSmbg3iVdGOMsVph+4EFH+h8UP/mz0Y05Wa6xBvtqgU7Gv2PfKe1nc44TKWMp7TjrxLPVE9BRyf/Gcj3LRGTcE0NPVv95g9vkCUxE5CcRWZJQkEtF5GBAvZl6SiphEJH7A4Kc4CkRac9QR4eIPB1RT+5LFqmu5czH/k3lYjfmWs5OzEbeL5hjJ9Mxi+6LMNdyFkT6XQB8H1mmhtQ33F6hHhc7Da8D16ZyVsTVv7nAu5S3PjwIXEaCXjKZInb8BjCnClz3DlLwBeZ+wBwSiwLF3rv+GrMP1QI8TOTescIh4LGKzwuIuDQRS5HXizVWAddgBlbXJphgDin3Yk6mv1Z4ZJOohzD/C5r/20GhKYxCUxiFpjAKTWEU/gG+0IFZP6ybdQAAAABJRU5ErkJggg==",
        @"加朋友": @"iVBORw0KGgoAAAANSUhEUgAAAEYAAABGCAYAAABxLuKEAAAFbklEQVR4nO2cW4hVVRjHfzNjpVGZEhoNE6Ip2dDVKBnUxrQrZPTQDaLsJaK3oIey6EYgERQRYaZm9JAFgVhRU2AXLGp6qJSprJzJaTTtocuY4kw18/WwztRwzvrWZe+19znB+cF++dZa3/rW/6xZe+11mRYRoUktrfUOoFFpCqPQFEahKYxCUxiFsoVpAW4CXgB2AeJ4xoFvKnlvLDlOEJGin2kislZEDkt+hkXkERFpKzrulgLnMRcCW4AzCvL/LXA78EkRzosQ5kzgY2BmascK+4FLgP6UTlOPMW9ixoWyRAFoB/YAb6V0mqrHnA98HlmmH/isUu5n4FfgWOAkYFbF50XAvAyxfBlZppYEA9VDgQPnqIg8LyILM9TRKSLPBdYjInJv3nblFWVzQJCDInJV3kAnPVeKyI8B9b5YL2F6PIGNicjKhIJUPytE5C9PDO+ULcxGT0AbCxSk+lnnieWlsoS5zxNIkb1Ee5Z7Ynog1mfsW6kT6FPS/gY6gIN5XwgZmY2Z07Qp6ecBO0OdxQozjvnesdFWSa8nU4GjjnQt9hpiJnjbHI5nUn9RAEaAGY70V0MdhQpzFrBKSVsO/BZaYQn8DnQraTdg2uIlVJjtin098EGgjzL5ENispL0d4iBkjOnCfBRWMwZMCakkgD7MwA4wQPxngMYo5jOjGu9nQ0iPWafYuwPKhjDAf6IAzAV+SOT7CsX+sq9gSI+xZRgE5vgKBnAicMiRdjhBHfuB0yz2Vuxt+zfRxaOKfXVYTF6mOtKOSVTHasW+1lXI12OOAMdX2YS06zgjwHEWe/CcIwBbI4eBk7UCvgZWiwL6mJOV6qVPwcygU/KMxTbdVcAlzM2K/YngcMLYh+kdi4FFlZj2Ja5jvWK/TivgEmaxYt8bGk0kvcSvAobylWK/WivgEmaFxbY3JppI7gLuLtD/HotN+/GdE7ROi+396HDCmDw4PknagXeCHdSOZ7Y2AvFvF61L5mGTxaZN5/Ngi139AWKFGYzMH8K5Fts5BdQzFJM5VpjhyPwh/GmxjRZQz5GYzLHCpJqN+nwWcdhgJCZzbACuRaCs2Ba4ihh822MyxwozOzJ/I3FKTOZYYc6OzN9IRA3oLmF2W2xL42JpKLosNnX64RJmh8WWamWtHsy32D7SMruEeUOxp/7yLQObKAA9WoEswqwJDqdxuEexb9MK+AZf20TrzuBwGoc7LLYxcixtPq7Yl4RGlJGUE8mVij3X0mYrRtlqhoDTw+Ly8ilwcZWtF8eSQCQHgFMtdueWsq/HjAPfWewd1DYmK7ZZrrYxH8sy7KL04dlSDpngXa/Y1VddJLYum0qY9xT7Lb6CIcLswr5yNwXYEFDeh21f6UACvxuwCzxEyHGQwIM08xyHcrpyHvq53OIz7+GjpY54gw5HxlS2xVHZtJwNuU3Mqc4REbk1p69Zjji3hvpJeXCoiKWCLIyhDxGFHBwCfWoNZhA9IdJfSmbg3iVdGOMsVph+4EFH+h8UP/mz0Y05Wa6xBvtqgU7Gv2PfKe1nc44TKWMp7TjrxLPVE9BRyf/Gcj3LRGTcE0NPVv95g9vkCUxE5CcRWZJQkEtF5GBAvZl6SiphEJH7A4Kc4CkRac9QR4eIPB1RT+5LFqmu5czH/k3lYjfmWs5OzEbeL5hjJ9Mxi+6LMNdyFkT6XQB8H1mmhtQ33F6hHhc7Da8D16ZyVsTVv7nAu5S3PjwIXEaCXjKZInb8BjCnClz3DlLwBeZ+wBwSiwLF3rv+GrMP1QI8TOTescIh4LGKzwuIuDQRS5HXizVWAddgBlbXJphgDin3Yk6mv1Z4ZJOohzD/C5r/20GhKYxCUxiFpjAKTWEU/gG+0IFZP6ybdQAAAABJRU5ErkJggg==",
        @"关注": @"iVBORw0KGgoAAAANSUhEUgAAAEYAAABGCAYAAABxLuKEAAAFdUlEQVR4nO2cW2geRRTHf7FN64VorSBSjMSm1hRsY/FatCkhLd5evOCDBQUVQcQHH0SMFHyoIvgmFnsh1EstYrFWUkEUBbWKeKlGWzUlmouifahGVGyTNs3xYVKt6VzO+Xb2S4TvBwvh7JwzZ//f7Mzs7GzqRIQaJ3LSVCcwXakJE6AmTICaMAFqwgSYCmFuBjYCPYBEjjGgF1gH3FDtJOuqNFw/DtwPnF4wzh/AeuDhwhklKFOYVuBl4MKS4vcAdwFflBG8DGGagA+BebkDBxgE2oAfcwbN3cdsAwaonijgfogfgFdyBs3VYhYBXwN1Bp8+4CPcrbAfGAZmAGcAZwOXAMuAhcZcFgDfG31ORESKHo+KjjER2SQijRXUMU9ENkzE0PBg0esqKspziiQHRWRl0USPOzpEZJ+i3henSpjuRGKjItKeUZDJR7uI/JnIobvawnQlEtpSoiCTj02JXLqqJUxnIpEyW0ms9cTotMa0jkpNuOHY248DDcBfBceDSmnAzYxDNAP92mBWYUKFjwIzLYFKZASY7bELhnmbZYK3I3LuTEOcsglNLuuArdog2hbTDHwXOLcCeF9bYZVYTjinCwhfyz9oW8w7Afv6SAJTyS7c0oaPtzUBNC1mKfC5xz4G1GsqUfAt0DLxdx/2x4AQh/HnuBjYG3PUtJgXAvbrFb4aBvhXFHBNfX+m2KsC9pdSjpoW4yswhBu6i1KP+1V9zI6cszAEnOexRx94Uy3msYD9Tk1GCk6LnMs10t0RsD8Rc0q1mFFgls9PmZSGcU+8w/jnIpXiu8hh4KyQQ6rF+ERZZ8lIwblKWxF8Oc+NOcSEuS1gf0qdjo6fcS3mUuDiib8PZK4jlPMtIYeYMFcG7MnJUYXsBr4sKXYo55Uhh5gwvqEu9ACZg/uAB0qMP+ixLQsVjnW+vhMbgXvtOSWZXFfOzv0YXcDdHru3LutbAvVju4HnPbYtJdTTaylsFWbIWF5Di9JWlJ8sha3CDBvLaxj12A6VUM8vlsJWYRqM5TX4Zr+nlFCPb04WxCrMDGN5DWMlxPRxqqWwVZhGY3kNZYxAPkyzaaswS4zlNVRr22irpXBMmD6Pbbktl4opQ6yrPLY9ocIxYd712OZbs5lGLPDYPggVjgnzuqGC6U5TwP5WyCEmTHfA/pA2GyW+zjd3h9wZsL8Wckh1viMe2z3abKYRvpyj/VhKmCcD9g5VOjp8rWM8Y/z2QB1rY06ppc2ZwBGPfRA4X5tZgo+ByyfZPgGuyBS/lMXwMdw7n8k04X6JHPjeeed6D96GX5SelKNmgnd7wP6mwleD7xVJrlspNOqsTjlqhNmNf+WuHnha4Z/Ct23k1wxxN+B/0zCI/y74L8qNNAsjm3I6Cm76uc4Tc1XBmG2RfJs0MSyVbYtUNrfghdwqbs/eiIisLhhrViTP7do41o1DRwnfftV6Sk4RuyB1jtan69gTqgAnG+PlZA7xTtu0g8IqzF5gTeT8IeBqY8wctAG/EW4Ra/CvFoSp8D7eGrmPRUSeKdhPWI7NiVwq2lpbJKGdiYRE3OhQliArRORgov43Ko1fNLnURmgRkSERuSajIG0iMqCo99ki9eRI9BFFkiJuKN4sIvMrqKNR3O05rqyr8EcWuT7LWQx8ZfTpx20i/AY3Gz2AW8mfA5yDW19eOhHbwiKMbx195P7C7VXgppwBDezAfYiahTI+/WsBdlK9JdB+3EbJfTmDlvF5cS9u5+US3FdvZfEZbh2nmcyiQLnfXe8BLsJNutYCBzPE/B33qXIdcBnwaYaYXqr13fXx3Ahci1uhayU8Wz2Cm62+h9uZvr0ayR1jKoT5X1D73w4BasIEqAkToCZMgJowAf4GrMunJLQSYksAAAAASUVORK5CYII=",
        @"特别关注": @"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",
        @"复制抖音号": @"iVBORw0KGgoAAAANSUhEUgAAAEYAAAAnCAYAAACyhj57AAADnElEQVR4nO2ayWsVQRCHv5jFJMYlbnE5CFFQEQ8uV4+CigqC5qIHUVEPgvhfiEdF1KCCqKBRL0ZFCYggeApxwQ2MgisEDKIEY0xeykPNoHmvu6f7zURjmB80CdXVVZ3qqaqu6lSICDlKMeFfb2CsIjeMBblhLMgNY0FVhrKagAagGhiORnWkoy/6fSLQC3wKlD0LaIxkDhbN1QKFaK4X+Fre9osgIuWOFhG5IenwTET2GGTvEZEnKWXfEZF1Btleo0LC0/Uu4EwmpzISh9Ev7sAoyG4BroQsCDVMF7AiZMEYwkNgpS+zr2FqgS/Rz/8ZBfRvGEpi9DXMDzRwjgf0AZOTmHyy0lPcRrkPXAfuRkqr0MwxDFRGPHHWqENPbDGwA9iQoLsDjWfdQE+0j0r0xIfR68YQUAHUR2M5GgfXWGQ2AJ3AaqfmhOi81RH1H4tIY7lRX0ROeGSW1hTyG0SkyyF7rWt9kiv1AtMN9NvAeqfF3YhP3Qe1wEAKXW3ANgP9Jw5PcN18V2E2ymvSGQXgYADvoZS6WtCMVIwa1O3McHxOly2f4KIUn3c8ejzcKMb7DPTNtMg+Z1vjcqVBSoPzS2BpGadWch4G2nHUxfYb5ioy0NkNLCyi9aMBuwQuVzJlrHNlbupPzLXQLwEXLXPzM9B7wkCrszGHFpHvA/lNmGehv0VTsAlNwMeUej+EMIcaxjeTuFBtoQ9QWjnHKGSg90cIc6hhlgXym/DGQnfFrp4M9DaHMLuCbz+ltdE7YEEZmyqGSWkrmkJ3GuayCL4vgCVFtAK2j8OR4tosKa45g/T5yjNVi4h0Z6Cv3iL7lG2NKysdtdBvhR9WCS4E8J7NQN8jC/20bUFSSdAHTDLQ24HN3tsyw7cRlNaNzqMFa5DspGb4Tgt9E/AEc8ngi1YPnmMp5M9Aq2ibUTa6Fidlpavobbc4aIHWGb3APeAa8IDf7YDvqNHr0TQ5HOkSYAradpiToBs00Legt9ZvaEqvQYu/Apre4wZ7IzANWATsw952AG2l3HQp9m1Ujad33G/A1CQm33el+Inif8dPYLYPo69hBlBXeF7ujsYAXqJu59XbCX2JXAbsZnRc6whwchTkFoDthHYFUlyatohIR8BFzYROEdllkL1X0j+4tctffnCzYQrqv3G7MC4I69Fn01q0zH+LZpFQ2Y2MbEUWGNmeHAA+o6VMamRpmHGF/L8dLMgNY0FuGAtyw1iQG8aCX8mBQ/t8XfoKAAAAAElFTkSuQmCC",
        @"联系客服": @"iVBORw0KGgoAAAANSUhEUgAAAEYAAABGCAYAAABxLuKEAAAFbklEQVR4nO2cW4hVVRjHfzNjpVGZEhoNE6Ip2dDVKBnUxrQrZPTQDaLsJaK3oIey6EYgERQRYaZm9JAFgVhRU2AXLGp6qJSprJzJaTTtocuY4kw18/WwztRwzvrWZe+19znB+cF++dZa3/rW/6xZe+11mRYRoUktrfUOoFFpCqPQFEahKYxCUxiFsoVpAW4CXgB2AeJ4xoFvKnlvLDlOEJGin2kislZEDkt+hkXkERFpKzrulgLnMRcCW4AzCvL/LXA78EkRzosQ5kzgY2BmascK+4FLgP6UTlOPMW9ixoWyRAFoB/YAb6V0mqrHnA98HlmmH/isUu5n4FfgWOAkYFbF50XAvAyxfBlZppYEA9VDgQPnqIg8LyILM9TRKSLPBdYjInJv3nblFWVzQJCDInJV3kAnPVeKyI8B9b5YL2F6PIGNicjKhIJUPytE5C9PDO+ULcxGT0AbCxSk+lnnieWlsoS5zxNIkb1Ee5Z7Ynog1mfsW6kT6FPS/gY6gIN5XwgZmY2Z07Qp6ecBO0OdxQozjvnesdFWSa8nU4GjjnQt9hpiJnjbHI5nUn9RAEaAGY70V0MdhQpzFrBKSVsO/BZaYQn8DnQraTdg2uIlVJjtin098EGgjzL5ENispL0d4iBkjOnCfBRWMwZMCakkgD7MwA4wQPxngMYo5jOjGu9nQ0iPWafYuwPKhjDAf6IAzAV+SOT7CsX+sq9gSI+xZRgE5vgKBnAicMiRdjhBHfuB0yz2Vuxt+zfRxaOKfXVYTF6mOtKOSVTHasW+1lXI12OOAMdX2YS06zgjwHEWe/CcIwBbI4eBk7UCvgZWiwL6mJOV6qVPwcygU/KMxTbdVcAlzM2K/YngcMLYh+kdi4FFlZj2Ja5jvWK/TivgEmaxYt8bGk0kvcSvAobylWK/WivgEmaFxbY3JppI7gLuLtD/HotN+/GdE7ROi+396HDCmDw4PknagXeCHdSOZ7Y2AvFvF61L5mGTxaZN5/Ngi139AWKFGYzMH8K5Fts5BdQzFJM5VpjhyPwh/GmxjRZQz5GYzLHCpJqN+nwWcdhgJCZzbACuRaCs2Ba4ihh822MyxwozOzJ/I3FKTOZYYc6OzN9IRA3oLmF2W2xL42JpKLosNnX64RJmh8WWamWtHsy32D7SMruEeUOxp/7yLQObKAA9WoEswqwJDqdxuEexb9MK+AZf20TrzuBwGoc7LLYxcixtPq7Yl4RGlJGUE8mVij3X0mYrRtlqhoDTw+Ly8ilwcZWtF8eSQCQHgFMtdueWsq/HjAPfWewd1DYmK7ZZrrYxH8sy7KL04dlSDpngXa/Y1VddJLYum0qY9xT7Lb6CIcLswr5yNwXYEFDeh21f6UACvxuwCzxEyHGQwIM08xyHcrpyHvq53OIz7+GjpY54gw5HxlS2xVHZtJwNuU3Mqc4REbk1p69Zjji3hvpJeXCoiKWCLIyhDxGFHBwCfWoNZhA9IdJfSmbg3iVdGOMsVph+4EFH+h8UP/mz0Y05Wa6xBvtqgU7Gv2PfKe1nc44TKWMp7TjrxLPVE9BRyf/Gcj3LRGTcE0NPVv95g9vkCUxE5CcRWZJQkEtF5GBAvZl6SiphEJH7A4Kc4CkRac9QR4eIPB1RT+5LFqmu5czH/k3lYjfmWs5OzEbeL5hjJ9Mxi+6LMNdyFkT6XQB8H1mmhtQ33F6hHhc7Da8D16ZyVsTVv7nAu5S3PjwIXEaCXjKZInb8BjCnClz3DlLwBeZ+wBwSiwLF3rv+GrMP1QI8TOTescIh4LGKzwuIuDQRS5HXizVWAddgBlbXJphgDin3Yk6mv1Z4ZJOohzD/C5r/20GhKYxCUxiFpjAKTWEU/gG+0IFZP6ybdQAAAABJRU5ErkJggg==" };
    });
    return d;
}

static UIImage *DKInsMenuIconForTitle(NSString *title) {
    NSString *b64 = nil;
    for (NSString *key in DKInsMenuIconB64()) {
        if ([title hasPrefix:key]) { b64 = DKInsMenuIconB64()[key]; break; }
    }
    if (!b64) return nil;   // 未知项走原生图标
    NSData *data = [[NSData alloc] initWithBase64EncodedString:b64 options:0];
    return data ? [UIImage imageWithData:data scale:3.0] : nil;
}

static NSInteger DKInsMenuOrderForTitle(NSString *title) {
    NSArray<NSString *> *order = @[@"举报", @"拉黑", @"特别关注", @"不让", @"不看",
                                   @"移除粉丝", @"取消关注", @"分享名片", @"联系客服",
                                   @"发私信", @"设置备注", @"设置分组", @"加朋友", @"关注"];
    for (NSInteger i = 0; i < (NSInteger)order.count; i++)
        if ([title hasPrefix:order[i]]) return i;
    return 50;
}

// 扫原生菜单：返回项数组（title/cell/disabled/order/seq），并带出抖音号
static NSArray<NSDictionary *> *DKInsCollectMenuItems(UIView *root, NSString **outDouyinID) {
    NSMutableArray<NSDictionary *> *items = [NSMutableArray array];
    NSMutableSet<UIView *> *seenCells = [NSMutableSet set];
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:root];
    NSInteger seq = 0;
    while (queue.count > 0) {
        UIView *cur = queue.firstObject; [queue removeObjectAtIndex:0];
        if ([cur isKindOfClass:UILabel.class]) {
            NSString *raw = ((UILabel *)cur).text ?: @"";
            NSString *title = DKInsMoreMenuNormTitle(raw);
            if (outDouyinID && !*outDouyinID && [raw containsString:@"抖音号"]) {
                NSRange colon = [raw rangeOfString:@":"];
                if (colon.location == NSNotFound) colon = [raw rangeOfString:@"："];
                if (colon.location != NSNotFound)
                    *outDouyinID = [[raw substringFromIndex:colon.location + 1]
                        stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            }
            // 菜单项标签必在原生菜单 cell 内；副标题（长文案）不算项
            UIView *cell = nil;
            for (UIView *v = cur.superview; v && v != root; v = v.superview) {
                NSString *cls = NSStringFromClass(v.class);
                if ([cls isEqualToString:@"AWEProfileMenuHorizontalCollectionViewCell"] ||
                    [cls isEqualToString:@"AWEProfileMenuCollectionViewCell"]) { cell = v; break; }
            }
            if (cell && title.length > 0 && title.length <= 8 &&
                ![seenCells containsObject:cell]) {
                [seenCells addObject:cell];
                // 禁用态：cell 子树任一容器 alpha<0.6（探针实测加朋友为 0.34）
                BOOL disabled = NO;
                NSMutableArray<UIView *> *sub = [NSMutableArray arrayWithObject:cell];
                while (sub.count > 0 && !disabled) {
                    UIView *s = sub.firstObject; [sub removeObjectAtIndex:0];
                    if (s != cell && ![s isKindOfClass:UILabel.class] && s.alpha < 0.6 && CGRectGetHeight(s.bounds) > 20.0) disabled = YES;
                    if ([s isKindOfClass:UILabel.class] &&
                        [((UILabel *)s).text containsString:@"无法添加"]) disabled = YES;
                    [sub addObjectsFromArray:s.subviews];
                }
                NSNumber *switchOn = nil;
                NSMutableArray<UIView *> *sub2 = [NSMutableArray arrayWithObject:cell];
                while (sub2.count > 0 && !switchOn) {
                    UIView *s2 = sub2.firstObject; [sub2 removeObjectAtIndex:0];
                    if ([s2 isKindOfClass:UISwitch.class])
                        switchOn = @(((UISwitch *)s2).isOn);
                    [sub2 addObjectsFromArray:s2.subviews];
                }
                NSMutableDictionary *entry = [@{ @"title": title, @"cell": cell,
                                    @"disabled": @(disabled),
                                    @"order": @(DKInsMenuOrderForTitle(title)),
                                    @"seq": @(seq++) } mutableCopy];
                if (switchOn) entry[@"switchOn"] = switchOn;
                NSMutableArray<UIView *> *sub4 = [NSMutableArray arrayWithObject:cell];
                while (sub4.count > 0) {
                    UIView *s4 = sub4.firstObject; [sub4 removeObjectAtIndex:0];
                    if ([s4 isKindOfClass:UISwitch.class]) { entry[@"nativeSwitch"] = s4; break; }
                    [sub4 addObjectsFromArray:s4.subviews];
                }
                // 原生 cell 里的图标（未知项用它，不拿 ⓘ 糊弄）
                UIImage *nativeIcon = nil; CGFloat bestArea = 0;
                NSMutableArray<UIView *> *sub3 = [NSMutableArray arrayWithObject:cell];
                while (sub3.count > 0) {
                    UIView *s3 = sub3.firstObject; [sub3 removeObjectAtIndex:0];
                    if ([s3 isKindOfClass:UIImageView.class] && ((UIImageView *)s3).image) {
                        CGFloat area = CGRectGetWidth(s3.bounds) * CGRectGetHeight(s3.bounds);
                        if (area > bestArea) { bestArea = area; nativeIcon = ((UIImageView *)s3).image; }
                    }
                    [sub3 addObjectsFromArray:s3.subviews];
                }
                if (nativeIcon) entry[@"nativeIcon"] = nativeIcon;
                [items addObject:entry];
            }
        }
        if (queue.count < 900) [queue addObjectsFromArray:cur.subviews];
    }
    [items sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSComparisonResult c = [a[@"order"] compare:b[@"order"]];
        return c != NSOrderedSame ? c : [a[@"seq"] compare:b[@"seq"]];
    }];
    return items;
}

@interface DKInsMoreMenuOverlay : UIView <UIGestureRecognizerDelegate>
@property (nonatomic, weak) UIViewController *nativeVC;
@property (nonatomic, strong) NSArray<NSDictionary *> *items;
@property (nonatomic, copy) NSString *douyinID;
@end
@implementation DKInsMoreMenuOverlay
- (void)dk_restoreNative {
    self.nativeVC.view.alpha = 1.0;
    self.nativeVC.view.userInteractionEnabled = YES;
}
- (void)dk_dismissAll {
    UIViewController *vc = self.nativeVC;
    [self removeFromSuperview];
    [vc dismissViewControllerAnimated:NO completion:^{ [self dk_restoreNative]; }];
    if (!vc) [self dk_restoreNative];
}
- (void)dk_backgroundTapped { [self dk_dismissAll]; }
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gr shouldReceiveTouch:(UITouch *)touch {
    return touch.view == self;
}
- (void)dk_rowTapped:(UIButton *)sender {
    NSInteger idx = [objc_getAssociatedObject(sender, @selector(dk_rowTapped:)) integerValue];
    NSDictionary *item = self.items[idx];
    NSString *title = item[@"title"];
    UIViewController *vc = self.nativeVC;
    if (item[@"nativeSwitch"]) {
        UISwitch *ns = item[@"nativeSwitch"];
        [ns setOn:!ns.isOn animated:NO];
        [ns sendActionsForControlEvents:UIControlEventValueChanged];
        // 同步自绘开关，保持菜单打开
        for (UIView *sub in sender.subviews)
            if ([sub isKindOfClass:UISwitch.class])
                [(UISwitch *)sub setOn:ns.isOn animated:YES];
        return;
    }
    [self removeFromSuperview];
    if ([title isEqualToString:@"复制抖音号"]) {
        BOOL ok = self.douyinID.length > 0;
        if (ok) UIPasteboard.generalPasteboard.string = self.douyinID;
        UIView *host = vc.presentingViewController.view ?: vc.view;
        [vc dismissViewControllerAnimated:NO completion:^{
            [self dk_restoreNative];
            // 复制反馈 toast（之前无反馈，用户以为没反应）
            UILabel *toast = [[UILabel alloc] initWithFrame:CGRectZero];
            toast.text = ok ? @"已复制抖音号" : @"未取到抖音号";
            toast.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightMedium];
            toast.textColor = UIColor.whiteColor;
            toast.textAlignment = NSTextAlignmentCenter;
            toast.backgroundColor = [UIColor colorWithWhite:0.12 alpha:0.92];
            toast.layer.cornerRadius = 10.0;
            toast.clipsToBounds = YES;
            [toast sizeToFit];
            CGRect tf = toast.frame;
            tf.size.width += 28.0; tf.size.height = 38.0;
            tf.origin.x = (CGRectGetWidth(host.bounds) - tf.size.width) * 0.5;
            tf.origin.y = CGRectGetHeight(host.bounds) - 140.0;
            toast.frame = tf;
            toast.alpha = 0.0;
            [host addSubview:toast];
            [UIView animateWithDuration:0.2 animations:^{ toast.alpha = 1.0; } completion:^(__unused BOOL f) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{
                    [UIView animateWithDuration:0.25 animations:^{ toast.alpha = 0.0; }
                                     completion:^(__unused BOOL f2) { [toast removeFromSuperview]; }];
                });
            }];
        }];
        return;
    }
    // 转发到探针证明的路径：内层 collectionView 的 delegate（容器 cell）
    UIView *cell = item[@"cell"];
    UICollectionView *cv = nil;
    for (UIView *a = cell.superview; a; a = a.superview)
        if ([a isKindOfClass:UICollectionView.class]) { cv = (UICollectionView *)a; break; }
    NSIndexPath *ip = (cv && [cell isKindOfClass:UICollectionViewCell.class])
        ? [cv indexPathForCell:(UICollectionViewCell *)cell] : nil;
    BOOL fired = NO;
    if (cv && ip && [cv.delegate respondsToSelector:@selector(collectionView:didSelectItemAtIndexPath:)]) {
        [cv selectItemAtIndexPath:ip animated:NO scrollPosition:UICollectionViewScrollPositionNone];
        [cv.delegate collectionView:cv didSelectItemAtIndexPath:ip];
        fired = YES;
    }
    if ([[NSUserDefaults standardUserDefaults] boolForKey:@"DYKillerInsMoreMenuDebug"])
        NSLog(@"[DYKiller ins8] more-menu tap %@ fired=%d cv=%@ ip=%@", title, fired, cv, ip);
    // 兜底：原生动作若只是 toast/改状态（如关注），菜单还留着就收掉；
    // 若原生又呈现了新页（举报流程等），恢复原生 view 可见，返回时不空白。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.8 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (!vc.presentingViewController) { [self dk_restoreNative]; return; }
        if (vc.presentedViewController) { [self dk_restoreNative]; return; }
        [vc dismissViewControllerAnimated:NO completion:^{ [self dk_restoreNative]; }];
    });
}
@end

static BOOL DKInsTakeoverMoreMenu(UIViewController *menuVC) {
    UIView *root = menuVC.view;
    if (objc_getAssociatedObject(root, &kDKInsMoreMenuOverlayKey)) return YES;
    NSString *douyinID = nil;
    NSMutableArray<NSDictionary *> *items =
        [DKInsCollectMenuItems(root, &douyinID) mutableCopy];
    if (items.count < 3) return NO;
    if (douyinID.length > 0)
        [items addObject:@{ @"title": @"复制抖音号", @"disabled": @NO }];
    UIWindow *window = root.window;
    if (!window) return NO;

    DKInsMoreMenuOverlay *overlay = [[DKInsMoreMenuOverlay alloc] initWithFrame:window.bounds];
    overlay.nativeVC = menuVC;
    overlay.items = items;
    overlay.douyinID = douyinID;
    overlay.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.25];
    UITapGestureRecognizer *bgTap = [[UITapGestureRecognizer alloc]
        initWithTarget:overlay action:@selector(dk_backgroundTapped)];
    bgTap.cancelsTouchesInView = NO;
    bgTap.delegate = overlay;
    [overlay addGestureRecognizer:bgTap];

    // 参考图实测比例：宽42.6%屏宽、右距60pt、顶109pt、行高56、图标19、字号17
    CGFloat screenW = CGRectGetWidth(window.bounds);
    CGFloat cardW = floor(screenW * 0.426), rowH = 56.0;
    CGFloat cardH = rowH * items.count + 16.0;
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake(
        screenW - cardW - 60.0, 109.0, cardW, cardH)];
    card.layer.cornerRadius = 28.0;
    card.layer.masksToBounds = YES;
    // 更多菜单样式：0 原生实色 / 1 液态玻璃 / 2 模糊玻璃（默认，与资料弹窗同款）
    NSNumber *styleNum = [[NSUserDefaults standardUserDefaults] objectForKey:DKKeyInsMoreMenuStyle];
    NSInteger menuStyle = styleNum ? styleNum.integerValue : 2;
    if (menuStyle == 0) {
        card.backgroundColor = [UIColor colorWithWhite:0.13 alpha:1.0];
    } else {
        UIVisualEffect *effect = nil;
        if (@available(iOS 26.0, *)) {
            if (NSClassFromString(@"UIGlassEffect")) {
                UIGlassEffect *glass = [UIGlassEffect effectWithStyle:
                    menuStyle == 1 ? UIGlassEffectStyleClear : UIGlassEffectStyleRegular];
                glass.tintColor = menuStyle == 1
                    ? [UIColor colorWithWhite:0.0 alpha:0.30] : nil;
                glass.interactive = YES;
                effect = glass;
            }
        }
        if (!effect)
            effect = [UIBlurEffect effectWithStyle:menuStyle == 1
                ? UIBlurEffectStyleSystemUltraThinMaterialDark
                : UIBlurEffectStyleSystemMaterialDark];
        UIVisualEffectView *blur = [[UIVisualEffectView alloc] initWithEffect:effect];
        blur.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
        blur.frame = card.bounds;
        blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        blur.userInteractionEnabled = NO;
        [card addSubview:blur];
    }

    CGFloat y = 8.0;
    for (NSInteger i = 0; i < (NSInteger)items.count; i++) {
        NSDictionary *d = items[i];
        NSString *title = d[@"title"];
        BOOL isReport = [title hasPrefix:@"举报"] || [title hasPrefix:@"移除粉丝"] || [title hasPrefix:@"取消关注"];
        BOOL disabled = [d[@"disabled"] boolValue];
        UIColor *ink = isReport ? [UIColor colorWithRed:1.0 green:0.23 blue:0.35 alpha:1.0]
                                : UIColor.whiteColor;
        if (disabled) ink = [ink colorWithAlphaComponent:0.35];
        UIButton *row = [UIButton buttonWithType:UIButtonTypeCustom];
        row.frame = CGRectMake(0, y, cardW, rowH);
        UIImage *iconImg = DKInsMenuIconForTitle(title);
        if (!iconImg && d[@"nativeIcon"])
            iconImg = [d[@"nativeIcon"] imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
        UIImageView *iconView = [[UIImageView alloc] initWithImage:iconImg];
        iconView.tintColor = ink;
        iconView.contentMode = UIViewContentModeScaleAspectFit;
        iconView.frame = CGRectMake(23.0, (rowH - 19.0) * 0.5, 19.0, 19.0);
        iconView.alpha = disabled ? 0.35 : 1.0;
        iconView.userInteractionEnabled = NO;
        [row addSubview:iconView];
        UILabel *label = [[UILabel alloc] initWithFrame:CGRectMake(58.0, 0, cardW - 66.0, rowH)];
        label.text = title;
        label.font = [UIFont systemFontOfSize:17.0];
        label.textColor = ink;
        label.userInteractionEnabled = NO;
        [row addSubview:label];
        if (d[@"switchOn"]) {
            UISwitch *sw = [[UISwitch alloc] initWithFrame:CGRectZero];
            sw.on = [d[@"switchOn"] boolValue];
            sw.userInteractionEnabled = NO;
            sw.transform = CGAffineTransformMakeScale(0.8, 0.8);
            sw.frame = CGRectMake(cardW - 58.0, (rowH - 28.0) * 0.5, 50.0, 28.0);
            [row addSubview:sw];
        }
        row.enabled = !disabled;
        objc_setAssociatedObject(row, @selector(dk_rowTapped:), @(i),
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [row addTarget:overlay action:@selector(dk_rowTapped:)
              forControlEvents:UIControlEventTouchUpInside];
        [card addSubview:row];
        y += rowH;
    }
    [overlay addSubview:card];
    [window addSubview:overlay];
    objc_setAssociatedObject(root, &kDKInsMoreMenuOverlayKey, overlay,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return YES;
}

static void DKInsStyleProfileMoreMenu(UIView *popover, NSString *entry,
                                      UIViewController *presented,
                                      UIViewController *presenter) {
    if (!popover || !DKInstagramProfileUIActive()) return;
    if (!popover.window) return;
    // 探针继续记录（诊断用，只写日志不拦截）；正式接管只认原生菜单 VC 本人
    (void)popover; (void)entry; (void)presented; (void)presenter;
    if (presented &&
        [NSStringFromClass(presented.class) isEqualToString:@"AWEProfileMoreMenuViewController"]) {
        presented.view.alpha = 0.0;
        presented.view.userInteractionEnabled = NO;
        if (!DKInsTakeoverMoreMenu(presented)) {
            presented.view.alpha = 1.0;
            presented.view.userInteractionEnabled = YES;
        }
    }
}

@interface DKInsDUXPopover : UIView
@property (nonatomic, strong) UIView *target;
@end

%group DKInsProfilePopoverTargetHooks
%hook DKInsDUXPopover
- (void)layoutSubviews {
    %orig;
    DKInsStyleProfileMoreMenu((UIView *)self, @"popoverLayout", nil, nil);
}
- (void)didMoveToWindow {
    %orig;
    if (((UIView *)self).window) {
        dispatch_async(dispatch_get_main_queue(), ^{
            DKInsStyleProfileMoreMenu((UIView *)self, @"popoverDidMoveToWindow", nil, nil);
        });
    }
}
- (void)setTarget:(UIView *)target {
    if (target && DKInstagramProfileUIActive()) {
        Class itemCls = NSClassFromString(@"AWERLSegmentItemView");
        for (UIView *cur = target; cur; cur = cur.superview) {
            if ((itemCls && [cur isKindOfClass:itemCls]) || [NSStringFromClass(cur.class) containsString:@"AWERLSegmentItemView"]) {
                UIImageView *iconOverlay = objc_getAssociatedObject(cur, &kDKInsProfTabIconKey);
                if (iconOverlay && iconOverlay.superview == cur) {
                    DKInsCenterHiddenSegmentItemAnchors(cur, iconOverlay);
                    %orig(cur);
                    return;
                }
                break;
            }
        }
    }
    %orig(target);
}
%end
%end

// ins4：他人主页「···」菜单未必是 DUXPopover（DYveil 只用它做排序小气泡）。
// 多入口扫描：任何 VC 被 present、DUXContentSheet 呈现时都扫一遍菜单文字，
// 命中 >=3 项才套样式；INS 主页关时直接返回，零副作用。
@interface DKInsDUXContentSheet : UIViewController
@end

%group DKInsProfileMoreMenuPresentHooks
%hook UIViewController
- (void)presentViewController:(UIViewController *)vc animated:(BOOL)animated completion:(void (^)(void))completion {
    // ins8：原生更多菜单呈现前先藏住其 view，杜绝原生 sheet 一闪而过；
    // 呈现完成后扫原生项建自绘卡，扫不到就恢复原生菜单。
    if (vc && DKInstagramProfileUIActive() &&
        [NSStringFromClass(vc.class) isEqualToString:@"AWEProfileMoreMenuViewController"]) {
        vc.view.alpha = 0.0;
        vc.view.userInteractionEnabled = NO;
        __weak UIViewController *weakVC = vc;
        __weak UIViewController *weakSelf = self;
        void (^wrapped)(void) = ^{
            if (completion) completion();
            UIViewController *menuVC = weakVC;
            if (!menuVC) return;
            (void)weakSelf;
            if (!DKInsTakeoverMoreMenu(menuVC)) {
                menuVC.view.alpha = 1.0;
                menuVC.view.userInteractionEnabled = YES;
            }
        };
        %orig(vc, animated, wrapped);
        return;
    }
    %orig;
}
%end
%end

%group DKInsProfileMoreMenuSheetHooks
%hook DKInsDUXContentSheet
- (void)viewWillAppear:(BOOL)animated {
    %orig;
    if (DKInstagramProfileUIActive())
        DKInsStyleProfileMoreMenu(((UIViewController *)self).view, @"sheetWillAppear", (UIViewController *)self, nil);
}
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    if (DKInstagramProfileUIActive())
        DKInsStyleProfileMoreMenu(((UIViewController *)self).view, @"sheetDidAppear", (UIViewController *)self, nil);
}
- (void)viewDidLayoutSubviews {
    %orig;
    if (DKInstagramProfileUIActive())
        DKInsStyleProfileMoreMenu(((UIViewController *)self).view, @"sheetLayout", (UIViewController *)self, nil);
}
%end
%end

@interface DKProfRefreshFooterTarget : UIView
- (void)placeSubviews;
- (void)p_updateLabel;
- (void)setState:(long long)state;
- (void)forceUpdateUI;
@end

%group DKInsProfileRefreshFooterHooks
%hook DKProfRefreshFooterTarget
- (void)placeSubviews {
    %orig;
    DKInsProfSuppressNoMoreFooter((UIView *)self);
}
- (void)p_updateLabel {
    %orig;
    DKInsProfSuppressNoMoreFooter((UIView *)self);
}
- (void)setState:(long long)state {
    %orig;
    DKInsProfSuppressNoMoreFooter((UIView *)self);
}
- (void)forceUpdateUI {
    %orig;
    DKInsProfSuppressNoMoreFooter((UIView *)self);
}
- (void)didMoveToSuperview {
    %orig;
    UIView *v = (UIView *)self;
    if (v.superview) DKInsProfSuppressNoMoreFooter(v);
}
%end
%end

%ctor {
    %init;
    if (NSClassFromString(@"AWEProfileNavigationPlatformV2DualContainerView")) {
        %init(DKInsProfilePlatformNavigationHooks);
    }
    if (NSClassFromString(@"AWEProfileHeaderContainerViewController")) {
        %init(DKInsProfileHeaderHooks);
    }
    Class bannerClass = NSClassFromString(@"AWEProfileNormalBannerView");
    if (bannerClass) {
        %init(DKInsProfileBannerHooks);
        NSMethodSignature *scroll = [bannerClass instanceMethodSignatureForSelector:@selector(scrollViewDidScrollWithOffset:)];
        NSMethodSignature *end = [bannerClass instanceMethodSignatureForSelector:@selector(scrollViewDidEndDragingWithOffset:)];
        if (scroll.numberOfArguments == 3 && end.numberOfArguments == 3
            && strcmp([scroll getArgumentTypeAtIndex:2], @encode(CGPoint)) == 0
            && strcmp([end getArgumentTypeAtIndex:2], @encode(CGPoint)) == 0) {
            %init(DKInsProfileBannerScrollHooks);
        }
    }
    if (NSClassFromString(@"AWEUserHomeViewControllerV2")) {
        %init(DKInsProfileHomeHooks);
    }
    if (NSClassFromString(@"AWEUserDetailViewControllerV2")) {
        %init(DKInsProfileDetailHooks);
    }
    Class tabListCls = NSClassFromString(@"AWERLTabListViewController");
    if (tabListCls) {
        %init(DKInsProfileTabListHooks);
        if ([tabListCls instancesRespondToSelector:NSSelectorFromString(@"pageViewController:didAddViewController:atIndex:")]
            && [tabListCls instancesRespondToSelector:NSSelectorFromString(@"pageViewController:didSelectIndex:hasRedDotWhenSwitched:actionType:")]
            && [tabListCls instancesRespondToSelector:NSSelectorFromString(@"replaceViewController:atIndex:")]) {
            %init(DKInsProfileTabListChildPageHooks);
        }
    }
    %init(DKInsProfileListDarkSurfaceHooks);
    Class segViewCls = NSClassFromString(@"AWERLSegmentView");
    if (segViewCls) {
        %init(DKInsProfileSegmentViewHooks);
        if ([segViewCls instancesRespondToSelector:NSSelectorFromString(@"__updateIndicator:right:percent:")]
            && [segViewCls instancesRespondToSelector:NSSelectorFromString(@"__updateIndicatorToIndex:animated:")]
            && [segViewCls instancesRespondToSelector:NSSelectorFromString(@"updateScrollProgress:")]
            && [segViewCls instancesRespondToSelector:@selector(setSelectedIndex:)]
            && [segViewCls instancesRespondToSelector:@selector(setSelectedIndex:animated:)]
            && [segViewCls instancesRespondToSelector:@selector(scrollViewDidScroll:)]) {
            %init(DKInsProfileSegmentRealtimeHooks);
        }
    }
    Class pageVCCls = NSClassFromString(@"AWERLPageViewController");
    if (pageVCCls && [pageVCCls instancesRespondToSelector:@selector(scrollViewDidScroll:)]
        && [pageVCCls instancesRespondToSelector:@selector(scrollViewDidEndDecelerating:)]
        && [pageVCCls instancesRespondToSelector:@selector(scrollViewDidEndScrollingAnimation:)]) {
        %init(DKInsProfilePageScrollHooks);
    }
    if (NSClassFromString(@"AWERLSegmentItemView")) {
        %init(DKInsProfileSegmentHooks);
    }
    %init(DKInsProfileMoreMenuPresentHooks);
    Class duxSheetCls = NSClassFromString(@"DUXContentSheet");
    if (duxSheetCls) {
        %init(DKInsProfileMoreMenuSheetHooks, DKInsDUXContentSheet = duxSheetCls);
    }
    Class duxPopoverCls = NSClassFromString(@"DUXPopover");
    if (duxPopoverCls && [duxPopoverCls instancesRespondToSelector:NSSelectorFromString(@"setTarget:")]) {
        %init(DKInsProfilePopoverTargetHooks, DKInsDUXPopover = duxPopoverCls);
    }
    if (NSClassFromString(@"AWERLTabListTopView")) {
        %init(DKInsProfileTabTopViewHooks);
    }
    Class innerMyHdrCls = NSClassFromString(@"AWEProfileHeaderMyProfileViewController");
    if (innerMyHdrCls && [innerMyHdrCls instancesRespondToSelector:NSSelectorFromString(@"configWithContext:user:useCache:")]) {
        %init(DKInsProfileInnerHeaderChildHooks);
    }
    Class statV2Cls = NSClassFromString(@"AWEProfileSocialStatisticViewV2");
    if (statV2Cls
        && [statV2Cls instancesRespondToSelector:NSSelectorFromString(@"applyCountTexts:")]
        && [statV2Cls instancesRespondToSelector:NSSelectorFromString(@"setupWithItems:style:initialCountTexts:skipCountTextRefreshOnReuse:")]) {
        %init(DKInsProfileSocialStatHooks);
    }
    Class detailV2Cls = NSClassFromString(@"AWEUserDetailViewControllerV2");
    if (detailV2Cls && [detailV2Cls instancesRespondToSelector:NSSelectorFromString(@"p_refreshWithUser:shouldRefreshTab:")]) {
        %init(DKInsProfileDetailRefreshUserHooks);
    }
    Class dcFeedCls = NSClassFromString(@"AWEDCFeedListViewController");
    if (dcFeedCls
        && [dcFeedCls instancesRespondToSelector:NSSelectorFromString(@"collectionViewBackgroundColor")]
        && [dcFeedCls instancesRespondToSelector:NSSelectorFromString(@"currentTopGradientViewColor")]
        && [dcFeedCls instancesRespondToSelector:NSSelectorFromString(@"currentContainerViewBackgroundColor")]) {
        %init(DKInsProfileDCFeedColorHooks, DKProfDCFeedHookTarget = dcFeedCls);
    }
    Class postWorkCls = NSClassFromString(@"AWEPostWorkViewControllerV2");
    if (postWorkCls && [postWorkCls instancesRespondToSelector:NSSelectorFromString(@"updateBackgroundColor")]) {
        %init(DKInsProfilePostWorkBgHooks, DKProfPostWorkHookTarget = postWorkCls);
    }
    Class refreshFooterCls = NSClassFromString(@"AWEFeedRefreshFooter");
    if (refreshFooterCls && [refreshFooterCls instancesRespondToSelector:NSSelectorFromString(@"placeSubviews")]) {
        %init(DKInsProfileRefreshFooterHooks, DKProfRefreshFooterTarget = refreshFooterCls);
    }
    [NSNotificationCenter.defaultCenter addObserverForName:DKInstagramSelfNoteDidChangeNotification
                                                    object:nil
                                                     queue:NSOperationQueue.mainQueue
                                                usingBlock:^(__unused NSNotification *n) {
        if (DKInstagramProfileUIActive()) DKInstagramProfileRefresh();
    }];
}
