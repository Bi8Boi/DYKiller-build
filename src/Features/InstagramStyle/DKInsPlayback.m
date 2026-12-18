//
//  DKInsPlayback.m
//  DYKiller
//
//  Instagram 风格播放页自写实现。功能面逐项对应参考模块，代码与结构均为本项目原创：
//  - FeedUI：右侧线框互动栏（点赞/评论/转发/分享/收藏/更多·音乐封面交替）、
//    每键独立显隐开关、计数规范化、右侧栏缩放/间距/横移/透明度微调；
//    左下作者信息区（头像渐变环/昵称/关注/文案展开/音乐行/发布日期）。
//  - BottomBlur：底部渐变模糊遮罩。
//  - PlaybackToggle：中央玻璃播放/暂停指示。
//  - LikeAnim：双击渐变红心、收藏书签弹出、可隐藏原生点赞特效。
//  - ProgressAndSpeed：细线进度条常显、倍速提示玻璃化。
//  - CommentSheet：评论区圆角 + 把手。LongPressUI：长按面板圆角 + 把手。
//  - TopDropMenu：顶部提示条玻璃胶囊。QuickPanel：清屏模式（双指点按切换）。
//  - StoryAndLiveRing：作者头像渐变环。
//  转发/评论/关注/主页/音乐等动作全部走 DKInstagramRuntimeBridge 的原生桥接；
//  分享与更多面板保持抖音原生；底栏、顶栏不做任何改动。
//

#import "DKInsPlayback.h"
#import "DKInstagramIconView.h"
#import "DKInstagramStyle.h"
#import "DKInstagramRuntimeBridge.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DouyinHeaders.h"
#import <objc/runtime.h>

#pragma mark - 开关判定

BOOL DKInsPlaybackActive(void) {
    return DKInstagramStyleEnabled() && !DKPrefBool(DKKeyInsPlaybackUI);
}
BOOL DKInsPlaybackRightRailActive(void) {
    return DKInsPlaybackActive() && !DKPrefBool(DKKeyInsRightIcons);
}
BOOL DKInsPlaybackAuthorActive(void) {
    return DKInsPlaybackActive() && !DKPrefBool(DKKeyInsAuthorOverlay);
}
BOOL DKInsPlaybackBottomBlurActive(void) {
    return DKInsPlaybackActive() && DKPrefBool(DKKeyInsBottomBlurMask);
}
BOOL DKInsPlaybackToggleActive(void) {
    return DKInsPlaybackActive() && !DKPrefBool(DKKeyInsPlayerControls);
}
BOOL DKInsPlaybackLikeAnimActive(void) {
    return DKInsPlaybackActive() && !DKPrefBool(DKKeyInsLikeAnimation);
}
BOOL DKInsPlaybackProgressActive(void) {
    return DKInsPlaybackActive() && !DKPrefBool(DKKeyInsPlaybackProgress);
}
BOOL DKInsPlaybackCommentSheetActive(void) {
    return DKInsPlaybackActive() && !DKPrefBool(DKKeyInsPlaybackCommentSheet);
}

static BOOL DKInsPlaybackCleanForced(void) {
    return DKInsPlaybackActive() && DKPrefBool(DKKeyInsPlaybackCleanScreen);
}

#pragma mark - 自绘线框图标

typedef NS_ENUM(NSInteger, DKInsRailKind) {
    DKInsRailKindAvatar = 0,
    DKInsRailKindLike,
    DKInsRailKindComment,
    DKInsRailKindRepost,
    DKInsRailKindShare,
    DKInsRailKindFavorite,
    DKInsRailKindMore,
    DKInsRailKindMusic,
};

static UIBezierPath *DKInsHeartPath(CGRect r) {
    CGFloat w = CGRectGetWidth(r), h = CGRectGetHeight(r);
    CGFloat x = CGRectGetMinX(r), y = CGRectGetMinY(r);
    UIBezierPath *p = [UIBezierPath bezierPath];
    [p moveToPoint:CGPointMake(x + w * 0.50, y + h * 0.92)];
    [p addCurveToPoint:CGPointMake(x + w * 0.06, y + h * 0.42)
         controlPoint1:CGPointMake(x + w * 0.28, y + h * 0.72)
         controlPoint2:CGPointMake(x + w * 0.06, y + h * 0.58)];
    [p addCurveToPoint:CGPointMake(x + w * 0.50, y + h * 0.30)
         controlPoint1:CGPointMake(x + w * 0.06, y + h * 0.14)
         controlPoint2:CGPointMake(x + w * 0.34, y + h * 0.08)];
    [p addCurveToPoint:CGPointMake(x + w * 0.94, y + h * 0.42)
         controlPoint1:CGPointMake(x + w * 0.66, y + h * 0.08)
         controlPoint2:CGPointMake(x + w * 0.94, y + h * 0.14)];
    [p addCurveToPoint:CGPointMake(x + w * 0.50, y + h * 0.92)
         controlPoint1:CGPointMake(x + w * 0.94, y + h * 0.58)
         controlPoint2:CGPointMake(x + w * 0.72, y + h * 0.72)];
    [p closePath];
    return p;
}

static void DKInsDrawRailIcon(CGContextRef ctx, DKInsRailKind kind, CGRect r, BOOL active) {
    UIColor *ink = UIColor.whiteColor;
    CGContextSetStrokeColorWithColor(ctx, ink.CGColor);
    CGContextSetFillColorWithColor(ctx, ink.CGColor);
    CGContextSetLineWidth(ctx, 2.0);
    CGContextSetLineCap(ctx, kCGLineCapRound);
    CGContextSetLineJoin(ctx, kCGLineJoinRound);
    CGFloat x = CGRectGetMinX(r), y = CGRectGetMinY(r);
    CGFloat w = CGRectGetWidth(r), h = CGRectGetHeight(r);
    switch (kind) {
        case DKInsRailKindLike: {
            UIBezierPath *p = DKInsHeartPath(r);
            if (active) {
                CGContextSaveGState(ctx);
                [p addClip];
                CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
                NSArray *colors = @[ (id)[UIColor colorWithRed:0.99 green:0.30 blue:0.45 alpha:1].CGColor,
                                     (id)[UIColor colorWithRed:0.85 green:0.10 blue:0.35 alpha:1].CGColor ];
                CGGradientRef g = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)colors, NULL);
                CGContextDrawLinearGradient(ctx, g, CGPointMake(x, y), CGPointMake(x, y + h), 0);
                CGGradientRelease(g);
                CGColorSpaceRelease(cs);
                CGContextRestoreGState(ctx);
            } else {
                [p stroke];
            }
            break;
        }
        case DKInsRailKindComment: {
            UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(r, 1.5, 2.5) cornerRadius:7];
            [p stroke];
            UIBezierPath *tail = [UIBezierPath bezierPath];
            [tail moveToPoint:CGPointMake(x + w * 0.28, y + h * 0.82)];
            [tail addLineToPoint:CGPointMake(x + w * 0.24, y + h * 0.98)];
            [tail addLineToPoint:CGPointMake(x + w * 0.46, y + h * 0.84)];
            [tail stroke];
            break;
        }
        case DKInsRailKindRepost: {
            // 双向循环箭头：上弧向右、下弧向左，箭头为小三角。
            UIBezierPath *top = [UIBezierPath bezierPath];
            [top moveToPoint:CGPointMake(x + w * 0.18, y + h * 0.38)];
            [top addQuadCurveToPoint:CGPointMake(x + w * 0.78, y + h * 0.38)
                        controlPoint:CGPointMake(x + w * 0.48, y + h * 0.08)];
            [top stroke];
            UIBezierPath *topHead = [UIBezierPath bezierPath];
            [topHead moveToPoint:CGPointMake(x + w * 0.66, y + h * 0.20)];
            [topHead addLineToPoint:CGPointMake(x + w * 0.82, y + h * 0.38)];
            [topHead addLineToPoint:CGPointMake(x + w * 0.62, y + h * 0.46)];
            [topHead stroke];
            UIBezierPath *bottom = [UIBezierPath bezierPath];
            [bottom moveToPoint:CGPointMake(x + w * 0.82, y + h * 0.62)];
            [bottom addQuadCurveToPoint:CGPointMake(x + w * 0.22, y + h * 0.62)
                           controlPoint:CGPointMake(x + w * 0.52, y + h * 0.92)];
            [bottom stroke];
            UIBezierPath *bottomHead = [UIBezierPath bezierPath];
            [bottomHead moveToPoint:CGPointMake(x + w * 0.34, y + h * 0.80)];
            [bottomHead addLineToPoint:CGPointMake(x + w * 0.18, y + h * 0.62)];
            [bottomHead addLineToPoint:CGPointMake(x + w * 0.38, y + h * 0.54)];
            [bottomHead stroke];
            if (active) {
                CGContextSetFillColorWithColor(ctx,
                    [UIColor colorWithRed:0.20 green:0.85 blue:0.45 alpha:1].CGColor);
                CGContextFillEllipseInRect(ctx, CGRectMake(x + w * 0.42, y + h * 0.42, w * 0.16, h * 0.16));
            }
            break;
        }
        case DKInsRailKindShare: {
            UIBezierPath *p = [UIBezierPath bezierPath];
            [p moveToPoint:CGPointMake(x + w * 0.94, y + h * 0.08)];
            [p addLineToPoint:CGPointMake(x + w * 0.10, y + h * 0.46)];
            [p addLineToPoint:CGPointMake(x + w * 0.40, y + h * 0.58)];
            [p addLineToPoint:CGPointMake(x + w * 0.52, y + h * 0.90)];
            [p closePath];
            [p stroke];
            UIBezierPath *fold = [UIBezierPath bezierPath];
            [fold moveToPoint:CGPointMake(x + w * 0.94, y + h * 0.08)];
            [fold addLineToPoint:CGPointMake(x + w * 0.40, y + h * 0.58)];
            [fold stroke];
            break;
        }
        case DKInsRailKindFavorite: {
            UIBezierPath *p = [UIBezierPath bezierPath];
            [p moveToPoint:CGPointMake(x + w * 0.24, y + h * 0.08)];
            [p addLineToPoint:CGPointMake(x + w * 0.76, y + h * 0.08)];
            [p addLineToPoint:CGPointMake(x + w * 0.76, y + h * 0.92)];
            [p addLineToPoint:CGPointMake(x + w * 0.50, y + h * 0.70)];
            [p addLineToPoint:CGPointMake(x + w * 0.24, y + h * 0.92)];
            [p closePath];
            if (active) [p fill]; else [p stroke];
            break;
        }
        case DKInsRailKindMore: {
            for (NSInteger i = 0; i < 3; i++) {
                CGFloat cx = x + w * (0.22 + 0.28 * i);
                CGContextFillEllipseInRect(ctx, CGRectMake(cx - 2.2, y + h * 0.5 - 2.2, 4.4, 4.4));
            }
            break;
        }
        case DKInsRailKindMusic: {
            UIBezierPath *p = [UIBezierPath bezierPath];
            [p moveToPoint:CGPointMake(x + w * 0.62, y + h * 0.10)];
            [p addLineToPoint:CGPointMake(x + w * 0.62, y + h * 0.72)];
            [p moveToPoint:CGPointMake(x + w * 0.62, y + h * 0.10)];
            [p addQuadCurveToPoint:CGPointMake(x + w * 0.88, y + h * 0.30)
                      controlPoint:CGPointMake(x + w * 0.84, y + h * 0.12)];
            [p stroke];
            CGContextFillEllipseInRect(ctx, CGRectMake(x + w * 0.30, y + h * 0.68, w * 0.34, h * 0.24));
            break;
        }
        case DKInsRailKindAvatar:
            break;
    }
}

