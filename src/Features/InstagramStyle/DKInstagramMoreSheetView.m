//
//  DKInstagramMoreSheetView.m
//  DYKiller / DYveil
//
//  1:1 复刻 Instagram Reels 第六键「=」悬浮三段卡片底部操作面板。
//

#import "DKInstagramMoreSheetView.h"
#import "DKInstagramPalette.h"
#import "DKGlassGuard.h"
#import "DKKeys.h"
#import "DKLongPressMenu.h"
#import "DKSmartClean.h"
#import "DKUtils.h"
#import <QuartzCore/QuartzCore.h>
#import <math.h>

NSString *const DKInsSheetItemMusic    = @"music";
NSString *const DKInsSheetItemShootSame = @"shootSame";
NSString *const DKInsSheetItemDuet     = @"duet";
NSString *const DKInsSheetItemListen   = @"listen";
NSString *const DKInsSheetItemSave     = @"save";
NSString *const DKInsSheetItemClearScreen = @"clearScreen";
NSString *const DKInsSheetItemPlayback = @"playback";
NSString *const DKInsSheetItemDislike  = @"dislike";
NSString *const DKInsSheetItemReport   = @"report";

typedef void (^DKInsSheetActionBlock)(void);

typedef NS_ENUM(NSInteger, DKInsSheetGlyphKind) {
    DKInsSheetGlyphShootSame = 0,
    DKInsSheetGlyphDuet,
    DKInsSheetGlyphListen,
    DKInsSheetGlyphSave,
    DKInsSheetGlyphClearScreen,
    DKInsSheetGlyphPlayback,
    DKInsSheetGlyphDislike,
    DKInsSheetGlyphReport,
    DKInsSheetGlyphMusicNote,
};

static UIColor *DKInsSheetDynamicColor(UIColor *light, UIColor *dark) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *tc) {
        return tc.userInterfaceStyle == UIUserInterfaceStyleDark ? dark : light;
    }];
}

