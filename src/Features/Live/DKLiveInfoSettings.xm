//
//  DKLiveInfoSettings.xm
//  DYKiller / DYveil
//
//  直播信息自定义设置页（卡片风格参考缓存管理页）。
//

#import "DKLiveInfo.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DKSettings.h"
#import <UIKit/UIKit.h>

static UIColor *DKLivePageColor(CGFloat dr, CGFloat dg, CGFloat db, CGFloat lr, CGFloat lg, CGFloat lb) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
        if (trait.userInterfaceStyle == UIUserInterfaceStyleDark) return [UIColor colorWithRed:dr green:dg blue:db alpha:1.0];
        return [UIColor colorWithRed:lr green:lg blue:lb alpha:1.0];
    }];
}

static UIColor *DKLivePageBackgroundColor(void) { return DKLivePageColor(0.039, 0.043, 0.055, 0.949, 0.953, 0.965); }
static UIColor *DKLivePageCardColor(void) { return DKLivePageColor(0.106, 0.110, 0.133, 1.0, 1.0, 1.0); }
static UIColor *DKLivePagePrimaryTextColor(void) { return DKLivePageColor(0.96, 0.96, 0.97, 0.07, 0.08, 0.10); }
static UIColor *DKLivePageSecondaryTextColor(void) { return DKLivePageColor(0.62, 0.63, 0.68, 0.42, 0.44, 0.50); }
static UIColor *DKLivePageIconTintColor(void) { return DKLivePageColor(0.82, 0.83, 0.86, 0.25, 0.27, 0.32); }
static UIColor *DKLivePageSeparatorColor(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
        return trait.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithWhite:1.0 alpha:0.075] : [UIColor colorWithWhite:0.0 alpha:0.065];
    }];
}
static UIColor *DKLivePageBorderColor(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
        return trait.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithWhite:1.0 alpha:0.065] : [UIColor colorWithWhite:0.0 alpha:0.045];
    }];
}
static UIColor *DKLivePageNavTintColor(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
        return trait.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithWhite:1.0 alpha:0.10] : [UIColor colorWithWhite:0.0 alpha:0.06];
    }];
}

static UIImage *DKLivePageSymbol(NSString *symbol, CGFloat pointSize, UIImageSymbolWeight weight) {
    UIImageSymbolConfiguration *configuration = [UIImageSymbolConfiguration configurationWithPointSize:pointSize weight:weight];
    return [UIImage systemImageNamed:symbol withConfiguration:configuration] ?: [UIImage systemImageNamed:@"circle" withConfiguration:configuration];
}

static void DKLivePageSetBool(NSString *key, BOOL value) {
    [NSUserDefaults.standardUserDefaults setBool:value forKey:key];
    DKInvalidatePreferences();
}

static void DKLivePageSetInteger(NSString *key, NSInteger value) {
    [NSUserDefaults.standardUserDefaults setInteger:value forKey:key];
    DKInvalidatePreferences();
}

@interface DKLiveInfoNavButton : UIControl
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
- (instancetype)initWithSymbol:(NSString *)symbol title:(NSString *)title;
@end

@implementation DKLiveInfoNavButton {
    UIVisualEffectView *_blurView;
    UIView *_tintView;
}