#pragma mark - 右侧栏按钮

@interface DKInsRailButton : UIControl
@property (nonatomic, assign) DKInsRailKind kind;
@property (nonatomic, assign) BOOL active;
@property (nonatomic, strong) UILabel *countLabel;
@property (nonatomic, strong) UIImageView *coverView;
@property (nonatomic, strong) DKInstagramIconView *iconView;
@end

static DKInstagramIconKind DKInsIconKindForRailKind(DKInsRailKind kind) {
    switch (kind) {
        case DKInsRailKindLike: return DKInstagramIconKindLike;
        case DKInsRailKindComment: return DKInstagramIconKindComment;
        case DKInsRailKindRepost: return DKInstagramIconKindRepost;
        case DKInsRailKindShare: return DKInstagramIconKindShare;
        case DKInsRailKindFavorite: return DKInstagramIconKindFavorite;
        case DKInsRailKindMore: return DKInstagramIconKindMore;
        default: return DKInstagramIconKindNone;
    }
}

@implementation DKInsRailButton

- (instancetype)initWithKind:(DKInsRailKind)kind {
    if (self = [super initWithFrame:CGRectZero]) {
        _kind = kind;
        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO;
        _countLabel = [[UILabel alloc] init];
        _countLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
        _countLabel.textColor = UIColor.whiteColor;
        _countLabel.textAlignment = NSTextAlignmentCenter;
        _countLabel.shadowColor = [UIColor colorWithWhite:0 alpha:0.45];
        _countLabel.shadowOffset = CGSizeMake(0, 1);
        [self addSubview:_countLabel];
        _coverView = [[UIImageView alloc] init];
        _coverView.contentMode = UIViewContentModeScaleAspectFill;
        _coverView.clipsToBounds = YES;
        _coverView.layer.cornerRadius = 7;
        _coverView.layer.borderWidth = 1.5;
        _coverView.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.85].CGColor;
        _coverView.hidden = YES;
        [self addSubview:_coverView];
        // 图标素材用 DYe 的 DKInstagramIconView（24×24 矢量路径），不自创。
        DKInstagramIconKind iconKind = DKInsIconKindForRailKind(kind);
        if (iconKind != DKInstagramIconKindNone) {
            _iconView = [[DKInstagramIconView alloc] initWithKind:iconKind];
            _iconView.userInteractionEnabled = NO;
            [self addSubview:_iconView];
        }
    }
    return self;
}

- (void)setActive:(BOOL)active {
    if (_active == active) return;
    _active = active;
    // 只取 DYe 图标素材，状态切换保持 test2 自己的静态方式。
    [self.iconView setActive:active animated:NO];
    [self setNeedsDisplay];
}

- (void)setCountText:(NSString *)text {
    self.countLabel.text = text;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds), h = CGRectGetHeight(self.bounds);
    BOOL hasCount = self.countLabel.text.length > 0;
    CGFloat iconSide = MIN(w, hasCount ? h - 18 : h) * 0.82;
    self.coverView.frame = CGRectMake((w - iconSide) / 2, 2, iconSide, iconSide);
    CGFloat glyphSide = MIN(w, hasCount ? h - 18 : h) * 0.72;
    self.iconView.frame = CGRectMake((w - glyphSide) / 2,
        hasCount ? (h - 18 - glyphSide) / 2 : (h - glyphSide) / 2,
        glyphSide, glyphSide);
    self.countLabel.frame = CGRectMake(-6, h - 18, w + 12, 16);
    self.countLabel.hidden = !hasCount;
}

- (void)drawRect:(CGRect)rect {
    if (self.iconView) return; // DYe 图标视图自绘，不再手绘
    if (self.kind == DKInsRailKindMusic && !self.coverView.hidden) return;
    if (self.kind == DKInsRailKindAvatar && !self.coverView.hidden) return;
    CGFloat w = CGRectGetWidth(self.bounds), h = CGRectGetHeight(self.bounds);
    BOOL hasCount = self.countLabel.text.length > 0;
    CGFloat side = MIN(w, hasCount ? h - 18 : h) * 0.72;
    CGRect iconRect = CGRectMake((w - side) / 2, (hasCount ? (h - 18 - side) / 2 : (h - side) / 2), side, side);
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGContextSetShadowWithColor(ctx, CGSizeMake(0, 1), 3,
                                [UIColor colorWithWhite:0 alpha:0.45].CGColor);
    DKInsDrawRailIcon(ctx, self.kind, iconRect, self.active);
}

@end

#pragma mark - 图片加载（头像/音乐封面）

static NSCache<NSString *, UIImage *> *DKInsPlaybackImageCache(void) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [[NSCache alloc] init]; cache.countLimit = 80; });
    return cache;
}

static void DKInsPlaybackLoadImage(NSString *urlString, UIImageView *target) {
    if (urlString.length == 0 || !target) return;
    UIImage *cached = [DKInsPlaybackImageCache() objectForKey:urlString];
    if (cached) { target.image = cached; return; }
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) return;
    __weak UIImageView *weakTarget = target;
    [[[NSURLSession sharedSession] dataTaskWithURL:url
        completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            if (!data || error) return;
            UIImage *image = [UIImage imageWithData:data];
            if (!image) return;
            [DKInsPlaybackImageCache() setObject:image forKey:urlString];
            dispatch_async(dispatch_get_main_queue(), ^{
                if ([weakTarget.accessibilityIdentifier isEqualToString:urlString]) {
                    weakTarget.image = image;
                }
            });
        }] resume];
    target.accessibilityIdentifier = urlString;
}

#pragma mark - 覆盖层

static const void *kDKInsPlaybackOverlayKey = &kDKInsPlaybackOverlayKey;
static const void *kDKInsPlaybackSavedAlphaKey = &kDKInsPlaybackSavedAlphaKey;
static const void *kDKInsPlaybackGestureKey = &kDKInsPlaybackGestureKey;

