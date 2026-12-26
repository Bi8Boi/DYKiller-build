//
//  DKInstagramProfileViews.m
//  DYKiller / DYveil
//
//  1:1 复刻 Instagram 个人主页（图五）顶栏、头像+黑底白加号角标+便签云朵、
//  三列数据（篇帖子 / 位粉丝 / 关注）、双圆角按钮+线框添加好友矢量图标、
//  以及纯矢量作品/Reels/标记/喜欢/收藏/私密标签栏图标。
//

#import "DKInstagramPalette.h"
#import "DKUtils.h"
#import "DKInstagramProfileViews.h"
#import "DKFeedHorizontalWake.h"
#import "DKInstagramLikeAnimation.h"
#import "DKInstagramNoteComposer.h"
#import "DKInstagramAuthorView.h"

#import <QuartzCore/QuartzCore.h>
#import <math.h>

// 2.0.7：「隐藏头像便签气泡」（与 DKKeys.h 的 DKKeyInsProfileHideNoteBubble 同值）。本文件也被 UI 测试单独编译，
// 不引入 DKKeys.h / DKUtils，直接读 NSUserDefaults。
static BOOL DKInsProfileHidesNoteBubble(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"DYKillerInsProfileHideNoteBubble"];
}

static BOOL DKInsProfileHidesHeaderName(void) {
    return [[NSUserDefaults standardUserDefaults] boolForKey:@"DYKillerInsProfileHideHeaderName"];
}

static BOOL DKInsProfileHidesAddFriendButton(BOOL isSelfProfile) {
    // 自己/他人主页分别开关，互不影响；默认均关闭（显示）。
    NSString *key = isSelfProfile ? @"DYKillerInsProfileHideAddFriendBtn"
                                  : @"DYKillerInsProfileHideOtherAddFriendBtn";
    return [[NSUserDefaults standardUserDefaults] boolForKey:key];
}

// 0 = 原生（Instagram 蓝 #4150F7），1 = 红色（抖音红 #FE2C55）。
static NSInteger DKInsProfileFollowButtonColorMode(void) {
    NSInteger val = [[NSUserDefaults standardUserDefaults] integerForKey:@"DYKillerInsProfileFollowBtnColor"];
    return (val == 1) ? 1 : 0;
}

// 0 = 原生（实色卡片），1 = 液态玻璃（清透折射 UIGlassEffectStyleClear），2 = 模糊玻璃（UIGlassEffectStyleRegular / 毛玻璃）。
static NSInteger DKInsProfileInfoPopoverStyle(void) {
    NSInteger val = [[NSUserDefaults standardUserDefaults] integerForKey:@"DYKillerInsProfileInfoPopoverStyle"];
    return (val >= 1 && val <= 2) ? val : 0;
}

@implementation DKInsProfileSnapshot
@end

static NSCache<NSString *, UIImage *> *DKInsProfileAvatarCache(void) {
    static NSCache<NSString *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        cache = [[NSCache alloc] init];
        cache.countLimit = 48;
    });
    return cache;
}

static NSString *DKInsFormatProfileStat(long long count) {
    if (count <= 0) return @"0";
    char buf[40] = {0};
    DKInsFormatCountC(count, buf, sizeof(buf));
    return buf[0] ? [NSString stringWithUTF8String:buf] : @"0";
}

#pragma mark - 1:1 Instagram Profile 矢量图标绘制（全部模板图像，绝不使用系统 Emoji）

static UIImage *DKInsProfileVectorImage(CGSize size, void (^draw)(CGContextRef c)) {
    UIGraphicsImageRendererFormat *fmt = UIGraphicsImageRendererFormat.preferredFormat;
    fmt.opaque = NO;
    UIImage *img = [[[UIGraphicsImageRenderer alloc] initWithSize:size format:fmt]
        imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            CGContextRef c = ctx.CGContext;
            CGContextSetStrokeColorWithColor(c, UIColor.whiteColor.CGColor);
            CGContextSetFillColorWithColor(c, UIColor.whiteColor.CGColor);
            CGContextSetLineCap(c, kCGLineCapRound);
            CGContextSetLineJoin(c, kCGLineJoinRound);
            if (draw) draw(c);
        }];
    return [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

// 顶栏左上角「+」
static UIImage *DKInsProfPlusIcon(void) {
    return DKInsProfileVectorImage(CGSizeMake(22.0, 22.0), ^(CGContextRef c) {
        CGContextSetLineWidth(c, 1.9);
        CGContextMoveToPoint(c, 11.0, 2.5);
        CGContextAddLineToPoint(c, 11.0, 19.5);
        CGContextMoveToPoint(c, 2.5, 11.0);
        CGContextAddLineToPoint(c, 19.5, 11.0);
        CGContextStrokePath(c);
    });
}

// 作者主页返回「<」
static UIImage *DKInsProfBackIcon(void) {
    return DKInsProfileVectorImage(CGSizeMake(22.0, 22.0), ^(CGContextRef c) {
        CGContextSetLineWidth(c, 2.1);
        CGContextMoveToPoint(c, 14.5, 3.5);
        CGContextAddLineToPoint(c, 7.0, 11.0);
        CGContextAddLineToPoint(c, 14.5, 18.5);
        CGContextStrokePath(c);
    });
}

static UIImage *DKInsProfThreadsIcon(void) {
    return DKInsProfileVectorImage(CGSizeMake(22.0, 22.0), ^(CGContextRef c) {
        CGContextSetLineWidth(c, 1.85);
        // 外圈大弧（右下方微开口，1:1 复刻 Instagram 主页 Threads 图标）
        UIBezierPath *outer = [UIBezierPath bezierPath];
        [outer moveToPoint:CGPointMake(17.8, 15.6)];
        [outer addCurveToPoint:CGPointMake(11.1, 19.6)
                 controlPoint1:CGPointMake(16.2, 18.4)
                 controlPoint2:CGPointMake(13.8, 19.6)];
        [outer addCurveToPoint:CGPointMake(3.0, 11.1)
                 controlPoint1:CGPointMake(6.3, 19.6)
                 controlPoint2:CGPointMake(3.0, 16.0)];
        [outer addCurveToPoint:CGPointMake(11.3, 2.4)
                 controlPoint1:CGPointMake(3.0, 6.0)
                 controlPoint2:CGPointMake(6.4, 2.4)];
        [outer addCurveToPoint:CGPointMake(18.6, 8.6)
                 controlPoint1:CGPointMake(15.5, 2.4)
                 controlPoint2:CGPointMake(18.1, 4.9)];
        CGContextAddPath(c, outer.CGPath);
        CGContextStrokePath(c);

        // 内部螺旋环
        UIBezierPath *inner = [UIBezierPath bezierPath];
        [inner moveToPoint:CGPointMake(7.8, 8.4)];
        [inner addCurveToPoint:CGPointMake(11.2, 6.6)
                 controlPoint1:CGPointMake(8.5, 7.1)
                 controlPoint2:CGPointMake(9.7, 6.6)];
        [inner addCurveToPoint:CGPointMake(14.5, 10.6)
                 controlPoint1:CGPointMake(13.4, 6.6)
                 controlPoint2:CGPointMake(14.5, 8.2)];
        [inner addCurveToPoint:CGPointMake(11.1, 15.2)
                 controlPoint1:CGPointMake(14.5, 13.5)
                 controlPoint2:CGPointMake(13.1, 15.2)];
        [inner addCurveToPoint:CGPointMake(7.5, 12.8)
                 controlPoint1:CGPointMake(9.0, 15.2)
                 controlPoint2:CGPointMake(7.5, 14.2)];
        [inner addCurveToPoint:CGPointMake(11.8, 10.3)
                 controlPoint1:CGPointMake(7.5, 11.2)
                 controlPoint2:CGPointMake(9.3, 10.3)];
        [inner addCurveToPoint:CGPointMake(18.5, 13.6)
                 controlPoint1:CGPointMake(15.2, 10.3)
                 controlPoint2:CGPointMake(18.6, 11.4)];
        [inner addCurveToPoint:CGPointMake(17.8, 15.6)
                 controlPoint1:CGPointMake(18.5, 14.5)
                 controlPoint2:CGPointMake(18.2, 15.1)];
        CGContextAddPath(c, inner.CGPath);
        CGContextStrokePath(c);
    });
}

static UIImage *DKInsProfMenuIcon(void) {
    return DKInsProfileVectorImage(CGSizeMake(22.0, 22.0), ^(CGContextRef c) {
        CGContextSetLineWidth(c, 2.0);
        CGContextMoveToPoint(c, 2.5, 5.2);
        CGContextAddLineToPoint(c, 19.5, 5.2);
        CGContextMoveToPoint(c, 2.5, 11.0);
        CGContextAddLineToPoint(c, 19.5, 11.0);
        CGContextMoveToPoint(c, 2.5, 16.8);
        CGContextAddLineToPoint(c, 19.5, 16.8);
        CGContextStrokePath(c);
    });
}

// 作者主页右上搜索放大镜
static UIImage *DKInsProfDotsIcon(void) {
    return DKInsProfileVectorImage(CGSizeMake(22.0, 22.0), ^(CGContextRef c) {
        CGContextAddEllipseInRect(c, CGRectMake(3.0, 9.5, 3.0, 3.0));
        CGContextAddEllipseInRect(c, CGRectMake(9.5, 9.5, 3.0, 3.0));
        CGContextAddEllipseInRect(c, CGRectMake(16.0, 9.5, 3.0, 3.0));
        CGContextFillPath(c);
    });
}

// 图五右侧「+👤」线框添加好友矢量图标（左侧细 +，右侧圆头+肩弧）
static UIImage *DKInsProfAddPersonIcon(void) {
    return DKInsProfileVectorImage(CGSizeMake(20.0, 18.0), ^(CGContextRef c) {
        CGContextSetLineWidth(c, 1.65);
        // 左侧小加号
        CGContextMoveToPoint(c, 4.2, 6.2);
        CGContextAddLineToPoint(c, 4.2, 11.4);
        CGContextMoveToPoint(c, 1.6, 8.8);
        CGContextAddLineToPoint(c, 6.8, 8.8);
        CGContextStrokePath(c);

        // 右侧人物头部
        CGContextAddEllipseInRect(c, CGRectMake(9.6, 2.4, 5.6, 5.6));
        CGContextStrokePath(c);

        // 右侧人物肩弧
        UIBezierPath *sh = [UIBezierPath bezierPath];
        [sh moveToPoint:CGPointMake(7.6, 15.6)];
        [sh addCurveToPoint:CGPointMake(12.4, 11.2)
              controlPoint1:CGPointMake(7.8, 12.8)
              controlPoint2:CGPointMake(9.8, 11.2)];
        [sh addCurveToPoint:CGPointMake(17.2, 15.6)
              controlPoint1:CGPointMake(15.0, 11.2)
              controlPoint2:CGPointMake(17.0, 12.8)];
        CGContextAddPath(c, sh.CGPath);
        CGContextStrokePath(c);
    });
}

#pragma mark - Instagram Profile 顶栏

@interface DKInstagramProfileInfoBackground : UIPopoverBackgroundView
@end

@implementation DKInstagramProfileInfoBackground {
    CGFloat _profileArrowOffset;
    UIPopoverArrowDirection _profileArrowDirection;
    UIVisualEffectView *_glassEffectView;
    CAShapeLayer *_glassRimLayer;
    NSInteger _appliedGlassMode;
    BOOL _appliedDark;
}

+ (Class)layerClass { return CAShapeLayer.class; }
+ (BOOL)wantsDefaultContentAppearance { return NO; }
+ (CGFloat)arrowBase { return 27.0; }
+ (CGFloat)arrowHeight { return 8.0; }
+ (UIEdgeInsets)contentViewInsets { return UIEdgeInsetsMake(4.0, 4.0, 4.0, 4.0); }

- (CGFloat)arrowOffset { return _profileArrowOffset; }
- (void)setArrowOffset:(CGFloat)offset {
    _profileArrowOffset = offset;
    [self setNeedsLayout];
}

- (UIPopoverArrowDirection)arrowDirection { return _profileArrowDirection; }
- (void)setArrowDirection:(UIPopoverArrowDirection)direction {
    _profileArrowDirection = direction;
    [self setNeedsLayout];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previous]) [self setNeedsLayout];
}

