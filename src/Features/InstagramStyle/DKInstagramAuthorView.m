//
//  DKInstagramAuthorView.m
//  DYKiller / DYveil
//
//  Instagram Reels 风格左下角作者信息区实现：
//   - 真实头像 + 作者名 + 关注/取消关注按钮；
//   - 默认单行视频描述，超长时行尾内联浅色「 ...」；点击文案在播放页原地展开多行全文（最多 220pt），再次点击收起；
//   - 音乐与拍同款统一由右侧「=」按钮进入，视频画面上不再显示音乐行。
//

#import "DKInstagramAuthorView.h"
#import "DKKeys.h"
#import "DKPrompt.h"
#import "DKPublishFormat.h"
#import "DKUtils.h"
#import "DKInstagramHDR.h"
#import "DKTabBarIconDraw.h"

#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <math.h>

// 文案中 #话题 / @提及 的强调色（默认 DYins 浅蓝 #1B84C1 / 亮版 #4FA3FF，可由设置读取；未设置时使用浅蓝）
static UIColor *DKInsCaptionTagColor(void) {
    NSString *hex = [[NSUserDefaults standardUserDefaults] stringForKey:@"DYKillerInsCaptionTagColorHex"];
    if (hex.length == 0) hex = @"#4FA3FF";
    hex = [hex stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    hex = [hex stringByReplacingOccurrencesOfString:@"#" withString:@""];
    if (hex.length == 8) hex = [hex substringFromIndex:2]; // #AARRGGBB -> RRGGBB
    if (hex.length == 3) {
        unichar c0 = [hex characterAtIndex:0], c1 = [hex characterAtIndex:1], c2 = [hex characterAtIndex:2];
        hex = [NSString stringWithFormat:@"%C%C%C%C%C%C", c0, c0, c1, c1, c2, c2];
    }
    unsigned int rgb = 0;
    if (hex.length != 6) return [UIColor colorWithRed:0.31 green:0.64 blue:1.0 alpha:1.0];
    NSScanner *sc = [NSScanner scannerWithString:hex];
    if (![sc scanHexInt:&rgb]) return [UIColor colorWithRed:0.31 green:0.64 blue:1.0 alpha:1.0];
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0
                           alpha:1.0];
}

static NSAttributedString *DKInsCaptionAttributedString(NSString *text, UIFont *font, UIColor *baseColor, UIColor *tagColor,
                                                       NSArray<NSValue *> *tagRanges, BOOL allowRegexFallback) {
    if (text.length == 0) return [[NSAttributedString alloc] initWithString:@"" attributes:@{ NSFontAttributeName: font, NSForegroundColorAttributeName: baseColor }];
    NSMutableAttributedString *attr = [[NSMutableAttributedString alloc] initWithString:text attributes:@{ NSFontAttributeName: font, NSForegroundColorAttributeName: baseColor }];
    if (!tagColor) return attr;
    // 优先用作品 textExtra 给出的真实标签范围：只有真正的 #话题 / @提及 才上色。
    // （正则会把 #/@ 之后直到空白的整段普通文案当成标签，导致整句文案跟着变蓝。）
    BOOL usedRanges = NO;
    for (NSValue *value in tagRanges) {
        NSRange r = value.rangeValue;
        if (r.location == NSNotFound || r.length == 0 || r.location >= text.length) continue;
        NSUInteger len = MIN(r.length, text.length - r.location);
        if (len == 0) continue;
        [attr addAttribute:NSForegroundColorAttributeName value:tagColor range:NSMakeRange(r.location, len)];
        usedRanges = YES;
    }
    // 已经有权威范围（作品 textExtra / 话题列表 / 原生富文本）时绝不再退回正则：
    // 折叠换行后标签被截掉时也不能把剩余正文当成标签染色。
    if (usedRanges || !allowRegexFallback) return attr;
    NSError *err = nil;
    NSRegularExpression *re = [NSRegularExpression regularExpressionWithPattern:@"[#@][^\\s#@，。！？；：、,.!?;:…]+" options:0 error:&err];
    if (re) {
        [re enumerateMatchesInString:text options:0 range:NSMakeRange(0, text.length) usingBlock:^(NSTextCheckingResult *m, __unused NSMatchingFlags flags, __unused BOOL *stop) {
            // 没有 textExtra 时才用正则：过长的「标签」（多半是整句普通文案）不上色，避免整条文案变蓝。
            if (m.range.location != NSNotFound && m.range.length > 0 && m.range.length <= 30) {
                [attr addAttribute:NSForegroundColorAttributeName value:tagColor range:m.range];
            }
        }];
    }
    return attr;
}

static char kDKInsAvatarLoadTokenKey;

static const CGFloat kDKInsAvatarSize = 34.0;
static const CGFloat kDKInsRowGap = 7.0;

static const char *const kDKInsMusicNotePath =
    "M9.2 18.2 A2.6 2.2 0 1 1 6.6 16.0 C7.5 16.0 8.3 16.3 8.8 16.8 V6.4 L19.0 4.4 V15.2 "
    "A2.6 2.2 0 1 1 16.4 13.0 C17.3 13.0 18.1 13.3 18.6 13.8 V7.7 L9.8 9.4 V18.2 Z";

static NSCache<NSString *, UIImage *> *DKInsAvatarImageCache(void) {
    static NSCache<NSString *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [[NSCache alloc] init];
        cache.countLimit = 480;
    });
    return cache;
}

static NSString *DKInsAvatarUIDCacheKey(NSString *authorUID) {
    return authorUID.length > 0 ? [@"uid:" stringByAppendingString:authorUID] : nil;
}

// 记录 UID 缓存对应的主 URL：模型给出新 URL 时不能继续命中旧 UID 缓存，否则头像永远不刷新。
static NSMutableDictionary<NSString *, NSString *> *DKInsAvatarUIDURLMap(void) {
    static NSMutableDictionary<NSString *, NSString *> *map;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ map = [NSMutableDictionary dictionary]; });
    return map;
}

static UIImage *DKInsPrepareDecodedAvatarImage(UIImage *raw) {
    if (!raw) return nil;
    if (@available(iOS 15.0, *)) {
        UIImage *prepared = [raw imageByPreparingForDisplay];
        if (prepared) return prepared;
    }
    return raw;
}

UIImage *DKInsCachedAvatarImage(NSString *urlString) {
    if (urlString.length == 0) return nil;
    return [DKInsAvatarImageCache() objectForKey:urlString];
}

UIImage *DKInsCachedAvatarImageForCandidates(NSArray<NSString *> *urlStrings, NSString *authorUID) {
    NSCache<NSString *, UIImage *> *cache = DKInsAvatarImageCache();
    NSMutableArray<NSString *> *validURLs = [NSMutableArray array];
    for (NSString *u in urlStrings) {
        if ([u isKindOfClass:NSString.class] && u.length > 0) {
            [validURLs addObject:u];
            UIImage *hit = [cache objectForKey:u];
            if (hit) return hit;
        }
    }
    NSString *uidKey = DKInsAvatarUIDCacheKey(authorUID);
    if (uidKey) {
        UIImage *hit = [cache objectForKey:uidKey];
        if (hit) {
            if (validURLs.count == 0) return hit;
            // 只有 UID 缓存记录的 URL 与当前候选一致时才复用；新 URL 必须重新拉取，避免旧头像锁死。
            NSString *mapped = nil;
            @synchronized (DKInsAvatarUIDURLMap()) { mapped = DKInsAvatarUIDURLMap()[authorUID]; }
            if (mapped.length && [validURLs containsObject:mapped]) return hit;
        }
    }
    return nil;
}

void DKInsStoreAvatarImage(UIImage *image, NSString *urlString) {
    if (!image || urlString.length == 0) return;
    [DKInsAvatarImageCache() setObject:image forKey:urlString];
}

void DKInsStoreAvatarImageForCandidates(UIImage *image, NSArray<NSString *> *urlStrings, NSString *authorUID) {
    if (!image) return;
    NSCache<NSString *, UIImage *> *cache = DKInsAvatarImageCache();
    for (NSString *u in urlStrings) {
        if ([u isKindOfClass:NSString.class] && u.length > 0) {
            [cache setObject:image forKey:u];
        }
    }
    NSString *uidKey = DKInsAvatarUIDCacheKey(authorUID);
    if (uidKey) {
        [cache setObject:image forKey:uidKey];
        NSString *primary = nil;
        for (NSString *u in urlStrings) {
            if ([u isKindOfClass:NSString.class] && u.length > 0) { primary = u; break; }
        }
        if (primary.length) {
            @synchronized (DKInsAvatarUIDURLMap()) { DKInsAvatarUIDURLMap()[authorUID] = [primary copy]; }
        }
    }
}