static UIImage *DKInsRenderSheetGlyph(DKInsSheetGlyphKind kind, UIColor *color, CGFloat side) {
    UIGraphicsImageRendererFormat *fmt = UIGraphicsImageRendererFormat.preferredFormat;
    fmt.opaque = NO;
    UIImage *img = [[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(side, side) format:fmt]
        imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            CGContextRef c = ctx.CGContext;
            CGContextScaleCTM(c, side / 24.0, side / 24.0);
            CGContextSetStrokeColorWithColor(c, color.CGColor);
            CGContextSetFillColorWithColor(c, color.CGColor);
            CGContextSetLineCap(c, kCGLineCapRound);
            CGContextSetLineJoin(c, kCGLineJoinRound);
            CGContextSetLineWidth(c, 1.80);

            switch (kind) {
                case DKInsSheetGlyphShootSame: {
                    // Instagram「用作参考 / 拍同款」竖向圆角相机框 + 右上小镜头圆点
                    UIBezierPath *body = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(5.5, 3.0, 13.0, 18.0)
                                                                    cornerRadius:3.2];
                    CGContextAddPath(c, body.CGPath);
                    CGContextStrokePath(c);
                    UIBezierPath *lens = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(11.6, 6.2, 3.8, 5.4)
                                                                    cornerRadius:1.6];
                    CGContextAddPath(c, lens.CGPath);
                    CGContextStrokePath(c);
                    break;
                }
                case DKInsSheetGlyphDuet: {
                    // Instagram「合拍和拼接」双循环折角 + 中央加号
                    UIBezierPath *top = [UIBezierPath bezierPath];
                    [top moveToPoint:CGPointMake(4.8, 12.2)];
                    [top addLineToPoint:CGPointMake(4.8, 7.6)];
                    [top addArcWithCenter:CGPointMake(7.6, 7.6) radius:2.8 startAngle:(CGFloat)M_PI endAngle:(CGFloat)(-M_PI_2) clockwise:YES];
                    [top addLineToPoint:CGPointMake(17.8, 4.8)];
                    [top moveToPoint:CGPointMake(15.2, 2.5)];
                    [top addLineToPoint:CGPointMake(17.9, 4.8)];
                    [top addLineToPoint:CGPointMake(15.2, 7.2)];
                    CGContextAddPath(c, top.CGPath);
                    CGContextStrokePath(c);

                    UIBezierPath *bot = [UIBezierPath bezierPath];
                    [bot moveToPoint:CGPointMake(19.2, 11.8)];
                    [bot addLineToPoint:CGPointMake(19.2, 16.4)];
                    [bot addArcWithCenter:CGPointMake(16.4, 16.4) radius:2.8 startAngle:0.0 endAngle:(CGFloat)M_PI_2 clockwise:YES];
                    [bot addLineToPoint:CGPointMake(6.2, 19.2)];
                    [bot moveToPoint:CGPointMake(8.8, 16.8)];
                    [bot addLineToPoint:CGPointMake(6.1, 19.2)];
                    [bot addLineToPoint:CGPointMake(8.8, 21.5)];
                    CGContextAddPath(c, bot.CGPath);
                    CGContextStrokePath(c);

                    CGContextMoveToPoint(c, 12.0, 9.2);
                    CGContextAddLineToPoint(c, 12.0, 14.8);
                    CGContextMoveToPoint(c, 9.2, 12.0);
                    CGContextAddLineToPoint(c, 14.8, 12.0);
                    CGContextStrokePath(c);
                    break;
                }
                case DKInsSheetGlyphListen: {
                    // 听抖音：简洁耳机轮廓
                    UIBezierPath *arch = [UIBezierPath bezierPathWithArcCenter:CGPointMake(12.0, 12.5)
                                                                        radius:7.4
                                                                    startAngle:(CGFloat)M_PI
                                                                      endAngle:0.0
                                                                     clockwise:YES];
                    CGContextAddPath(c, arch.CGPath);
                    CGContextStrokePath(c);
                    UIBezierPath *leftCup = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(3.6, 12.6, 3.8, 6.6)
                                                                       cornerRadius:1.8];
                    UIBezierPath *rightCup = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(16.6, 12.6, 3.8, 6.6)
                                                                        cornerRadius:1.8];
                    CGContextAddPath(c, leftCup.CGPath);
                    CGContextAddPath(c, rightCup.CGPath);
                    CGContextStrokePath(c);
                    break;
                }
                case DKInsSheetGlyphSave: {
                    // 保存视频：向下箭头 + 托盘
                    CGContextMoveToPoint(c, 12.0, 4.0);
                    CGContextAddLineToPoint(c, 12.0, 14.6);
                    CGContextMoveToPoint(c, 8.2, 11.2);
                    CGContextAddLineToPoint(c, 12.0, 15.0);
                    CGContextAddLineToPoint(c, 15.8, 11.2);
                    CGContextStrokePath(c);

                    UIBezierPath *tray = [UIBezierPath bezierPath];
                    [tray moveToPoint:CGPointMake(4.5, 15.4)];
                    [tray addLineToPoint:CGPointMake(4.5, 17.8)];
                    [tray addArcWithCenter:CGPointMake(6.7, 17.8) radius:2.2 startAngle:(CGFloat)M_PI endAngle:(CGFloat)M_PI_2 clockwise:NO];
                    [tray addLineToPoint:CGPointMake(17.3, 20.0)];
                    [tray addArcWithCenter:CGPointMake(17.3, 17.8) radius:2.2 startAngle:(CGFloat)M_PI_2 endAngle:0.0 clockwise:NO];
                    [tray addLineToPoint:CGPointMake(19.5, 15.4)];
                    CGContextAddPath(c, tray.CGPath);
                    CGContextStrokePath(c);
                    break;
                }
                case DKInsSheetGlyphClearScreen: {
                    // 清屏：矩形屏幕 + 斜线
                    UIBezierPath *screen = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(3.8, 5.2, 16.4, 13.6)
                                                                       cornerRadius:3.0];
                    CGContextAddPath(c, screen.CGPath);
                    CGContextStrokePath(c);
                    CGContextMoveToPoint(c, 5.0, 19.0);
                    CGContextAddLineToPoint(c, 19.0, 5.0);
                    CGContextStrokePath(c);
                    break;
                }
                case DKInsSheetGlyphPlayback: {
                    // Instagram「播放」外圆 + 居中播放三角
                    CGContextStrokeEllipseInRect(c, CGRectMake(3.2, 3.2, 17.6, 17.6));
                    UIBezierPath *tri = [UIBezierPath bezierPath];
                    [tri moveToPoint:CGPointMake(10.0, 8.6)];
                    [tri addLineToPoint:CGPointMake(15.6, 12.0)];
                    [tri addLineToPoint:CGPointMake(10.0, 15.4)];
                    [tri closePath];
                    CGContextAddPath(c, tri.CGPath);
                    CGContextStrokePath(c);
                    break;
                }
                case DKInsSheetGlyphDislike: {
                    // Instagram「不感兴趣」外圆 + X
                    CGContextStrokeEllipseInRect(c, CGRectMake(3.2, 3.2, 17.6, 17.6));
                    CGContextMoveToPoint(c, 9.0, 9.0);
                    CGContextAddLineToPoint(c, 15.0, 15.0);
                    CGContextMoveToPoint(c, 15.0, 9.0);
                    CGContextAddLineToPoint(c, 9.0, 15.0);
                    CGContextStrokePath(c);
                    break;
                }
                case DKInsSheetGlyphReport: {
                    // Instagram「举报」红色对话气泡 + 居中感叹号
                    UIBezierPath *bubble = [UIBezierPath bezierPath];
                    [bubble moveToPoint:CGPointMake(6.4, 4.2)];
                    [bubble addLineToPoint:CGPointMake(17.6, 4.2)];
                    [bubble addArcWithCenter:CGPointMake(17.6, 6.8) radius:2.6 startAngle:(CGFloat)(-M_PI_2) endAngle:0.0 clockwise:YES];
                    [bubble addLineToPoint:CGPointMake(20.2, 14.2)];
                    [bubble addArcWithCenter:CGPointMake(17.6, 14.2) radius:2.6 startAngle:0.0 endAngle:(CGFloat)M_PI_2 clockwise:YES];
                    [bubble addLineToPoint:CGPointMake(14.3, 16.8)];
                    [bubble addLineToPoint:CGPointMake(12.0, 20.1)];
                    [bubble addLineToPoint:CGPointMake(9.7, 16.8)];
                    [bubble addLineToPoint:CGPointMake(6.4, 16.8)];
                    [bubble addArcWithCenter:CGPointMake(6.4, 14.2) radius:2.6 startAngle:(CGFloat)M_PI_2 endAngle:(CGFloat)M_PI clockwise:YES];
                    [bubble addLineToPoint:CGPointMake(3.8, 6.8)];
                    [bubble addArcWithCenter:CGPointMake(6.4, 6.8) radius:2.6 startAngle:(CGFloat)M_PI endAngle:(CGFloat)(-M_PI_2) clockwise:YES];
                    [bubble closePath];
                    CGContextAddPath(c, bubble.CGPath);
                    CGContextStrokePath(c);

                    CGContextMoveToPoint(c, 12.0, 7.6);
                    CGContextAddLineToPoint(c, 12.0, 11.4);
                    CGContextStrokePath(c);
                    CGContextFillEllipseInRect(c, CGRectMake(11.0, 13.0, 2.0, 2.0));
                    break;
                }
                case DKInsSheetGlyphMusicNote: {
                    // 音频占位音符
                    CGContextMoveToPoint(c, 10.0, 16.4);
                    CGContextAddLineToPoint(c, 10.0, 7.2);
                    CGContextAddLineToPoint(c, 17.5, 5.5);
                    CGContextAddLineToPoint(c, 17.5, 14.8);
                    CGContextStrokePath(c);
                    CGContextFillEllipseInRect(c, CGRectMake(6.5, 14.6, 4.4, 3.6));
                    CGContextFillEllipseInRect(c, CGRectMake(14.0, 13.0, 4.4, 3.6));
                    break;
                }
            }
        }];
    return [img imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

static NSCache<NSString *, UIImage *> *DKInsSheetCoverCache(void) {
    static NSCache<NSString *, UIImage *> *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 48; });
    return cache;
}