- (void)configureGlassCardInFrame:(CGRect)frame radius:(CGFloat)radius style:(NSInteger)styleMode dark:(BOOL)dark {
    if (!_glassEffectView) {
        _glassEffectView = [[UIVisualEffectView alloc] initWithEffect:nil];
        _glassEffectView.userInteractionEnabled = NO;
        _appliedGlassMode = -1;
        [self addSubview:_glassEffectView];
    }
    if (!_glassRimLayer) {
        _glassRimLayer = [CAShapeLayer layer];
        _glassRimLayer.fillColor = UIColor.clearColor.CGColor;
        _glassRimLayer.lineWidth = 0.75;
        [self.layer addSublayer:_glassRimLayer];
    }
    _glassEffectView.hidden = NO;
    _glassRimLayer.hidden = NO;
    _glassEffectView.frame = frame;

    BOOL hasNativeLiquidGlass = NO;
    if (@available(iOS 26.0, *)) {
        hasNativeLiquidGlass = (NSClassFromString(@"UIGlassEffect") != nil);
    }

    if (_appliedGlassMode != styleMode || _appliedDark != dark || !_glassEffectView.effect) {
        _appliedGlassMode = styleMode;
        _appliedDark = dark;
        if (@available(iOS 26.0, *)) {
            if (hasNativeLiquidGlass) {
                BOOL isClearLiquid = (styleMode == 1);
                UIGlassEffect *glass = [UIGlassEffect effectWithStyle:isClearLiquid
                    ? UIGlassEffectStyleClear : UIGlassEffectStyleRegular];
                if (isClearLiquid) {
                    // 浅色模式严格使用无底色透明液态玻璃（tintColor = nil），暗色模式使用标准暗色液态玻璃染色
                    glass.tintColor = dark ? [UIColor colorWithWhite:0.0 alpha:0.30] : nil;
                } else {
                    glass.tintColor = nil;
                }
                _glassEffectView.overrideUserInterfaceStyle = dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
                glass.interactive = YES;
                _glassEffectView.effect = glass;
            }
        }
        if (!hasNativeLiquidGlass) {
            UIBlurEffectStyle blurStyle = (styleMode == 1)
                ? (dark ? UIBlurEffectStyleSystemUltraThinMaterialDark : UIBlurEffectStyleSystemUltraThinMaterialLight)
                : (dark ? UIBlurEffectStyleSystemChromeMaterialDark : UIBlurEffectStyleSystemChromeMaterialLight);
            _glassEffectView.effect = [UIBlurEffect effectWithStyle:blurStyle];
            _glassEffectView.overrideUserInterfaceStyle = dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
        }
    }

    if (@available(iOS 26.0, *)) {
        if (hasNativeLiquidGlass) {
            _glassEffectView.cornerConfiguration =
                [UICornerConfiguration configurationWithRadius:[UICornerRadius fixedRadius:radius]];
        } else {
            _glassEffectView.layer.cornerRadius = radius;
            _glassEffectView.layer.masksToBounds = YES;
        }
    } else {
        _glassEffectView.layer.cornerRadius = radius;
        _glassEffectView.layer.masksToBounds = YES;
    }

    _glassRimLayer.frame = self.bounds;
    _glassRimLayer.path = [UIBezierPath bezierPathWithRoundedRect:CGRectInset(frame, 0.375, 0.375)
                                                     cornerRadius:radius].CGPath;
    CGFloat rimAlpha = (styleMode == 1) ? (dark ? 0.26 : 0.34) : (dark ? 0.18 : 0.14);
    _glassRimLayer.strokeColor = [UIColor colorWithWhite:(dark ? 1.0 : (styleMode == 1 ? 1.0 : 0.0))
                                                   alpha:rimAlpha].CGColor;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect frame = CGRectInset(self.bounds, 1.0, 1.0);
    BOOL up = self.arrowDirection == UIPopoverArrowDirectionUp;
    BOOL down = self.arrowDirection == UIPopoverArrowDirectionDown;
    CGFloat arrowHeight = [DKInstagramProfileInfoBackground arrowHeight];
    CGFloat halfBase = [DKInstagramProfileInfoBackground arrowBase] * 0.5;
    if (up) frame.origin.y += arrowHeight;
    if (up || down) frame.size.height -= arrowHeight;
    if (CGRectIsEmpty(frame)) return;

    CGFloat left = CGRectGetMinX(frame), right = CGRectGetMaxX(frame);
    CGFloat top = CGRectGetMinY(frame), bottom = CGRectGetMaxY(frame);
    CGFloat radius = MIN(28.0, MIN(CGRectGetHeight(frame) * 0.5, CGRectGetWidth(frame) * 0.25));
    BOOL dark = (DKInsResolvedViewInterfaceStyle(self) == UIUserInterfaceStyleDark);
    NSInteger styleMode = DKInsProfileInfoPopoverStyle();
    CAShapeLayer *shape = (CAShapeLayer *)self.layer;

    if (styleMode == 1 || styleMode == 2) {
        // 液态玻璃 / 模糊玻璃：严格清除父层 fill 与 shadowOpacity，防止破坏 iOS 26+ UIGlassEffect 实时背景折射采样。
        shape.path = NULL;
        shape.fillColor = UIColor.clearColor.CGColor;
        shape.strokeColor = UIColor.clearColor.CGColor;
        shape.shadowOpacity = 0.0f;
        shape.shadowPath = NULL;
        [self configureGlassCardInFrame:frame radius:radius style:styleMode dark:dark];
        return;
    }

    if (_glassEffectView) _glassEffectView.hidden = YES;
    if (_glassRimLayer) _glassRimLayer.hidden = YES;

    CGFloat curve = radius * 0.62;
    CGFloat arrowX = MIN(right - radius - halfBase,
                         MAX(left + radius + halfBase, CGRectGetMidX(frame) + self.arrowOffset));
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(left + radius, top)];
    if (up) {
        [path addLineToPoint:CGPointMake(arrowX - halfBase, top)];
        [path addCurveToPoint:CGPointMake(arrowX, top - arrowHeight)
               controlPoint1:CGPointMake(arrowX - halfBase * 0.45, top)
               controlPoint2:CGPointMake(arrowX - halfBase * 0.36, top - arrowHeight)];
        [path addCurveToPoint:CGPointMake(arrowX + halfBase, top)
               controlPoint1:CGPointMake(arrowX + halfBase * 0.36, top - arrowHeight)
               controlPoint2:CGPointMake(arrowX + halfBase * 0.45, top)];
    }
    [path addLineToPoint:CGPointMake(right - radius, top)];
    [path addCurveToPoint:CGPointMake(right, top + radius)
           controlPoint1:CGPointMake(right - radius + curve, top)
           controlPoint2:CGPointMake(right, top + radius - curve)];
    [path addLineToPoint:CGPointMake(right, bottom - radius)];
    [path addCurveToPoint:CGPointMake(right - radius, bottom)
           controlPoint1:CGPointMake(right, bottom - radius + curve)
           controlPoint2:CGPointMake(right - radius + curve, bottom)];
    if (down) {
        [path addLineToPoint:CGPointMake(arrowX + halfBase, bottom)];
        [path addCurveToPoint:CGPointMake(arrowX, bottom + arrowHeight)
               controlPoint1:CGPointMake(arrowX + halfBase * 0.45, bottom)
               controlPoint2:CGPointMake(arrowX + halfBase * 0.36, bottom + arrowHeight)];
        [path addCurveToPoint:CGPointMake(arrowX - halfBase, bottom)
               controlPoint1:CGPointMake(arrowX - halfBase * 0.36, bottom + arrowHeight)
               controlPoint2:CGPointMake(arrowX - halfBase * 0.45, bottom)];
    }
    [path addLineToPoint:CGPointMake(left + radius, bottom)];
    [path addCurveToPoint:CGPointMake(left, bottom - radius)
           controlPoint1:CGPointMake(left + radius - curve, bottom)
           controlPoint2:CGPointMake(left, bottom - radius + curve)];
    [path addLineToPoint:CGPointMake(left, top + radius)];
    [path addCurveToPoint:CGPointMake(left + radius, top)
           controlPoint1:CGPointMake(left, top + radius - curve)
           controlPoint2:CGPointMake(left + radius - curve, top)];
    [path closePath];

    shape.path = path.CGPath;
    shape.fillColor = (dark ? DKInsDarkControlColor() : DKInsRGBColor(0xFBFBFC)).CGColor;
    shape.strokeColor = [UIColor colorWithWhite:(dark ? 1.0 : 0.0) alpha:(dark ? 0.20 : 0.14)].CGColor;
    shape.lineWidth = 1.0;
    shape.lineJoin = kCALineJoinRound;
    shape.shadowPath = path.CGPath;
    shape.shadowColor = UIColor.blackColor.CGColor;
    shape.shadowRadius = 11.0;
    shape.shadowOffset = CGSizeMake(0.0, 3.0);
    shape.shadowOpacity = dark ? 0.32f : 0.14f;
}
@end

@interface DKInstagramProfileInfoController : UIViewController <UIPopoverPresentationControllerDelegate>
@end

@implementation DKInstagramProfileInfoController
- (UIModalPresentationStyle)adaptivePresentationStyleForPresentationController:(__unused UIPresentationController *)controller
                                                              traitCollection:(__unused UITraitCollection *)traitCollection {
    return UIModalPresentationNone;
}

- (BOOL)accessibilityPerformEscape {
    [self dismissViewControllerAnimated:YES completion:nil];
    return YES;
}
@end

@implementation DKInstagramProfileNavBarView {
    UIView *_solidBgView;
    UIButton *_leadingBtn;
    UIButton *_titleBtn;
    UILabel *_titleLabel;
    CAShapeLayer *_chevronLayer;
    UIButton *_secTrailBtn;
    UIButton *_trailBtn;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.clearColor;
        self.clipsToBounds = NO;

        // 纯净实底顶栏（延伸覆盖状态栏，彻底消除图一顶部抖音原横幅暗色透底）
        _solidBgView = [[UIView alloc] initWithFrame:CGRectZero];
        _solidBgView.userInteractionEnabled = NO;
        [self addSubview:_solidBgView];

        _leadingBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [_leadingBtn addTarget:self action:@selector(handleLeading) forControlEvents:UIControlEventTouchUpInside];
        [DKInstagramLikeAnimation attachLiquidGlassPressMotionToButton:_leadingBtn];
        [self addSubview:_leadingBtn];

        _titleBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        [_titleBtn addTarget:self action:@selector(handleTitle) forControlEvents:UIControlEventTouchUpInside];
        [DKInstagramLikeAnimation attachLiquidGlassPressMotionToButton:_titleBtn];
        [self addSubview:_titleBtn];

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.font = [UIFont systemFontOfSize:20.5 weight:UIFontWeightBold];
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _titleLabel.userInteractionEnabled = NO;
        [_titleBtn addSubview:_titleLabel];

        _chevronLayer = [CAShapeLayer layer];
        _chevronLayer.fillColor = UIColor.clearColor.CGColor;
        _chevronLayer.lineWidth = 1.75;
        _chevronLayer.lineCap = kCALineCapRound;
        _chevronLayer.lineJoin = kCALineJoinRound;
        [_titleBtn.layer addSublayer:_chevronLayer];

        _secTrailBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        [_secTrailBtn addTarget:self action:@selector(handleSecTrail) forControlEvents:UIControlEventTouchUpInside];
        [DKInstagramLikeAnimation attachLiquidGlassPressMotionToButton:_secTrailBtn];
        [self addSubview:_secTrailBtn];

        _trailBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        UIEdgeInsets iconInsets = UIEdgeInsetsMake(2.0, 0.0, 0.0, 0.0);
        _leadingBtn.imageEdgeInsets = iconInsets;
        _secTrailBtn.imageEdgeInsets = iconInsets;
        _trailBtn.imageEdgeInsets = iconInsets;
        [_trailBtn addTarget:self action:@selector(handleTrail) forControlEvents:UIControlEventTouchUpInside];
        [DKInstagramLikeAnimation attachLiquidGlassPressMotionToButton:_trailBtn];
        [self addSubview:_trailBtn];

        [self refreshTheme];
    }
    return self;
}