static void DKInsCancelHostImageRequestOnView(UIImageView *iv) {
    if (!iv) return;
    SEL bdCancel = NSSelectorFromString(@"bd_cancelImageLoad");
    if ([iv respondsToSelector:bdCancel]) {
        ((void (*)(id, SEL))objc_msgSend)(iv, bdCancel);
    }
    SEL tsCancel = NSSelectorFromString(@"ts_cancelImageRequest");
    if ([iv respondsToSelector:tsCancel]) {
        ((void (*)(id, SEL))objc_msgSend)(iv, tsCancel);
    }
}

// 通过抖音原生 BDWebImage 管线加载/预解码头像（原生支持 .avis / .awebp / .heic / .webp 字节自研格式，且内存缓存同步 0ms 命中）
static BOOL DKInsLoadAvatarViaHostWebImage(UIImageView *targetView,
                                           NSArray<NSString *> *urlStrings,
                                           void (^onImage)(UIImage *img)) {
    if (!targetView || urlStrings.count == 0) return NO;
    NSMutableArray<NSURL *> *urls = [NSMutableArray arrayWithCapacity:urlStrings.count];
    for (NSString *s in urlStrings) {
        if (![s isKindOfClass:NSString.class] || s.length == 0) continue;
        NSURL *u = [NSURL URLWithString:s];
        if (u) [urls addObject:u];
    }
    if (urls.count == 0) return NO;

    SEL tsArrayCompSel = NSSelectorFromString(@"ts_setImageWithURLArray:placeholder:completion:");
    if ([targetView respondsToSelector:tsArrayCompSel]) {
        UIImage *beforeImage = targetView.image;
        void (^comp)(UIImage *, NSURL *, NSError *) = ^(UIImage *img, __unused NSURL *fromURL, __unused NSError *err) {
            // 不能拿 targetView.image 兜底：复用视图上可能还留着上一位作者/旧头像，会把旧图错写进新 URL 缓存。
            if (img) { if (onImage) onImage(img); }
            else if (onImage) onImage(nil);
        };
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [UIView performWithoutAnimation:^{
            ((void (*)(id, SEL, id, id, id))objc_msgSend)(targetView, tsArrayCompSel, urls, nil, comp);
        }];
        [targetView.layer removeAnimationForKey:@"contents"];
        [CATransaction commit];
        if (targetView.image && targetView.image != beforeImage && onImage) onImage(targetView.image);
        return YES;
    }

    SEL bdCompSel = NSSelectorFromString(@"bd_setImageWithURL:placeholder:options:completion:");
    if ([targetView respondsToSelector:bdCompSel]) {
        UIImage *beforeImage = targetView.image;
        void (^comp)(UIImage *, NSURL *, long long, long long, NSError *) =
            ^(UIImage *img, __unused NSURL *u, __unused long long from, __unused long long stage, __unused NSError *e) {
            if (img) { if (onImage) onImage(img); }
            else if (onImage) onImage(nil);
        };
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [UIView performWithoutAnimation:^{
            ((id (*)(id, SEL, id, id, long long, id))objc_msgSend)(targetView, bdCompSel, urls.firstObject, nil, 0, comp);
        }];
        [targetView.layer removeAnimationForKey:@"contents"];
        [CATransaction commit];
        if (targetView.image && targetView.image != beforeImage && onImage) onImage(targetView.image);
        return YES;
    }

    SEL bdSimpleSel = NSSelectorFromString(@"bd_setImageWithURL:");
    if ([targetView respondsToSelector:bdSimpleSel]) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [UIView performWithoutAnimation:^{
            ((id (*)(id, SEL, id))objc_msgSend)(targetView, bdSimpleSel, urls.firstObject);
        }];
        [targetView.layer removeAnimationForKey:@"contents"];
        [CATransaction commit];
        if (targetView.image && onImage) onImage(targetView.image);
        return YES;
    }
    return NO;
}

void DKInsPrewarmAvatarURLs(NSArray<NSString *> *urlStrings, NSString *authorUID) {
    if (urlStrings.count == 0) return;
    if (DKInsCachedAvatarImageForCandidates(urlStrings, authorUID)) return;

    NSString *primary = urlStrings.firstObject;
    if (![primary isKindOfClass:NSString.class] || primary.length == 0) return;

    static NSMutableSet<NSString *> *inFlight;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        inFlight = [NSMutableSet set];
    });
    @synchronized (inFlight) {
        if ([inFlight containsObject:primary]) return;
        if (inFlight.count > 64) return;
        [inFlight addObject:primary];
    }

    NSArray<NSString *> *urlsCopy = [urlStrings copy];
    NSString *uidCopy = [authorUID copy];

    if (NSThread.isMainThread) {
        static NSMutableArray<UIImageView *> *sPrewarmPool;
        static NSUInteger sCursor = 0;
        if (!sPrewarmPool) {
            sPrewarmPool = [NSMutableArray arrayWithCapacity:12];
            for (NSUInteger i = 0; i < 12; i++) {
                UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(0, 0, kDKInsAvatarSize, kDKInsAvatarSize)];
                iv.layer.actions = @{ @"contents": [NSNull null], @"opacity": [NSNull null] };
                [sPrewarmPool addObject:iv];
            }
        }
        UIImageView *slot = sPrewarmPool[sCursor % sPrewarmPool.count];
        sCursor++;
        DKInsCancelHostImageRequestOnView(slot);
        slot.image = nil;
        BOOL usedHost = DKInsLoadAvatarViaHostWebImage(slot, urlsCopy, ^(UIImage *img) {
            @synchronized (inFlight) { [inFlight removeObject:primary]; }
            if (img) {
                DKInsStoreAvatarImageForCandidates(img, urlsCopy, uidCopy);
            }
        });
        if (usedHost) {
            // 超时兜底回收 inFlight 标记，防止极端网络取消长期驻留
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(6.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                @synchronized (inFlight) { [inFlight removeObject:primary]; }
            });
            return;
        }
    }

    NSURL *url = [NSURL URLWithString:primary];
    if (!url) {
        @synchronized (inFlight) { [inFlight removeObject:primary]; }
        return;
    }
    NSURLSessionDataTask *task = [NSURLSession.sharedSession dataTaskWithURL:url
                                                           completionHandler:^(NSData *data, __unused NSURLResponse *resp, NSError *err) {
        @synchronized (inFlight) { [inFlight removeObject:primary]; }
        if (err || data.length == 0) return;
        UIImage *raw = [UIImage imageWithData:data];
        UIImage *decoded = DKInsPrepareDecodedAvatarImage(raw);
        if (decoded) {
            DKInsStoreAvatarImageForCandidates(decoded, urlsCopy, uidCopy);
        }
    }];
    [task resume];
}

void DKInsPrewarmAvatarURL(NSString *urlString) {
    if (urlString.length == 0) return;
    DKInsPrewarmAvatarURLs(@[ urlString ], nil);
}

BOOL DKInsLoadAvatarImageForView(UIImageView *targetView, NSArray<NSString *> *urlStrings, void (^onImage)(UIImage *img)) {
    return DKInsLoadAvatarViaHostWebImage(targetView, urlStrings, onImage);
}

void DKInsCancelAvatarLoadOnView(UIImageView *targetView) {
    DKInsCancelHostImageRequestOnView(targetView);
}

static void DKInsApplyTextShadow(CALayer *layer, float opacity) {
    layer.shadowColor = UIColor.blackColor.CGColor;
    layer.shadowOffset = CGSizeMake(0.0, 1.0);
    layer.shadowRadius = 2.4;
    layer.shadowOpacity = opacity;
}