static NSHashTable *DKInsPlaybackLiveOverlays(void) {
    static NSHashTable *table;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ table = [NSHashTable weakObjectsHashTable]; });
    return table;
}

void DKInsPlaybackAttachToInteraction(UIViewController *interactionVC);
static void DKInsPlaybackScheduleReevaluate(void);

@interface DKInsPlaybackOverlay : UIView
@property (nonatomic, weak) UIViewController *interactionVC;
@property (nonatomic, strong) UIVisualEffectView *bottomBlurView;
@property (nonatomic, strong) CAGradientLayer *bottomGradient;
@property (nonatomic, strong) NSMutableDictionary<NSNumber *, DKInsRailButton *> *railButtons;
@property (nonatomic, strong) UIView *authorBar;
@property (nonatomic, strong) UIImageView *avatarView;
@property (nonatomic, strong) CAGradientLayer *avatarRing;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UIButton *followButton;
@property (nonatomic, strong) UILabel *captionLabel;
@property (nonatomic, strong) UILabel *musicLabel;
@property (nonatomic, strong) UILabel *dateLabel;
@property (nonatomic, strong) NSTimer *alternateTimer;
@property (nonatomic, assign) BOOL showingMusicSlot;
@property (nonatomic, assign) BOOL captionExpanded;
@property (nonatomic, assign) BOOL cleanMode;
@property (nonatomic, copy) NSString *lastAwemeID;
@property (nonatomic, assign) NSTimeInterval lastRefreshAt;
@property (nonatomic, strong) DKInsAuthorSnapshot *snapshot;
- (void)refreshFromHost;
- (void)restoreHost;
- (void)applyHostVisibility;
@end

BOOL DKInsPlaybackHostViewSuppressed(UIView *view) {
    if (!view) return NO;
    return objc_getAssociatedObject(view, kDKInsPlaybackSavedAlphaKey) != nil;
}

@implementation DKInsPlaybackOverlay

- (instancetype)initWithInteraction:(UIViewController *)vc {
    if (self = [super initWithFrame:vc.view.bounds]) {
        _interactionVC = vc;
        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;

        _bottomBlurView = [[UIVisualEffectView alloc]
            initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleDark]];
        _bottomBlurView.userInteractionEnabled = NO;
        [self addSubview:_bottomBlurView];
        _bottomGradient = [CAGradientLayer layer];
        _bottomGradient.colors = @[ (id)[UIColor colorWithWhite:0 alpha:0].CGColor,
                                    (id)[UIColor colorWithWhite:0 alpha:0.55].CGColor ];
        [self.layer addSublayer:_bottomGradient];

        _railButtons = [NSMutableDictionary dictionary];
        for (NSNumber *kindNum in @[ @(DKInsRailKindAvatar), @(DKInsRailKindLike),
                                     @(DKInsRailKindComment), @(DKInsRailKindRepost),
                                     @(DKInsRailKindShare), @(DKInsRailKindFavorite),
                                     @(DKInsRailKindMore), @(DKInsRailKindMusic) ]) {
            DKInsRailButton *button = [[DKInsRailButton alloc] initWithKind:kindNum.integerValue];
            [button addTarget:self action:@selector(railButtonTapped:)
             forControlEvents:UIControlEventTouchUpInside];
            [self addSubview:button];
            _railButtons[kindNum] = button;
        }

        _authorBar = [[UIView alloc] init];
        [self addSubview:_authorBar];
        _avatarView = [[UIImageView alloc] init];
        _avatarView.contentMode = UIViewContentModeScaleAspectFill;
        _avatarView.clipsToBounds = YES;
        _avatarView.layer.cornerRadius = 17;
        _avatarView.userInteractionEnabled = YES;
        [_avatarView addGestureRecognizer:
            [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(avatarTapped)]];
        [_authorBar addSubview:_avatarView];
        _avatarRing = [CAGradientLayer layer];
        _avatarRing.colors = @[ (id)[UIColor colorWithRed:0.98 green:0.65 blue:0.15 alpha:1].CGColor,
                                (id)[UIColor colorWithRed:0.85 green:0.15 blue:0.45 alpha:1].CGColor,
                                (id)[UIColor colorWithRed:0.55 green:0.25 blue:0.85 alpha:1].CGColor ];
        _avatarRing.startPoint = CGPointMake(0, 1);
        _avatarRing.endPoint = CGPointMake(1, 0);
        [_authorBar.layer insertSublayer:_avatarRing atIndex:0];

        _nameLabel = [[UILabel alloc] init];
        _nameLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightBold];
        _nameLabel.textColor = UIColor.whiteColor;
        _nameLabel.shadowColor = [UIColor colorWithWhite:0 alpha:0.5];
        _nameLabel.shadowOffset = CGSizeMake(0, 1);
        _nameLabel.userInteractionEnabled = YES;
        [_nameLabel addGestureRecognizer:
            [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(avatarTapped)]];
        [_authorBar addSubview:_nameLabel];

        // 关注按钮素材/样式对齐 DYe 作者区：描边胶囊，非蓝底。
        _followButton = [UIButton buttonWithType:UIButtonTypeCustom];
        _followButton.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        _followButton.layer.cornerRadius = 7.5;
        _followButton.layer.cornerCurve = kCACornerCurveContinuous;
        _followButton.layer.borderWidth = 1;
        _followButton.contentEdgeInsets = UIEdgeInsetsMake(0, 11, 0, 11);
        [_followButton addTarget:self action:@selector(followTapped)
                forControlEvents:UIControlEventTouchUpInside];
        [_authorBar addSubview:_followButton];

        _captionLabel = [[UILabel alloc] init];
        _captionLabel.font = [UIFont systemFontOfSize:14];
        _captionLabel.textColor = UIColor.whiteColor;
        _captionLabel.numberOfLines = 2;
        _captionLabel.shadowColor = [UIColor colorWithWhite:0 alpha:0.5];
        _captionLabel.shadowOffset = CGSizeMake(0, 1);
        _captionLabel.userInteractionEnabled = YES;
        [_captionLabel addGestureRecognizer:
            [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(captionTapped)]];
        [_authorBar addSubview:_captionLabel];

        _musicLabel = [[UILabel alloc] init];
        _musicLabel.font = [UIFont systemFontOfSize:13];
        _musicLabel.textColor = [UIColor colorWithWhite:1 alpha:0.92];
        _musicLabel.shadowColor = [UIColor colorWithWhite:0 alpha:0.5];
        _musicLabel.shadowOffset = CGSizeMake(0, 1);
        _musicLabel.userInteractionEnabled = YES;
        [_musicLabel addGestureRecognizer:
            [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(musicTapped)]];
        [_authorBar addSubview:_musicLabel];

        _dateLabel = [[UILabel alloc] init];
        _dateLabel.font = [UIFont systemFontOfSize:12];
        _dateLabel.textColor = [UIColor colorWithWhite:1 alpha:0.65];
        [_authorBar addSubview:_dateLabel];
    }
    return self;
}

- (void)dealloc {
    [_alternateTimer invalidate];
}

// 覆盖层铺满交互层，但只拦截自己控件的触摸，其余全部透传给抖音原生手势
// （滑动翻页、双击点赞、长按面板、进度拖动都不受影响）。
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    if (self.hidden || self.alpha < 0.01) return nil;
    for (UIView *sub in [self.subviews reverseObjectEnumerator]) {
        if (sub.hidden || sub.alpha < 0.01 || !sub.userInteractionEnabled) continue;
        if (sub == self.bottomBlurView) continue;
        CGPoint local = [self convertPoint:point toView:sub];
        UIView *hit = [sub hitTest:local withEvent:event];
        if (hit && hit != sub) return hit;
        if (hit == sub && sub != self.authorBar) return hit;
        if (hit == self.authorBar) {
            // 作者区空白处透传，只让头像/昵称/关注/文案/音乐行响应。
            for (UIView *inner in self.authorBar.subviews) {
                if (inner.hidden || !inner.userInteractionEnabled) continue;
                CGPoint innerPoint = [self convertPoint:point toView:inner];
                if ([inner pointInside:innerPoint withEvent:event]) return inner;
            }
            return nil;
        }
    }
    return nil;
}

- (void)didMoveToWindow {
    [super didMoveToWindow];
    [self.alternateTimer invalidate];
    self.alternateTimer = nil;
    if (self.window) {
        [self setNeedsLayout];
        // cell 复用/切 tab 回来重新入窗时，hidden 可能还停留在闸门藏的状态，
        // 安排重判定恢复（相交检查保证不在播放页的不误显）。
        DKInsPlaybackScheduleReevaluate();
        __weak __typeof(self) weakSelf = self;
        self.alternateTimer = [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES
            block:^(__unused NSTimer *timer) { [weakSelf alternateMoreMusicSlot]; }];
    }
}

#pragma mark 原生行定位