- (void)setIsSelfProfile:(BOOL)isSelfProfile {
    if (_isSelfProfile == isSelfProfile) return;
    _isSelfProfile = isSelfProfile;
    [self refreshTheme];
    [self setNeedsLayout];
}

- (void)setTitleText:(NSString *)titleText {
    titleText = titleText ?: @"";
    if ([_titleText isEqualToString:titleText]) return;
    _titleText = [titleText copy];
    _titleLabel.text = _titleText.length ? _titleText : @"主页";
    _titleBtn.accessibilityLabel = _titleLabel.text;
    [self setNeedsLayout];
}

- (void)refreshTheme {
    BOOL dark = (DKInsResolvedViewInterfaceStyle(self) == UIUserInterfaceStyleDark);
    UIColor *bg = DKInsPageBackground(dark);
    UIColor *ink = dark ? UIColor.whiteColor : [UIColor colorWithWhite:0.06 alpha:1.0];

    _solidBgView.backgroundColor = bg;
    _leadingBtn.tintColor = ink;
    _titleLabel.textColor = ink;
    _chevronLayer.strokeColor = ink.CGColor;
    _chevronLayer.hidden = !_isSelfProfile;
    _secTrailBtn.tintColor = ink;
    _trailBtn.tintColor = ink;

    [_leadingBtn setTitle:nil forState:UIControlStateNormal];
    [_leadingBtn setImage:(_isSelfProfile ? DKInsProfPlusIcon() : DKInsProfBackIcon()) forState:UIControlStateNormal];

    [_secTrailBtn setTitle:nil forState:UIControlStateNormal];
    _secTrailBtn.hidden = !_isSelfProfile;
    [_secTrailBtn setImage:(_isSelfProfile ? DKInsProfThreadsIcon() : nil) forState:UIControlStateNormal];
    _leadingBtn.accessibilityLabel = _isSelfProfile ? @"发布" : @"返回";
    _titleBtn.accessibilityHint = _isSelfProfile ? @"切换账号" : @"查看公开资料";
    _secTrailBtn.accessibilityLabel = @"DYveil 设置";
    _trailBtn.accessibilityLabel = @"更多";

    [_trailBtn setTitle:nil forState:UIControlStateNormal];
    [_trailBtn setImage:(_isSelfProfile ? DKInsProfMenuIcon() : DKInsProfDotsIcon()) forState:UIControlStateNormal];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (previousTraitCollection.userInterfaceStyle != self.traitCollection.userInterfaceStyle) {
        [self refreshTheme];
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat h = CGRectGetHeight(self.bounds);
    if (w <= 10.0 || h <= 10.0) return;

    CGFloat barH = 44.0;
    CGFloat barY = MAX(0.0, h - barH);
    CGFloat safeTop = self.window.safeAreaInsets.top;
    CGFloat originY = [self convertPoint:CGPointZero toView:self.window].y;
    CGFloat cover = MAX(0.0, MIN(safeTop, originY));
    _solidBgView.frame = CGRectMake(0.0, -cover, w, h + cover);
    // 44pt 触控热区内嵌 22pt 图标：x=5 与 w-49 使左右图标视觉外沿精确对齐下方头像与按钮的 16pt 页面边距。
    _leadingBtn.frame = CGRectMake(5.0, barY, 44.0, barH);
    _trailBtn.frame = CGRectMake(w - 49.0, barY, 44.0, barH);
    _secTrailBtn.frame = CGRectMake(w - 97.0, barY, 44.0, barH);

    CGFloat authorTitleX = CGRectGetMaxX(_leadingBtn.frame) + 6.0;
    CGFloat maxTitleW = _isSelfProfile ? MAX(0.0, w - 220.0)
                                     : MAX(0.0, CGRectGetMinX(_trailBtn.frame) - authorTitleX - 10.0);
    CGSize tsz = [_titleLabel sizeThatFits:CGSizeMake(maxTitleW, barH)];
    CGFloat textW = MIN(maxTitleW, ceil(tsz.width));
    CGFloat chevW = _isSelfProfile ? 10.0 : 0.0;
    CGFloat gap = _isSelfProfile ? 6.0 : 0.0;
    CGFloat groupW = textW + gap + chevW;
    CGFloat btnW = MAX(groupW + (_isSelfProfile ? 16.0 : 0.0), 44.0);
    CGFloat titleX = _isSelfProfile ? floor((w - btnW) * 0.5) : authorTitleX;
    _titleBtn.frame = CGRectMake(titleX, barY, btnW, barH);

    CGFloat contentStartX = _isSelfProfile ? floor((btnW - groupW) * 0.5) : 0.0;
    _titleLabel.frame = CGRectMake(contentStartX, 1.0, textW, barH);

    if (_isSelfProfile) {
        CGFloat cx = contentStartX + textW + gap + 5.0;
        CGFloat cy = barH * 0.5 + 1.5;
        UIBezierPath *chev = [UIBezierPath bezierPath];
        [chev moveToPoint:CGPointMake(cx - 4.4, cy - 2.3)];
        [chev addLineToPoint:CGPointMake(cx, cy + 2.3)];
        [chev addLineToPoint:CGPointMake(cx + 4.4, cy - 2.3)];
        _chevronLayer.frame = _titleBtn.bounds;
        _chevronLayer.path = chev.CGPath;
    } else {
        _chevronLayer.path = NULL;
    }
}

- (UIView *)titleAnchor { return _titleBtn; }

- (void)handleLeading { if (self.onTapLeading) self.onTapLeading(); }
- (void)handleTitle { if (self.onTapTitle) self.onTapTitle(); }
- (void)handleSecTrail { if (self.onTapSecondaryTrailing) self.onTapSecondaryTrailing(); }
- (void)handleTrail { if (self.onTapTrailing) self.onTapTrailing(); }

@end

@interface DKInstagramProfileInfoRowView : UIView
@property (nonatomic, copy) NSString *fieldTitle;
@property (nonatomic, copy) NSString *pasteboardText;
@property (nonatomic, assign) BOOL darkTheme;
@property (nonatomic, copy) void (^onCopied)(NSString *fieldTitle, NSString *copiedValue);
- (instancetype)initWithTitle:(NSString *)fieldTitle
                 displayValue:(NSString *)displayValue
               pasteboardText:(NSString *)pasteboardText
                        muted:(UIColor *)muted
                          ink:(UIColor *)ink
                         dark:(BOOL)dark;
@end

@implementation DKInstagramProfileInfoRowView {
    UILabel *_rowLabel;
}

- (instancetype)initWithTitle:(NSString *)fieldTitle
                 displayValue:(NSString *)displayValue
               pasteboardText:(NSString *)pasteboardText
                        muted:(UIColor *)muted
                          ink:(UIColor *)ink
                         dark:(BOOL)dark {
    if ((self = [super initWithFrame:CGRectZero])) {
        _fieldTitle = [fieldTitle copy] ?: @"";
        _pasteboardText = [pasteboardText copy] ?: @"";
        _darkTheme = dark;
        self.backgroundColor = UIColor.clearColor;
        self.layer.cornerRadius = 7.0;
        if (@available(iOS 13.0, *)) {
            self.layer.cornerCurve = kCACornerCurveContinuous;
        }
        self.isAccessibilityElement = YES;
        self.accessibilityLabel = [NSString stringWithFormat:@"%@ %@", _fieldTitle, displayValue ?: @""];
        if (_pasteboardText.length > 0) {
            self.accessibilityHint = @"长按复制该项";
        }

        _rowLabel = [UILabel new];
        _rowLabel.numberOfLines = 0;
        _rowLabel.translatesAutoresizingMaskIntoConstraints = NO;
        UIFont *font = [UIFont preferredFontForTextStyle:UIFontTextStyleSubheadline];
        NSMutableAttributedString *attr = [NSMutableAttributedString new];
        [attr appendAttributedString:[[NSAttributedString alloc]
            initWithString:[NSString stringWithFormat:@"%@  ", _fieldTitle]
                attributes:@{ NSFontAttributeName: font, NSForegroundColorAttributeName: muted }]];
        [attr appendAttributedString:[[NSAttributedString alloc]
            initWithString:(displayValue.length ? displayValue : @"未公开")
                attributes:@{ NSFontAttributeName: font, NSForegroundColorAttributeName: ink }]];
        _rowLabel.attributedText = attr;
        [self addSubview:_rowLabel];

        [NSLayoutConstraint activateConstraints:@[
            [_rowLabel.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:6.0],
            [_rowLabel.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-6.0],
            [_rowLabel.topAnchor constraintEqualToAnchor:self.topAnchor constant:2.5],
            [_rowLabel.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-2.5],
        ]];

        UILongPressGestureRecognizer *lp = [[UILongPressGestureRecognizer alloc]
            initWithTarget:self action:@selector(handleLongPress:)];
        lp.minimumPressDuration = 0.36;
        [self addGestureRecognizer:lp];
    }
    return self;
}

- (void)performCopyNow {
    if (_pasteboardText.length == 0) return;
    UIPasteboard.generalPasteboard.string = _pasteboardText;
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
    if (self.onCopied) {
        self.onCopied(_fieldTitle, _pasteboardText);
    }
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)gr {
    if (_pasteboardText.length == 0) return;
    if (gr.state == UIGestureRecognizerStateBegan) {
        UIColor *hl = _darkTheme
            ? [UIColor colorWithWhite:1.0 alpha:0.14]
            : [UIColor colorWithWhite:0.0 alpha:0.07];
        [UIView animateWithDuration:0.12 animations:^{
            self.backgroundColor = hl;
        }];
        [self performCopyNow];
    } else if (gr.state == UIGestureRecognizerStateEnded
               || gr.state == UIGestureRecognizerStateCancelled
               || gr.state == UIGestureRecognizerStateFailed) {
        [UIView animateWithDuration:0.22 animations:^{
            self.backgroundColor = UIColor.clearColor;
        }];
    }
}

@end

void DKInstagramPresentProfileInfo(UIView *anchor, UIViewController *presenter,
                                   NSString *douyinID, NSString *gender,
                                   NSString *location, NSString *workLocation) {
    if (!anchor.window || anchor.window != presenter.viewIfLoaded.window || presenter.presentedViewController) return;

    BOOL dark = (DKInsResolvedViewInterfaceStyle(anchor) == UIUserInterfaceStyleDark);
    DKInstagramProfileInfoController *details = [DKInstagramProfileInfoController new];
    details.modalPresentationStyle = UIModalPresentationPopover;
    details.overrideUserInterfaceStyle = dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    details.view.backgroundColor = UIColor.clearColor;
    details.view.accessibilityViewIsModal = YES;

    UIColor *ink = dark ? UIColor.whiteColor : DKInsRGBColor(0x101418);
    UIColor *muted = dark ? DKInsDarkSecondaryInk() : DKInsRGBColor(0x626873);

    UILabel *title = [UILabel new];
    title.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    title.textColor = ink;
    title.text = @"公开资料";
    title.accessibilityTraits = UIAccessibilityTraitHeader;
    [title setContentHuggingPriority:UILayoutPriorityDefaultHigh forAxis:UILayoutConstraintAxisHorizontal];

    UILabel *copiedBadge = [UILabel new];
    copiedBadge.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightSemibold];
    copiedBadge.textColor = dark
        ? [UIColor colorWithRed:0.42 green:0.86 blue:0.56 alpha:1.0]
        : [UIColor colorWithRed:0.11 green:0.62 blue:0.28 alpha:1.0];
    copiedBadge.textAlignment = NSTextAlignmentRight;
    copiedBadge.alpha = 0.0;
    copiedBadge.translatesAutoresizingMaskIntoConstraints = NO;

    UIView *headerRow = [UIView new];
    headerRow.translatesAutoresizingMaskIntoConstraints = NO;
    title.translatesAutoresizingMaskIntoConstraints = NO;
    [headerRow addSubview:title];
    [headerRow addSubview:copiedBadge];
    [NSLayoutConstraint activateConstraints:@[
        [title.leadingAnchor constraintEqualToAnchor:headerRow.leadingAnchor constant:6.0],
        [title.topAnchor constraintEqualToAnchor:headerRow.topAnchor],
        [title.bottomAnchor constraintEqualToAnchor:headerRow.bottomAnchor],
        [copiedBadge.leadingAnchor constraintGreaterThanOrEqualToAnchor:title.trailingAnchor constant:8.0],
        [copiedBadge.trailingAnchor constraintEqualToAnchor:headerRow.trailingAnchor constant:-6.0],
        [copiedBadge.centerYAnchor constraintEqualToAnchor:title.centerYAnchor],
    ]];

    NSString *cleanID = [douyinID stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *cleanGender = [gender stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *cleanLoc = [location stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *cleanWorkLoc = [workLocation stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];

    NSMutableArray<UIView *> *arranged = [NSMutableArray arrayWithObject:headerRow];
    __weak UILabel *weakBadge = copiedBadge;
    __block NSUInteger copyTicket = 0;
    void (^notifyCopied)(NSString *, NSString *) = ^(NSString *fieldName, __unused NSString *val) {
        UILabel *badge = weakBadge;
        if (!badge) return;
        NSUInteger ticket = ++copyTicket;
        badge.text = [NSString stringWithFormat:@"已复制%@", fieldName ?: @""];
        [UIView animateWithDuration:0.15 animations:^{
            badge.alpha = 1.0;
        }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.45 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (copyTicket != ticket || !weakBadge) return;
            [UIView animateWithDuration:0.25 animations:^{
                weakBadge.alpha = 0.0;
            }];
        });
    };

    void (^appendRow)(NSString *, NSString *, NSString *) = ^(NSString *lbl, NSString *disp, NSString *textToCopy) {
        DKInstagramProfileInfoRowView *row = [[DKInstagramProfileInfoRowView alloc]
            initWithTitle:lbl displayValue:disp pasteboardText:textToCopy muted:muted ink:ink dark:dark];
        row.onCopied = notifyCopied;
        [arranged addObject:row];
    };

    NSString *idDisplay = cleanID.length ? cleanID : @"未公开";
    appendRow(@"抖音号", idDisplay, cleanID.length ? cleanID : nil);
    NSString *genderDisplay = cleanGender.length ? cleanGender : @"未公开";
    appendRow(@"性别", genderDisplay, cleanGender.length ? cleanGender : genderDisplay);
    NSString *locDisplay = cleanLoc.length ? cleanLoc : @"未公开";
    appendRow(@"IP 属地", locDisplay, cleanLoc.length ? cleanLoc : locDisplay);
    if (cleanWorkLoc.length && ![cleanWorkLoc isEqualToString:cleanLoc]) {
        appendRow(@"可见作品发布地", cleanWorkLoc, cleanWorkLoc);
    }

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:arranged];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 2.0;
    [stack setCustomSpacing:6.0 afterView:headerRow];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [details.view addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:details.view.leadingAnchor constant:12.0],
        [stack.trailingAnchor constraintEqualToAnchor:details.view.trailingAnchor constant:-12.0],
        [stack.topAnchor constraintEqualToAnchor:details.view.topAnchor constant:14.0],
        [stack.bottomAnchor constraintEqualToAnchor:details.view.bottomAnchor constant:-12.0],
    ]];
    CGFloat width = MIN(212.0, CGRectGetWidth(anchor.window.bounds) - 28.0);
    CGSize content = [stack systemLayoutSizeFittingSize:CGSizeMake(width - 24.0, UILayoutFittingCompressedSize.height)
                           withHorizontalFittingPriority:UILayoutPriorityRequired
                                 verticalFittingPriority:UILayoutPriorityFittingSizeLevel];
    details.preferredContentSize = CGSizeMake(width, ceil(content.height) + 26.0);

    UIPopoverPresentationController *popover = details.popoverPresentationController;
    popover.delegate = details;
    popover.sourceView = anchor;
    popover.sourceRect = anchor.bounds;
    popover.permittedArrowDirections = UIPopoverArrowDirectionUp | UIPopoverArrowDirectionDown;
    popover.popoverBackgroundViewClass = DKInstagramProfileInfoBackground.class;
    [presenter presentViewController:details animated:YES completion:nil];
}