static NSString *DKInsSingleLineCaption(NSString *raw, BOOL *hadNewlineOut) {
    if (hadNewlineOut) *hadNewlineOut = NO;
    if (raw.length == 0) return @"";
    NSCharacterSet *nlSet = NSCharacterSet.newlineCharacterSet;
    BOOL hasNL = ([raw rangeOfCharacterFromSet:nlSet].location != NSNotFound);
    if (hadNewlineOut) *hadNewlineOut = hasNL;
    if (!hasNL) return raw;
    NSArray<NSString *> *parts = [raw componentsSeparatedByCharactersInSet:nlSet];
    NSMutableArray<NSString *> *clean = [NSMutableArray arrayWithCapacity:parts.count];
    for (NSString *p in parts) {
        NSString *t = [p stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (t.length > 0) [clean addObject:t];
    }
    return [clean componentsJoinedByString:@" "];
}

// 将折叠文案（换行压成空格、逐行去首尾空格）的 UTF-16 范围映回原文。
static NSRange DKInsCaptionRawRange(NSString *raw, NSRange displayedRange) {
    if (displayedRange.location == NSNotFound || displayedRange.length == 0) return NSMakeRange(NSNotFound, 0);
    NSCharacterSet *newlines = NSCharacterSet.newlineCharacterSet;
    NSCharacterSet *whitespace = NSCharacterSet.whitespaceCharacterSet;
    NSMutableArray<NSNumber *> *offsets = [NSMutableArray array];
    NSUInteger cursor = 0;
    while (cursor <= raw.length) {
        NSRange search = NSMakeRange(cursor, raw.length - cursor);
        NSRange newline = [raw rangeOfCharacterFromSet:newlines options:0 range:search];
        NSUInteger end = newline.location == NSNotFound ? raw.length : newline.location;
        NSUInteger begin = cursor;
        while (begin < end && [whitespace characterIsMember:[raw characterAtIndex:begin]]) begin++;
        while (end > begin && [whitespace characterIsMember:[raw characterAtIndex:end - 1]]) end--;
        if (end > begin) {
            if (offsets.count) [offsets addObject:@(NSNotFound)]; // DKInsSingleLineCaption 合成的空格
            for (NSUInteger i = begin; i < end; i++) [offsets addObject:@(i)];
        }
        if (newline.location == NSNotFound) break;
        cursor = NSMaxRange(newline);
    }
    if (displayedRange.location >= offsets.count || displayedRange.length > offsets.count - displayedRange.location)
        return NSMakeRange(NSNotFound, 0);
    NSUInteger start = offsets[displayedRange.location].unsignedIntegerValue;
    NSUInteger last = offsets[NSMaxRange(displayedRange) - 1].unsignedIntegerValue;
    if (start == NSNotFound || last == NSNotFound || last < start) return NSMakeRange(NSNotFound, 0);
    return NSMakeRange(start, last - start + 1);
}

// INS 作者卡的文案是自绘的（原生左栈被穿透），原生「长按复制文案」装在原生行上的手势收不到这里的触摸，
// 所以在 _captionButton 上补一个长按手势，开关与文案来源同原生：DKKeyLongPressCopyDescription + 作品文案全文。
@interface DKInstagramAuthorView () <UIGestureRecognizerDelegate>
@end

@implementation DKInstagramAuthorView {
    UIButton *_avatarButton;
    UIImageView *_avatarImageView;
    UIButton *_nameButton;
    UILabel *_nameLabel;
    UILabel *_publishInfoLabel;
    UIButton *_followButton;

    UIButton *_musicButton;
    CAShapeLayer *_musicNoteLayer;
    UILabel *_musicLabel;

    UIButton *_captionButton;
    UILabel *_captionLabel;
    UILabel *_captionDotsLabel;
    UIColor *_captionBaseColor;

    NSString *_awemeID;
    NSString *_authorUID;
    NSString *_avatarURL;
    NSArray<NSString *> *_avatarURLs;
    NSURLSessionDataTask *_avatarTask;
    NSString *_authorName;
    NSString *_musicTitle;
    NSString *_captionText;
    NSInteger _followStatus;
    BOOL _isSelfAuthor;
    BOOL _expanded;
    BOOL _captionTruncated;
    BOOL _captionHadNewline;
    CGFloat _captionPrefixWidth;
    CGFloat _captionDotsWidth;
    CGFloat _lastCaptionMeasuredWidth;
    NSString *_lastCaptionMeasuredSource;
    CGFloat _cachedPreferredWidth;
    CGFloat _cachedPreferredHeight;
    BOOL _hasCachedPreferredHeight;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.clearColor;
        self.clipsToBounds = NO;
        self.semanticContentAttribute = UISemanticContentAttributeForceLeftToRight;
        _showAvatar = YES;
        _showFollowButton = YES;
        _hdrExposure = 1.48;

        // 1. 圆形头像（禁用 CALayer 隐式 contents 交叉淡入，杜绝切视频时头像闪变）
        _avatarButton = [UIButton buttonWithType:UIButtonTypeCustom];
        _avatarButton.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.22];
        _avatarButton.layer.cornerRadius = kDKInsAvatarSize * 0.5;
        _avatarButton.layer.borderWidth = 0.85;
        _avatarButton.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.32].CGColor;
        _avatarButton.clipsToBounds = YES;
        [_avatarButton addTarget:self action:@selector(handleAuthorTap) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_avatarButton];

        _avatarImageView = [[UIImageView alloc] initWithFrame:CGRectMake(0.0, 0.0, kDKInsAvatarSize, kDKInsAvatarSize)];
        _avatarImageView.contentMode = UIViewContentModeScaleAspectFill;
        _avatarImageView.clipsToBounds = YES;
        _avatarImageView.userInteractionEnabled = NO;
        _avatarImageView.layer.actions = @{
            @"contents": [NSNull null],
            @"opacity": [NSNull null],
            @"hidden": [NSNull null],
        };
        [_avatarButton addSubview:_avatarImageView];

        // 2. 作者名
        _nameButton = [UIButton buttonWithType:UIButtonTypeCustom];
        _nameButton.backgroundColor = UIColor.clearColor;
        [_nameButton addTarget:self action:@selector(handleAuthorTap) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_nameButton];

        _nameLabel = [[UILabel alloc] init];
        _nameLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightBold];
        _nameLabel.textColor = UIColor.whiteColor;
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _nameLabel.userInteractionEnabled = NO;
        DKInsApplyTextShadow(_nameLabel.layer, 0.42f);
        [_nameButton addSubview:_nameLabel];

        _publishInfoLabel = [UILabel new];
        _publishInfoLabel.numberOfLines = 2;
        _publishInfoLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _publishInfoLabel.userInteractionEnabled = NO;
        _publishInfoLabel.hidden = YES;
        [self addSubview:_publishInfoLabel];

        // 3. 关注 / 已关注 按钮（1:1 复刻图六细边透明圆角描边按钮）
        _followButton = [UIButton buttonWithType:UIButtonTypeCustom];
        _followButton.titleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
        _followButton.layer.cornerRadius = 7.5;
        if (@available(iOS 13.0, *)) {
            _followButton.layer.cornerCurve = kCACornerCurveContinuous;
        }
        _followButton.layer.borderWidth = 1.0;
        _followButton.contentEdgeInsets = UIEdgeInsetsMake(0.0, 11.0, 0.0, 11.0);
        [_followButton addTarget:self action:@selector(handleFollowTap) forControlEvents:UIControlEventTouchUpInside];
        [_followButton addTarget:self action:@selector(handleControlPressDown:)
                forControlEvents:UIControlEventTouchDown | UIControlEventTouchDragEnter];
        [_followButton addTarget:self action:@selector(handleControlPressUp:)
                forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel | UIControlEventTouchDragExit];
        [self addSubview:_followButton];

        // 4. 音乐行保留子视图以兼容旧接口，默认永久隐藏（音乐与拍同款已收口至右侧「=」菜单）
        _musicButton = [UIButton buttonWithType:UIButtonTypeCustom];
        _musicButton.backgroundColor = UIColor.clearColor;
        _musicButton.hidden = YES;
        [_musicButton addTarget:self action:@selector(handleMusicTap) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_musicButton];

        _musicNoteLayer = [CAShapeLayer layer];
        _musicNoteLayer.fillColor = UIColor.whiteColor.CGColor;
        _musicNoteLayer.strokeColor = UIColor.clearColor.CGColor;
        DKInsApplyTextShadow(_musicNoteLayer, 0.36f);
        [_musicButton.layer addSublayer:_musicNoteLayer];

        _musicLabel = [[UILabel alloc] init];
        _musicLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
        _musicLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.92];
        _musicLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _musicLabel.userInteractionEnabled = NO;
        DKInsApplyTextShadow(_musicLabel.layer, 0.36f);
        [_musicButton addSubview:_musicLabel];

        // 5. 第三行：严格单行视频文案（超出单行在行尾内联显示浅色「 ...」，点击拉起完整文案 + 日期 + 评论区）
        _captionButton = [UIButton buttonWithType:UIButtonTypeCustom];
        _captionButton.backgroundColor = UIColor.clearColor;
        [_captionButton addTarget:self action:@selector(handleCaptionTap:forEvent:) forControlEvents:UIControlEventTouchUpInside];
        // 长按文案复制：与原生元素栈「长按复制文案」同一时长与开关，识别后取消触摸，不触发点击展开。
        UILongPressGestureRecognizer *captionPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self
                                                                                                  action:@selector(handleCaptionLongPress:)];
        captionPress.minimumPressDuration = 0.4;
        captionPress.cancelsTouchesInView = YES;
        captionPress.delegate = self;
        [_captionButton addGestureRecognizer:captionPress];
        [self addSubview:_captionButton];

        _captionLabel = [[UILabel alloc] init];
        _captionLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightRegular];
        _captionLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.95];
        _captionLabel.backgroundColor = UIColor.clearColor;
        _captionLabel.opaque = NO;
        // 默认严格单行（尾行内联浅色「 ...」），点击原地展开为多行（最多 220pt 内部纵向滚动），再次点击收起
        _captionLabel.numberOfLines = 1;
        _captionLabel.lineBreakMode = NSLineBreakByWordWrapping;
        _captionLabel.userInteractionEnabled = NO;
        _captionBaseColor = _captionLabel.textColor;
        DKInsApplyTextShadow(_captionLabel.layer, 0.38f);
        [_captionButton addSubview:_captionLabel];

        _captionDotsLabel = [[UILabel alloc] init];
        _captionDotsLabel.font = _captionLabel.font;
        _captionDotsLabel.text = @" ...";
        _captionDotsLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.72];
        _captionDotsLabel.backgroundColor = UIColor.clearColor;
        _captionDotsLabel.opaque = NO;
        _captionDotsLabel.numberOfLines = 1;
        _captionDotsLabel.userInteractionEnabled = NO;
        _captionDotsLabel.hidden = YES;
        DKInsApplyTextShadow(_captionDotsLabel.layer, 0.34f);
        [_captionButton addSubview:_captionDotsLabel];

        [self rebuildMusicGlyph];
        [self updateFollowAppearance];
        [self applyHDRColors];
    }
    return self;
}