@interface DKInsSheetRowButton : UIControl
@property (nonatomic, copy) void (^onTap)(void);
@end

@implementation DKInsSheetRowButton {
    UIColor *_highlightBg;
}

- (instancetype)initWithHighlightColor:(UIColor *)hl {
    if ((self = [super initWithFrame:CGRectZero])) {
        _highlightBg = hl;
        self.backgroundColor = UIColor.clearColor;
        [self addTarget:self action:@selector(handleTap) forControlEvents:UIControlEventTouchUpInside];
    }
    return self;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.backgroundColor = highlighted ? _highlightBg : UIColor.clearColor;
}

- (void)handleTap {
    if (self.onTap) self.onTap();
}

@end

static __weak DKInstagramMoreSheetView *gActiveMoreSheet = nil;

@implementation DKInstagramMoreSheetView {
    UIView *_backdropView;
    UIView *_sheetContainer;
    UIVisualEffectView *_materialView;
    UIView *_grabberView;
    UIImageView *_coverImageView;
    NSString *_audioTitle;
    NSString *_audioSubtitle;
    NSString *_coverURL;
    UIImage *_coverImage;
    BOOL _dismissing;
    CGFloat _sheetHeight;
    NSInteger _style;
    BOOL _glassActive;
    UIUserInterfaceStyle _themeStyle;
    BOOL _observingStyle;
    __weak UIWindow *_hostWindow;
}

// 把面板全部操作项并入 INS 更多菜单目录（DKLongPressMenuInsSheet），设置页据此列出移除开关。
#ifdef __cplusplus
extern "C"
#endif
void DKInsMoreSheetCatalogRecord(void) {
    DKLongPressMenuRecord(DKLongPressMenuInsSheet, [DKInstagramMoreSheetView catalogEntries]);
}

+ (NSArray<NSDictionary *> *)catalogEntries {
    return @[
        @{ @"id": DKInsSheetItemMusic,    @"title": @"去听音乐" },
        @{ @"id": DKInsSheetItemShootSame, @"title": @"拍同款" },
        @{ @"id": DKInsSheetItemDuet,     @"title": @"合拍和拼接" },
        @{ @"id": DKInsSheetItemListen,   @"title": @"听抖音" },
        @{ @"id": DKInsSheetItemSave,     @"title": @"保存视频" },
        @{ @"id": DKInsSheetItemClearScreen, @"title": @"一键清屏" },
        @{ @"id": DKInsSheetItemPlayback, @"title": @"播放与更多选项" },
        @{ @"id": DKInsSheetItemDislike,  @"title": @"不感兴趣" },
        @{ @"id": DKInsSheetItemReport,   @"title": @"举报" },
    ];
}

@synthesize sheetContainer = _sheetContainer;
@synthesize audioTitle = _audioTitle;

+ (instancetype)presentInWindow:(UIWindow *)window
                          style:(NSInteger)style
                     audioTitle:(NSString *)audioTitle
                  audioSubtitle:(NSString *)audioSubtitle
                     coverImage:(UIImage *)coverImage
                       coverURL:(NSString *)coverURL
                      configure:(void (^)(DKInstagramMoreSheetView *sheet))configure {
    if (!window) return nil;
    if (gActiveMoreSheet) {
        [gActiveMoreSheet dismissAnimated:NO completion:nil];
    }
    DKInstagramMoreSheetView *sheet = [[DKInstagramMoreSheetView alloc] initWithFrame:window.bounds
                                                                            hostWindow:window
                                                                                style:style
                                                                           audioTitle:audioTitle
                                                                        audioSubtitle:audioSubtitle
                                                                           coverImage:coverImage
                                                                             coverURL:coverURL];
    if (configure) configure(sheet);
    gActiveMoreSheet = sheet;
    [window addSubview:sheet];
    [sheet presentAnimated:YES];
    return sheet;
}