- (UIView *)nativeRowForKind:(DKInsRailKind)kind {
    UIViewController *vc = self.interactionVC;
    UIView *right = [vc respondsToSelector:@selector(rightContainerView)]
        ? [(AWEPlayInteractionViewController *)vc rightContainerView] : nil;
    if (![right isKindOfClass:UIStackView.class]) return nil;
    // 行身份以原生按钮图标名为准（DKInteractionIconRules 已实机验证的
    // 图标族），元素类名只作兜底：旧实现只猜元素类名，点赞/分享/收藏
    // 定位错行或定位不到，计数错位且点击无反应。
    NSArray<NSString *> *iconNeedles = nil;
    NSArray<NSString *> *needles = nil;
    switch (kind) {
        case DKInsRailKindLike:
            iconNeedles = @[ @"icon_home_like", @"img_like_mask" ];
            needles = @[ @"LikeElement", @"DiggElement" ]; break;
        case DKInsRailKindComment:
            iconNeedles = @[ @"icon_home_comment" ];
            needles = @[ @"CommentElement" ]; break;
        case DKInsRailKindFavorite:
            iconNeedles = @[ @"icon_home_favorite", @"icon_home_unfavorite", @"img_collect_mask" ];
            needles = @[ @"FavoriteElement", @"CollectElement" ]; break;
        case DKInsRailKindShare:
            iconNeedles = @[ @"iconHomeShareRight", @"icon_home_share", @"img_share_mask" ];
            needles = @[ @"ShareElement" ]; break;
        case DKInsRailKindMore:
            iconNeedles = @[ @"icon_home_more" ];
            needles = @[ @"MoreElement", @"MenuElement" ]; break;
        case DKInsRailKindMusic:
            iconNeedles = @[];
            needles = @[ @"MusicElement" ]; break;
        case DKInsRailKindAvatar:
            iconNeedles = @[];
            needles = @[ @"AvatarElement", @"ProfileElement" ]; break;
        case DKInsRailKindRepost:
            iconNeedles = @[]; needles = @[]; break;
    }
    for (UIView *row in ((UIStackView *)right).arrangedSubviews) {
        NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:row];
        while (queue.count) {
            UIView *view = queue.firstObject;
            [queue removeObjectAtIndex:0];
            if ([view respondsToSelector:@selector(imageNameString)]) {
                NSString *name = [(AWEFeedVideoButton *)view imageNameString];
                for (NSString *needle in iconNeedles) {
                    if ([name containsString:needle]) return row;
                }
            }
            [queue addObjectsFromArray:view.subviews];
        }
    }
    for (UIView *row in ((UIStackView *)right).arrangedSubviews) {
        NSString *cls = @"";
        @try { cls = [row valueForKey:@"elementClassName"] ?: @""; }
        @catch (__unused NSException *e) {}
        if (!cls.length) {
            id element = nil;
            @try { element = [row valueForKey:@"element"]; } @catch (__unused NSException *e) {}
            cls = element ? NSStringFromClass([element class]) : @"";
        }
        for (NSString *needle in needles) {
            if ([cls containsString:needle]) return row;
        }
    }
    return nil;
}

- (NSString *)countTextInRow:(UIView *)row {
    if (!row) return nil;
    NSMutableArray<UIView *> *queue = [NSMutableArray arrayWithObject:row];
    while (queue.count) {
        UIView *view = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if ([view isKindOfClass:UILabel.class]) {
            NSString *text = ((UILabel *)view).text;
            if (text.length && [text rangeOfCharacterFromSet:
                    NSCharacterSet.decimalDigitCharacterSet].location != NSNotFound) {
                return text;
            }
        }
        [queue addObjectsFromArray:view.subviews];
    }
    return nil;
}

- (BOOL)activeStateInRow:(UIView *)row {
    NSMutableArray<UIView *> *queue = row ? [NSMutableArray arrayWithObject:row] : nil;
    while (queue.count) {
        UIView *view = queue.firstObject;
        [queue removeObjectAtIndex:0];
        if ([view respondsToSelector:@selector(imageNameString)]) {
            NSString *name = [(AWEFeedVideoButton *)view imageNameString];
            if ([name containsString:@"after"] || [name containsString:@"active"]) return YES;
            if (name.length) return NO;
        }
        [queue addObjectsFromArray:view.subviews];
    }
    return NO;
}

#pragma mark 显隐与刷新

- (void)applyHostVisibility {
    UIViewController *vc = self.interactionVC;
    if (![vc isKindOfClass:NSClassFromString(@"AWEPlayInteractionViewController")]) return;
    AWEPlayInteractionViewController *interaction = (AWEPlayInteractionViewController *)vc;
    // 清屏时覆盖层元素隐藏，原生容器必须继续隐藏而不是还原，
    // 否则清屏反而把原生栏放出来。
    BOOL railOn = DKInsPlaybackRightRailActive() || self.cleanMode;
    BOOL authorOn = DKInsPlaybackAuthorActive() || self.cleanMode;
    [self setHostView:interaction.rightContainerView hidden:railOn];
    [self setHostView:interaction.leftContainerView hidden:authorOn];
    [self setHostView:interaction.bottomContainerView hidden:authorOn];
}