#pragma mark - Instagram Profile 头部信息卡

@implementation DKInstagramProfileHeaderView {
    DKInsProfileSnapshot *_snap;
    NSString *_inflightAvatarURL;
    UIImageView *_avatarIV;
    UIView *_avatarPlusBadge;
    CAShapeLayer *_avatarPlusCross;
    UIButton *_avatarBtn;
    DKInstagramNoteBubbleView *_noteBubble;
    UILabel *_nameLabel;
    UIButton *_postStatBtn;
    UIButton *_followerStatBtn;
    UIButton *_followingStatBtn;
    UILabel *_bioLabel;
    UILabel *_metaLabel;
    UIButton *_primaryBtn;
    UIButton *_secondaryBtn;
    UIButton *_accessoryBtn;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.clipsToBounds = NO;

        _avatarIV = [[UIImageView alloc] init];
        _avatarIV.contentMode = UIViewContentModeScaleAspectFill;
        _avatarIV.clipsToBounds = YES;
        _avatarIV.layer.cornerRadius = 41.0;
        [self addSubview:_avatarIV];

        // 图五本人头像右下角黑底白加号圆标（深色模式反白底黑加号，带页面底色白环描边）
        _avatarPlusBadge = [[UIView alloc] init];
        _avatarPlusBadge.layer.cornerRadius = 13.0;
        _avatarPlusBadge.layer.borderWidth = 2.5;
        _avatarPlusBadge.userInteractionEnabled = NO;
        _avatarPlusBadge.hidden = YES;
        [self addSubview:_avatarPlusBadge];

        _avatarPlusCross = [CAShapeLayer layer];
        _avatarPlusCross.fillColor = UIColor.clearColor.CGColor;
        _avatarPlusCross.lineWidth = 2.05;
        _avatarPlusCross.lineCap = kCALineCapRound;
        [_avatarPlusBadge.layer addSublayer:_avatarPlusCross];

        _avatarBtn = [UIButton buttonWithType:UIButtonTypeCustom];
        [_avatarBtn addTarget:self action:@selector(handleAvatarTap) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_avatarBtn];

        _noteBubble = [[DKInstagramNoteBubbleView alloc] initWithFrame:CGRectZero];
        _noteBubble.placeholderText = @"打造你的专属\n空间...";
        [_noteBubble addTarget:self action:@selector(handleNoteTap) forControlEvents:UIControlEventTouchUpInside];
        _noteBubble.hidden = YES;
        [self addSubview:_noteBubble];

        _nameLabel = [[UILabel alloc] init];
        _nameLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightSemibold];
        _nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [self addSubview:_nameLabel];

        _postStatBtn = [self makeStatButtonWithAction:@selector(handlePostsTap)];
        _followerStatBtn = [self makeStatButtonWithAction:@selector(handleFollowersTap)];
        _followingStatBtn = [self makeStatButtonWithAction:@selector(handleFollowingTap)];

        _bioLabel = [[UILabel alloc] init];
        _bioLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightRegular];
        _bioLabel.numberOfLines = 4;
        [self addSubview:_bioLabel];

        _metaLabel = [[UILabel alloc] init];
        _metaLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightRegular];
        _metaLabel.hidden = YES;
        [self addSubview:_metaLabel];

        _primaryBtn = [self makePillButtonWithAction:@selector(handlePrimaryTap)];
        _secondaryBtn = [self makePillButtonWithAction:@selector(handleSecondaryTap)];
        _accessoryBtn = [self makePillButtonWithAction:@selector(handleAccessoryTap)];
        [_accessoryBtn setTitle:nil forState:UIControlStateNormal];
        [_accessoryBtn setImage:DKInsProfAddPersonIcon() forState:UIControlStateNormal];

        [self refreshThemeAndNote];
    }
    return self;
}

- (UIButton *)makeStatButtonWithAction:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.titleLabel.numberOfLines = 2;
    btn.titleLabel.textAlignment = NSTextAlignmentLeft;
    btn.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    if (action) [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [DKInstagramLikeAnimation attachLiquidGlassPressMotionToButton:btn];
    [self addSubview:btn];
    return btn;
}