- (void)setHdrExposure:(CGFloat)hdrExposure {
    CGFloat clamped = isfinite(hdrExposure) ? fmax(1.0, fmin(2.0, hdrExposure)) : 1.0;
    if (fabs(_hdrExposure - clamped) < 0.02) return;
    _hdrExposure = clamped;
    _lastCaptionMeasuredSource = nil;
    _hasCachedPreferredHeight = NO;
    [self applyHDRColors];
    [self setNeedsLayout];
}

- (void)applyHDRColors {
    BOOL hdrOn = (_hdrExposure > 1.02);
    CGFloat exposure = _hdrExposure;
    UIColor *whiteHDR = DKInsHDRWhiteColor(1.0, exposure);
    UIColor *musicHDR = DKInsHDRWhiteColor(0.92, exposure);
    UIColor *captionHDR = DKInsHDRWhiteColor(0.95, exposure);
    UIColor *dotsHDR = DKInsHDRWhiteColor(0.72, fmax(1.0, exposure * 0.88));

    DKInsSetLayerHDR(self.layer, hdrOn);
    DKInsSetLayerHDR(_nameLabel.layer, hdrOn);
    DKInsSetLayerHDR(_musicLabel.layer, hdrOn);
    DKInsSetLayerHDR(_musicNoteLayer, hdrOn);
    DKInsSetLayerHDR(_captionLabel.layer, hdrOn);
    DKInsSetLayerHDR(_captionDotsLabel.layer, hdrOn);
    DKInsSetLayerHDR(_followButton.titleLabel.layer, hdrOn);

    _nameLabel.textColor = whiteHDR;
    _musicLabel.textColor = musicHDR;
    _musicNoteLayer.fillColor = whiteHDR.CGColor;
    _captionLabel.textColor = captionHDR;
    _captionBaseColor = captionHDR;
    _captionDotsLabel.textColor = dotsHDR;
    [self dk_applyCaptionAttributedText];
    [_followButton setTitleColor:whiteHDR forState:UIControlStateNormal];
}

- (NSString *)renderedCaptionText {
    NSString *base = _captionLabel.text ?: @"";
    if (_captionTruncated && !_captionDotsLabel.isHidden) {
        return [base stringByAppendingString:(_captionDotsLabel.text ?: @" ...")];
    }
    return base;
}

- (void)rebuildMusicGlyph {
    CGPathRef raw = DKSVGPathCreate(kDKInsMusicNotePath);
    if (!raw) return;
    CGAffineTransform t = CGAffineTransformMakeScale(13.0 / 24.0, 13.0 / 24.0);
    CGPathRef scaled = CGPathCreateCopyByTransformingPath(raw, &t);
    CGPathRelease(raw);
    _musicNoteLayer.path = scaled;
    if (scaled) CGPathRelease(scaled);
}

- (void)configureWithAwemeID:(NSString *)awemeID
                  authorName:(NSString *)authorName
                 avatarImage:(UIImage *)avatarImage
                   avatarURL:(NSString *)avatarURL
                followStatus:(NSInteger)followStatus
                isSelfAuthor:(BOOL)isSelfAuthor
                  musicTitle:(NSString *)musicTitle
                 captionText:(NSString *)captionText {
    NSArray<NSString *> *urls = avatarURL.length ? @[ avatarURL ] : nil;
    [self configureWithAwemeID:awemeID
                    authorName:authorName
                   avatarImage:avatarImage
                     avatarURL:avatarURL
                    avatarURLs:urls
                     authorUID:nil
                  followStatus:followStatus
                  isSelfAuthor:isSelfAuthor
                    musicTitle:musicTitle
                   captionText:captionText];
}