- (void)setHostView:(UIView *)view hidden:(BOOL)hidden {
    if (!view) return;
    NSNumber *saved = objc_getAssociatedObject(view, kDKInsPlaybackSavedAlphaKey);
    if (hidden) {
        if (!saved) {
            // 保存 alpha 与 hidden 两项原值（alpha 存数值，hidden 存符号位）。
            double packed = view.alpha * (view.hidden ? -1 : 1);
            objc_setAssociatedObject(view, kDKInsPlaybackSavedAlphaKey,
                                     @(packed), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        // 只设 alpha 不够：抖音出现/滑动时对容器做淡入动画，presentation
        // layer 会在动画期间把原生栏画出来与覆盖层重叠（实机截图证据）。
        // 杀掉在途动画并直接 hidden，动画与模型值一起断掉。
        [view.layer removeAllAnimations];
        if (view.alpha != 0) view.alpha = 0;
        if (!view.hidden) view.hidden = YES;
        view.userInteractionEnabled = NO;
    } else if (saved) {
        double packed = saved.doubleValue;
        objc_setAssociatedObject(view, kDKInsPlaybackSavedAlphaKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        view.hidden = packed < 0;
        view.alpha = fabs(packed);
        view.userInteractionEnabled = YES;
    }
}

- (void)restoreHost {
    UIViewController *vc = self.interactionVC;
    if (![vc isKindOfClass:NSClassFromString(@"AWEPlayInteractionViewController")]) return;
    AWEPlayInteractionViewController *interaction = (AWEPlayInteractionViewController *)vc;
    [self setHostView:interaction.rightContainerView hidden:NO];
    [self setHostView:interaction.leftContainerView hidden:NO];
    [self setHostView:interaction.bottomContainerView hidden:NO];
}

- (BOOL)kindVisible:(DKInsRailKind)kind {
    switch (kind) {
        case DKInsRailKindAvatar: return DKPrefBool(DKKeyInsRightCleanAvatarMusic);
        case DKInsRailKindLike: return !DKPrefBool(DKKeyInsBtnLike);
        case DKInsRailKindComment: return !DKPrefBool(DKKeyInsBtnComment);
        case DKInsRailKindRepost: return !DKPrefBool(DKKeyInsPlaybackRepost);
        case DKInsRailKindShare: return !DKPrefBool(DKKeyInsBtnShare);
        case DKInsRailKindFavorite: return !DKPrefBool(DKKeyInsBtnFavorite);
        case DKInsRailKindMore: return !DKPrefBool(DKKeyInsBtnMore);
        case DKInsRailKindMusic: return !DKPrefBool(DKKeyInsPlaybackMusicSquare);
    }
    return YES;
}

- (void)refreshFromHost {
    if (!DKInsPlaybackActive()) return;
    UIViewController *vc = self.interactionVC;
    if (!vc.viewIfLoaded.window && !vc.viewIfLoaded.superview) return;
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;
    DKInsAuthorSnapshot *snapshot = DKInsReadAuthorSnapshotFast(vc, YES);
    BOOL sameWork = [snapshot.awemeID isEqualToString:self.lastAwemeID];
    if (sameWork && now - self.lastRefreshAt < 0.6) return;
    self.lastRefreshAt = now;
    if (!sameWork) {
        self.lastAwemeID = snapshot.awemeID;
        self.captionExpanded = NO;
        self.captionLabel.numberOfLines = 2;
    }
    self.snapshot = snapshot;

    self.nameLabel.text = snapshot.authorName.length ? snapshot.authorName : @"";
    self.captionLabel.text = snapshot.captionText ?: @"";
    self.musicLabel.text = snapshot.musicTitle.length
        ? [NSString stringWithFormat:@"♪ %@", snapshot.musicTitle] : @"";
    self.dateLabel.text = snapshot.publishDateText ?: @"";
    if (snapshot.liveAvatarImage) {
        self.avatarView.image = snapshot.liveAvatarImage;
        self.avatarView.accessibilityIdentifier = nil;
    } else {
        DKInsPlaybackLoadImage(snapshot.avatarURL, self.avatarView);
    }
    BOOL followed = snapshot.followStatus > 0;
    BOOL showFollow = !snapshot.isSelfAuthor && !DKPrefBool(DKKeyInsShowFollowButton);
    self.followButton.hidden = !showFollow;
    [self.followButton setTitle:snapshot.followStatus == 2 ? @"互相关注"
        : (followed ? @"已关注" : @"关注") forState:UIControlStateNormal];
    [self.followButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    self.followButton.backgroundColor = followed
        ? [UIColor colorWithWhite:1 alpha:0.16]
        : [UIColor colorWithWhite:0 alpha:0.12];
    self.followButton.layer.borderColor = [UIColor colorWithWhite:1
        alpha:followed ? 0.38 : 0.62].CGColor;

    for (NSNumber *kindNum in self.railButtons) {
        DKInsRailKind kind = kindNum.integerValue;
        DKInsRailButton *button = self.railButtons[kindNum];
        if (kind == DKInsRailKindRepost) {
            BOOL active = NO, supported = NO;
            long long count = 0;
            DKInsQueryRepostState(vc, &active, &count, &supported);
            button.active = active;
            [button setCountText:count > 0 ? DKInsFormatCountString(count) : nil];
        } else if (kind == DKInsRailKindMusic) {
            [button setCountText:nil];
            if (snapshot.liveMusicCoverImage) {
                button.coverView.image = snapshot.liveMusicCoverImage;
                button.coverView.hidden = NO;
            } else if (snapshot.musicCoverURL.length) {
                button.coverView.hidden = NO;
                DKInsPlaybackLoadImage(snapshot.musicCoverURL, button.coverView);
            } else {
                button.coverView.hidden = YES;
            }
            [button setNeedsDisplay];
        } else if (kind == DKInsRailKindAvatar) {
            [button setCountText:nil];
            button.coverView.layer.cornerRadius = 17;
            if (snapshot.liveAvatarImage) {
                button.coverView.image = snapshot.liveAvatarImage;
                button.coverView.hidden = NO;
            } else if (snapshot.avatarURL.length) {
                button.coverView.hidden = NO;
                DKInsPlaybackLoadImage(snapshot.avatarURL, button.coverView);
            } else {
                button.coverView.hidden = YES;
            }
            [button setNeedsDisplay];
        } else {
            UIView *row = [self nativeRowForKind:kind];
            [button setCountText:[self countTextInRow:row]];
            button.active = [self activeStateInRow:row];
        }
    }
    [self applyHostVisibility];
    [self setNeedsLayout];
}

#pragma mark 布局

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = CGRectGetWidth(self.bounds);
    CGFloat height = CGRectGetHeight(self.bounds);
    if (width <= 0 || height <= 0) return;
    // 串页兜底：不在窗口或与窗口不相交时整层不画（切 tab/主页残留）。
    if (!self.window) { self.authorBar.hidden = YES; return; }
    CGRect selfInWindow = [self convertRect:self.bounds toView:nil];
    if (!CGRectIntersectsRect(selfInWindow, self.window.bounds)) {
        self.authorBar.hidden = YES;
        for (NSNumber *k in self.railButtons) self.railButtons[k].hidden = YES;
        return;
    }

    BOOL clean = self.cleanMode || DKInsPlaybackCleanForced();
    BOOL railOn = DKInsPlaybackRightRailActive() && !clean;
    BOOL authorOn = DKInsPlaybackAuthorActive() && !clean;
    BOOL blurOn = DKInsPlaybackBottomBlurActive() && !clean;
    self.bottomBlurView.hidden = !blurOn;
    self.bottomGradient.hidden = !blurOn;
    CGRect blurRect = CGRectMake(0, height - 210, width, 210);
    self.bottomBlurView.frame = blurRect;
    self.bottomGradient.frame = CGRectMake(0, height - 260, width, 260);
    if (blurOn) {
        CAGradientLayer *mask = [CAGradientLayer layer];
        mask.frame = self.bottomBlurView.bounds;
        mask.colors = @[ (id)[UIColor colorWithWhite:0 alpha:0].CGColor,
                         (id)[UIColor colorWithWhite:0 alpha:1].CGColor ];
        self.bottomBlurView.layer.mask = mask;
    }

    // 右侧栏：底边锚定原生右侧栈底边，不整体上移；底栏原样不动。
    CGFloat scale = DKPrefFraction(DKKeyInsRightStackScale, 100);
    scale = MAX(0.6, MIN(1.4, scale));
    CGFloat spacingScale = MAX(0.5, MIN(1.8, DKPrefFraction(DKKeyInsRightStackSpacing, 100)));
    CGFloat offsetX = (DKPrefFraction(DKKeyInsRightStackOffsetX, 50) - 0.5) * 40;
    CGFloat railAlpha = MAX(0.2, MIN(1.0, DKPrefFraction(DKKeyInsRightStackAlpha, 100)));

    CGFloat anchorBottom = height - 120;
    UIViewController *vc = self.interactionVC;
    if ([vc respondsToSelector:@selector(rightContainerView)]) {
        UIView *right = [(AWEPlayInteractionViewController *)vc rightContainerView];
        if (right && right.superview && vc.viewIfLoaded) {
            // 锚点必须在交互层本地坐标里算：convertRect:toView:self 在
            // overlay 尚未入层级/ cell 在屏外时走窗口坐标，cell 的滚动
            // 偏移会把底边拉到屏幕上半部（实机右侧栏飘到右上、评论键
            // 被顶栏遮住正是这个）。先转到 vc.view 本地，再减 overlay
            // 在 vc.view 中的原点，与滚动位置无关。
            CGRect frame = [right.superview convertRect:right.frame
                                                 toView:vc.viewIfLoaded];
            CGFloat bottom = CGRectGetMaxY(frame) - CGRectGetMinY(self.frame);
            if (CGRectGetHeight(frame) > 40 && bottom > height * 0.5 &&
                bottom <= height + 1) {
                anchorBottom = bottom;
            }
        }
    }

    NSArray<NSNumber *> *order = @[ @(DKInsRailKindAvatar), @(DKInsRailKindLike),
                                    @(DKInsRailKindComment), @(DKInsRailKindRepost),
                                    @(DKInsRailKindShare), @(DKInsRailKindFavorite) ];
    CGFloat itemW = 52 * scale;
    CGFloat itemH = 60 * scale;
    CGFloat gap = 6 * spacingScale;
    CGFloat railX = width - itemW - 8 + offsetX;

    BOOL moreVisible = [self kindVisible:DKInsRailKindMore];
    BOOL musicVisible = [self kindVisible:DKInsRailKindMusic];
    BOOL slotVisible = moreVisible || musicVisible;
    CGFloat slotH = slotVisible ? itemH : 0;
    CGFloat cursorBottom = anchorBottom;
    DKInsRailButton *moreButton = self.railButtons[@(DKInsRailKindMore)];
    DKInsRailButton *musicButton = self.railButtons[@(DKInsRailKindMusic)];
    CGRect slotFrame = CGRectMake(railX, cursorBottom - slotH, itemW, slotH);
    moreButton.frame = slotFrame;
    musicButton.frame = slotFrame;
    moreButton.hidden = !railOn || !moreVisible || (musicVisible && self.showingMusicSlot);
    musicButton.hidden = !railOn || !musicVisible || (moreVisible && !self.showingMusicSlot);
    moreButton.alpha = railAlpha;
    musicButton.alpha = railAlpha;
    cursorBottom -= slotH + (slotVisible ? gap : 0);

    for (NSNumber *kindNum in [order reverseObjectEnumerator]) {
        DKInsRailKind kind = kindNum.integerValue;
        DKInsRailButton *button = self.railButtons[kindNum];
        BOOL visible = railOn && [self kindVisible:kind];
        button.hidden = !visible;
        button.alpha = railAlpha;
        if (!visible) continue;
        cursorBottom -= itemH;
        button.frame = CGRectMake(railX, cursorBottom, itemW, itemH);
        cursorBottom -= gap;
    }

    // 左下作者区：底边与右侧栏底边对齐，宽度避开右侧栏。
    self.authorBar.hidden = !authorOn;
    if (authorOn) {
        CGFloat barW = MIN(320, width - itemW - 36);
        CGFloat captionH = 0;
        if (self.captionLabel.text.length) {
            CGSize fit = [self.captionLabel sizeThatFits:CGSizeMake(barW, CGFLOAT_MAX)];
            captionH = MIN(fit.height, self.captionExpanded ? 120 : 40);
        }
        CGFloat musicH = self.musicLabel.text.length ? 20 : 0;
        CGFloat dateH = self.dateLabel.text.length ? 16 : 0;
        CGFloat barH = 38 + (captionH ? captionH + 6 : 0) + musicH + dateH;
        CGFloat barY = anchorBottom - barH;
        self.authorBar.frame = CGRectMake(12, barY, barW, barH);
        self.avatarRing.frame = CGRectMake(-2, -2, 38, 38);
        self.avatarRing.cornerRadius = 19;
        // 渐变环用遮罩只留边缘
        CAShapeLayer *ringMask = [CAShapeLayer layer];
        ringMask.path = [UIBezierPath bezierPathWithOvalInRect:
            CGRectInset(self.avatarRing.bounds, 1, 1)].CGPath;
        ringMask.fillColor = UIColor.clearColor.CGColor;
        ringMask.strokeColor = UIColor.blackColor.CGColor;
        ringMask.lineWidth = 2.5;
        self.avatarRing.mask = ringMask;
        self.avatarView.frame = CGRectMake(0, 0, 34, 34);
        CGFloat nameFit = [self.nameLabel sizeThatFits:CGSizeMake(barW, 22)].width;
        CGFloat nameW = MAX(40, MIN(nameFit, barW - 120));
        self.nameLabel.frame = CGRectMake(42, 6, nameW, 22);
        self.followButton.frame = CGRectMake(42 + nameW + 10, 4, 58, 26);
        CGFloat y = 38;
        if (captionH) {
            self.captionLabel.frame = CGRectMake(0, y + 6, barW, captionH);
            y += captionH + 6;
        } else {
            self.captionLabel.frame = CGRectZero;
        }
        self.musicLabel.frame = musicH ? CGRectMake(0, y, barW, 20) : CGRectZero;
        y += musicH;
        self.dateLabel.frame = dateH ? CGRectMake(0, y, barW, 16) : CGRectZero;
    }
}

- (void)alternateMoreMusicSlot {
    if (!DKInsPlaybackRightRailActive()) return;
    if (![self kindVisible:DKInsRailKindMore] || ![self kindVisible:DKInsRailKindMusic]) return;
    self.showingMusicSlot = !self.showingMusicSlot;
    DKInsRailButton *moreButton = self.railButtons[@(DKInsRailKindMore)];
    DKInsRailButton *musicButton = self.railButtons[@(DKInsRailKindMusic)];
    [UIView transitionWithView:self duration:0.35
                       options:UIViewAnimationOptionTransitionCrossDissolve
                    animations:^{
                        moreButton.hidden = self.showingMusicSlot;
                        musicButton.hidden = !self.showingMusicSlot;
                    } completion:nil];
}

#pragma mark 动作

- (void)showToast:(NSString *)text {
    UILabel *toast = [[UILabel alloc] init];
    toast.text = text;
    toast.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    toast.textColor = UIColor.whiteColor;
    toast.backgroundColor = [UIColor colorWithWhite:0 alpha:0.72];
    toast.textAlignment = NSTextAlignmentCenter;
    toast.layer.cornerRadius = 16;
    toast.clipsToBounds = YES;
    [toast sizeToFit];
    CGRect frame = toast.frame;
    frame.size.width += 32;
    frame.size.height = 34;
    frame.origin = CGPointMake((CGRectGetWidth(self.bounds) - frame.size.width) / 2,
                               CGRectGetHeight(self.bounds) * 0.72);
    toast.frame = frame;
    [self addSubview:toast];
    [UIView animateWithDuration:0.3 delay:1.4 options:0 animations:^{
        toast.alpha = 0;
    } completion:^(__unused BOOL finished) { [toast removeFromSuperview]; }];
}

- (void)railButtonTapped:(DKInsRailButton *)button {
    UIViewController *vc = self.interactionVC;
    [UIView animateWithDuration:0.12 animations:^{
        button.transform = CGAffineTransformMakeScale(0.86, 0.86);
    } completion:^(__unused BOOL finished) {
        [UIView animateWithDuration:0.18 animations:^{
            button.transform = CGAffineTransformIdentity;
        }];
    }];
    switch (button.kind) {
        case DKInsRailKindAvatar:
            DKInsOpenAuthorProfile(vc);
            break;
        case DKInsRailKindComment:
            if (!DKInsOpenCommentPanelForInteractionVC(vc)) {
                UIView *row = [self nativeRowForKind:button.kind];
                if (row) DKInsInvokeNativeTapOnView(row);
            }
            break;
        case DKInsRailKindRepost: {
            BOOL wasActive = button.active;
            if (DKInsTriggerRepostAction(vc)) {
                [self showToast:wasActive ? @"已取消转发" : @"已转发"];
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)),
                               dispatch_get_main_queue(), ^{ [self refreshFromHost]; });
            } else {
                [self showToast:@"转发入口未找到"];
            }
            break;
        }
        case DKInsRailKindMusic:
            DKInsOpenMusicDetail(vc);
            break;
        case DKInsRailKindMore: {
            UIView *row = [self nativeRowForKind:button.kind];
            if (!row || !DKInsInvokeNativeTapOnView(row)) {
                DKInsTriggerNativeLongPressPanel(vc);
            }
            break;
        }
        default: {
            UIView *row = [self nativeRowForKind:button.kind];
            // AWEFeedVideoButton 的点击是 block 驱动（touchUpInsideBlock /
            // _onTouchUpInside，调试包类头证据），没有注册 target 时
            // sendActions 静默无反应——收藏/分享无效正是这个。优先直接
            // 调原生按钮的 _onTouchUpInside，祖先 hidden 不影响它。
            BOOL fired = NO;
            NSMutableArray<UIView *> *scan =
                row ? [NSMutableArray arrayWithObject:row] : nil;
            while (scan.count && !fired) {
                UIView *view = scan.firstObject;
                [scan removeObjectAtIndex:0];
                if ([view isKindOfClass:NSClassFromString(@"AWEFeedVideoButton")] &&
                    [view respondsToSelector:NSSelectorFromString(@"_onTouchUpInside")]) {
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Warc-performSelector-leaks"
                    [view performSelector:NSSelectorFromString(@"_onTouchUpInside")];
#pragma clang diagnostic pop
                    fired = YES;
                    break;
                }
                [scan addObjectsFromArray:view.subviews];
            }
            if (DKPrefBool(DKKeyInsMoreMenuDebug)) {
                NSLog(@"[DKInsPlayback] tap kind=%ld row=%@ fired=%d",
                      (long)button.kind, row, fired);
            }
            if (row && !fired && !DKInsInvokeNativeTapOnView(row)) {
                // 桥接只查一层子视图；原生按钮可能再深一层，递归兜底。
                NSMutableArray<UIView *> *queue =
                    [NSMutableArray arrayWithArray:row.subviews];
                while (queue.count) {
                    UIView *sub = queue.firstObject;
                    [queue removeObjectAtIndex:0];
                    if (DKInsInvokeNativeTapOnView(sub)) break;
                    [queue addObjectsFromArray:sub.subviews];
                }
            }
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{ [self refreshFromHost]; });
            break;
        }
    }
}