- (instancetype)initWithFrame:(CGRect)frame
                   hostWindow:(UIWindow *)window
                        style:(NSInteger)style
                   audioTitle:(NSString *)audioTitle
                audioSubtitle:(NSString *)audioSubtitle
                   coverImage:(UIImage *)coverImage
                     coverURL:(NSString *)coverURL {
    if ((self = [super initWithFrame:frame])) {
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.backgroundColor = UIColor.clearColor;
        _hostWindow = window;
        _audioTitle = audioTitle.length ? [audioTitle copy] : @"原创音频";
        _audioSubtitle = audioSubtitle.length ? [audioSubtitle copy] : @"音频 · 去听音乐";
        _coverImage = coverImage;
        _coverURL = [coverURL copy];
        // 材质：0 原生 / 1 液态玻璃（iOS 26+，低系统回退模糊）/ 2 模糊玻璃。液态与模糊玻璃共用同一套调度：
        // 外观（浅/深）一律取 DKPluginInterfaceStyle（全局「外观跟随」= 跟随系统或跟随抖音），不读系统 trait。
        _style = style;
        BOOL wantsGlass = (style == 1 || style == 2);
        _glassActive = wantsGlass && DKGlassOSAvailable();
        BOOL blurFallback = wantsGlass && !_glassActive;
        UIUserInterfaceStyle theme = DKPluginInterfaceStyle(window);
        if (theme == UIUserInterfaceStyleUnspecified) theme = DKInsResolvedViewInterfaceStyle(window);
        _themeStyle = theme == UIUserInterfaceStyleDark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;

        _backdropView = [[UIView alloc] initWithFrame:self.bounds];
        _backdropView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        _backdropView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:(wantsGlass || blurFallback) ? 0.22 : 0.44];
        _backdropView.alpha = 0.0;
        UITapGestureRecognizer *dismissTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(handleBackdropTap)];
        [_backdropView addGestureRecognizer:dismissTap];
        [self addSubview:_backdropView];

        _sheetContainer = [[UIView alloc] init];
        _sheetContainer.backgroundColor = DKInsSheetDynamicColor(
            UIColor.whiteColor,
            [UIColor colorWithRed:28.0 / 255.0 green:28.0 / 255.0 blue:30.0 / 255.0 alpha:1.0]);
        _sheetContainer.layer.cornerRadius = 28.0;
        if (@available(iOS 13.0, *)) {
            _sheetContainer.layer.cornerCurve = kCACornerCurveContinuous;
        }
        _sheetContainer.layer.masksToBounds = YES;
        [self applyTheme:_themeStyle];
        if (blurFallback) {
            _backdropView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.22];
            _sheetContainer.backgroundColor = UIColor.clearColor;
            _materialView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemMaterial]];
            _materialView.userInteractionEnabled = NO;
            _materialView.layer.cornerRadius = _sheetContainer.layer.cornerRadius;
            _materialView.layer.cornerCurve = kCACornerCurveContinuous;
            _materialView.clipsToBounds = YES;
            [_sheetContainer addSubview:_materialView];
        }
        [self addSubview:_sheetContainer];

        UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(handleSheetPan:)];
        [_sheetContainer addGestureRecognizer:pan];

        _grabberView = [[UIView alloc] init];
        _grabberView.tag = 110;
        _grabberView.backgroundColor = DKInsSheetDynamicColor(
            [UIColor colorWithWhite:0.55 alpha:0.50],
            [UIColor colorWithWhite:0.85 alpha:0.35]);
        _grabberView.layer.cornerRadius = 2.0;
        [_sheetContainer addSubview:_grabberView];

        [self buildGroupedCards];
        if (_glassActive) [self installGlass];
        [self layoutSheetFrames];
        [self loadCoverImageIfNeeded];
        [self observeAppearance];
    }
    return self;
}

#pragma mark - 材质（液态玻璃 / 模糊玻璃 / 原生）与浅深外观调度

- (BOOL)glassClear {
    return _style == 1 && DKPrefBool(DKKeyInsMoreSheetGlassClear);
}

- (CGFloat)glassOpacity {
    return DKPrefFraction(DKKeyInsMoreSheetGlassOpacity, 100);
}

// 原生（实色）与模糊玻璃卡片底色跟随 _themeStyle（由 overrideUserInterfaceStyle 驱动动态色）。
- (UIColor *)cardFillColor {
    BOOL dark = (_themeStyle == UIUserInterfaceStyleDark);
    if (_glassActive) {
        // 液态/模糊玻璃：卡片为半透明浅色叠层，透出玻璃材质。
        return [UIColor colorWithWhite:(dark ? 0.08 : 1.0) alpha:(dark ? 0.50 : 0.54)];
    }
    return dark ? [UIColor colorWithRed:44.0 / 255.0 green:44.0 / 255.0 blue:46.0 / 255.0 alpha:1.0]
                : [UIColor colorWithRed:244.0 / 255.0 green:245.0 / 255.0 blue:247.0 / 255.0 alpha:1.0];
}

- (void)applyTheme:(UIUserInterfaceStyle)style {
    _themeStyle = style == UIUserInterfaceStyleDark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight;
    // 强制子视图动态色按全局外观解析，不跟系统 trait。
    self.overrideUserInterfaceStyle = _themeStyle;
    UIView *grabber = [_sheetContainer viewWithTag:110];
    grabber.backgroundColor = DKInsSheetDynamicColor([UIColor colorWithWhite:0.55 alpha:0.50],
                                                     [UIColor colorWithWhite:0.85 alpha:0.35]);
    for (NSInteger tag = 301; tag <= 303; tag++) {
        UIView *card = [_sheetContainer viewWithTag:tag];
        card.backgroundColor = [self cardFillColor];
    }
    // 行高亮/文字/图标是创建时的动态色，强制按 _themeStyle 重取：重建卡片。
    [self rebuildRows];
}

// 玻璃材质：与「分享面板 / 长按菜单」液态玻璃同一调度方式——UIGlassEffect(Clear/Regular) +
// DKGlassOpacityTint（清透深色用黑色 0.30 染色、浅色无染色；透明度百分比统一合成），interactive=YES。
- (void)installGlass API_AVAILABLE(ios(26.0)) {
    if (!_glassActive) return;
    BOOL clear = [self glassClear];
    UIUserInterfaceStyle style = _themeStyle;
    CGFloat opacity = [self glassOpacity];
    _sheetContainer.backgroundColor = UIColor.clearColor;
    _backdropView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.22];
    if (!_materialView) {
        _materialView = [[UIVisualEffectView alloc] initWithEffect:nil];
        _materialView.userInteractionEnabled = NO;
        _materialView.layer.cornerRadius = _sheetContainer.layer.cornerRadius;
        _materialView.layer.cornerCurve = kCACornerCurveContinuous;
        _materialView.clipsToBounds = YES;
        [_sheetContainer insertSubview:_materialView atIndex:0];
    }
    _materialView.frame = _sheetContainer.bounds;
    _materialView.overrideUserInterfaceStyle = clear ? UIUserInterfaceStyleUnspecified : style;
    UIGlassEffect *effect = [UIGlassEffect effectWithStyle:clear ? UIGlassEffectStyleClear : UIGlassEffectStyleRegular];
    effect.interactive = YES;
    effect.tintColor = DKGlassOpacityTint(clear ? DKGlassTintForStyle(style) : nil, clear, style, opacity);
    _materialView.effect = effect;
}