- (instancetype)initWithSymbol:(NSString *)symbol title:(NSString *)title {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.clipsToBounds = YES;
        self.layer.cornerRadius = 20.0;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 0.7;
        _blurView = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial]];
        _blurView.userInteractionEnabled = NO;
        _blurView.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_blurView];
        _tintView = [[UIView alloc] init];
        _tintView.userInteractionEnabled = NO;
        _tintView.backgroundColor = DKLivePageNavTintColor();
        _tintView.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_tintView];
        [NSLayoutConstraint activateConstraints:@[
            [_blurView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
            [_blurView.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
            [_blurView.topAnchor constraintEqualToAnchor:self.topAnchor],
            [_blurView.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
            [_tintView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
            [_tintView.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
            [_tintView.topAnchor constraintEqualToAnchor:self.topAnchor],
            [_tintView.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        ]];
        _iconView = [[UIImageView alloc] initWithImage:DKLivePageSymbol(symbol, 15.0, UIImageSymbolWeightSemibold)];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        _iconView.tintColor = title.length ? DKLivePageSecondaryTextColor() : DKLivePagePrimaryTextColor();
        _iconView.userInteractionEnabled = NO;
        NSMutableArray<UIView *> *items = [NSMutableArray arrayWithObject:_iconView];
        if (title.length) {
            _titleLabel = [[UILabel alloc] init];
            _titleLabel.text = title;
            _titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
            _titleLabel.textColor = DKLivePageSecondaryTextColor();
            _titleLabel.userInteractionEnabled = NO;
            [items addObject:_titleLabel];
        }
        UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:items];
        stack.axis = UILayoutConstraintAxisHorizontal;
        stack.alignment = UIStackViewAlignmentCenter;
        stack.spacing = 3.0;
        stack.userInteractionEnabled = NO;
        stack.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:stack];
        [NSLayoutConstraint activateConstraints:@[
            [stack.centerXAnchor constraintEqualToAnchor:self.centerXAnchor],
            [stack.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
        ]];
        [self addTarget:self action:@selector(dk_handleTap) forControlEvents:UIControlEventTouchUpInside];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.layer.borderColor = [DKLivePageBorderColor() resolvedColorWithTraitCollection:self.traitCollection].CGColor;
}

- (void)dk_handleTap {}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.55 : 1.0;
}
@end

@interface DKLiveInfoCardView : UIView
@end

@implementation DKLiveInfoCardView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.backgroundColor = DKLivePageCardColor();
        self.layer.cornerRadius = 20.0;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 0.7;
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.layer.borderColor = [DKLivePageBorderColor() resolvedColorWithTraitCollection:self.traitCollection].CGColor;
}
@end

@interface DKLiveInfoRowBase : UIControl
@property (nonatomic, strong) UIView *separator;
- (void)setSeparatorHidden:(BOOL)hidden;
@end

@implementation DKLiveInfoRowBase
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        _separator = [[UIView alloc] init];
        _separator.backgroundColor = DKLivePageSeparatorColor();
        _separator.translatesAutoresizingMaskIntoConstraints = NO;
        _separator.userInteractionEnabled = NO;
        [self addSubview:_separator];
        [NSLayoutConstraint activateConstraints:@[
            [_separator.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:47.0],
            [_separator.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
            [_separator.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
            [_separator.heightAnchor constraintEqualToConstant:0.5],
        ]];
    }
    return self;
}
- (void)setSeparatorHidden:(BOOL)hidden { self.separator.hidden = hidden; }
@end

@interface DKLiveInfoRowView : DKLiveInfoRowBase
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIView *rightContainer;
@property (nonatomic, copy) void (^onTap)(void);
- (instancetype)initWithSymbol:(NSString *)symbol title:(NSString *)title subtitle:(NSString *)subtitle;
- (void)setAccessoryView:(UIView *)view;
- (void)setShowsChevron:(BOOL)show;
@end

@implementation DKLiveInfoRowView {
    NSLayoutConstraint *_rightZeroWidthConstraint;
}

- (instancetype)initWithSymbol:(NSString *)symbol title:(NSString *)title subtitle:(NSString *)subtitle {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.iconView = [[UIImageView alloc] initWithImage:DKLivePageSymbol(symbol, 18.0, UIImageSymbolWeightMedium)];
        self.iconView.contentMode = UIViewContentModeScaleAspectFit;
        self.iconView.tintColor = DKLivePageIconTintColor();
        self.iconView.translatesAutoresizingMaskIntoConstraints = NO;
        self.iconView.userInteractionEnabled = NO;
        [self addSubview:self.iconView];
        self.titleLabel = [[UILabel alloc] init];
        self.titleLabel.text = title;
        self.titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightSemibold];
        self.titleLabel.textColor = DKLivePagePrimaryTextColor();
        self.titleLabel.numberOfLines = 1;
        self.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        self.titleLabel.userInteractionEnabled = NO;
        self.subtitleLabel = [[UILabel alloc] init];
        self.subtitleLabel.text = subtitle;
        self.subtitleLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightRegular];
        self.subtitleLabel.textColor = DKLivePageSecondaryTextColor();
        self.subtitleLabel.numberOfLines = 1;
        self.subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        self.subtitleLabel.userInteractionEnabled = NO;
        self.subtitleLabel.hidden = subtitle.length == 0;
        UIStackView *textStack = [[UIStackView alloc] initWithArrangedSubviews:@[self.titleLabel, self.subtitleLabel]];
        textStack.axis = UILayoutConstraintAxisVertical;
        textStack.alignment = UIStackViewAlignmentLeading;
        textStack.spacing = 2.0;
        textStack.userInteractionEnabled = NO;
        textStack.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:textStack];
        self.rightContainer = [[UIView alloc] init];
        self.rightContainer.translatesAutoresizingMaskIntoConstraints = NO;
        self.rightContainer.userInteractionEnabled = YES;
        [self addSubview:self.rightContainer];
        _rightZeroWidthConstraint = [self.rightContainer.widthAnchor constraintEqualToConstant:0.0];
        _rightZeroWidthConstraint.active = YES;
        [NSLayoutConstraint activateConstraints:@[
            [self.heightAnchor constraintEqualToConstant:56.0],
            [self.iconView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:16.0],
            [self.iconView.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [self.iconView.widthAnchor constraintEqualToConstant:21.0],
            [self.iconView.heightAnchor constraintEqualToConstant:21.0],
            [textStack.leadingAnchor constraintEqualToAnchor:self.iconView.trailingAnchor constant:10.0],
            [textStack.trailingAnchor constraintLessThanOrEqualToAnchor:self.rightContainer.leadingAnchor constant:-8.0],
            [textStack.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [textStack.topAnchor constraintGreaterThanOrEqualToAnchor:self.topAnchor constant:8.0],
            [textStack.bottomAnchor constraintLessThanOrEqualToAnchor:self.bottomAnchor constant:-8.0],
            [self.rightContainer.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-12.0],
            [self.rightContainer.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [self.rightContainer.heightAnchor constraintGreaterThanOrEqualToConstant:22.0],
        ]];
        [self addTarget:self action:@selector(dk_rowTapped) forControlEvents:UIControlEventTouchUpInside];
    }
    return self;
}

- (void)setAccessoryView:(UIView *)view {
    for (UIView *subview in self.rightContainer.subviews.copy) [subview removeFromSuperview];
    if (!view) {
        _rightZeroWidthConstraint.active = YES;
        return;
    }
    _rightZeroWidthConstraint.active = NO;
    view.translatesAutoresizingMaskIntoConstraints = NO;
    [self.rightContainer addSubview:view];
    [NSLayoutConstraint activateConstraints:@[
        [view.leadingAnchor constraintEqualToAnchor:self.rightContainer.leadingAnchor],
        [view.trailingAnchor constraintEqualToAnchor:self.rightContainer.trailingAnchor],
        [view.topAnchor constraintEqualToAnchor:self.rightContainer.topAnchor],
        [view.bottomAnchor constraintEqualToAnchor:self.rightContainer.bottomAnchor],
    ]];
}

- (void)setShowsChevron:(BOOL)show {
    if (!show) { [self setAccessoryView:nil]; return; }
    UIImageView *chevron = [[UIImageView alloc] initWithImage:DKLivePageSymbol(@"chevron.right", 12.0, UIImageSymbolWeightSemibold)];
    chevron.contentMode = UIViewContentModeScaleAspectFit;
    chevron.tintColor = [DKLivePageSecondaryTextColor() colorWithAlphaComponent:0.75];
    [self setAccessoryView:chevron];
}

- (void)dk_rowTapped { if (self.onTap) self.onTap(); }
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.55 : 1.0;
}
@end