- (void)configureWithAwemeID:(NSString *)awemeID
                  authorName:(NSString *)authorName
                 avatarImage:(UIImage *)avatarImage
                   avatarURL:(NSString *)avatarURL
                  avatarURLs:(NSArray<NSString *> *)avatarURLs
                   authorUID:(NSString *)authorUID
                followStatus:(NSInteger)followStatus
                isSelfAuthor:(BOOL)isSelfAuthor
                  musicTitle:(NSString *)musicTitle
                 captionText:(NSString *)captionText {
    NSMutableArray<NSString *> *candidates = [NSMutableArray arrayWithCapacity:avatarURLs.count + 1];
    if (avatarURL.length > 0) [candidates addObject:avatarURL];
    for (NSString *u in avatarURLs) {
        if ([u isKindOfClass:NSString.class] && u.length > 0 && ![candidates containsObject:u]) {
            [candidates addObject:u];
        }
    }
    NSString *primaryURL = candidates.firstObject ?: avatarURL;
    UIImage *cachedHit = avatarImage ?: DKInsCachedAvatarImageForCandidates(candidates, authorUID);

    BOOL modelChanged = awemeID.length && ![awemeID isEqualToString:_awemeID];
    BOOL authorChanged = authorUID.length && _authorUID.length && ![authorUID isEqualToString:_authorUID];
    if (modelChanged || authorChanged) {
        if (awemeID.length) _awemeID = [awemeID copy];
        _authorUID = [authorUID copy];
        [_avatarTask cancel];
        _avatarTask = nil;
        DKInsCancelHostImageRequestOnView(_avatarImageView);
        _avatarURL = nil;
        _avatarURLs = nil;
        _expanded = NO;
        _lastCaptionMeasuredSource = nil;
        _lastCaptionMeasuredWidth = 0.0;
        _hasCachedPreferredHeight = NO;
        if (!cachedHit && !authorChanged && authorUID.length && [_authorUID isEqualToString:authorUID]) {
            // 同作者切不同作品保持原头像零闪烁
        } else if (!cachedHit) {
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            [_avatarImageView.layer removeAnimationForKey:@"contents"];
            _avatarImageView.image = nil;
            [CATransaction commit];
        }
    } else {
        if (!_awemeID && awemeID.length) _awemeID = [awemeID copy];
        if (!_authorUID && authorUID.length) _authorUID = [authorUID copy];
    }

    // A partial same-item refresh must not blink the name or collapse the
    // caption row while the controller is rebuilding its native elements.
    if (modelChanged || authorName.length) _authorName = authorName ?: @"";
    if (![_nameLabel.text isEqualToString:_authorName]) {
        _nameLabel.text = _authorName;
    }

    // 视频画面不再显示音乐/汽水音乐/跟拍条，统一由右侧「=」菜单进入音乐详情与拍同款。
    (void)musicTitle;
    _musicTitle = @"";
    if (_musicLabel.text.length > 0) {
        _musicLabel.text = @"";
    }
    _musicButton.hidden = YES;

    NSString *newCap = (!modelChanged && !captionText.length && !authorName.length)
        ? (_captionText ?: @"") : (captionText ?: @"");
    if (![_captionText isEqualToString:newCap]) {
        _captionText = [newCap copy];
        _lastCaptionMeasuredSource = nil;
        _hasCachedPreferredHeight = NO;
    }
    BOOL hideCap = (_captionText.length == 0);
    if (_captionButton.hidden != hideCap) {
        _captionButton.hidden = hideCap;
        _hasCachedPreferredHeight = NO;
    }

    [self updateFollowStatus:followStatus isSelfAuthor:isSelfAuthor];

    if (cachedHit) {
        [_avatarTask cancel];
        _avatarTask = nil;
        objc_setAssociatedObject(self, &kDKInsAvatarLoadTokenKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        DKInsCancelHostImageRequestOnView(_avatarImageView);
        _avatarURL = [primaryURL copy];
        _avatarURLs = [candidates copy];
        DKInsStoreAvatarImageForCandidates(cachedHit, candidates, authorUID);
        if (_avatarImageView.image != cachedHit) {
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            [_avatarImageView.layer removeAnimationForKey:@"contents"];
            _avatarImageView.image = cachedHit;
            [CATransaction commit];
        }
    } else if (candidates.count > 0 && (![primaryURL isEqualToString:_avatarURL] || !_avatarImageView.image)) {
        [_avatarTask cancel];
        _avatarTask = nil;
        DKInsCancelHostImageRequestOnView(_avatarImageView);
        _avatarURL = [primaryURL copy];
        _avatarURLs = [candidates copy];
        NSString *expectedAweme = [_awemeID copy];
        NSString *expectedUID = [_authorUID copy];
        NSArray<NSString *> *urlsCopy = [candidates copy];
        __weak typeof(self) weakSelf = self;

        void (^startRawFallback)(void) = ^{
            if (primaryURL.length == 0) return;
            NSString *urlCopy = [primaryURL copy];
            NSURL *url = [NSURL URLWithString:urlCopy];
            if (!url) return;
            DKInstagramAuthorView *strongSelf = weakSelf;
            if (!strongSelf || strongSelf->_avatarTask) return;
            [strongSelf->_avatarTask cancel];
            strongSelf->_avatarTask = [NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, __unused NSURLResponse *resp, NSError *err) {
                if (err || data.length == 0) return;
                UIImage *decoded = DKInsPrepareDecodedAvatarImage([UIImage imageWithData:data]);
                if (!decoded) return;
                DKInsStoreAvatarImageForCandidates(decoded, urlsCopy, expectedUID);
                dispatch_async(dispatch_get_main_queue(), ^{
                    DKInstagramAuthorView *s2 = weakSelf;
                    if (!s2 || (expectedAweme.length && ![s2->_awemeID isEqualToString:expectedAweme])
                        || ![s2->_avatarURL isEqualToString:urlCopy]) return;
                    s2->_avatarTask = nil;
                    if (!s2->_avatarImageView.image) {
                        [CATransaction begin];
                        [CATransaction setDisableActions:YES];
                        [s2->_avatarImageView.layer removeAnimationForKey:@"contents"];
                        s2->_avatarImageView.image = decoded;
                        [CATransaction commit];
                    }
                });
            }];
            [strongSelf->_avatarTask resume];
        };

        // 优先走抖音原生 BDWebImage（同步命中内存/磁盘缓存并原生解码 .avis/.awebp/.webp，零延迟无闪烁）
        NSObject *loadToken = [NSObject new];
        objc_setAssociatedObject(self, &kDKInsAvatarLoadTokenKey, loadToken, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        BOOL handledByHost = DKInsLoadAvatarViaHostWebImage(_avatarImageView, urlsCopy, ^(UIImage *img) {
            if (!img) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    DKInstagramAuthorView *s = weakSelf;
                    if (!s || s->_avatarImageView.image) return;
                    if ((expectedAweme.length && ![s->_awemeID isEqualToString:expectedAweme])
                        || (expectedUID.length && s->_authorUID.length && ![s->_authorUID isEqualToString:expectedUID])
                        || ![s->_avatarURL isEqualToString:primaryURL]) return;
                    startRawFallback();
                });
                return;
            }
            DKInsStoreAvatarImageForCandidates(img, urlsCopy, expectedUID);
            dispatch_async(dispatch_get_main_queue(), ^{
                DKInstagramAuthorView *strongSelf = weakSelf;
                if (!strongSelf) return;
                if ((expectedAweme.length && ![strongSelf->_awemeID isEqualToString:expectedAweme])
                    || (expectedUID.length && strongSelf->_authorUID.length && ![strongSelf->_authorUID isEqualToString:expectedUID])) {
                    return;
                }
                if (strongSelf->_avatarImageView.image != img) {
                    [CATransaction begin];
                    [CATransaction setDisableActions:YES];
                    [strongSelf->_avatarImageView.layer removeAnimationForKey:@"contents"];
                    strongSelf->_avatarImageView.image = img;
                    [CATransaction commit];
                }
            });
        });

        if (!handledByHost) {
            startRawFallback();
        } else {
            // 原生 BDWebImage 偶发不回调（尤其离屏/预绑定阶段创建的作者卡），短暂等待后并行走直连兜底，
            // 谁先到用谁；令牌确保切换作品后旧定时器不会误写。
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                DKInstagramAuthorView *s = weakSelf;
                if (!s || objc_getAssociatedObject(s, &kDKInsAvatarLoadTokenKey) != loadToken) return;
                if (s->_avatarImageView.image || s->_avatarTask) return;
                if ((expectedAweme.length && ![s->_awemeID isEqualToString:expectedAweme])
                    || (expectedUID.length && s->_authorUID.length && ![s->_authorUID isEqualToString:expectedUID])
                    || ![s->_avatarURL isEqualToString:primaryURL]) return;
                startRawFallback();
            });
        }
    }

    [self setNeedsLayout];
}

- (void)dealloc {
    [_avatarTask cancel];
    DKInsCancelHostImageRequestOnView(_avatarImageView);
}

- (BOOL)hasAvatarImage {
    return _avatarImageView.image != nil;
}

- (void)updateAvatarImage:(UIImage *)avatarImage {
    if (avatarImage && _avatarImageView.image != avatarImage) {
        DKInsStoreAvatarImageForCandidates(avatarImage,
                                           _avatarURLs ?: (_avatarURL.length ? @[ _avatarURL ] : nil),
                                           _authorUID);
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [_avatarImageView.layer removeAnimationForKey:@"contents"];
        _avatarImageView.image = avatarImage;
        [CATransaction commit];
    }
}

- (void)updateFollowStatus:(NSInteger)followStatus isSelfAuthor:(BOOL)isSelfAuthor {
    if (_followStatus == followStatus && _isSelfAuthor == isSelfAuthor && _followButton.currentTitle.length > 0) {
        return;
    }
    _followStatus = followStatus;
    _isSelfAuthor = isSelfAuthor;
    [self updateFollowAppearance];
    [self setNeedsLayout];
}

- (void)setShowAvatar:(BOOL)showAvatar {
    if (_showAvatar == showAvatar) return;
    _showAvatar = showAvatar;
    _avatarButton.hidden = !showAvatar;
    _hasCachedPreferredHeight = NO;
    [self setNeedsLayout];
}

- (void)setShowFollowButton:(BOOL)showFollowButton {
    if (_showFollowButton == showFollowButton) return;
    _showFollowButton = showFollowButton;
    [self updateFollowAppearance];
    [self setNeedsLayout];
}