// 全局外观变化（跟随抖音时抖音主题切换 / 跟随系统时系统切换）后实时刷新材质与文字。
- (void)refreshAppearanceIfNeeded {
    if (_dismissing || !self.window) return;
    UIUserInterfaceStyle want = DKPluginInterfaceStyle(self.window);
    if (want == UIUserInterfaceStyleUnspecified) return;
    BOOL dark = (want == UIUserInterfaceStyleDark);
    if (dark == (_themeStyle == UIUserInterfaceStyleDark)) return;
    [self applyTheme:dark ? UIUserInterfaceStyleDark : UIUserInterfaceStyleLight];
    if (_glassActive) {
        if (@available(iOS 26.0, *)) [self installGlass];
    }
}

- (void)observeAppearance {
    if (_observingStyle) return;
    _observingStyle = YES;
    NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
    [center addObserver:self selector:@selector(refreshAppearanceIfNeeded) name:DKPluginAppearanceDidChangeNotification object:nil];
    // 跟随系统时系统深浅切换：观察宿主 UIWindow 的 trait（视图是 window 的直接子视图）。
    UIWindow *host = self.window;
    if (host && @available(iOS 17.0, *)) {
        __weak typeof(self) weakSelf = self;
        [host registerForTraitChanges:@[ UITraitUserInterfaceStyle.class ]
                          withHandler:^(__unused id changed, __unused UITraitCollection *previous) {
            [weakSelf refreshAppearanceIfNeeded];
        }];
    }
}

- (void)willMoveToWindow:(UIWindow *)newWindow {
    [super willMoveToWindow:newWindow];
    if (newWindow && !_observingStyle) [self observeAppearance];
    if (newWindow) dispatch_async(dispatch_get_main_queue(), ^{ [self refreshAppearanceIfNeeded]; });
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (UIView *)makeGroupCard {
    UIView *card = [[UIView alloc] init];
    card.backgroundColor = [self cardFillColor];
    card.layer.cornerRadius = 16.0;
    if (@available(iOS 13.0, *)) {
        card.layer.cornerCurve = kCACornerCurveContinuous;
    }
    card.layer.masksToBounds = YES;
    return card;
}

- (UIView *)makeHairlineDivider {
    UIView *line = [[UIView alloc] init];
    line.backgroundColor = DKInsSheetDynamicColor(
        [UIColor colorWithWhite:0.0 alpha:0.06],
        [UIColor colorWithWhite:1.0 alpha:0.08]);
    line.userInteractionEnabled = NO;
    return line;
}

- (DKInsSheetRowButton *)makeActionRowWithGlyph:(DKInsSheetGlyphKind)glyph
                                          title:(NSString *)title
                                    destructive:(BOOL)destructive
                                   actionGetter:(DKInsSheetActionBlock (^)(DKInstagramMoreSheetView *sheet))actionGetter {
    UIColor *hl = DKInsSheetDynamicColor(
        [UIColor colorWithWhite:0.0 alpha:0.06],
        [UIColor colorWithWhite:1.0 alpha:0.08]);
    UIColor *ink = destructive
        ? DKInsSheetDynamicColor(
            [UIColor colorWithRed:232.0 / 255.0 green:56.0 / 255.0 blue:68.0 / 255.0 alpha:1.0],
            [UIColor colorWithRed:1.0 green:69.0 / 255.0 blue:58.0 / 255.0 alpha:1.0])
        : DKInsSheetDynamicColor(
            [UIColor colorWithRed:18.0 / 255.0 green:18.0 / 255.0 blue:20.0 / 255.0 alpha:1.0],
            UIColor.whiteColor);

    DKInsSheetRowButton *row = [[DKInsSheetRowButton alloc] initWithHighlightColor:hl];
    row.accessibilityLabel = title;
    row.accessibilityTraits = UIAccessibilityTraitButton;

    UIImageView *iv = [[UIImageView alloc] initWithImage:DKInsRenderSheetGlyph(glyph, UIColor.whiteColor, 24.0)];
    iv.tintColor = ink;
    iv.contentMode = UIViewContentModeScaleAspectFit;
    iv.userInteractionEnabled = NO;
    iv.tag = 101;
    [row addSubview:iv];

    UILabel *lbl = [[UILabel alloc] init];
    lbl.text = title;
    lbl.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightMedium];
    lbl.textColor = ink;
    lbl.userInteractionEnabled = NO;
    lbl.tag = 102;
    [row addSubview:lbl];

    __weak typeof(self) weakSelf = self;
    row.onTap = ^{
        [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
        __strong typeof(weakSelf) s = weakSelf;
        if (!s) return;
        void (^cb)(void) = actionGetter ? actionGetter(s) : nil;
        [s dismissAnimated:YES completion:cb];
    };
    return row;
}

- (DKInsSheetRowButton *)makeAudioHeaderRow {
    UIColor *hl = DKInsSheetDynamicColor(
        [UIColor colorWithWhite:0.0 alpha:0.06],
        [UIColor colorWithWhite:1.0 alpha:0.08]);
    UIColor *ink = DKInsSheetDynamicColor(
        [UIColor colorWithRed:18.0 / 255.0 green:18.0 / 255.0 blue:20.0 / 255.0 alpha:1.0],
        UIColor.whiteColor);
    UIColor *subInk = DKInsSheetDynamicColor(
        [UIColor colorWithWhite:0.42 alpha:1.0],
        [UIColor colorWithWhite:0.65 alpha:1.0]);

    DKInsSheetRowButton *row = [[DKInsSheetRowButton alloc] initWithHighlightColor:hl];
    row.accessibilityLabel = [NSString stringWithFormat:@"去听音乐 %@", _audioTitle];
    row.accessibilityTraits = UIAccessibilityTraitButton;

    _coverImageView = [[UIImageView alloc] init];
    _coverImageView.contentMode = UIViewContentModeScaleAspectFill;
    _coverImageView.clipsToBounds = YES;
    _coverImageView.layer.cornerRadius = 9.0;
    _coverImageView.layer.borderWidth = 0.5;
    _coverImageView.layer.borderColor = DKInsSheetDynamicColor(
        [UIColor colorWithWhite:0.0 alpha:0.08],
        [UIColor colorWithWhite:1.0 alpha:0.12]).CGColor;
    _coverImageView.backgroundColor = DKInsSheetDynamicColor(
        [UIColor colorWithWhite:0.88 alpha:1.0],
        [UIColor colorWithWhite:0.24 alpha:1.0]);
    _coverImageView.tintColor = subInk;
    _coverImageView.image = _coverImage ?: DKInsRenderSheetGlyph(DKInsSheetGlyphMusicNote, UIColor.whiteColor, 22.0);
    if (!_coverImage) _coverImageView.contentMode = UIViewContentModeCenter;
    _coverImageView.userInteractionEnabled = NO;
    _coverImageView.tag = 201;
    [row addSubview:_coverImageView];

    UILabel *titleLbl = [[UILabel alloc] init];
    titleLbl.text = _audioTitle;
    titleLbl.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightSemibold];
    titleLbl.textColor = ink;
    titleLbl.lineBreakMode = NSLineBreakByTruncatingTail;
    titleLbl.userInteractionEnabled = NO;
    titleLbl.tag = 202;
    [row addSubview:titleLbl];

    UILabel *subLbl = [[UILabel alloc] init];
    subLbl.text = _audioSubtitle;
    subLbl.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightRegular];
    subLbl.textColor = subInk;
    subLbl.lineBreakMode = NSLineBreakByTruncatingTail;
    subLbl.userInteractionEnabled = NO;
    subLbl.tag = 203;
    [row addSubview:subLbl];

    __weak typeof(self) weakSelf = self;
    row.onTap = ^{
        [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
        __strong typeof(weakSelf) s = weakSelf;
        void (^cb)(void) = s.onTapMusic;
        [s dismissAnimated:YES completion:cb];
    };
    return row;
}