- (void)avatarTapped { DKInsOpenAuthorProfile(self.interactionVC); }
- (void)musicTapped { DKInsOpenMusicDetail(self.interactionVC); }
- (void)followTapped {
    BOOL followed = self.snapshot.followStatus > 0;
    if (DKInsTriggerFollowToggle(self.interactionVC, followed)) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [self refreshFromHost]; });
    }
}
- (void)toggleCleanMode:(__unused UIGestureRecognizer *)gesture {
    if (!DKInsPlaybackActive()) return;
    self.cleanMode = !self.cleanMode;
    [self applyHostVisibility];
    [self setNeedsLayout];
    [UIView animateWithDuration:0.25 animations:^{ [self layoutIfNeeded]; }];
    if (!self.cleanMode) [self refreshFromHost];
}

- (void)captionTapped {
    self.captionExpanded = !self.captionExpanded;
    self.captionLabel.numberOfLines = self.captionExpanded ? 0 : 2;
    [self setNeedsLayout];
    [UIView animateWithDuration:0.25 animations:^{ [self layoutIfNeeded]; }];
}

@end

#pragma mark - 覆盖层生命周期

// 显隐闸门只负责「藏」，恢复不能只靠交互层 viewWillAppear/viewDidLayoutSubviews：
// 弹窗 dismiss、导航 pop、切 tab 回来、滑动切页停稳时，feed 里的子 VC
// 经常不走 appearance 回调、bounds 没变也不再 layout，覆盖层就一直 hidden，
// 原生容器又被硬隐藏，播放页元素全丢（时不时丢正是这个时序）。
// 每次闸门藏完都安排延迟重判定：转场结束后按窗口相交重新 Attach，
// 在播放页的恢复显示，不在的继续藏，串页防护不打折。
static void DKInsPlaybackScheduleReevaluate(void) {
    static BOOL scheduled = NO;
    if (scheduled) return;
    scheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.45 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        scheduled = NO;
        if (!DKInsPlaybackActive()) return;
        for (DKInsPlaybackOverlay *overlay in
             [DKInsPlaybackLiveOverlays() allObjects]) {
            if (overlay.interactionVC) {
                DKInsPlaybackAttachToInteraction(overlay.interactionVC);
            }
        }
    });
}