@interface DKLiveInfoSliderRowView : DKLiveInfoRowBase
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *valueLabel;
@property (nonatomic, strong) UISlider *slider;
@property (nonatomic, copy) void (^onChange)(CGFloat value);
- (instancetype)initWithTitle:(NSString *)title minimum:(CGFloat)minimum maximum:(CGFloat)maximum value:(CGFloat)value;
@end

@implementation DKLiveInfoSliderRowView

- (instancetype)initWithTitle:(NSString *)title minimum:(CGFloat)minimum maximum:(CGFloat)maximum value:(CGFloat)value {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.titleLabel = [[UILabel alloc] init];
        self.titleLabel.text = title;
        self.titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightSemibold];
        self.titleLabel.textColor = DKLivePagePrimaryTextColor();
        self.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:self.titleLabel];
        self.valueLabel = [[UILabel alloc] init];
        self.valueLabel.font = [UIFont monospacedDigitSystemFontOfSize:14.0 weight:UIFontWeightMedium];
        self.valueLabel.textColor = DKLivePageSecondaryTextColor();
        self.valueLabel.textAlignment = NSTextAlignmentRight;
        self.valueLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:self.valueLabel];
        self.slider = [[UISlider alloc] init];
        self.slider.minimumValue = minimum;
        self.slider.maximumValue = maximum;
        self.slider.value = value;
        self.slider.minimumTrackTintColor = [UIColor colorWithWhite:0.82 alpha:1.0];
        self.slider.maximumTrackTintColor = [UIColor colorWithWhite:0.30 alpha:0.45];
        self.slider.translatesAutoresizingMaskIntoConstraints = NO;
        [self.slider addTarget:self action:@selector(dk_sliderChanged) forControlEvents:UIControlEventValueChanged];
        [self addSubview:self.slider];
        [NSLayoutConstraint activateConstraints:@[
            [self.heightAnchor constraintEqualToConstant:78.0],
            [self.titleLabel.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:16.0],
            [self.titleLabel.topAnchor constraintEqualToAnchor:self.topAnchor constant:12.0],
            [self.valueLabel.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-16.0],
            [self.valueLabel.centerYAnchor constraintEqualToAnchor:self.titleLabel.centerYAnchor],
            [self.valueLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:self.titleLabel.trailingAnchor constant:8.0],
            [self.slider.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:16.0],
            [self.slider.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-16.0],
            [self.slider.bottomAnchor constraintEqualToAnchor:self.bottomAnchor constant:-6.0],
        ]];
    }
    return self;
}