- (CGFloat)firstRowHeight {
    if (_showAvatar) return kDKInsAvatarSize;
    CGFloat nameH = MAX(20.0, ceil(_nameLabel.font.lineHeight) + 2.0);
    return _followButton.isHidden ? nameH : MAX(26.0, nameH);
}

- (void)updateFollowAppearance {
    BOOL nextHidden = _isSelfAuthor || !_showFollowButton;
    if (_followButton.hidden != nextHidden) {
        _followButton.hidden = nextHidden;
        _hasCachedPreferredHeight = NO;
    }
    BOOL followed = (_followStatus > 0);
    NSString *title = (_followStatus == 2) ? @"互相关注" : (followed ? @"已关注" : @"关注");
    [_followButton setTitle:title forState:UIControlStateNormal];
    [_followButton setTitleColor:DKInsHDRWhiteColor(1.0, _hdrExposure) forState:UIControlStateNormal];
    if (followed) {
        _followButton.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.16];
        _followButton.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.38].CGColor;
    } else {
        _followButton.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.12];
        _followButton.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.62].CGColor;
    }
}

- (void)setExpanded:(BOOL)expanded animated:(BOOL)animated {
    (void)animated;
    _expanded = expanded;
    _hasCachedPreferredHeight = NO;
    [self setNeedsLayout];
    if (self.onToggleExpanded) self.onToggleExpanded(expanded);
}

/// 将任意长度文案在默认态排版为严格单行：未超宽且无换行则整行直出；超出单行或含多行时，
/// 二分查找单行最大可容纳字符边界并由独立纯文本标签拼接浅色「 ...」。
- (void)rebuildSingleLineCaptionForWidth:(CGFloat)width {
    if (_captionText.length == 0 || width <= 16.0) {
        _captionLabel.text = nil;
        _captionDotsLabel.hidden = YES;
        _captionTruncated = NO;
        _captionPrefixWidth = 0.0;
        _captionDotsWidth = 0.0;
        return;
    }
    if ([_lastCaptionMeasuredSource isEqualToString:_captionText]
        && fabs(_lastCaptionMeasuredWidth - width) < 0.5) {
        return;
    }
    _lastCaptionMeasuredSource = [_captionText copy];
    _lastCaptionMeasuredWidth = width;

    UIFont *font = _captionLabel.font;
    NSDictionary *fontAttrs = @{ NSFontAttributeName: font };

    BOOL hadNewline = NO;
    NSString *singleLine = DKInsSingleLineCaption(_captionText, &hadNewline);
    _captionHadNewline = hadNewline;
    CGFloat fullW = ceil([singleLine sizeWithAttributes:fontAttrs].width);
    if (!hadNewline && fullW <= width) {
        _captionTruncated = NO;
        _captionLabel.text = singleLine;
        _captionDotsLabel.hidden = YES;
        _captionPrefixWidth = MIN(width, fullW);
        _captionDotsWidth = 0.0;
        return;
    }

    _captionTruncated = YES;
    NSString *suffix = @" ...";
    CGFloat suffixW = ceil([suffix sizeWithAttributes:fontAttrs].width);
    CGFloat budget = MAX(0.0, width - suffixW - 1.0);

    // 二分查找单行最大前缀长度（按 composed character sequence 对齐，避免撕裂 Emoji）
    NSUInteger lo = 0;
    NSUInteger hi = singleLine.length;
    while (lo < hi) {
        NSUInteger mid = (lo + hi + 1) / 2;
        NSRange seq = [singleLine rangeOfComposedCharacterSequenceAtIndex:(mid - 1)];
        NSUInteger safeEnd = NSMaxRange(seq);
        if (safeEnd > singleLine.length) safeEnd = singleLine.length;
        NSString *cand = [singleLine substringToIndex:safeEnd];
        CGFloat w = ceil([cand sizeWithAttributes:fontAttrs].width);
        if (w <= budget) {
            lo = safeEnd;
            if (safeEnd == hi) break;
        } else {
            hi = (seq.location < mid) ? seq.location : (mid - 1);
        }
    }

    NSString *prefix = (lo > 0)
        ? [[singleLine substringToIndex:lo] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet]
        : @"";
    CGFloat prefixW = (prefix.length > 0)
        ? MIN(budget, ceil([prefix sizeWithAttributes:fontAttrs].width))
        : 0.0;
    _captionLabel.text = prefix;
    _captionDotsLabel.text = suffix;
    _captionDotsLabel.hidden = NO;
    _captionPrefixWidth = prefixW;
    _captionDotsWidth = suffixW;
}

// 换行折叠后字符偏移变化：把原始文案里的标签片段在显示文案里重新定位（按片段文本查找）。
static NSArray<NSValue *> *DKInsAdaptTagRangesToText(NSString *rawText, NSString *displayedText, NSArray<NSValue *> *ranges) {
    if (!ranges.count || !displayedText.length || !rawText.length) return nil;
    NSMutableArray<NSValue *> *out = [NSMutableArray array];
    for (NSValue *value in ranges) {
        NSRange r = value.rangeValue;
        if (r.location == NSNotFound || r.length == 0 || NSMaxRange(r) > rawText.length) continue;
        NSString *token = [rawText substringWithRange:r];
        if (!token.length) continue;
        NSRange found = [displayedText rangeOfString:token options:0];
        if (found.location != NSNotFound && found.length > 0) [out addObject:[NSValue valueWithRange:found]];
    }
    return out.count ? out : nil;
}

- (void)dk_applyCaptionAttributedText {
    // 正文底色单独建档：不能依赖 _captionLabel.textColor（attributedText 生效后它未必等于正文色，
    // 文案以 #话题 开头时一旦取到标签色，整条文案会跟着一起变蓝）。
    UIColor *base = _captionBaseColor ?: [UIColor colorWithWhite:1.0 alpha:0.95];
    UIColor *tag = DKInsCaptionTagColor();
    BOOL hasAuthoritativeRanges = (self.captionTagRanges.count > 0);
    if (_expanded) {
        _captionLabel.attributedText = DKInsCaptionAttributedString(_captionText, _captionLabel.font, base, tag,
                                                                    self.captionTagRanges, !hasAuthoritativeRanges);
    } else {
        NSString *displayed = _captionLabel.text ?: @"";
        NSArray<NSValue *> *ranges = self.captionTagRanges;
        if (_captionHadNewline) ranges = DKInsAdaptTagRangesToText(_captionText, displayed, ranges);
        _captionLabel.attributedText = DKInsCaptionAttributedString(displayed, _captionLabel.font, base, tag, ranges,
                                                                    !hasAuthoritativeRanges);
    }
}

- (CGFloat)dk_expandedCaptionHeightForWidth:(CGFloat)width {
    if (_captionText.length == 0 || width <= 16.0) return 0.0;
    CGRect r = [_captionText boundingRectWithSize:CGSizeMake(width, CGFLOAT_MAX)
                                          options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
                                       attributes:@{ NSFontAttributeName: _captionLabel.font }
                                          context:nil];
    return MIN(220.0, ceil(CGRectGetHeight(r)));
}

- (CGFloat)dk_captionHeightForWidth:(CGFloat)width {
    if (_captionText.length == 0 || width <= 16.0) return 0.0;
    if (_expanded) return MAX(ceil(_captionLabel.font.lineHeight), [self dk_expandedCaptionHeightForWidth:width]);
    return ceil(_captionLabel.font.lineHeight);
}

- (CGFloat)preferredHeightForWidth:(CGFloat)maxWidth {
    if (_hasCachedPreferredHeight && fabs(_cachedPreferredWidth - maxWidth) <= 0.5) {
        return _cachedPreferredHeight;
    }
    CGFloat rowGap = _showAvatar ? kDKInsRowGap : 5.0;
    CGFloat y = [self firstRowHeight];
    if (!_musicButton.isHidden) {
        y += rowGap + 18.0;
    }
    if (!_captionButton.isHidden) {
        if (!_expanded) {
            [self rebuildSingleLineCaptionForWidth:maxWidth];
        }
        y += rowGap + [self dk_captionHeightForWidth:maxWidth];
    } else {
        _captionTruncated = NO;
    }
    CGFloat result = ceil(y);
    _cachedPreferredWidth = maxWidth;
    _cachedPreferredHeight = result;
    _hasCachedPreferredHeight = YES;
    return result;
}