// 三个分组：@[ 卡片 tag, @[ @[ 项 id, 行 tag, 高度 ], ... ] ]。隐藏项（移除开关）不生成行，分隔线随之补齐。
- (NSArray<NSArray *> *)groupSpecs {
    return @[
        @[ @301, @[ @[ DKInsSheetItemMusic, @401, @64.0 ],
                    @[ DKInsSheetItemShootSame, @402, @50.0 ],
                    @[ DKInsSheetItemDuet, @403, @50.0 ] ] ],
        @[ @302, @[ @[ DKInsSheetItemListen, @404, @50.0 ],
                    @[ DKInsSheetItemSave, @405, @50.0 ],
                    @[ DKInsSheetItemClearScreen, @409, @50.0 ],
                    @[ DKInsSheetItemPlayback, @406, @50.0 ] ] ],
        @[ @303, @[ @[ DKInsSheetItemDislike, @407, @50.0 ],
                    @[ DKInsSheetItemReport, @408, @50.0 ] ] ],
    ];
}

- (BOOL)itemHidden:(NSString *)itemID {
    return itemID.length && DKPrefBool([DKKeyInsMoreSheetHidePrefix stringByAppendingString:itemID]);
}

- (DKInsSheetRowButton *)rowForItem:(NSString *)itemID tag:(NSInteger)tag {
    if ([itemID isEqualToString:DKInsSheetItemMusic]) {
        return [self makeAudioHeaderRow];
    }
    if ([itemID isEqualToString:DKInsSheetItemShootSame]) {
        return [self makeActionRowWithGlyph:DKInsSheetGlyphShootSame title:@"拍同款" destructive:NO
            actionGetter:^DKInsSheetActionBlock(DKInstagramMoreSheetView *s) { return s.onTapShootSame; }];
    }
    if ([itemID isEqualToString:DKInsSheetItemDuet]) {
        return [self makeActionRowWithGlyph:DKInsSheetGlyphDuet title:@"合拍和拼接" destructive:NO
            actionGetter:^DKInsSheetActionBlock(DKInstagramMoreSheetView *s) { return s.onTapDuet; }];
    }
    if ([itemID isEqualToString:DKInsSheetItemListen]) {
        return [self makeActionRowWithGlyph:DKInsSheetGlyphListen title:@"听抖音" destructive:NO
            actionGetter:^DKInsSheetActionBlock(DKInstagramMoreSheetView *s) { return s.onTapListenDouyin; }];
    }
    if ([itemID isEqualToString:DKInsSheetItemSave]) {
        return [self makeActionRowWithGlyph:DKInsSheetGlyphSave title:@"保存视频" destructive:NO
            actionGetter:^DKInsSheetActionBlock(DKInstagramMoreSheetView *s) { return s.onTapSaveMedia; }];
    }
    if ([itemID isEqualToString:DKInsSheetItemClearScreen]) {
        // 清屏模式需要保留悬浮清屏按钮作为退出入口；关闭「一键清屏按钮」时不显示此项。
        if (!DKPrefBool(DKKeyPlaybackClearButton)) return nil;
        BOOL active = DKSmartCleanQuickClearActiveInWindow(_hostWindow ?: self.window);
        return [self makeActionRowWithGlyph:DKInsSheetGlyphClearScreen title:(active ? @"退出清屏" : @"一键清屏") destructive:NO
            actionGetter:^DKInsSheetActionBlock(DKInstagramMoreSheetView *s) { return s.onTapClearScreen; }];
    }
    if ([itemID isEqualToString:DKInsSheetItemPlayback]) {
        return [self makeActionRowWithGlyph:DKInsSheetGlyphPlayback title:@"播放与更多选项" destructive:NO
            actionGetter:^DKInsSheetActionBlock(DKInstagramMoreSheetView *s) { return s.onTapMoreNative; }];
    }
    if ([itemID isEqualToString:DKInsSheetItemDislike]) {
        return [self makeActionRowWithGlyph:DKInsSheetGlyphDislike title:@"不感兴趣" destructive:NO
            actionGetter:^DKInsSheetActionBlock(DKInstagramMoreSheetView *s) { return s.onTapDislike; }];
    }
    if ([itemID isEqualToString:DKInsSheetItemReport]) {
        return [self makeActionRowWithGlyph:DKInsSheetGlyphReport title:@"举报" destructive:YES
            actionGetter:^DKInsSheetActionBlock(DKInstagramMoreSheetView *s) { return s.onTapReport; }];
    }
    return nil;
}