- (void)dk_sliderChanged {
    if (self.onChange) self.onChange(self.slider.value);
}
@end

static UIView *DKLiveInfoCardWithRows(NSArray<UIView *> *rows) {
    DKLiveInfoCardView *card = [[DKLiveInfoCardView alloc] initWithFrame:CGRectZero];
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:rows];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 0.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [stack.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [stack.topAnchor constraintEqualToAnchor:card.topAnchor],
        [stack.bottomAnchor constraintEqualToAnchor:card.bottomAnchor],
    ]];
    [rows enumerateObjectsUsingBlock:^(UIView *row, NSUInteger index, __unused BOOL *stop) {
        if ([row isKindOfClass:DKLiveInfoRowBase.class]) [(DKLiveInfoRowBase *)row setSeparatorHidden:(index == rows.count - 1)];
    }];
    return card;
}

static UIView *DKLiveInfoInsetLabel(NSString *text, BOOL isHeader) {
    UILabel *label = [[UILabel alloc] init];
    label.text = text;
    label.numberOfLines = 0;
    label.lineBreakMode = NSLineBreakByWordWrapping;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    if (isHeader) {
        label.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
        label.textColor = DKLivePageSecondaryTextColor();
    } else {
        label.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightRegular];
        label.textColor = [DKLivePageSecondaryTextColor() colorWithAlphaComponent:0.80];
    }
    UIView *wrap = [[UIView alloc] init];
    wrap.translatesAutoresizingMaskIntoConstraints = NO;
    [wrap addSubview:label];
    [NSLayoutConstraint activateConstraints:@[
        [label.leadingAnchor constraintEqualToAnchor:wrap.leadingAnchor constant:8.0],
        [label.trailingAnchor constraintEqualToAnchor:wrap.trailingAnchor constant:-8.0],
        [label.topAnchor constraintEqualToAnchor:wrap.topAnchor],
        [label.bottomAnchor constraintEqualToAnchor:wrap.bottomAnchor],
    ]];
    return wrap;
}

#pragma mark - 直播信息设置页

@interface DKLiveInfoPageViewController : UIViewController
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UISwitch *viewerSwitch;
@property (nonatomic, strong) UISwitch *cardDurationSwitch;
@property (nonatomic, strong) UISwitch *inRoomDurationSwitch;
@property (nonatomic, strong) DKLiveInfoRowView *countFormatRow;
@property (nonatomic, strong) DKLiveInfoRowView *cardGlassRow;
@property (nonatomic, strong) DKLiveInfoRowView *inRoomGlassRow;
@property (nonatomic, strong) DKLiveInfoSliderRowView *refreshRow;
@property (nonatomic, strong) DKLiveInfoSliderRowView *opacityRow;
@property (nonatomic, strong) DKLiveInfoSliderRowView *fontSizeRow;
@property (nonatomic, assign) BOOL previousNavBarHidden;
@property (nonatomic, assign) BOOL savedNavBarHidden;
@property (nonatomic, strong) id appearanceObserver;
@end