- (void)setPublishInfoText:(NSAttributedString *)text {
    if (_publishInfoLabel.attributedText == text || [_publishInfoLabel.attributedText isEqualToAttributedString:text]) return;
    _publishInfoLabel.attributedText = text;
    _publishInfoLabel.hidden = text.length == 0;
    [self setNeedsLayout];
}

- (NSAttributedString *)publishInfoText {
    return _publishInfoLabel.attributedText;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds);
    if (w <= 1.0) return;

    // 第一行：
    //  - 显示头像：[34pt 圆形头像] + 9pt + [作者名] + 8pt + [关注按钮] + 8pt + [发布信息（时间与属地）]
    //  - 隐藏头像：[作者名紧贴 x=0 与下方文案左齐] + [关注按钮] + [发布信息]，同步收紧行高与行距
    //  - 没有关注按钮（本人作品或关闭关注按钮）时，发布信息紧跟作者名，不留下空位。
    CGFloat firstRowH = [self firstRowHeight];
    CGFloat rowGap = _showAvatar ? kDKInsRowGap : 5.0;
    _avatarButton.hidden = !_showAvatar;
    if (_showAvatar) {
        _avatarButton.frame = CGRectMake(0.0, 0.0, kDKInsAvatarSize, kDKInsAvatarSize);
        _avatarImageView.frame = _avatarButton.bounds;
    } else {
        _avatarButton.frame = CGRectZero;
    }

    CGFloat followW = 0.0;
    CGFloat followH = 26.0;
    if (!_followButton.isHidden) {
        CGSize fSize = [_followButton sizeThatFits:CGSizeMake(120.0, followH)];
        followW = MAX(52.0, ceil(fSize.width));
    }
    BOOL showFollow = !_followButton.isHidden && followW > 0.0;
    CGFloat spacing = 8.0;
    CGFloat nameX = _showAvatar ? (kDKInsAvatarSize + 9.0) : 0.0;
    CGFloat desiredInfoW = self.publishInfoText.length
        ? ceil([_publishInfoLabel sizeThatFits:CGSizeMake(CGFLOAT_MAX, firstRowH)].width) : 0.0;
    CGFloat infoW = 0.0;
    if (desiredInfoW > 0.0) {
        CGFloat reserved = showFollow ? (followW + spacing) : 0.0;
        CGFloat maxInfoW = w - nameX - reserved - 52.0 - spacing;
        if (maxInfoW >= 24.0) infoW = MIN(desiredInfoW, maxInfoW);
    }
    CGFloat availNameW = MAX(40.0, w - nameX - (showFollow ? (followW + spacing) : 0.0)
                                   - (infoW > 0.0 ? (infoW + spacing) : 0.0));
    CGFloat nameH = _showAvatar ? 24.0 : MAX(20.0, ceil(_nameLabel.font.lineHeight) + 2.0);
    CGSize nameSize = [_nameLabel sizeThatFits:CGSizeMake(availNameW, nameH)];
    CGFloat nameW = MIN(availNameW, ceil(nameSize.width));
    _nameButton.frame = CGRectMake(nameX, (firstRowH - nameH) * 0.5, nameW, nameH);
    _nameLabel.frame = _nameButton.bounds;

    CGFloat cursorX = CGRectGetMaxX(_nameButton.frame) + spacing;
    if (showFollow) {
        _followButton.frame = CGRectMake(cursorX, (firstRowH - followH) * 0.5, followW, followH);
        cursorX = CGRectGetMaxX(_followButton.frame) + spacing;
    }
    if (infoW > 0.0) {
        CGFloat infoH = _showAvatar ? 30.0 : MIN(firstRowH, 24.0);
        // 有 transform 时直接改 frame 结果不可靠：先恢复默认再按新 frame 写入并重新应用位置 / 缩放 / 透明度。
        DKPublishInsClearLabelAppearance(_publishInfoLabel);
        _publishInfoLabel.hidden = NO;
        _publishInfoLabel.frame = CGRectMake(cursorX, CGRectGetMidY(_nameButton.frame) - infoH * 0.5, infoW, infoH);
        DKPublishInsApplyLabelAppearance(_publishInfoLabel);
    } else {
        _publishInfoLabel.hidden = YES;
        _publishInfoLabel.frame = CGRectZero;
        DKPublishInsClearLabelAppearance(_publishInfoLabel);
    }

    CGFloat y = firstRowH;

    // 第二行：[♪] + 音乐名称
    if (!_musicButton.isHidden) {
        y += rowGap;
        CGFloat musicH = 18.0;
        _musicButton.frame = CGRectMake(0.0, y, w, musicH);
        _musicNoteLayer.frame = CGRectMake(0.0, (musicH - 13.0) * 0.5, 13.0, 13.0);
        _musicLabel.frame = CGRectMake(18.0, 0.0, MAX(0.0, w - 18.0), musicH);
        y += musicH;
    }

    // 第三行：视频文案（默认单行超宽显示「 ...」，点击原地展开全文多行，再次点击收起）
    if (!_captionButton.isHidden) {
        y += rowGap;
        if (_expanded) {
            CGFloat fullH = MAX(ceil(_captionLabel.font.lineHeight), [self dk_expandedCaptionHeightForWidth:w]);
            _captionButton.frame = CGRectMake(0.0, y, w, fullH);
            _captionLabel.numberOfLines = 0;
            _captionLabel.text = _captionText;
            _captionLabel.frame = _captionButton.bounds;
            [self dk_applyCaptionAttributedText];
            _captionDotsLabel.hidden = YES;
            _captionDotsLabel.frame = CGRectZero;
        } else {
            CGFloat lineH = ceil(_captionLabel.font.lineHeight);
            [self rebuildSingleLineCaptionForWidth:w];
            _captionButton.frame = CGRectMake(0.0, y, w, lineH);
            _captionLabel.numberOfLines = 1;
            if (_captionTruncated && !_captionDotsLabel.isHidden) {
                CGFloat dotsW = MIN(w, _captionDotsWidth);
                CGFloat prefixW = MIN(MAX(0.0, w - dotsW), _captionPrefixWidth);
                _captionLabel.frame = CGRectMake(0.0, 0.0, prefixW, lineH);
                _captionDotsLabel.frame = CGRectMake(prefixW, 0.0, dotsW, lineH);
            } else {
                _captionLabel.frame = _captionButton.bounds;
                _captionDotsLabel.frame = CGRectZero;
            }
            [self dk_applyCaptionAttributedText];
        }
    }
}

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.isHidden || !self.userInteractionEnabled || self.alpha < 0.01) return nil;
    // 温和扩展关注按钮纵向热区，避免手指偏上下 4~6pt 时误落入昵称按钮跳进作者主页。
    if (!_followButton.isHidden && _followButton.userInteractionEnabled && _followButton.alpha > 0.01
        && !CGRectIsEmpty(_followButton.frame)) {
        CGRect followHit = CGRectInset(_followButton.frame, -3.0, -7.0);
        if (!CGRectIsEmpty(_nameButton.frame)) {
            CGFloat minX = CGRectGetMaxX(_nameButton.frame) + 2.0;
            if (followHit.origin.x < minX) {
                CGFloat delta = minX - followHit.origin.x;
                followHit.origin.x = minX;
                followHit.size.width = MAX(0.0, followHit.size.width - delta);
            }
        }
        if (CGRectContainsPoint(followHit, point)) {
            return _followButton;
        }
    }
    // 扩展单行文案点击热区（上下各 +6pt），让点按「...」极其顺手。
    if (!_captionButton.isHidden && !CGRectIsEmpty(_captionButton.frame)) {
        CGRect capHit = CGRectInset(_captionButton.frame, -4.0, -6.0);
        if (CGRectContainsPoint(capHit, point)) {
            return _captionButton;
        }
    }
    return [super hitTest:point withEvent:event];
}

#pragma mark - 交互回调

- (void)handleControlPressDown:(UIButton *)btn {
    if (UIAccessibilityIsReduceMotionEnabled()) return;
    [UIView animateWithDuration:0.10 delay:0.0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionCurveEaseOut
                     animations:^{ btn.transform = CGAffineTransformMakeScale(0.95, 0.95); } completion:nil];
}

- (void)handleControlPressUp:(UIButton *)btn {
    [UIView animateWithDuration:0.20 delay:0.0 usingSpringWithDamping:0.91 initialSpringVelocity:0.0
                        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionAllowUserInteraction
                     animations:^{ btn.transform = CGAffineTransformIdentity; } completion:nil];
}