- (void)buildGroupedCards {
    for (NSArray *spec in [self groupSpecs]) {
        NSInteger cardTag = [spec[0] integerValue];
        NSArray *rows = spec[1];
        NSMutableArray<NSArray *> *visible = [NSMutableArray array];
        for (NSArray *rowSpec in rows) {
            if (![self itemHidden:rowSpec[0]]) [visible addObject:rowSpec];
        }
        if (visible.count == 0) continue;  // 整组移除：不留空卡片
        UIView *card = [self makeGroupCard];
        card.tag = cardTag;
        BOOL first = YES;
        for (NSArray *rowSpec in visible) {
            if (!first) [card addSubview:[self makeHairlineDivider]];
            first = NO;
            DKInsSheetRowButton *row = [self rowForItem:rowSpec[0] tag:[rowSpec[1] integerValue]];
            if (!row) continue;
            row.tag = [rowSpec[1] integerValue];
            [card addSubview:row];
        }
        [_sheetContainer addSubview:card];
    }
}

// 外观变化时按新主题重建卡片（行内文字/图标/高亮为创建时的动态色），保留同一组隐藏项规则。
- (void)rebuildRows {
    if (_dismissing) return;
    for (NSInteger tag = 301; tag <= 303; tag++) {
        [[_sheetContainer viewWithTag:tag] removeFromSuperview];
    }
    [self buildGroupedCards];
    [self layoutSheetFrames];
    if (!CGAffineTransformIsIdentity(_sheetContainer.transform)) return;
}

- (void)layoutRowSubviews:(UIView *)row width:(CGFloat)w height:(CGFloat)h {
    if (row.tag == 401) {
        UIView *cover = [row viewWithTag:201];
        UIView *title = [row viewWithTag:202];
        UIView *sub = [row viewWithTag:203];
        CGFloat coverSide = 40.0;
        cover.frame = CGRectMake(16.0, (h - coverSide) * 0.5, coverSide, coverSide);
        CGFloat textX = CGRectGetMaxX(cover.frame) + 12.0;
        CGFloat textW = MAX(60.0, w - textX - 16.0);
        title.frame = CGRectMake(textX, 13.0, textW, 20.0);
        sub.frame = CGRectMake(textX, 34.0, textW, 17.0);
    } else {
        UIView *iv = [row viewWithTag:101];
        UIView *lbl = [row viewWithTag:102];
        iv.frame = CGRectMake(18.0, (h - 24.0) * 0.5, 24.0, 24.0);
        CGFloat textX = CGRectGetMaxX(iv.frame) + 14.0;
        lbl.frame = CGRectMake(textX, 0.0, MAX(60.0, w - textX - 16.0), h);
    }
}

- (void)layoutCard:(UIView *)card width:(CGFloat)w rowHeights:(NSArray<NSNumber *> *)heights rowTags:(NSArray<NSNumber *> *)rowTags {
    CGFloat y = 0.0;
    NSUInteger rowIdx = 0;
    for (UIView *sub in card.subviews) {
        if ([sub isKindOfClass:DKInsSheetRowButton.class]) {
            NSUInteger idx = [rowTags indexOfObject:@(sub.tag)];
            if (idx != NSNotFound && idx < heights.count) rowIdx = idx;
            CGFloat rh = (rowIdx < heights.count) ? heights[rowIdx].doubleValue : 50.0;
            sub.frame = CGRectMake(0.0, y, w, rh);
            [self layoutRowSubviews:sub width:w height:rh];
            y += rh;
        } else {
            // 分割线
            sub.frame = CGRectMake(54.0, y, MAX(0.0, w - 54.0), 0.5);
            y += 0.5;
        }
    }
}

- (void)layoutSheetFrames {
    CGFloat boundsW = CGRectGetWidth(self.bounds);
    CGFloat boundsH = CGRectGetHeight(self.bounds);
    if (boundsW <= 1.0 || boundsH <= 1.0) return;

    CGFloat sideInset = 10.0;
    CGFloat sheetW = MIN(420.0, boundsW - sideInset * 2.0);
    CGFloat innerPad = 14.0;
    CGFloat cardW = sheetW - innerPad * 2.0;

    CGFloat y = 10.0;
    _grabberView.frame = CGRectMake((sheetW - 38.0) * 0.5, y, 38.0, 4.0);
    y += 18.0;

    NSMutableArray<UIView *> *cards = [NSMutableArray array];
    for (NSArray *spec in [self groupSpecs]) {
        UIView *card = [_sheetContainer viewWithTag:[spec[0] integerValue]];
        if (card) [cards addObject:card];
    }
    NSInteger lastTag = cards.lastObject.tag;
    for (UIView *card in cards) {
        NSMutableArray<NSNumber *> *heights = [NSMutableArray array];
        NSMutableArray<NSNumber *> *rowTags = [NSMutableArray array];
        for (NSArray *spec in [self groupSpecs]) {
            if ([spec[0] integerValue] != card.tag) continue;
            for (NSArray *rowSpec in spec[1]) {
                if ([card viewWithTag:[rowSpec[1] integerValue]]) {
                    [heights addObject:rowSpec[2]];
                    [rowTags addObject:rowSpec[1]];
                }
            }
        }
        CGFloat cardH = 0.5 * (CGFloat)(heights.count > 0 ? heights.count - 1 : 0);
        for (NSNumber *h in heights) cardH += h.doubleValue;
        card.frame = CGRectMake(innerPad, y, cardW, cardH);
        // 按行 tag 顺序排列（与 addSubview 顺序一致），高度逐一取用。
        [self layoutCard:card width:cardW rowHeights:heights rowTags:rowTags];
        y += cardH + (card.tag == lastTag ? 16.0 : 12.0);
    }
    if (cards.count == 0) y += 6.0;

    _sheetHeight = y;
    CGFloat safeBot = self.safeAreaInsets.bottom;
    if (safeBot < 1.0 && self.window) safeBot = self.window.safeAreaInsets.bottom;
    CGFloat bottomMargin = MAX(12.0, safeBot);
    CGFloat sheetX = (boundsW - sheetW) * 0.5;
    CGFloat sheetY = boundsH - bottomMargin - _sheetHeight;
    _sheetContainer.bounds = CGRectMake(0.0, 0.0, sheetW, _sheetHeight);
    _materialView.frame = _sheetContainer.bounds;
    _sheetContainer.center = CGPointMake(sheetX + sheetW * 0.5, sheetY + _sheetHeight * 0.5);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    if (!_dismissing && CGAffineTransformIsIdentity(_sheetContainer.transform)) {
        [self layoutSheetFrames];
    }
}