@implementation DKLiveInfoPageViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = DKLivePageBackgroundColor();
    self.navigationItem.hidesBackButton = YES;
    [self dk_applyAppearance];
    [self dk_buildHeader];
    [self dk_buildContent];
    [self reloadPrefsUI];
    __weak DKLiveInfoPageViewController *weakSelf = self;
    self.appearanceObserver = [NSNotificationCenter.defaultCenter addObserverForName:DKPluginAppearanceDidChangeNotification
                                                                               object:nil
                                                                                queue:NSOperationQueue.mainQueue
                                                                           usingBlock:^(__unused NSNotification *note) {
        [weakSelf dk_applyAppearance];
    }];
}

- (void)dealloc {
    if (self.appearanceObserver) [NSNotificationCenter.defaultCenter removeObserver:self.appearanceObserver];
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return DKPluginInterfaceStyle(self.viewIfLoaded) == UIUserInterfaceStyleLight ? UIStatusBarStyleDarkContent : UIStatusBarStyleLightContent;
}

- (void)dk_applyAppearance {
    if (!self.isViewLoaded) return;
    UIUserInterfaceStyle style = DKPluginInterfaceStyle(self.view);
    if (style == UIUserInterfaceStyleUnspecified) style = UIUserInterfaceStyleDark;
    if (self.overrideUserInterfaceStyle != style) self.overrideUserInterfaceStyle = style;
    self.view.backgroundColor = DKLivePageBackgroundColor();
    [self.view setNeedsLayout];
    [self setNeedsStatusBarAppearanceUpdate];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.navigationController) {
        self.savedNavBarHidden = YES;
        self.previousNavBarHidden = self.navigationController.navigationBarHidden;
        [self.navigationController setNavigationBarHidden:YES animated:animated];
    }
    [self dk_applyAppearance];
    [self reloadPrefsUI];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.navigationController && self.savedNavBarHidden) {
        [self.navigationController setNavigationBarHidden:self.previousNavBarHidden animated:animated];
    }
}