- (UIButton *)makePillButtonWithAction:(SEL)action {
    UIButton *btn = [UIButton buttonWithType:UIButtonTypeCustom];
    btn.layer.cornerRadius = 8.0;
    if (@available(iOS 13.0, *)) {
        btn.layer.cornerCurve = kCACornerCurveContinuous;
    }
    btn.titleLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
    [btn addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [DKInstagramLikeAnimation attachLiquidGlassPressMotionToButton:btn];
    [self addSubview:btn];
    return btn;
}

- (NSAttributedString *)statAttrWithNumber:(NSString *)num label:(NSString *)lbl dark:(BOOL)dark {
    UIColor *ink = dark ? UIColor.whiteColor : [UIColor colorWithWhite:0.06 alpha:1.0];
    NSMutableParagraphStyle *ps = [[NSMutableParagraphStyle alloc] init];
    ps.lineSpacing = 1.5;
    NSMutableAttributedString *att = [[NSMutableAttributedString alloc] init];
    [att appendAttributedString:[[NSAttributedString alloc] initWithString:[NSString stringWithFormat:@"%@\n", num]
                                                                attributes:@{
        NSFontAttributeName: [UIFont monospacedDigitSystemFontOfSize:16.5 weight:UIFontWeightBold],
        NSForegroundColorAttributeName: ink,
        NSParagraphStyleAttributeName: ps,
    }]];
    [att appendAttributedString:[[NSAttributedString alloc] initWithString:lbl
                                                                attributes:@{
        NSFontAttributeName: [UIFont systemFontOfSize:13.0 weight:UIFontWeightRegular],
        NSForegroundColorAttributeName: ink,
        NSParagraphStyleAttributeName: ps,
    }]];
    return att;
}

- (void)applySnapshot:(DKInsProfileSnapshot *)snapshot {
    NSString *previousAvatarURL = _snap.avatarURL;
    BOOL avatarURLChanged = previousAvatarURL.length > 0 && snapshot.avatarURL.length > 0
        && ![snapshot.avatarURL isEqualToString:previousAvatarURL];
    _snap = snapshot;
    if (avatarURLChanged) {
        // 头像 URL 变化才清空旧头像；同一 URL 不重复替换，避免打开主页时先显示缓存图再被原生图覆盖闪一下。
        _inflightAvatarURL = nil;
        DKInsCancelAvatarLoadOnView(_avatarIV);
        _avatarIV.image = nil;
    }
    _nameLabel.text = snapshot.displayName.length ? snapshot.displayName : @"用户";
    _bioLabel.text = snapshot.bioText;
    _bioLabel.hidden = (snapshot.bioText.length == 0);
    _metaLabel.text = snapshot.metaPillText;
    _metaLabel.hidden = (snapshot.metaPillText.length == 0);
    _noteBubble.hidden = !snapshot.isSelfProfile || DKInsProfileHidesNoteBubble();
    _avatarPlusBadge.hidden = !snapshot.isSelfProfile
        || [NSUserDefaults.standardUserDefaults boolForKey:@"DYKillerInsProfileHideAvatarPlus"];

    BOOL keepExistingAvatar = (_avatarIV.image != nil && !avatarURLChanged);
    if (keepExistingAvatar) {
        // 同 URL 已有头像：只补充缓存，不替换正在显示的图片，避免打开主页时闪一下。
        if (snapshot.avatarImage && snapshot.avatarURL.length) DKInsStoreAvatarImage(snapshot.avatarImage, snapshot.avatarURL);
    } else if (snapshot.avatarImage) {
        _inflightAvatarURL = nil;
        DKInsCancelAvatarLoadOnView(_avatarIV);
        if (snapshot.avatarURL.length) DKInsStoreAvatarImage(snapshot.avatarImage, snapshot.avatarURL);
        _avatarIV.image = snapshot.avatarImage;
    } else if (snapshot.avatarURL.length) {
        UIImage *cached = DKInsCachedAvatarImage(snapshot.avatarURL)
            ?: [DKInsProfileAvatarCache() objectForKey:snapshot.avatarURL];
        if (cached) {
            _inflightAvatarURL = nil;
            DKInsCancelAvatarLoadOnView(_avatarIV);
            if (_avatarIV.image != cached) _avatarIV.image = cached;
        } else if (![_inflightAvatarURL isEqualToString:snapshot.avatarURL]) {
            NSString *urlKey = [snapshot.avatarURL copy];
            NSURL *u = [NSURL URLWithString:urlKey];
            if (u) {
                _inflightAvatarURL = urlKey;
                __weak typeof(self) weakSelf = self;
                void (^finish)(UIImage *im) = ^(UIImage *im) {
                    if (!im) return;
                    [DKInsProfileAvatarCache() setObject:im forKey:urlKey];
                    DKInsStoreAvatarImage(im, urlKey);
                    dispatch_async(dispatch_get_main_queue(), ^{
                        DKInstagramProfileHeaderView *s = weakSelf;
                        if (!s) return;
                        if ([s->_inflightAvatarURL isEqualToString:urlKey]) s->_inflightAvatarURL = nil;
                        if ([s->_snap.avatarURL isEqualToString:urlKey] && s->_avatarIV.image == nil) {
                            s->_avatarIV.image = im;
                        }
                    });
                };
                DKInsCancelAvatarLoadOnView(_avatarIV);
                // 优先走抖音原生 BDWebImage（支持 webp/avis/awebp/heic 与内存/磁盘缓存同步命中）
                BOOL handled = DKInsLoadAvatarImageForView(_avatarIV, @[ urlKey ], ^(UIImage *img) {
                    if (img) {
                        finish(img);
                    } else {
                        // 失败时释放 in-flight 标记，下次布局/刷新可重试，避免头像永久空白
                        dispatch_async(dispatch_get_main_queue(), ^{
                            DKInstagramProfileHeaderView *s = weakSelf;
                            if (s && [s->_inflightAvatarURL isEqualToString:urlKey]) s->_inflightAvatarURL = nil;
                        });
                    }
                });
                if (!handled) {
                    [[NSURLSession.sharedSession dataTaskWithURL:u completionHandler:^(NSData *d, __unused NSURLResponse *r, NSError *e) {
                        UIImage *im = nil;
                        if (!e && d.length > 0) {
                            im = [UIImage imageWithData:d];
                            if (im) {
                                if (@available(iOS 15.0, *)) {
                                    UIImage *prepared = [im imageByPreparingForDisplay];
                                    if (prepared) im = prepared;
                                }
                            }
                        }
                        finish(im);
                    }] resume];
                }
            }
        }
    }

    [self refreshThemeAndNote];
    [self setNeedsLayout];
}

- (void)refreshThemeAndNote {
    BOOL dark = (DKInsResolvedViewInterfaceStyle(self) == UIUserInterfaceStyleDark);
    UIColor *bg = DKInsPageBackground(dark);
    UIColor *ink = dark ? UIColor.whiteColor : [UIColor colorWithWhite:0.06 alpha:1.0];
    UIColor *subInk = dark ? DKInsDarkSecondaryInk() : [UIColor colorWithWhite:0.46 alpha:1.0];
    UIColor *pillBg = dark
        ? DKInsDarkControlColor()
        : [UIColor colorWithRed:240.0 / 255.0 green:242.0 / 255.0 blue:245.0 / 255.0 alpha:1.0];

    self.backgroundColor = bg;
    _avatarIV.backgroundColor = pillBg;
    _avatarPlusBadge.backgroundColor = dark ? UIColor.whiteColor : [UIColor colorWithWhite:0.12 alpha:1.0];
    _avatarPlusBadge.layer.borderColor = bg.CGColor;
    _avatarPlusCross.strokeColor = dark ? UIColor.blackColor.CGColor : UIColor.whiteColor.CGColor;

    _nameLabel.textColor = ink;
    _bioLabel.textColor = ink;
    _metaLabel.textColor = subInk;

    _noteBubble.darkTheme = dark;
    _noteBubble.noteText = DKInstagramReadSelfNote();
    BOOL wantNoteHidden = !_snap.isSelfProfile || DKInsProfileHidesNoteBubble();
    if (_noteBubble.hidden != wantNoteHidden) {
        _noteBubble.hidden = wantNoteHidden;
        [self setNeedsLayout];
    }
    BOOL wantNameHidden = DKInsProfileHidesHeaderName();
    if (_nameLabel.hidden != wantNameHidden) {
        _nameLabel.hidden = wantNameHidden;
        [self setNeedsLayout];
    }
    BOOL wantAccHidden = DKInsProfileHidesAddFriendButton(_snap.isSelfProfile);
    if (_accessoryBtn.hidden != wantAccHidden) {
        _accessoryBtn.hidden = wantAccHidden;
        _accessoryBtn.userInteractionEnabled = !wantAccHidden;
        [self setNeedsLayout];
    }

    // 1:1 复刻图五：篇帖子 / 位粉丝 / 关注
    [_postStatBtn setAttributedTitle:[self statAttrWithNumber:DKInsFormatProfileStat(_snap.postCount) label:@"篇帖子" dark:dark]
                            forState:UIControlStateNormal];
    [_followerStatBtn setAttributedTitle:[self statAttrWithNumber:DKInsFormatProfileStat(_snap.followerCount) label:@"位粉丝" dark:dark]
                                forState:UIControlStateNormal];
    [_followingStatBtn setAttributedTitle:[self statAttrWithNumber:DKInsFormatProfileStat(_snap.followingCount) label:@"关注" dark:dark]
                                 forState:UIControlStateNormal];

    if (_snap.isSelfProfile) {
        [_primaryBtn setTitle:@"编辑主页" forState:UIControlStateNormal];
        _primaryBtn.backgroundColor = pillBg;
        [_primaryBtn setTitleColor:ink forState:UIControlStateNormal];

        [_secondaryBtn setTitle:@"分享主页" forState:UIControlStateNormal];
        _secondaryBtn.backgroundColor = pillBg;
        [_secondaryBtn setTitleColor:ink forState:UIControlStateNormal];
    } else {
        BOOL followed = (_snap.followStatus > 0);
        NSString *fTitle = (_snap.followStatus == 2) ? @"互相关注" : (followed ? @"已关注" : @"关注");
        [_primaryBtn setTitle:fTitle forState:UIControlStateNormal];
        if (followed) {
            _primaryBtn.backgroundColor = pillBg;
            [_primaryBtn setTitleColor:ink forState:UIControlStateNormal];
        } else {
            BOOL useRed = (DKInsProfileFollowButtonColorMode() == 1);
            _primaryBtn.backgroundColor = useRed
                ? [UIColor colorWithRed:254.0 / 255.0 green:44.0 / 255.0 blue:85.0 / 255.0 alpha:1.0]
                : [UIColor colorWithRed:65.0 / 255.0 green:80.0 / 255.0 blue:247.0 / 255.0 alpha:1.0];
            [_primaryBtn setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        }
        [_secondaryBtn setTitle:@"发消息" forState:UIControlStateNormal];
        _secondaryBtn.backgroundColor = pillBg;
        [_secondaryBtn setTitleColor:ink forState:UIControlStateNormal];
    }
    _accessoryBtn.backgroundColor = pillBg;
    _accessoryBtn.tintColor = ink;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (previousTraitCollection.userInterfaceStyle != self.traitCollection.userInterfaceStyle) {
        [self refreshThemeAndNote];
    }
}

- (CGFloat)preferredHeightForWidth:(CGFloat)width {
    CGFloat w = MAX(300.0, width);
    CGFloat topPad = _snap.isSelfProfile ? 38.0 : 12.0;
    CGFloat y = topPad + 82.0 + 18.0;
    if (!_bioLabel.isHidden && _bioLabel.text.length > 0) {
        CGSize bs = [_bioLabel sizeThatFits:CGSizeMake(w - 32.0, 82.0)];
        y += ceil(bs.height) + 10.0;
    }
    if (!_metaLabel.isHidden && _metaLabel.text.length > 0) {
        y += 18.0 + 6.0;
    }
    y += 33.0 + 12.0; // 按钮行 + 底部留白
    return ceil(y);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds);
    if (w <= 20.0) return;

    CGFloat topPad = _snap.isSelfProfile ? 38.0 : 12.0;
    CGFloat avX = 16.0;
    CGFloat avSize = 82.0;
    _avatarIV.frame = CGRectMake(avX, topPad, avSize, avSize);
    _avatarIV.layer.cornerRadius = avSize * 0.5;
    _avatarBtn.frame = _avatarIV.frame;

    CGFloat badgeSide = 26.0;
    _avatarPlusBadge.frame = CGRectMake(avX + avSize - badgeSide + 3.0,
                                        topPad + avSize - badgeSide + 2.0,
                                        badgeSide, badgeSide);
    _avatarPlusBadge.layer.cornerRadius = badgeSide * 0.5;
    {
        CGFloat cx = badgeSide * 0.5;
        CGFloat cy = badgeSide * 0.5;
        CGFloat arm = 4.6;
        UIBezierPath *cross = [UIBezierPath bezierPath];
        [cross moveToPoint:CGPointMake(cx, cy - arm)];
        [cross addLineToPoint:CGPointMake(cx, cy + arm)];
        [cross moveToPoint:CGPointMake(cx - arm, cy)];
        [cross addLineToPoint:CGPointMake(cx + arm, cy)];
        _avatarPlusCross.frame = _avatarPlusBadge.bounds;
        _avatarPlusCross.path = cross.CGPath;
    }

    if (!_noteBubble.isHidden) {
        CGSize bsz = [_noteBubble preferredBubbleSizeWithMaxWidth:100.0];
        _noteBubble.frame = CGRectMake(avX - 2.0,
                                       MAX(0.0, topPad - bsz.height + 16.0),
                                       bsz.width, bsz.height);
    }

    CGFloat rightX = avX + avSize + 20.0;
    CGFloat rightW = MAX(140.0, w - rightX - 16.0);
    BOOL hideName = DKInsProfileHidesHeaderName();
    _nameLabel.hidden = hideName;
    _nameLabel.frame = CGRectMake(rightX, topPad + 2.0, rightW, 20.0);

    CGFloat colW = rightW / 3.0;
    // 隐藏头像旁重复名字时，三列帖子/粉丝/关注数据自动相对头像垂直居中对齐，版式紧凑协调。
    CGFloat statY = hideName ? (topPad + floor((avSize - 44.0) * 0.5)) : (topPad + 28.0);
    _postStatBtn.frame = CGRectMake(rightX, statY, colW, 44.0);
    _followerStatBtn.frame = CGRectMake(rightX + colW, statY, colW, 44.0);
    _followingStatBtn.frame = CGRectMake(rightX + colW * 2.0, statY, colW, 44.0);

    CGFloat y = CGRectGetMaxY(_avatarIV.frame) + 18.0;
    if (!_bioLabel.isHidden) {
        CGSize bs = [_bioLabel sizeThatFits:CGSizeMake(w - 32.0, 82.0)];
        _bioLabel.frame = CGRectMake(16.0, y, w - 32.0, ceil(bs.height));
        y = CGRectGetMaxY(_bioLabel.frame) + 10.0;
    }
    if (!_metaLabel.isHidden) {
        _metaLabel.frame = CGRectMake(16.0, y, w - 32.0, 18.0);
        y = CGRectGetMaxY(_metaLabel.frame) + 6.0;
    }

    CGFloat gap = 6.0;
    BOOL hideAcc = DKInsProfileHidesAddFriendButton(_snap.isSelfProfile);
    _accessoryBtn.hidden = hideAcc;
    _accessoryBtn.userInteractionEnabled = !hideAcc;
    if (hideAcc) {
        CGFloat btnW = (w - 32.0 - gap) * 0.5;
        _primaryBtn.frame = CGRectMake(16.0, y, btnW, 33.0);
        _secondaryBtn.frame = CGRectMake(CGRectGetMaxX(_primaryBtn.frame) + gap, y, btnW, 33.0);
        _accessoryBtn.frame = CGRectZero;
    } else {
        CGFloat accW = 34.0;
        CGFloat btnW = (w - 32.0 - accW - gap * 2.0) * 0.5;
        _primaryBtn.frame = CGRectMake(16.0, y, btnW, 33.0);
        _secondaryBtn.frame = CGRectMake(CGRectGetMaxX(_primaryBtn.frame) + gap, y, btnW, 33.0);
        _accessoryBtn.frame = CGRectMake(CGRectGetMaxX(_secondaryBtn.frame) + gap, y, accW, 33.0);
    }
}

- (UIView *)avatarAnchor { return _avatarBtn; }
- (void)handleAvatarTap { if (self.onTapAvatar) self.onTapAvatar(); }
- (void)handleNoteTap { if (self.onTapNote) self.onTapNote(); }
- (void)handlePostsTap { if (self.onTapPosts) self.onTapPosts(); }
- (void)handleFollowersTap { if (self.onTapFollowers) self.onTapFollowers(); }
- (void)handleFollowingTap { if (self.onTapFollowing) self.onTapFollowing(); }
- (void)handlePrimaryTap { if (self.onTapPrimaryButton) self.onTapPrimaryButton(); }
- (void)handleSecondaryTap { if (self.onTapSecondaryButton) self.onTapSecondaryButton(); }
- (void)handleAccessoryTap { if (self.onTapAccessoryButton) self.onTapAccessoryButton(); }

@end

#pragma mark - Instagram Profile 图标标签栏矢量图标（1:1 复刻图五）

typedef NS_ENUM(NSInteger, DKInsProfileTabIconKind) {
    DKInsProfileTabIconKindGrid = 0,    // 作品：九宫格
    DKInsProfileTabIconKindReels = 1,
    DKInsProfileTabIconKindSaved = 2,   // 收藏：书签
    DKInsProfileTabIconKindLiked = 3,
    DKInsProfileTabIconKindTagged = 4,
    DKInsProfileTabIconKindPrivate = 5,
    DKInsProfileTabIconKindClock = 6,   // 日常：时钟
    DKInsProfileTabIconKindBag = 7,     // 橱窗：购物袋
    DKInsProfileTabIconKindRepeat = 8,  // 推荐：双向箭头
    DKInsProfileTabIconKindMusic = 9,   // 音乐：圆角框+播放三角
    DKInsProfileTabIconKindCount = 10,
};

static DKInsProfileTabIconKind DKInsProfileClassifyTabTitle(NSString *title) {
    if ([title containsString:@"喜欢"]) return DKInsProfileTabIconKindLiked;
    if ([title containsString:@"收藏"]) return DKInsProfileTabIconKindSaved;
    if ([title containsString:@"私密"] || [title containsString:@"锁"]) return DKInsProfileTabIconKindPrivate;
    // 0.7.7-ins5（用户截图五栏）：作品=九宫格、日常=时钟、橱窗=购物袋、
    // 收藏=书签、推荐=双向箭头，自己与他人主页一致。
    if ([title containsString:@"日常"] || [title containsString:@"动态"] || [title containsString:@"图文"]) {
        return DKInsProfileTabIconKindClock;
    }
    if ([title containsString:@"橱窗"] || [title containsString:@"商品"] || [title containsString:@"店铺"]) {
        return DKInsProfileTabIconKindBag;
    }
    if ([title containsString:@"推荐"]) return DKInsProfileTabIconKindRepeat;
    if ([title containsString:@"音乐"] || [title containsString:@"汽水"]) return DKInsProfileTabIconKindMusic;
    if ([title containsString:@"作品"] || [title containsString:@"视频"]
        || [title containsString:@"短剧"] || [title containsString:@"合集"] || [title containsString:@"帖子"]) {
        return DKInsProfileTabIconKindGrid;
    }
    if ([title containsString:@"足迹"] || [title containsString:@"标记"]) {
        return DKInsProfileTabIconKindTagged;
    }
    return DKInsProfileTabIconKindGrid;
}

// 0.7.7-ins5：优先 SF Symbols 统一线性描边（线宽/圆角端点由系统保证一致），
// 选中态加粗（semibold）+ 实色，未选中 regular + 灰色；符号缺失时回退下方手绘路径。
static NSString *DKInsProfileTabSymbolName(DKInsProfileTabIconKind kind, BOOL selected) {
    switch (kind) {
        case DKInsProfileTabIconKindGrid:    return @"square.grid.3x3";
        case DKInsProfileTabIconKindClock:   return @"clock";
        case DKInsProfileTabIconKindBag:     return selected ? @"bag.fill" : @"bag";
        case DKInsProfileTabIconKindSaved:   return selected ? @"bookmark.fill" : @"bookmark";
        case DKInsProfileTabIconKindRepeat:  return @"repeat";
        case DKInsProfileTabIconKindLiked:   return selected ? @"heart.fill" : @"heart";
        case DKInsProfileTabIconKindPrivate: return selected ? @"lock.fill" : @"lock";
        case DKInsProfileTabIconKindMusic:   return @"play.square";
        case DKInsProfileTabIconKindReels:   return @"play.rectangle";
        case DKInsProfileTabIconKindTagged:  return @"person.crop.square";
        default:                             return nil;
    }
}

UIImage *DKInstagramProfileTabIconForTitle(NSString *title, BOOL selected, BOOL darkTheme) {
    DKInsProfileTabIconKind kind = DKInsProfileClassifyTabTitle(title ?: @"");
    int selIdx = selected ? 1 : 0;
    int darkIdx = darkTheme ? 1 : 0;
    static UIImage *sIconCache[DKInsProfileTabIconKindCount][2][2];
    UIImage *cached = sIconCache[kind][selIdx][darkIdx];
    if (cached) return cached;

    UIColor *ink = darkTheme
        ? [UIColor colorWithWhite:1.0 alpha:(selected ? 1.0 : 0.8)]
        : [UIColor colorWithWhite:0.06 alpha:(selected ? 1.0 : 0.45)];

    // ins11：分页图标用用户截图提取素材（base64 内嵌），不再用 SF Symbols。
    NSString *b64 = nil;
    switch (kind) {
        case DKInsProfileTabIconKindGrid: b64 = @"iVBORw0KGgoAAAANSUhEUgAAAEoAAABKCAYAAAAc0MJxAAAGPUlEQVR4nO2cTWhdRRTHf+8leUmfhvrRtLT4UaFoFUSwYv3a1YVWBF0IbsSCGOlK3QgqojvBjZYiIroouHClomh0JeqmVHRRurAVFYrSNolfJRrN57iYd5uX+86cmTO5xDS9f3gk787MmTP/O3PmzJmZ13DOUSOO5v+twPmCmqhE1EQloiYqETVRiejPLHcRcB0wDAwBrcRyjdLf8vNUFFP1YmL+eeAs8C/wY+d/E6xE3QDsAW4GrgI24MlKldNNSNGbUxsr5U/1bWaBqc7fk8A3wFfAscTyNBL9qBawF3gMuIf8nriW8CHwNvAF8FcscwpRA8AjwEvAlSvTbc3hDPA88A4wp2VMIeoB4HVgWxWarUGMA6PAR1qm2Kx3E/A465ckgC3AE/i2BhEjajfeNq137AVu1TJoRnkTcJuS/hbwMXAcP+02WD4LLeJfRAs4iJ8EunEIOAD8Snz26gMuA54E9pXSxjrPZ/FuQJNeN6QNXAvchx9mEm7BD79xKTFG1KZA2hvAi8CkUr4bkt8yCZwA/kmUMQlMCM+ngB8Syh8HDgMLwH4hfTP+ZYhEaUNvS6ewhDHSSQL/tstw+J6YilDeGYOMSeDTQNpWwu1ViboY74FLOJ6m1zlIPbeBH1Kp6EP24AeMunwXeD6Mb7MIjagm4YZYo30LwrNFvE1Jxbwix4KQ7n0ofGhENQivwaxvUWpMqIdo+kg9UyJPQ0h3dbWRS5R1USn1TGtPCJWxDF/QdQ++uJgfFeqm1qEXIsoS5mlQDVGhHqi+OE1RrSFDKRp1QSK2FXiuyahi6A1H6hCRG7izTMkQfluW4eewx60k/J1TKJcoi/8Typ/TaElfyUez6pJVcQwLwOXGMpcG6m4bZLSR7dElFegShTYlav7GQfzsMcMS2d1rvXIk8y5BzkP4KOl0gp4NfDR1t5B2J/AufhgX9Uu6O2AQxanUkBupLC9wc7ANeLACOZuBhyuQo6LehUlETVQiYp55jQ5ybdQhfMiigZ+ei329wtdpsuQI9uNt0faSjGPAl/gdkJAexcuaw896d+O3zLpxEviApc2BPpYMe1F+Bm/IHd6mPRprYBm5RL0K/IQnaZbe6Gb39wH87La9JOMw8DLwO3EHtoUPqrXpJepb4Bkiuyj41UQT2MkqEnWa5Xth5em4+/scsjd8FjiVWN9Mp05pQTtNnCRYcjR/SaxzGXKN+QZj/lBowxKu6Uf2j6whn9Tt/2VYrVmvirVe1qpfQNYRw1yicmJJZZTtWgxVLYqzZOQSZQnhgkzILHbCJaNvDbNkveTa4UxELlHW2VLq7q2M+geFZ9YIZ1abc4mqoidabY7Vpmn1mrFaQy9Uj6X+UM+xtmFVjXnqNniBkEOY4igWmEdupEUG2COiQD5RW/EBsMJ5085kDiDvOG/Ex6RSNioGO3VuFNLapDmdQ528VyTk7UHuEuZpbIviXYKM24Fn0RfFBebxjbxDSNsFvIJtUWxGLlH7Mst148bOZ6W4GniqAjkqtKFX3ybqQu1wJqImKhG5NuozbNtVe+g1oqeAI9i3q8oHbyeAz7FtV9nPpTrnQp/7nXMnXC/mnXM7lHLS5z1BzmvOubZBRts5d0CQ875Rl2sEGc45932nzWK5nKHXB/xmLPOH8GyRtN5UYBo5UvBnBbpEkWujrKdZpPw5s6oUIrFGLK26A/lESav4nHqs56OqcFlC51JVxPb1QkEx64kQaY02G3iuyZAChtYwy1SkDhExokJKWFfgEuFN7OejJH2tEc6sKETMMw+lS4tTDSGirKiCKE33rBN3TlHCGtoINdC6uVDF0Avpru4DxM5whoaGdehJjWlic3j7FTkWhHRfQDEFWiXThG9G7kxUqoD0trQeKyHUA629+/rA8ymUm6AaUeMELtDglwAjaXoBsq/TwObThPJaXJUR4N5A2mnkS0mA3vUnCV8M2t8pm3oNTTKgI/ib7pZraFLQbRjYwcqvoU3gD4yIiF2VHQXe1DKsI4zi7yCKiBnCI/grZ+sdY8DXWoYYUUfxLKcezzkfMY4fNUe1TClT6yfAC8DPFSi11nAGeI7wZcdzqH8gosIfiOhG/ZMjRlxwP2KTS9QFh3oXJhE1UYmoiUpETVQiaqIS8R9feUve2/d0wQAAAABJRU5ErkJggg=="; break;
        case DKInsProfileTabIconKindClock: b64 = @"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"; break;
        case DKInsProfileTabIconKindBag: b64 = @"iVBORw0KGgoAAAANSUhEUgAAAEAAAABDCAYAAAAs/QNwAAAFS0lEQVR4nO2b32tcRRTHP7vJprFpJG1Ro6kKldZqFAvJQ0FUVPDFHw8Kgi+CIOijf4H4qn9B/fFS64Pgm4IYsfVBfBANiCgIYhGkTbRuXVN33SSbHB9mbnd39szcu5u7dyekX1gue+7OzJnvPXPOmXNnSyLCXkZ51AqMGtcJGLUCo8aeJ2B8BGPuA6aAiiPfBOrAepHKFEnALHAb8CAwDywAt9t7vwPLwE/A18BF4I8ilCoVFAYfA14FnsFYQAjrwMfAaeD8kPUCERnm5wYReVNEGtI/miLylogcGKaOw5z8MRH5SERaA0y+k4QPReTobiPgkIi8u4OJuzht+8xd12E5wdeAlz33fgW+BL4CVqzsVuAh4FHgLqXNK8CfwOu5aglDsYC7RWTV8ySXRORZETmitDti7y152l6yfUe/BN5RlF8XkTMi8kCG9iftb9eVft6OnYBbRHd6SyKy0Ec/C6JbQsuOkZvOeabCJeAEMObIa8D7mEQnK5Ztm5ojHwPusWPlgjwJGAeeUuSfA+cG6O8csKTIn6SX5IGRNQoctdemvSZ5fN32sYV5+seVthsYz14GJgCh+wm6qWgJsy+4017d3x8HTgE/Y4jYwuwtsL8HmLTXC2kTy5oKf4LJ3SfsoGV7bdrBko3MnKd91Sq6Bex3dXC+123fY8BhT38XaW+oEh2S/jeAbcwyejptYlkJuISJ1bsJK5jNVxBZfEAFOLhjdYrHQTIs8SwEzGX8XWwok8Fqs0zsGGZN7TZsozvlLmSJAofpJWoZOAN8j3GASVRIiCpjHFODtvevW9mG05cb0hLnOkXboe23ss7+6Rj7JPAisNjRTxm4KW1yWQjQWLwAfIrZ2MSAFeBhugmADBaQZQlMY55gJ5rAv5lUKwYN++lEBaN7EFkImFVkNXrT1FGiRq8+JXTdu5A1CmgDFlq9TUEDWFPkvsTsGga1gKsZ2hWNmiLLxQK0WKqxPWpoDyUXAmac73XPYKPGGu3NWoLUDHaQDK+uDBQDmhjd+kIaAfcqssvEaQF1zC7RxXyoURoBM56B/sumU6HwWcBMqFEaAVoYqRKnBVxFjwTBUJhGgLafjpmAqiIP1gQGsYArDOBsCsAaRjcXO7KAOxRZlTjzgDr6EtDmcA0hAkr40+AYnWAD+FuRzxEoo4cImED3oDHtAl24O0Iwc/CeSQgRsIm+n671pVKx+EuRzRNI3EIETNFbB0hKz7Fik96KEwTqAiECtJp8Fd3MYkETPRT63i8ECdDqaVXiDIEJfJHAWxsMEXCzIqsRZwhMsIZOgLc8HiJAC4GxboQSNNCTIW9dwEfAuKfRKnFuhRM0MUdpXMziqYD7CJhE95w14iZgA30JTON5pd6vD9CqLjGhht8C3KO5gJ+AKfQlcJm4qsEuWvid4JQiDy4BzQmuDqRWsdB07NsCmuj7AC3JiA01RTaNZ+mGCNDuxZwGJ9AStQrt4zNd8BFQQU95U+vsEUBz3pu0zw11wUfANvqb3+fQj7LGgqPA84r8FzwW4Hs9fgXz54UnHPkLGHK+wLwib2GiQguz525hig/iueaB5FDTFia2V+z1BPAI5pyAix/QM8TgIalF4NudaBoRTgHfaDdCidB3wNmhqFMszhI4pZpWFH2DIv62Mjycx8yh5ftBlnOCi8BLmLV1IC/Nhow68AHwHsaSvch6UPIQ8DhwP3AfJqTcSG9oKTP8E2XuGFu0T6rWgR8xDvwz4J+0zvr919g+TJ19suPjIgsBviiRdgV92TYxecs68BsBk3dR1N/mosVuPAGaK64TMGoFRo09T8D/KtDka+Ltp6QAAAAASUVORK5CYII="; break;
        case DKInsProfileTabIconKindSaved: b64 = @"iVBORw0KGgoAAAANSUhEUgAAADwAAABCCAYAAAAL1LXDAAAFi0lEQVR4nO3bf4hc1RUH8E92Exuz5EdZkiZEQkQtitI2NgpWiMSEBK1EkEDQKhIxxkK1pdoKggql9A/BPxQV/IEgQiD4648ioRUNCKJNFKsoSpLVkj9saI1NNqxG183tH2eGjG/um5m3O7NJNvuFYWffve+c83333HPPu/fMjJSS0wl9J9qAycY04amO047wzC7I6MNsHOuCrFYYw+hEhVQl3Icf43wsxQDOEIS/mqgxbTCAbwXp/+AT7MOBKkI6JTwLC3EVrsUKnFVFUZcxgo/wDv6OV3X4wGd0uA5fgvuwCvPHZ2PP8D5exIP4pl3nTkZ4Fe7F+onZ1TP8FIswKAblSKvO7aL0CvwWq7tiWu+wBBuxFQtadWw3wjeLOdufaduHPfhf7f8fVDKxGWMN3/sz145iLs4WgXOgcP/Smr1DeLlMSSvCq/FLzWT31wS+js9EAGm1JNXbjrboA3PatNftGBSedw3W4MyGPheJwLqjTF8Z4ZlYi3ML17/ANjyBf7UxsFcYEtH5M7Ecri20rxYe8EHu5rI5fC5+nrm+E684cWSJqXMMb+JvYk1uxDJBOIsywgOZm77GLiVPbhJRX3pGxLT6R6bPsrKbywgfEkGgEQeEOw1Xs6+n+FK4diNGhatnUUZ4MHNtZJxG9RK5gNkvUtAsTru3pSqEc2vxKYfpEa6hbDTHSq6fSMyo0rmM8JTdyqzq0r3e1aiKGSp6XRnhnJucjO5c2aYywmPybn2yRervxG5MEaWe2Mqlc6N8ys/t6WVpqmOa8FTHNOGpjmnCUx3ThE9BVHqhOVkIT5od3TgQr4L5uAI/w0Fx1LnXJL52TibhObgBt4qjkkP4hTjFeGMCcit5RyvC3X4z2oCbcHHt/x9ikzgDOmR8G/yVX1ervB6O9114jjjg+iMuy8i8BZs1b/x3gpm6tOPRrf7EgfVW4cZl2CzOdxeMQ34l9Do6Xoy7xRlzK8zH7zvol0NXdi27gYXYgus67L8Mv8Gv9DCYdpvw3NrfefiDCFJFfCvOmN/LtK3EXbgyIzOHpCKHbhM+Io5abxRLULEsAV7A73A//p1pX4E7HI/mLYtUqqIXLr1RuGYu6m7DX/BfvCVI78v0uwZ34sI2uirbX+WGMe0DxAbchgsybe/gYVFQ1i8yrefxEg5n+m8SMWB5BRvbotXZ0hkl1+soBpZLcY/Inor4UIxsfd7W187DeBrbNZ/pzna8FCm391y3p1h/+bUWA1nWkDtQLlbFfFf7OyDc9055snvwqKjJyBWHDgnSOzQnEUuFe28psXVMc0J0pha5eVn4zxm2qOF7X4PQ80U03pS556AIUttF+pjDMezG42Ikry60XyRGebgm66h4yCNiihVHf5YW2VfZCA87XnBWxyIsFg+pTnZQJAu/1vzwjuJZPKWcbCN2CkK7Mm0/8f2KwHr5xaDm8oxRLcqMy0b4CD4WuW89UM0W7nVQuOcgrhfVb8X5Xl9rn9N5idOocOt+MRArC+0rBekFIsLPq+m/PKP7YJmSMsLDeFusiY2VbutF6d+QSAgulQ9uO/AY/lmmuAQHhFcQ83dJoX29yMj21PSvFMSLMvaXakgplX1Wp5R2p+r4a0ppXQu5nXwWp5T+lFL6vKLuwymlR1JK88pkt1P8UErp0woK304prZog2fpnXk3/NxX0v5ZioErldqL0gZTSlx0oezOltKZLZOufH6WU/twh2Z0ppQ3tZHZSEb9cBK8tohyxMWUcEcHtYzwjtmq6vT+1EOtwu4gfjfqHa7r34km8q81PATr9CQCcJwifI9bBUVH692FNaVeT/AL6anqX1+xYINbaAyKADWkuMs2iCuFG5bPEcjVq8ms/6plVPYeo9NOe8RA+pXGybMRPGqYJT3WcdoT/D0yzXumL6NY2AAAAAElFTkSuQmCC"; break;
        case DKInsProfileTabIconKindRepeat: b64 = @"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"; break;
        case DKInsProfileTabIconKindMusic: b64 = @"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"; break;
        case DKInsProfileTabIconKindLiked: b64 = @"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"; break;
        default: break;
    }
    if (b64) {
        NSData *data = [[NSData alloc] initWithBase64EncodedString:b64 options:0];
        UIImage *asset = data ? [UIImage imageWithData:data scale:3.0] : nil;
        if (asset) {
            // INS 主页为深色底，图标恒白（darkTheme 检测在强制深色下会误判为浅色导致黑图标）
            UIColor *assetInk = [UIColor colorWithWhite:1.0 alpha:(selected ? 1.0 : 0.55)];
            asset = [asset imageWithTintColor:assetInk renderingMode:UIImageRenderingModeAlwaysTemplate];
            UIGraphicsImageRendererFormat *afmt = UIGraphicsImageRendererFormat.preferredFormat;
            afmt.opaque = NO;
            UIImage *rendered = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(24.0, 24.0) format:afmt]
                imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
                    CGSize sz = asset.size;
                    if (sz.width <= 0.0 || sz.height <= 0.0) return;
                    CGFloat box = 24.0;
                    CGFloat scale = MIN(box / sz.width, box / sz.height);
                    CGSize drawSize = CGSizeMake(sz.width * scale, sz.height * scale);
                    CGRect drawRect = CGRectMake((24.0 - drawSize.width) * 0.5,
                                                 (24.0 - drawSize.height) * 0.5,
                                                 drawSize.width, drawSize.height);
                    [asset drawInRect:drawRect];
                }];
            if (rendered) {
                sIconCache[kind][selIdx][darkIdx] = rendered;
                return rendered;
            }
        }
    }

    // 回退：手绘矢量路径（符号缺失的旧系统/未知种类）。
    UIGraphicsImageRendererFormat *fmt = UIGraphicsImageRendererFormat.preferredFormat;
    fmt.opaque = NO;
    UIImage *rendered = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(24.0, 24.0) format:fmt]
        imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            CGContextRef c = ctx.CGContext;
            CGContextSetStrokeColorWithColor(c, ink.CGColor);
            CGContextSetFillColorWithColor(c, ink.CGColor);
            CGContextSetLineWidth(c, selected ? 2.0 : 1.8);
            CGContextSetLineCap(c, kCGLineCapRound);
            CGContextSetLineJoin(c, kCGLineJoinRound);

            if (kind == DKInsProfileTabIconKindLiked) {
                UIBezierPath *p = [UIBezierPath bezierPath];
                [p moveToPoint:CGPointMake(12.0, 20.0)];
                [p addCurveToPoint:CGPointMake(3.2, 9.2) controlPoint1:CGPointMake(6.8, 16.5) controlPoint2:CGPointMake(3.2, 13.0)];
                [p addCurveToPoint:CGPointMake(7.8, 4.4) controlPoint1:CGPointMake(3.2, 6.2) controlPoint2:CGPointMake(5.2, 4.4)];
                [p addCurveToPoint:CGPointMake(12.0, 7.2) controlPoint1:CGPointMake(9.7, 4.4) controlPoint2:CGPointMake(11.2, 5.6)];
                [p addCurveToPoint:CGPointMake(16.2, 4.4) controlPoint1:CGPointMake(12.8, 5.6) controlPoint2:CGPointMake(14.3, 4.4)];
                [p addCurveToPoint:CGPointMake(20.8, 9.2) controlPoint1:CGPointMake(18.8, 4.4) controlPoint2:CGPointMake(20.8, 6.2)];
                [p addCurveToPoint:CGPointMake(12.0, 20.0) controlPoint1:CGPointMake(20.8, 13.0) controlPoint2:CGPointMake(17.2, 16.5)];
                [p closePath];
                CGContextAddPath(c, p.CGPath);
                CGContextDrawPath(c, selected ? kCGPathFillStroke : kCGPathStroke);
            } else if (kind == DKInsProfileTabIconKindSaved) {
                UIBezierPath *p = [UIBezierPath bezierPath];
                [p moveToPoint:CGPointMake(5.4, 3.8)];
                [p addLineToPoint:CGPointMake(18.6, 3.8)];
                [p addLineToPoint:CGPointMake(18.6, 20.2)];
                [p addLineToPoint:CGPointMake(12.0, 15.2)];
                [p addLineToPoint:CGPointMake(5.4, 20.2)];
                [p closePath];
                CGContextAddPath(c, p.CGPath);
                CGContextDrawPath(c, selected ? kCGPathFillStroke : kCGPathStroke);
            } else if (kind == DKInsProfileTabIconKindPrivate) {
                UIBezierPath *body = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(5.0, 10.5, 14.0, 9.5) cornerRadius:2.6];
                CGContextAddPath(c, body.CGPath);
                CGContextStrokePath(c);
                UIBezierPath *shackle = [UIBezierPath bezierPathWithArcCenter:CGPointMake(12.0, 10.5)
                                                                       radius:4.2
                                                                   startAngle:(CGFloat)M_PI
                                                                     endAngle:0.0
                                                                    clockwise:YES];
                CGContextAddPath(c, shackle.CGPath);
                CGContextStrokePath(c);
            } else if (kind == DKInsProfileTabIconKindReels) {
                // 图五中栏：Instagram 竖向圆角 Reels 播放框
                UIBezierPath *box = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(4.2, 2.6, 15.6, 18.8) cornerRadius:5.0];
                CGContextAddPath(c, box.CGPath);
                CGContextStrokePath(c);
                UIBezierPath *tri = [UIBezierPath bezierPath];
                [tri moveToPoint:CGPointMake(9.8, 8.6)];
                [tri addLineToPoint:CGPointMake(15.6, 12.0)];
                [tri addLineToPoint:CGPointMake(9.8, 15.4)];
                [tri closePath];
                CGContextAddPath(c, tri.CGPath);
                if (selected) CGContextFillPath(c);
                else CGContextStrokePath(c);
            } else if (kind == DKInsProfileTabIconKindTagged) {
                // 图五右栏：Instagram 标记人物方框（带顶部小尖角 + 人物头肩）
                UIBezierPath *frame = [UIBezierPath bezierPath];
                [frame moveToPoint:CGPointMake(9.2, 5.2)];
                [frame addLineToPoint:CGPointMake(12.0, 2.6)];
                [frame addLineToPoint:CGPointMake(14.8, 5.2)];
                [frame addLineToPoint:CGPointMake(18.2, 5.2)];
                [frame addQuadCurveToPoint:CGPointMake(20.6, 7.6) controlPoint:CGPointMake(20.6, 5.2)];
                [frame addLineToPoint:CGPointMake(20.6, 18.2)];
                [frame addQuadCurveToPoint:CGPointMake(18.2, 20.6) controlPoint:CGPointMake(20.6, 20.6)];
                [frame addLineToPoint:CGPointMake(5.8, 20.6)];
                [frame addQuadCurveToPoint:CGPointMake(3.4, 18.2) controlPoint:CGPointMake(3.4, 20.6)];
                [frame addLineToPoint:CGPointMake(3.4, 7.6)];
                [frame addQuadCurveToPoint:CGPointMake(5.8, 5.2) controlPoint:CGPointMake(3.4, 5.2)];
                [frame closePath];
                CGContextAddPath(c, frame.CGPath);
                CGContextStrokePath(c);
                CGContextAddEllipseInRect(c, CGRectMake(9.3, 8.2, 5.4, 5.4));
                CGContextStrokePath(c);
                UIBezierPath *sh = [UIBezierPath bezierPath];
                [sh moveToPoint:CGPointMake(7.2, 20.2)];
                [sh addCurveToPoint:CGPointMake(12.0, 15.6) controlPoint1:CGPointMake(7.4, 17.2) controlPoint2:CGPointMake(9.4, 15.6)];
                [sh addCurveToPoint:CGPointMake(16.8, 20.2) controlPoint1:CGPointMake(14.6, 15.6) controlPoint2:CGPointMake(16.6, 17.2)];
                CGContextAddPath(c, sh.CGPath);
                CGContextStrokePath(c);
            } else if (kind == DKInsProfileTabIconKindMusic) {
                // 音乐：竖向圆角框 + 播放三角（回退手绘，与截图一致）
                UIBezierPath *box = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(4.6, 2.8, 14.8, 18.4) cornerRadius:4.6];
                CGContextAddPath(c, box.CGPath);
                CGContextStrokePath(c);
                UIBezierPath *tri = [UIBezierPath bezierPath];
                [tri moveToPoint:CGPointMake(10.0, 8.8)];
                [tri addLineToPoint:CGPointMake(15.4, 12.0)];
                [tri addLineToPoint:CGPointMake(10.0, 15.2)];
                [tri closePath];
                CGContextAddPath(c, tri.CGPath);
                if (selected) CGContextFillPath(c);
                else CGContextStrokePath(c);
            } else if (kind == DKInsProfileTabIconKindClock) {
                // 日常：时钟圆 + 时分针（回退手绘）
                CGContextAddEllipseInRect(c, CGRectMake(3.2, 3.2, 17.6, 17.6));
                CGContextStrokePath(c);
                UIBezierPath *hands = [UIBezierPath bezierPath];
                [hands moveToPoint:CGPointMake(12.0, 7.4)];
                [hands addLineToPoint:CGPointMake(12.0, 12.0)];
                [hands addLineToPoint:CGPointMake(15.6, 14.2)];
                CGContextAddPath(c, hands.CGPath);
                CGContextStrokePath(c);
            } else if (kind == DKInsProfileTabIconKindBag) {
                // 橱窗：购物袋 + 提手（回退手绘）
                UIBezierPath *bag = [UIBezierPath bezierPath];
                [bag moveToPoint:CGPointMake(5.2, 8.0)];
                [bag addLineToPoint:CGPointMake(18.8, 8.0)];
                [bag addLineToPoint:CGPointMake(19.8, 19.4)];
                [bag addQuadCurveToPoint:CGPointMake(18.2, 20.8) controlPoint:CGPointMake(19.9, 20.8)];
                [bag addLineToPoint:CGPointMake(5.8, 20.8)];
                [bag addQuadCurveToPoint:CGPointMake(4.2, 19.4) controlPoint:CGPointMake(4.1, 20.8)];
                [bag closePath];
                CGContextAddPath(c, bag.CGPath);
                CGContextDrawPath(c, selected ? kCGPathFillStroke : kCGPathStroke);
                UIBezierPath *handle = [UIBezierPath bezierPathWithArcCenter:CGPointMake(12.0, 8.0)
                                                                      radius:3.6
                                                                  startAngle:(CGFloat)M_PI
                                                                    endAngle:0.0
                                                                   clockwise:YES];
                CGContextAddPath(c, handle.CGPath);
                CGContextStrokePath(c);
            } else if (kind == DKInsProfileTabIconKindRepeat) {
                // 推荐：双向循环箭头（回退手绘）
                UIBezierPath *top = [UIBezierPath bezierPath];
                [top moveToPoint:CGPointMake(5.0, 9.0)];
                [top addCurveToPoint:CGPointMake(16.8, 5.2) controlPoint1:CGPointMake(7.0, 5.6) controlPoint2:CGPointMake(12.4, 5.2)];
                [top addLineToPoint:CGPointMake(14.6, 2.9)];
                [top moveToPoint:CGPointMake(16.8, 5.2)];
                [top addLineToPoint:CGPointMake(14.2, 7.8)];
                CGContextAddPath(c, top.CGPath);
                CGContextStrokePath(c);
                UIBezierPath *bottom = [UIBezierPath bezierPath];
                [bottom moveToPoint:CGPointMake(19.0, 15.0)];
                [bottom addCurveToPoint:CGPointMake(7.2, 18.8) controlPoint1:CGPointMake(17.0, 18.4) controlPoint2:CGPointMake(11.6, 18.8)];
                [bottom addLineToPoint:CGPointMake(9.4, 21.1)];
                [bottom moveToPoint:CGPointMake(7.2, 18.8)];
                [bottom addLineToPoint:CGPointMake(9.8, 16.2)];
                CGContextAddPath(c, bottom.CGPath);
                CGContextStrokePath(c);
            } else {
                // 九宫格：3×3 等宽等高圆角小方块、纯线性描边，间距均匀（回退手绘）
                CGFloat cell = 5.0;
                CGFloat gap = 1.9;
                CGFloat start = (24.0 - (cell * 3.0 + gap * 2.0)) * 0.5;
                CGContextSetLineWidth(c, selected ? 1.8 : 1.55);
                for (NSInteger r = 0; r < 3; r++) {
                    for (NSInteger col = 0; col < 3; col++) {
                        CGRect sq = CGRectMake(start + col * (cell + gap),
                                               start + r * (cell + gap),
                                               cell, cell);
                        UIBezierPath *p = [UIBezierPath bezierPathWithRoundedRect:sq cornerRadius:1.4];
                        CGContextAddPath(c, p.CGPath);
                        CGContextStrokePath(c);
                    }
                }
            }
        }];
    if (rendered) {
        sIconCache[kind][selIdx][darkIdx] = rendered;
    }
    return rendered;
}