- (void)loadCoverImageIfNeeded {
    if (_coverImage || !_coverURL.length) return;
    UIImage *cached = [DKInsSheetCoverCache() objectForKey:_coverURL];
    if (cached) {
        _coverImageView.contentMode = UIViewContentModeScaleAspectFill;
        _coverImageView.image = cached;
        return;
    }
    NSURL *url = [NSURL URLWithString:_coverURL];
    if (!url) return;
    NSString *key = [_coverURL copy];
    __weak typeof(self) weakSelf = self;
    [[NSURLSession.sharedSession dataTaskWithURL:url completionHandler:^(NSData *data, __unused NSURLResponse *r, NSError *e) {
        if (e || data.length == 0) return;
        UIImage *img = [UIImage imageWithData:data];
        if (!img) return;
        [DKInsSheetCoverCache() setObject:img forKey:key];
        dispatch_async(dispatch_get_main_queue(), ^{
            DKInstagramMoreSheetView *s = weakSelf;
            if (!s || !s->_coverImageView) return;
            s->_coverImageView.contentMode = UIViewContentModeScaleAspectFill;
            s->_coverImageView.image = img;
        });
    }] resume];
}

- (void)presentAnimated:(BOOL)animated {
    [self layoutSheetFrames];
    CGFloat offY = MAX(180.0, _sheetHeight * 0.42);
    if (!animated || UIAccessibilityIsReduceMotionEnabled()) {
        _backdropView.alpha = 1.0;
        _sheetContainer.transform = CGAffineTransformIdentity;
        return;
    }
    _backdropView.alpha = 0.0;
    _sheetContainer.transform = CGAffineTransformScale(CGAffineTransformMakeTranslation(0.0, offY), 0.935, 0.915);
    [UIView animateWithDuration:0.34
                          delay:0.0
         usingSpringWithDamping:0.76
          initialSpringVelocity:0.35
                        options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                     animations:^{
        self->_backdropView.alpha = 1.0;
        self->_sheetContainer.transform = CGAffineTransformIdentity;
    } completion:nil];

    for (NSInteger idx = 0; idx < 3; idx++) {
        UIView *card = [_sheetContainer viewWithTag:(301 + idx)];
        if (!card) continue;
        card.alpha = 0.0;
        card.transform = CGAffineTransformScale(CGAffineTransformMakeTranslation(0.0, 16.0), 0.94, 0.94);
        [UIView animateWithDuration:0.32
                              delay:0.022 * (double)idx
             usingSpringWithDamping:0.78
              initialSpringVelocity:0.2
                            options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                         animations:^{
            card.alpha = 1.0;
            card.transform = CGAffineTransformIdentity;
        } completion:nil];
    }
}

- (void)dismissAnimated:(BOOL)animated completion:(void (^)(void))completion {
    if (_dismissing) return;
    _dismissing = YES;
    if (gActiveMoreSheet == self) gActiveMoreSheet = nil;
    CGFloat offY = _sheetHeight + 48.0;
    if (!animated || UIAccessibilityIsReduceMotionEnabled()) {
        [self removeFromSuperview];
        if (completion) completion();
        return;
    }
    [UIView animateWithDuration:0.20
                          delay:0.0
                        options:UIViewAnimationOptionCurveEaseOut | UIViewAnimationOptionBeginFromCurrentState
                     animations:^{
        self->_backdropView.alpha = 0.0;
        self->_sheetContainer.transform = CGAffineTransformScale(CGAffineTransformMakeTranslation(0.0, offY), 0.94, 0.92);
    } completion:^(__unused BOOL finished) {
        [self removeFromSuperview];
        if (completion) completion();
    }];
}

- (void)handleBackdropTap {
    [self dismissAnimated:YES completion:nil];
}

- (void)handleSheetPan:(UIPanGestureRecognizer *)pan {
    CGPoint trans = [pan translationInView:self];
    CGPoint vel = [pan velocityInView:self];
    if (pan.state == UIGestureRecognizerStateChanged) {
        CGFloat ty = trans.y >= 0.0 ? trans.y : (trans.y * 0.16);
        _sheetContainer.transform = CGAffineTransformMakeTranslation(0.0, ty);
        CGFloat frac = MAX(0.0, MIN(1.0, ty / MAX(120.0, _sheetHeight)));
        _backdropView.alpha = 1.0 - frac * 0.75;
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        if (trans.y > 76.0 || vel.y > 540.0) {
            [self dismissAnimated:YES completion:nil];
        } else {
            [UIView animateWithDuration:0.28
                                  delay:0.0
                 usingSpringWithDamping:0.92
                  initialSpringVelocity:0.0
                                options:UIViewAnimationOptionAllowUserInteraction | UIViewAnimationOptionBeginFromCurrentState
                             animations:^{
                self->_backdropView.alpha = 1.0;
                self->_sheetContainer.transform = CGAffineTransformIdentity;
            } completion:nil];
        }
    }
}

@end