- (void)dk_buildHeader {
    UIView *header = [[UIView alloc] init];
    header.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:header];
    UILabel *title = [[UILabel alloc] init];
    title.text = @"直播信息";
    title.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightSemibold];
    title.textColor = DKLivePagePrimaryTextColor();
    title.textAlignment = NSTextAlignmentCenter;
    title.translatesAutoresizingMaskIntoConstraints = NO;
    [header addSubview:title];
    DKLiveInfoNavButton *back = [[DKLiveInfoNavButton alloc] initWithSymbol:@"chevron.left" title:@"返回"];
    [back addTarget:self action:@selector(dk_backTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:back];
    [NSLayoutConstraint activateConstraints:@[
        [header.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [header.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [header.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [header.heightAnchor constraintEqualToConstant:46.0],
        [back.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16.0],
        [back.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [back.widthAnchor constraintEqualToConstant:72.0],
        [back.heightAnchor constraintEqualToConstant:40.0],
        [title.centerXAnchor constraintEqualToAnchor:header.centerXAnchor],
        [title.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
    ]];
    self.scrollView = [[UIScrollView alloc] init];
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView.alwaysBounceVertical = YES;
    self.scrollView.showsVerticalScrollIndicator = YES;
    self.scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentAlways;
    [self.view addSubview:self.scrollView];
    [NSLayoutConstraint activateConstraints:@[
        [self.scrollView.topAnchor constraintEqualToAnchor:header.bottomAnchor],
        [self.scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
}

- (UISwitch *)dk_makeSwitch:(SEL)action {
    UISwitch *sw = [[UISwitch alloc] init];
    sw.onTintColor = [UIColor colorWithWhite:0.56 alpha:1.0];
    [sw addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    return sw;
}

- (void)dk_buildContent {
    UIView *content = [[UIView alloc] init];
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [self.scrollView addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.leadingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.leadingAnchor],
        [content.trailingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.trailingAnchor],
        [content.topAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.topAnchor],
        [content.bottomAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.bottomAnchor],
        [content.widthAnchor constraintEqualToAnchor:self.scrollView.frameLayoutGuide.widthAnchor],
    ]];
    UIStackView *stack = [[UIStackView alloc] init];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentFill;
    stack.spacing = 0.0;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [content addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:16.0],
        [stack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-16.0],
        [stack.topAnchor constraintEqualToAnchor:content.topAnchor constant:6.0],
        [stack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-26.0],
    ]];
    __weak DKLiveInfoPageViewController *weakSelf = self;

    self.viewerSwitch = [self dk_makeSwitch:@selector(dk_viewersChanged:)];
    DKLiveInfoRowView *viewerRow = [[DKLiveInfoRowView alloc] initWithSymbol:@"person.2.fill" title:@"显示在线人数" subtitle:@"无需进入直播间，查看当前可读取的人数"];
    [viewerRow setAccessoryView:self.viewerSwitch];

    self.countFormatRow = [[DKLiveInfoRowView alloc] initWithSymbol:@"slider.horizontal.3" title:@"人数格式" subtitle:@"简洁 · 1.2万"];
    self.countFormatRow.onTap = ^{ [weakSelf dk_countFormatTapped]; };
    [self.countFormatRow setShowsChevron:YES];

    self.refreshRow = [[DKLiveInfoSliderRowView alloc] initWithTitle:@"人数刷新间隔" minimum:2.0 maximum:10.0 value:(CGFloat)DKLiveInfoRefreshInterval()];
    self.refreshRow.onChange = ^(CGFloat value) {
        NSInteger seconds = MAX(2, MIN(10, (NSInteger)llround(value)));
        DKLivePageSetInteger(DKKeyLiveInfoRefresh, seconds);
        weakSelf.refreshRow.valueLabel.text = [NSString stringWithFormat:@"%.1f 秒", (double)seconds];
        DKLiveInfoRefreshAll();
    };

    self.cardDurationSwitch = [self dk_makeSwitch:@selector(dk_cardDurationChanged:)];
    DKLiveInfoRowView *cardDurationRow = [[DKLiveInfoRowView alloc] initWithSymbol:@"clock" title:@"显示开播时长" subtitle:@"独立于在线人数开关"];
    [cardDurationRow setAccessoryView:self.cardDurationSwitch];

    self.cardGlassRow = [[DKLiveInfoRowView alloc] initWithSymbol:@"drop" title:@"液态玻璃样式" subtitle:@"清透玻璃"];
    self.cardGlassRow.onTap = ^{ [weakSelf dk_glassTapped]; };
    [self.cardGlassRow setShowsChevron:YES];

    self.opacityRow = [[DKLiveInfoSliderRowView alloc] initWithTitle:@"胶囊不透明度" minimum:0.0 maximum:100.0 value:(CGFloat)DKLiveInfoInteger(DKKeyLiveInfoOpacity, 100)];
    self.opacityRow.onChange = ^(CGFloat value) {
        NSInteger percent = MAX(0, MIN(100, (NSInteger)llround(value)));
        DKLivePageSetInteger(DKKeyLiveInfoOpacity, percent);
        weakSelf.opacityRow.valueLabel.text = [NSString stringWithFormat:@"%ld%%", (long)percent];
        DKLiveInfoRefreshAll();
    };

    self.fontSizeRow = [[DKLiveInfoSliderRowView alloc] initWithTitle:@"文字大小" minimum:11.0 maximum:20.0 value:(CGFloat)DKLiveInfoInteger(DKKeyLiveInfoFontSize, 15)];
    self.fontSizeRow.onChange = ^(CGFloat value) {
        NSInteger size = MAX(11, MIN(20, (NSInteger)llround(value)));
        DKLivePageSetInteger(DKKeyLiveInfoFontSize, size);
        weakSelf.fontSizeRow.valueLabel.text = [NSString stringWithFormat:@"%ld pt", (long)size];
        DKLiveInfoRefreshAll();
    };

    DKLiveInfoRowView *resetCardRow = [[DKLiveInfoRowView alloc] initWithSymbol:@"arrow.counterclockwise" title:@"恢复直播卡片位置" subtitle:@"重置卡片在横竖屏的位置及固定状态"];
    resetCardRow.onTap = ^{ [weakSelf dk_resetTapped]; };
    [resetCardRow setShowsChevron:YES];
    UIView *card1 = DKLiveInfoCardWithRows(@[viewerRow, self.countFormatRow, self.refreshRow, cardDurationRow, self.cardGlassRow, self.opacityRow, self.fontSizeRow, resetCardRow]);

    self.inRoomDurationSwitch = [self dk_makeSwitch:@selector(dk_inRoomDurationChanged:)];
    DKLiveInfoRowView *inRoomDurationRow = [[DKLiveInfoRowView alloc] initWithSymbol:@"clock.fill" title:@"显示开播时长" subtitle:@"在当前直播间显示可拖动的时间胶囊"];
    [inRoomDurationRow setAccessoryView:self.inRoomDurationSwitch];

    self.inRoomGlassRow = [[DKLiveInfoRowView alloc] initWithSymbol:@"sparkles" title:@"时长胶囊样式" subtitle:@"液态玻璃 · 清透/磨砂"];
    self.inRoomGlassRow.onTap = ^{ [weakSelf dk_glassTapped]; };
    [self.inRoomGlassRow setShowsChevron:YES];

    DKLiveInfoRowView *resetInRoomRow = [[DKLiveInfoRowView alloc] initWithSymbol:@"arrow.counterclockwise" title:@"恢复默认位置" subtitle:@"同时重置横屏和竖屏位置及固定状态"];
    resetInRoomRow.onTap = ^{ [weakSelf dk_resetTapped]; };
    [resetInRoomRow setShowsChevron:YES];
    UIView *card2 = DKLiveInfoCardWithRows(@[inRoomDurationRow, self.inRoomGlassRow, resetInRoomRow]);

    UIView *h1 = DKLiveInfoInsetLabel(@"各页面直播卡片", YES);
    UIView *f1 = DKLiveInfoInsetLabel(@"人数与时长为一组，可拖动、长按固定或解除。横竖屏分别保存位置；卡片不可见或进入后台暂停刷新。", NO);
    UIView *h2 = DKLiveInfoInsetLabel(@"直播间浮层", YES);
    UIView *f2 = DKLiveInfoInsetLabel(@"默认在画面上方居中显示，可拖动避开直播内容，长按固定或解除固定。横屏、竖屏分别记忆位置和固定状态；返回直播间继续使用对应设置。未取得有效开播时间时暂不显示。", NO);
    UIView *h3 = DKLiveInfoInsetLabel(@"显示说明", YES);
    UIView *f3 = DKLiveInfoInsetLabel(@"在线人数以本次可读取的数据为准，可能随直播间刷新节奏变化；开播时长依据房间返回的开播时间计算。卡片配色独立于直播间浮层。", NO);

    for (UIView *view in @[h1, card1, f1, h2, card2, f2, h3, f3]) [stack addArrangedSubview:view];
    [stack setCustomSpacing:6.0 afterView:h1];
    [stack setCustomSpacing:6.0 afterView:card1];
    [stack setCustomSpacing:18.0 afterView:f1];
    [stack setCustomSpacing:6.0 afterView:h2];
    [stack setCustomSpacing:6.0 afterView:card2];
    [stack setCustomSpacing:18.0 afterView:f2];
    [stack setCustomSpacing:6.0 afterView:h3];
}

- (void)reloadPrefsUI {
    if (!self.viewIfLoaded) return;
    self.viewerSwitch.on = DKLiveInfoViewersEnabled();
    self.cardDurationSwitch.on = DKLiveInfoCardDurationEnabled();
    self.inRoomDurationSwitch.on = DKLiveInfoDurationEnabled();
    self.countFormatRow.subtitleLabel.text = DKLiveInfoCountFormat() == 0 ? @"简洁 · 1.2万" : @"完整 · 19,684";
    NSString *glass = DKLiveInfoGlassStyle() == 0 ? @"清透玻璃" : @"磨砂玻璃";
    self.cardGlassRow.subtitleLabel.text = glass;
    self.inRoomGlassRow.subtitleLabel.text = [NSString stringWithFormat:@"液态玻璃 · %@", glass];
    NSInteger refresh = DKLiveInfoRefreshInterval();
    self.refreshRow.slider.value = (float)refresh;
    self.refreshRow.valueLabel.text = [NSString stringWithFormat:@"%.1f 秒", (double)refresh];
    NSInteger opacity = MAX(0, MIN(100, DKLiveInfoInteger(DKKeyLiveInfoOpacity, 100)));
    self.opacityRow.slider.value = (float)opacity;
    self.opacityRow.valueLabel.text = [NSString stringWithFormat:@"%ld%%", (long)opacity];
    NSInteger fontSize = MAX(11, MIN(20, DKLiveInfoInteger(DKKeyLiveInfoFontSize, 15)));
    self.fontSizeRow.slider.value = (float)fontSize;
    self.fontSizeRow.valueLabel.text = [NSString stringWithFormat:@"%ld pt", (long)fontSize];
}

- (void)dk_presentAlert:(UIAlertController *)alert {
    UIUserInterfaceStyle style = DKPluginInterfaceStyle(self.viewIfLoaded);
    if (style != UIUserInterfaceStyleUnspecified) alert.overrideUserInterfaceStyle = style;
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)dk_showChoices:(NSArray<NSString *> *)choices title:(NSString *)title current:(NSInteger)current handler:(void (^)(NSInteger index))handler {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    __weak DKLiveInfoPageViewController *weakSelf = self;
    [choices enumerateObjectsUsingBlock:^(NSString *choice, NSUInteger index, __unused BOOL *stop) {
        [sheet addAction:[UIAlertAction actionWithTitle:choice style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            handler((NSInteger)index);
            [weakSelf reloadPrefsUI];
            DKLiveInfoRefreshAll();
        }]];
    }];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = self.view;
        sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
    }
    [self dk_presentAlert:sheet];
}

- (void)dk_viewersChanged:(UISwitch *)sender {
    DKLivePageSetBool(DKKeyLiveInfoViewers, sender.isOn);
    DKLiveInfoRefreshAll();
}

- (void)dk_cardDurationChanged:(UISwitch *)sender {
    DKLivePageSetBool(DKKeyLiveInfoCardDuration, sender.isOn);
    DKLiveInfoRefreshAll();
}

- (void)dk_inRoomDurationChanged:(UISwitch *)sender {
    DKLivePageSetBool(DKKeyLiveInfoDuration, sender.isOn);
    if (sender.isOn) DKLiveInfoInstallHooks();
    DKLiveInfoRefreshAll();
}

- (void)dk_countFormatTapped {
    [self dk_showChoices:@[@"简洁 · 1.2万", @"完整 · 19,684"] title:@"人数格式" current:DKLiveInfoCountFormat() handler:^(NSInteger index) {
        DKLivePageSetInteger(DKKeyLiveInfoCountFormat, index == 0 ? 0 : 1);
    }];
}

- (void)dk_glassTapped {
    [self dk_showChoices:@[@"清透玻璃", @"磨砂玻璃"] title:@"液态玻璃样式" current:DKLiveInfoGlassStyle() handler:^(NSInteger index) {
        DKLivePageSetInteger(DKKeyLiveInfoGlassStyle, index == 0 ? 0 : 1);
    }];
}

- (void)dk_resetTapped {
    DKLiveInfoResetPositions();
    [self reloadPrefsUI];
    DKLiveInfoRefreshAll();
}

- (void)dk_backTapped {
    if (self.navigationController.viewControllers.count > 1) {
        [self.navigationController popViewControllerAnimated:YES];
    } else if (self.navigationController.presentingViewController) {
        [self.navigationController dismissViewControllerAnimated:YES completion:nil];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

@end

static void DKLiveInfoSettingsOpen(UIViewController *presenter) {
    if (!presenter) return;
    DKLiveInfoPageViewController *page = [[DKLiveInfoPageViewController alloc] init];
    page.hidesBottomBarWhenPushed = YES;
    if (presenter.navigationController) {
        [presenter.navigationController pushViewController:page animated:YES];
    } else {
        UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:page];
        navigation.modalPresentationStyle = UIModalPresentationFullScreen;
        [presenter presentViewController:navigation animated:YES completion:nil];
    }
}

%ctor {
    DKSettingsRegister(DKKeyLiveInfoPage, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeAction(DKKeyLiveInfoPage, @"直播信息", nil,
            ^(__unused AWESettingItemModel *sender, UIViewController *presenter) {
                DKLiveInfoSettingsOpen(presenter);
            });
        return DKSettingsWithoutBackup(item);
    });
}