- (void)handleAuthorTap {
    if (self.onTapAuthor) self.onTapAuthor();
}

- (void)handleFollowTap {
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    if (self.onTapFollow) self.onTapFollow(_followStatus > 0);
}

- (void)handleMusicTap {
    if (self.onTapMusic) self.onTapMusic();
}

- (BOOL)dk_captionTagAtPoint:(CGPoint)point token:(NSString **)tokenOut isHashtag:(BOOL *)hashtagOut range:(NSRange *)rangeOut {
    NSAttributedString *attributed = _captionLabel.attributedText;
    NSString *visibleText = attributed.string ?: @"";
    if (visibleText.length == 0 || !CGRectContainsPoint(_captionLabel.bounds, point)) return NO;

    NSTextStorage *storage = [[NSTextStorage alloc] initWithAttributedString:attributed];
    NSLayoutManager *layout = [[NSLayoutManager alloc] init];
    [layout addTextContainer:[[NSTextContainer alloc] initWithSize:_captionLabel.bounds.size]];
    [storage addLayoutManager:layout];
    NSTextContainer *container = layout.textContainers.firstObject;
    container.lineFragmentPadding = 0.0;
    container.maximumNumberOfLines = _captionLabel.numberOfLines;
    container.lineBreakMode = _captionLabel.lineBreakMode;
    [layout ensureLayoutForTextContainer:container];
    CGRect used = [layout usedRectForTextContainer:container];
    // UILabel 垂直居中，而 TextKit 从容器顶部排字。
    point.y -= (CGRectGetHeight(_captionLabel.bounds) - CGRectGetHeight(used)) * 0.5 - CGRectGetMinY(used);

    CGFloat fraction = 0.0;
    NSUInteger glyph = [layout glyphIndexForPoint:point inTextContainer:container fractionOfDistanceThroughGlyph:&fraction];
    if (glyph >= layout.numberOfGlyphs) return NO;
    CGRect glyphRect = [layout boundingRectForGlyphRange:NSMakeRange(glyph, 1) inTextContainer:container];
    if (!CGRectContainsPoint(CGRectInset(glyphRect, -1.5, -1.5), point)) return NO;
    NSUInteger character = [layout characterIndexForGlyphAtIndex:glyph];
    if (character >= visibleText.length) return NO;

    // 有作品 textExtra 真实范围时只按真实标签判定：范围外的整段文案不再被正则当成标签可点。
    BOOL hadAuthoritativeRanges = (self.captionTagRanges.count > 0);
    NSArray<NSValue *> *tagRanges = self.captionTagRanges;
    if (!_expanded && _captionHadNewline) tagRanges = DKInsAdaptTagRangesToText(_captionText, visibleText, tagRanges);
    if (hadAuthoritativeRanges) {
        for (NSValue *value in tagRanges) {
            NSRange r = value.rangeValue;
            if (r.location == NSNotFound || r.length == 0 || r.location >= visibleText.length) continue;
            if (NSMaxRange(r) > visibleText.length) r.length = visibleText.length - r.location;
            if (!NSLocationInRange(character, r)) continue;
            NSString *matchedToken = [visibleText substringWithRange:r];
            BOOL isHashtag = [matchedToken hasPrefix:@"#"] || [matchedToken hasPrefix:@"＃"];
            NSString *tag = [matchedToken substringFromIndex:1];
            NSCharacterSet *punctuation = NSCharacterSet.punctuationCharacterSet;
            while (tag.length > 0) {
                unichar last = [tag characterAtIndex:tag.length - 1];
                if (last == '_' || ![punctuation characterIsMember:last]) break;
                tag = [tag substringToIndex:tag.length - 1];
            }
            if (tag.length == 0) return NO;
            NSRange clickableRange = NSMakeRange(r.location, tag.length + 1);
            if (tokenOut) *tokenOut = tag;
            if (hashtagOut) *hashtagOut = isHashtag;
            if (rangeOut) *rangeOut = clickableRange;
            return YES;
        }
        return NO;
    }

    NSError *error = nil;
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"[#@][^\\s#@，。！？；：、,.!?;:…]+" options:0 error:&error];
    if (!regex) return NO;
    NSRange fullRange = NSMakeRange(0, visibleText.length);
    NSTextCheckingResult *match = [regex firstMatchInString:visibleText options:0 range:fullRange];
    while (match) {
        if (NSLocationInRange(character, match.range)) {
            NSString *matchedToken = [visibleText substringWithRange:match.range];
            BOOL isHashtag = [matchedToken hasPrefix:@"#"];
            NSString *tag = [matchedToken substringFromIndex:1];
            NSCharacterSet *punctuation = NSCharacterSet.punctuationCharacterSet;
            while (tag.length > 0) {
                unichar last = [tag characterAtIndex:tag.length - 1];
                if (last == '_' || ![punctuation characterIsMember:last]) break;
                tag = [tag substringToIndex:tag.length - 1];
            }
            if (tag.length == 0) return NO;
            NSRange clickableRange = NSMakeRange(match.range.location, tag.length + 1);
            if (!NSLocationInRange(character, clickableRange)) return NO;
            if (tokenOut) *tokenOut = tag;
            if (hashtagOut) *hashtagOut = isHashtag;
            if (rangeOut) *rangeOut = clickableRange;
            return YES;
        }
        NSUInteger next = NSMaxRange(match.range);
        if (next >= visibleText.length) break;
        match = [regex firstMatchInString:visibleText options:0 range:NSMakeRange(next, visibleText.length - next)];
    }
    return NO;
}

#pragma mark - 长按复制文案

// 开关开启且有文案时才接收触摸；关闭时手势不识别，文案点击/展开保持原样。
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gestureRecognizer {
    if ([gestureRecognizer isKindOfClass:UILongPressGestureRecognizer.class]) {
        return DKPrefBool(DKKeyLongPressCopyDescription) && _captionText.length > 0 && !_captionButton.isHidden;
    }
    return YES;
}

// 与原生外层长按（播放器长按倍速/长按面板）保持原生竞争：不抢占外层长按。
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldBeRequiredToFailByGestureRecognizer:(UIGestureRecognizer *)other {
    return [other isKindOfClass:UILongPressGestureRecognizer.class] && other.view != self && [self isDescendantOfView:other.view];
}

- (void)handleCaptionLongPress:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    if (!DKPrefBool(DKKeyLongPressCopyDescription) || _captionText.length == 0) return;
    UIPasteboard.generalPasteboard.string = _captionText;
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    DKPromptContent *content = [DKPromptContent new];
    content.icon = [UIImage systemImageNamed:@"checkmark" withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:15.0 weight:UIImageSymbolWeightSemibold]];
    content.title = @"复制成功";
    content.subtitle = nil;
    content.capsule = YES;
    content.tone = DKPromptToneSuccess;
    UIWindowScene *scene = DKPromptSceneForResponder(self);
    DKPromptDismissOwner(@"info_long_press_copy", scene);
    DKPromptPostResult(content, scene, @"info_long_press_copy");
    // 识别后放弃这一次触摸：避免抬起时 _captionButton 的 TouchUpInside 把文案展开。
    _captionButton.highlighted = NO;
}

- (void)handleCaptionTap:(__unused UIButton *)button forEvent:(UIEvent *)event {
    if (_captionText.length == 0) return;
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];

    UITouch *touch = event.allTouches.anyObject;
    if (touch && self.onTapCaptionTag) {
        CGPoint point = [touch locationInView:_captionLabel];
        NSString *tag = nil;
        BOOL hashtag = NO;
        NSRange range = NSMakeRange(NSNotFound, 0);
        if ([self dk_captionTagAtPoint:point token:&tag isHashtag:&hashtag range:&range]
            && tag.length > 0) {
            NSRange rawRange = (_expanded || !_captionTruncated)
                ? range : DKInsCaptionRawRange(_captionText, range);
            if (rawRange.location != NSNotFound && self.onTapCaptionTag(tag, hashtag, rawRange)) return;
        }
    }

    // 非标签点击维持原有行为：仅长文案/已展开文案切换原地展开收起。
    if (!_captionTruncated && !_expanded) return;
    _expanded = !_expanded;
    _hasCachedPreferredHeight = NO;
    [self setNeedsLayout];
    [self layoutIfNeeded];
    if (self.onToggleExpanded) self.onToggleExpanded(_expanded);
}

@end