void DKInsPlaybackAttachToInteraction(UIViewController *interactionVC) {
    if (!interactionVC.viewIfLoaded) return;
    DKInsPlaybackOverlay *overlay =
        objc_getAssociatedObject(interactionVC, kDKInsPlaybackOverlayKey);
    // 去重：调试包实锤每个交互 VC 里有两份覆盖层（作者区上下两份、
    // 一份位置过期）。按类名扫子视图，凡不是关联对象那份的同名覆盖层
    // 一律摘除——热注入新旧两份 dylib 时关联键不同，只有类名扫描能清掉。
    for (UIView *sub in [interactionVC.view.subviews copy]) {
        if (sub != overlay &&
            [NSStringFromClass(sub.class) isEqualToString:@"DKInsPlaybackOverlay"]) {
            [sub removeFromSuperview];
        }
    }
    if (!DKInsPlaybackActive()) {
        if (overlay) {
            [overlay restoreHost];
            [overlay removeFromSuperview];
            objc_setAssociatedObject(interactionVC, kDKInsPlaybackOverlayKey, nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    if (!overlay) {
        overlay = [[DKInsPlaybackOverlay alloc] initWithInteraction:interactionVC];
        objc_setAssociatedObject(interactionVC, kDKInsPlaybackOverlayKey, overlay,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [DKInsPlaybackLiveOverlays() addObject:overlay];
        // 双指点按切换清屏（QuickPanel 等价入口），仅播放页开启时安装。
        if (!objc_getAssociatedObject(interactionVC.view, kDKInsPlaybackGestureKey)) {
            UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc]
                initWithTarget:overlay action:@selector(toggleCleanMode:)];
            tap.numberOfTouchesRequired = 2;
            tap.cancelsTouchesInView = NO;
            [interactionVC.view addGestureRecognizer:tap];
            objc_setAssociatedObject(interactionVC.view, kDKInsPlaybackGestureKey, tap,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    if (overlay.superview != interactionVC.view) {
        [interactionVC.view addSubview:overlay];
    }
    overlay.frame = interactionVC.view.bounds;
    BOOL pure = NO;
    if ([interactionVC respondsToSelector:@selector(pureMode)]) {
        pure = [(AWEPlayInteractionViewController *)interactionVC pureMode];
    }
    BOOL commentShowing = NO;
    if ([interactionVC respondsToSelector:@selector(isCommentVCShowing)]) {
        commentShowing = [(AWEPlayInteractionViewController *)interactionVC isCommentVCShowing];
    }
    // 串页闸门：覆盖层只允许在交互层真正位于窗口内且与窗口相交时显示。
    // 切 tab/进主页/图文页时 feed cell 仍在层级里但不在窗口可见区，
    // 不加闸门就会残留到非播放页与原生内容重叠。
    BOOL inWindow = interactionVC.view.window != nil;
    BOOL intersects = NO;
    if (inWindow) {
        CGRect inWin = [interactionVC.view convertRect:interactionVC.view.bounds
                                                toView:nil];
        intersects = CGRectIntersectsRect(inWin, interactionVC.view.window.bounds);
    }
    overlay.hidden = pure || commentShowing || !inWindow || !intersects;
    // 原生容器隐藏不走 refreshFromHost 的 0.6 秒节流：每次布局都重压，
    // 抖音淡入/复用重置 alpha 后立刻再隐藏，不留重叠窗口。
    [overlay applyHostVisibility];
    if (!overlay.hidden) {
        // 滑动中途 layoutSubviews 的相交检查可能把 rail/author 子视图藏掉，
        // 停稳后 bounds 不变不会再 layout，必须强制重排恢复子视图显隐。
        [overlay setNeedsLayout];
        [overlay layoutIfNeeded];
        [overlay refreshFromHost];
    }
}

void DKInsPlaybackDetachFromInteraction(UIViewController *interactionVC) {
    // viewWillDisappear 在滑动切页时触发，此时 cell 还在屏幕上过渡，
    // 还原原生容器会让原生栏与覆盖层同屏重叠（实机截图正是这一幕）。
    // 消失时不还原原生容器（防切页重叠）；但覆盖层本身必须立刻隐藏，
    // 否则切 tab/进主页时残留串页。回来时 Attach 重新判定显示。
    DKInsPlaybackOverlay *overlay =
        objc_getAssociatedObject(interactionVC, kDKInsPlaybackOverlayKey);
    overlay.hidden = YES;
    // 滑动切页停稳后该 cell 可能成为当前页却不再走 appearance/layout，
    // 安排重判定，回到播放页必恢复。
    DKInsPlaybackScheduleReevaluate();
}

void DKInsPlaybackHideAllOverlays(void) {
    // 参考 DIInsEnhancedMore 的显隐闸门：切 tab / 导航 push-pop /
    // present-dismiss 时先把全部覆盖层藏掉，回到播放页由 Attach
    // 按窗口相交重新判定显示，杜绝串页残留。
    for (DKInsPlaybackOverlay *overlay in [DKInsPlaybackLiveOverlays() allObjects]) {
        overlay.hidden = YES;
    }
    // 藏完必须有恢复路径：dismiss/pop/切 tab 回来后交互层常不走
    // appearance 回调，靠延迟重判定按相交恢复播放页那份。
    DKInsPlaybackScheduleReevaluate();
}

void DKInsPlaybackRefreshAll(void) {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(), ^{ DKInsPlaybackRefreshAll(); });
        return;
    }
    for (DKInsPlaybackOverlay *overlay in [DKInsPlaybackLiveOverlays() allObjects]) {
        if (!DKInsPlaybackActive()) {
            [overlay restoreHost];
            [overlay removeFromSuperview];
            if (overlay.interactionVC) {
                objc_setAssociatedObject(overlay.interactionVC, kDKInsPlaybackOverlayKey, nil,
                                         OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        } else {
            overlay.lastRefreshAt = 0;
            [overlay refreshFromHost];
            [overlay setNeedsLayout];
        }
    }
}

#pragma mark - 点赞/收藏动画

@interface DKInsHeartView : UIView
@end
@implementation DKInsHeartView
- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    UIBezierPath *path = DKInsHeartPath(CGRectInset(rect, 4, 4));
    [path addClip];
    CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
    NSArray *colors = @[ (id)[UIColor colorWithRed:1.0 green:0.45 blue:0.55 alpha:1].CGColor,
                         (id)[UIColor colorWithRed:0.90 green:0.10 blue:0.38 alpha:1].CGColor ];
    CGGradientRef g = CGGradientCreateWithColors(cs, (__bridge CFArrayRef)colors, NULL);
    CGContextDrawLinearGradient(ctx, g, CGPointMake(0, 0),
                                CGPointMake(CGRectGetWidth(rect), CGRectGetHeight(rect)), 0);
    CGGradientRelease(g);
    CGColorSpaceRelease(cs);
}
@end

void DKInsPlaybackPlayLikeHeart(UIViewController *interactionVC) {
    if (!DKInsPlaybackLikeAnimActive() || !interactionVC.viewIfLoaded) return;
    UIView *host = interactionVC.view;
    DKInsHeartView *heart = [[DKInsHeartView alloc] initWithFrame:CGRectMake(0, 0, 96, 96)];
    heart.backgroundColor = UIColor.clearColor;
    heart.opaque = NO;
    heart.userInteractionEnabled = NO;
    heart.center = CGPointMake(CGRectGetWidth(host.bounds) / 2,
                               CGRectGetHeight(host.bounds) * 0.44);
    heart.transform = CGAffineTransformMakeScale(0.3, 0.3);
    heart.alpha = 0;
    [host addSubview:heart];
    [UIView animateWithDuration:0.22 delay:0
        usingSpringWithDamping:0.55 initialSpringVelocity:0.8 options:0 animations:^{
            heart.transform = CGAffineTransformIdentity;
            heart.alpha = 1;
        } completion:^(__unused BOOL finished) {
            [UIView animateWithDuration:0.45 delay:0.25 options:0 animations:^{
                heart.transform = CGAffineTransformConcat(
                    CGAffineTransformMakeTranslation(0, -46),
                    CGAffineTransformMakeScale(1.12, 1.12));
                heart.alpha = 0;
            } completion:^(__unused BOOL done) { [heart removeFromSuperview]; }];
        }];
    // 星点微爆
    for (NSInteger i = 0; i < 8; i++) {
        UIView *dot = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 6, 6)];
        dot.backgroundColor = [UIColor colorWithRed:1 green:0.55 blue:0.65 alpha:1];
        dot.layer.cornerRadius = 3;
        dot.center = heart.center;
        dot.userInteractionEnabled = NO;
        [host addSubview:dot];
        CGFloat angle = (CGFloat)i / 8.0 * M_PI * 2;
        CGPoint target = CGPointMake(heart.center.x + cos(angle) * 74,
                                     heart.center.y + sin(angle) * 74 - 14);
        [UIView animateWithDuration:0.55 delay:0.05 options:UIViewAnimationOptionCurveEaseOut
            animations:^{
                dot.center = target;
                dot.alpha = 0;
                dot.transform = CGAffineTransformMakeScale(0.3, 0.3);
            } completion:^(__unused BOOL finished) { [dot removeFromSuperview]; }];
    }
}

void DKInsPlaybackPlayFavoritePop(UIViewController *interactionVC) {
    if (!DKInsPlaybackLikeAnimActive() || !interactionVC.viewIfLoaded) return;
    UIView *host = interactionVC.view;
    UILabel *label = [[UILabel alloc] init];
    label.text = @"已收藏";
    label.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
    label.textColor = UIColor.whiteColor;
    label.backgroundColor = [UIColor colorWithWhite:0 alpha:0.72];
    label.textAlignment = NSTextAlignmentCenter;
    label.layer.cornerRadius = 17;
    label.clipsToBounds = YES;
    [label sizeToFit];
    CGRect frame = label.frame;
    frame.size.width += 36;
    frame.size.height = 36;
    frame.origin = CGPointMake((CGRectGetWidth(host.bounds) - frame.size.width) / 2,
                               CGRectGetHeight(host.bounds) * 0.68);
    label.frame = frame;
    label.transform = CGAffineTransformMakeScale(0.8, 0.8);
    [host addSubview:label];
    [UIView animateWithDuration:0.2 animations:^{
        label.transform = CGAffineTransformIdentity;
    } completion:^(__unused BOOL finished) {
        [UIView animateWithDuration:0.3 delay:0.9 options:0 animations:^{
            label.alpha = 0;
        } completion:^(__unused BOOL done) { [label removeFromSuperview]; }];
    }];
}

#pragma mark - 中央播放/暂停指示

@interface DKInsToggleIndicator : UIView
@property (nonatomic, assign) BOOL paused;
@end
@implementation DKInsToggleIndicator
- (void)drawRect:(CGRect)rect {
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    CGRect circle = CGRectInset(rect, 2, 2);
    CGContextSetFillColorWithColor(ctx, [UIColor colorWithWhite:0 alpha:0.42].CGColor);
    CGContextFillEllipseInRect(ctx, circle);
    CGContextSetStrokeColorWithColor(ctx, [UIColor colorWithWhite:1 alpha:0.35].CGColor);
    CGContextSetLineWidth(ctx, 1);
    CGContextStrokeEllipseInRect(ctx, circle);
    CGContextSetFillColorWithColor(ctx, UIColor.whiteColor.CGColor);
    CGFloat cx = CGRectGetMidX(rect), cy = CGRectGetMidY(rect);
    if (self.paused) {
        UIBezierPath *tri = [UIBezierPath bezierPath];
        [tri moveToPoint:CGPointMake(cx - 11, cy - 17)];
        [tri addLineToPoint:CGPointMake(cx - 11, cy + 17)];
        [tri addLineToPoint:CGPointMake(cx + 18, cy)];
        [tri closePath];
        [tri fill];
    } else {
        CGContextFillRect(ctx, CGRectMake(cx - 15, cy - 17, 10, 34));
        CGContextFillRect(ctx, CGRectMake(cx + 5, cy - 17, 10, 34));
    }
}
@end

static const void *kDKInsToggleIndicatorKey = &kDKInsToggleIndicatorKey;

void DKInsPlaybackShowToggleIndicator(UIViewController *interactionVC, BOOL paused) {
    if (!DKInsPlaybackToggleActive() || !interactionVC.viewIfLoaded) return;
    UIView *host = interactionVC.view;
    DKInsToggleIndicator *indicator =
        objc_getAssociatedObject(host, kDKInsToggleIndicatorKey);
    if (!indicator) {
        indicator = [[DKInsToggleIndicator alloc] initWithFrame:CGRectMake(0, 0, 76, 76)];
        indicator.backgroundColor = UIColor.clearColor;
        indicator.opaque = NO;
        indicator.userInteractionEnabled = NO;
        objc_setAssociatedObject(host, kDKInsToggleIndicatorKey, indicator,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    indicator.paused = paused;
    [indicator setNeedsDisplay];
    indicator.center = CGPointMake(CGRectGetWidth(host.bounds) / 2,
                                   CGRectGetHeight(host.bounds) * 0.46);
    if (indicator.superview != host) [host addSubview:indicator];
    [host bringSubviewToFront:indicator];
    indicator.alpha = 1;
    indicator.transform = CGAffineTransformMakeScale(0.85, 0.85);
    [UIView animateWithDuration:0.18 animations:^{
        indicator.transform = CGAffineTransformIdentity;
    } completion:^(__unused BOOL finished) {
        [UIView animateWithDuration:0.35 delay:paused ? 0.9 : 0.45 options:0 animations:^{
            indicator.alpha = 0;
        } completion:^(__unused BOOL done) { [indicator removeFromSuperview]; }];
    }];
}

#pragma mark - 面板/提示条/进度条样式

static const void *kDKInsGrabberKey = &kDKInsGrabberKey;

static void DKInsAddGrabber(UIView *host) {
    if (!host || objc_getAssociatedObject(host, kDKInsGrabberKey)) return;
    UIView *grabber = [[UIView alloc] initWithFrame:CGRectMake(0, 8, 40, 5)];
    grabber.backgroundColor = [UIColor colorWithWhite:1 alpha:0.45];
    grabber.layer.cornerRadius = 2.5;
    grabber.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin |
                               UIViewAutoresizingFlexibleRightMargin;
    grabber.center = CGPointMake(CGRectGetWidth(host.bounds) / 2, 10.5);
    grabber.userInteractionEnabled = NO;
    [host addSubview:grabber];
    objc_setAssociatedObject(host, kDKInsGrabberKey, grabber,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

void DKInsPlaybackStyleCommentSheet(UIViewController *commentVC) {
    if (!DKInsPlaybackCommentSheetActive() || !commentVC.viewIfLoaded) return;
    UIView *view = commentVC.view;
    view.layer.cornerRadius = 18;
    view.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    view.clipsToBounds = YES;
    if (!DKPrefBool(DKKeyInsCommentGrabber)) DKInsAddGrabber(view);
}

void DKInsPlaybackStyleLongPressPanel(UIViewController *panelVC) {
    if (!DKInsPlaybackActive() || DKPrefBool(DKKeyInsPlaybackLongPressGlass)) return;
    if (!panelVC.viewIfLoaded) return;
    UIView *view = panelVC.view;
    view.layer.cornerRadius = 20;
    view.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    view.clipsToBounds = YES;
    DKInsAddGrabber(view);
}

void DKInsPlaybackStyleSnackBar(UIView *snackBar) {
    if (!DKInsPlaybackActive() || !snackBar) return;
    snackBar.layer.cornerRadius = MIN(22, CGRectGetHeight(snackBar.bounds) / 2);
    snackBar.clipsToBounds = YES;
    snackBar.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.88];
    snackBar.layer.borderWidth = 0.5;
    snackBar.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.18].CGColor;
}

void DKInsPlaybackStyleSpeedView(UIView *speedView) {
    if (!DKInsPlaybackActive() || DKPrefBool(DKKeyInsPlaybackSpeedGlass)) return;
    if (!speedView) return;
    speedView.layer.cornerRadius = 16;
    speedView.clipsToBounds = YES;
    speedView.backgroundColor = [UIColor colorWithWhite:0 alpha:0.45];
    speedView.layer.borderWidth = 0.5;
    speedView.layer.borderColor = [UIColor colorWithWhite:1 alpha:0.22].CGColor;
}

void DKInsPlaybackStyleProgressSlider(UIView *slider) {
    if (!DKInsPlaybackProgressActive() || !slider) return;
    if (slider.alpha < 1) slider.alpha = 1;
    if ([slider respondsToSelector:@selector(sliderRightView)]) {
        UIView *track = [(AWEFeedProgressSlider *)slider sliderRightView];
        if (track) {
            track.backgroundColor = [UIColor colorWithWhite:1 alpha:0.32];
            track.layer.cornerRadius = 1;
        }
    }
    for (UIView *sub in slider.subviews) {
        if (CGRectGetHeight(sub.bounds) > 0 && CGRectGetHeight(sub.bounds) <= 6 &&
            CGRectGetWidth(sub.bounds) > 20) {
            sub.layer.cornerRadius = 1;
        }
    }
}
