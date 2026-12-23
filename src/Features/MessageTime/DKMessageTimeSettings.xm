//
//  DKMessageTimeSettings.xm
//  DYKiller / DYveil
//
//  时间标签自定义设置页（卡片风格参考直播信息 / 缓存管理页，内容对照 DY778 时间标签页）。
//

#import "DKMessageTime.h"
#import "DKMessageTimeLayout.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DKSettings.h"
#import "DKSettingsColorEditors.h"
#import <UIKit/UIKit.h>

static UIColor *DKMTPStyleColor(CGFloat dr, CGFloat dg, CGFloat db, CGFloat lr, CGFloat lg, CGFloat lb) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
        if (trait.userInterfaceStyle == UIUserInterfaceStyleDark)
            return [UIColor colorWithRed:dr green:dg blue:db alpha:1.0];
        return [UIColor colorWithRed:lr green:lg blue:lb alpha:1.0];
    }];
}

static UIColor *DKMTPStyleBackgroundColor(void) { return DKMTPStyleColor(0.039, 0.043, 0.055, 0.949, 0.953, 0.965); }
static UIColor *DKMTPStyleCardColor(void) { return DKMTPStyleColor(0.106, 0.110, 0.133, 1.0, 1.0, 1.0); }
static UIColor *DKMTPStylePrimaryTextColor(void) { return DKMTPStyleColor(0.96, 0.96, 0.97, 0.07, 0.08, 0.10); }
static UIColor *DKMTPStyleSecondaryTextColor(void) { return DKMTPStyleColor(0.62, 0.63, 0.68, 0.42, 0.44, 0.50); }
static UIColor *DKMTPStyleIconTintColor(void) { return DKMTPStyleColor(0.82, 0.83, 0.86, 0.25, 0.27, 0.32); }
static UIColor *DKMTPStyleSeparatorColor(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
        return trait.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithWhite:1.0 alpha:0.075] : [UIColor colorWithWhite:0.0 alpha:0.065];
    }];
}
static UIColor *DKMTPStyleBorderColor(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
        return trait.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithWhite:1.0 alpha:0.065] : [UIColor colorWithWhite:0.0 alpha:0.045];
    }];
}
static UIColor *DKMTPStyleNavTintColor(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
        return trait.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithWhite:1.0 alpha:0.10] : [UIColor colorWithWhite:0.0 alpha:0.06];
    }];
}

static UIImage *DKMTPSymbol(NSString *symbol, CGFloat pointSize, UIImageSymbolWeight weight) {
    UIImageSymbolConfiguration *configuration = [UIImageSymbolConfiguration configurationWithPointSize:pointSize weight:weight];
    return [UIImage systemImageNamed:symbol withConfiguration:configuration]
        ?: [UIImage systemImageNamed:@"circle" withConfiguration:configuration];
}

static void DKMTPSetBool(NSString *key, BOOL value) {
    [NSUserDefaults.standardUserDefaults setBool:value forKey:key];
    DKInvalidatePreferences();
}

static void DKMTPSetInteger(NSString *key, NSInteger value) {
    [NSUserDefaults.standardUserDefaults setInteger:value forKey:key];
    DKInvalidatePreferences();
}

static void DKMTPSetString(NSString *key, NSString *value) {
    if (!value.length) return;
    [NSUserDefaults.standardUserDefaults setObject:value forKey:key];
    DKInvalidatePreferences();
}

static NSArray<NSString *> *DKMTFormatLabels(void) {
    return @[@"14:26", @"14:26:08", @"10-30 14:26", @"2026-10-30 14:26:08"];
}

static NSArray<NSString *> *DKMTFormatPatterns(void) {
    return @[@"HH:mm", @"HH:mm:ss", @"MM-dd HH:mm", @"yyyy-MM-dd HH:mm:ss"];
}

static NSString *DKMTFormatDisplayName(NSString *format) {
    NSArray<NSString *> *patterns = DKMTFormatPatterns();
    NSUInteger index = [patterns indexOfObject:format ?: @""];
    if (index == NSNotFound) return @"自定义";
    NSArray<NSString *> *labels = DKMTFormatLabels();
    return labels[index];
}

static NSString *DKMTColorDisplayHex(void) {
    NSString *raw = [NSUserDefaults.standardUserDefaults stringForKey:DKKeyMessageTimeColor];
    if (![raw isKindOfClass:NSString.class] || !raw.length) return @"#474747";
    raw = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].uppercaseString;
    if ([raw hasPrefix:@"#"]) raw = [raw substringFromIndex:1];
    if (raw.length == 9 && [raw hasPrefix:@"FF"]) raw = [raw substringFromIndex:2];
    if (raw.length != 6 && raw.length != 8) return @"#474747";
    return [@"#" stringByAppendingString:raw];
}

static UIColor *DKMTPSwatchColor(NSString *hex) {
    NSString *raw = hex ?: @"#474747";
    if ([raw hasPrefix:@"#"]) raw = [raw substringFromIndex:1];
    if (raw.length == 8) raw = [raw substringFromIndex:2];
    if (raw.length != 6) raw = @"474747";
    unsigned int value = 0;
    [[NSScanner scannerWithString:raw] scanHexInt:&value];
    return [UIColor colorWithRed:((value >> 16) & 255) / 255.0 green:((value >> 8) & 255) / 255.0
                            blue:(value & 255) / 255.0 alpha:1.0];
}

static NSString *DKMTPSettingString(NSString *key, NSString *fallback) {
    id value = [NSUserDefaults.standardUserDefaults objectForKey:key];
    return [value isKindOfClass:NSString.class] && [(NSString *)value length] ? value : fallback;
}

static CGRect DKMTPreviewRect(DKMTLayoutRect rect) {
    return CGRectMake(rect.x, rect.y, rect.width, rect.height);
}

static BOOL DKMTFormatIsValid(NSString *format, NSString **sampleOut) {
    if (![format isKindOfClass:NSString.class] || format.length == 0 || format.length > 64) return NO;
    @try {
        NSDateFormatter *formatter = [NSDateFormatter new];
        formatter.locale = [NSLocale localeWithLocaleIdentifier:@"zh_CN"];
        formatter.dateFormat = format;
        NSString *sample = [formatter stringFromDate:NSDate.date] ?: @"";
        if (sampleOut) *sampleOut = sample;
        return sample.length > 0 && sample.length < 160;
    } @catch (__unused NSException *exception) {
        return NO;
    }
}

#pragma mark - 页面组件

@interface DKMessageTimeNavButton : UIControl
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
- (instancetype)initWithSymbol:(NSString *)symbol title:(NSString *)title;
@end

@implementation DKMessageTimeNavButton {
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
        _tintView.backgroundColor = DKMTPStyleNavTintColor();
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
        _iconView = [[UIImageView alloc] initWithImage:DKMTPSymbol(symbol, 15.0, UIImageSymbolWeightSemibold)];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        _iconView.tintColor = title.length ? DKMTPStyleSecondaryTextColor() : DKMTPStylePrimaryTextColor();
        _iconView.userInteractionEnabled = NO;
        NSMutableArray<UIView *> *items = [NSMutableArray arrayWithObject:_iconView];
        if (title.length) {
            _titleLabel = [[UILabel alloc] init];
            _titleLabel.text = title;
            _titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
            _titleLabel.textColor = DKMTPStyleSecondaryTextColor();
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
    self.layer.borderColor = [DKMTPStyleBorderColor() resolvedColorWithTraitCollection:self.traitCollection].CGColor;
}

- (void)dk_handleTap {}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.55 : 1.0;
}
@end

@interface DKMTPStyleCardView : UIView
@end

@implementation DKMTPStyleCardView
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        self.backgroundColor = DKMTPStyleCardColor();
        self.layer.cornerRadius = 20.0;
        self.layer.cornerCurve = kCACornerCurveContinuous;
        self.layer.borderWidth = 0.7;
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.layer.borderColor = [DKMTPStyleBorderColor() resolvedColorWithTraitCollection:self.traitCollection].CGColor;
}
@end

@interface DKMTPStyleRowBase : UIControl
@property (nonatomic, strong) UIView *separator;
- (void)setSeparatorHidden:(BOOL)hidden;
@end

@implementation DKMTPStyleRowBase
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.translatesAutoresizingMaskIntoConstraints = NO;
        _separator = [[UIView alloc] init];
        _separator.backgroundColor = DKMTPStyleSeparatorColor();
        _separator.translatesAutoresizingMaskIntoConstraints = NO;
        _separator.userInteractionEnabled = NO;
        [self addSubview:_separator];
        [NSLayoutConstraint activateConstraints:@[
            [_separator.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:16.0],
            [_separator.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
            [_separator.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
            [_separator.heightAnchor constraintEqualToConstant:0.5],
        ]];
    }
    return self;
}
- (void)setSeparatorHidden:(BOOL)hidden { self.separator.hidden = hidden; }
@end

@interface DKMTTitleRowView : DKMTPStyleRowBase
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIView *rightContainer;
@property (nonatomic, copy) void (^onTap)(void);
- (instancetype)initWithSymbol:(NSString *)symbol title:(NSString *)title subtitle:(NSString *)subtitle
                 subtitleLines:(NSInteger)lines height:(CGFloat)height;
- (void)setAccessoryView:(UIView *)view;
- (void)setShowsChevron:(BOOL)show;
@end

@implementation DKMTTitleRowView {
    NSLayoutConstraint *_rightZeroWidthConstraint;
}

- (instancetype)initWithSymbol:(NSString *)symbol title:(NSString *)title subtitle:(NSString *)subtitle
                 subtitleLines:(NSInteger)lines height:(CGFloat)height {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.iconView = [[UIImageView alloc] initWithImage:DKMTPSymbol(symbol, 18.0, UIImageSymbolWeightMedium)];
        self.iconView.contentMode = UIViewContentModeScaleAspectFit;
        self.iconView.tintColor = DKMTPStyleIconTintColor();
        self.iconView.translatesAutoresizingMaskIntoConstraints = NO;
        self.iconView.userInteractionEnabled = NO;
        [self addSubview:self.iconView];
        self.titleLabel = [[UILabel alloc] init];
        self.titleLabel.text = title;
        self.titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightSemibold];
        self.titleLabel.textColor = DKMTPStylePrimaryTextColor();
        self.titleLabel.numberOfLines = 1;
        self.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        self.titleLabel.userInteractionEnabled = NO;
        self.subtitleLabel = [[UILabel alloc] init];
        self.subtitleLabel.text = subtitle;
        self.subtitleLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightRegular];
        self.subtitleLabel.textColor = DKMTPStyleSecondaryTextColor();
        self.subtitleLabel.numberOfLines = MAX(1, lines);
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
            [self.heightAnchor constraintEqualToConstant:height],
            [self.iconView.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:16.0],
            [self.iconView.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [self.iconView.widthAnchor constraintEqualToConstant:21.0],
            [self.iconView.heightAnchor constraintEqualToConstant:21.0],
            [textStack.leadingAnchor constraintEqualToAnchor:self.iconView.trailingAnchor constant:10.0],
            [textStack.trailingAnchor constraintLessThanOrEqualToAnchor:self.rightContainer.leadingAnchor constant:-8.0],
            [textStack.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [textStack.topAnchor constraintGreaterThanOrEqualToAnchor:self.topAnchor constant:7.0],
            [textStack.bottomAnchor constraintLessThanOrEqualToAnchor:self.bottomAnchor constant:-7.0],
            [self.rightContainer.trailingAnchor constraintEqualToAnchor:self.trailingAnchor constant:-16.0],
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
        self.rightContainer.userInteractionEnabled = NO;
        _rightZeroWidthConstraint.active = YES;
        return;
    }
    _rightZeroWidthConstraint.active = NO;
    BOOL interactive = [view isKindOfClass:UIControl.class];
    self.rightContainer.userInteractionEnabled = interactive;
    view.userInteractionEnabled = interactive;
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
    UIImageView *chevron = [[UIImageView alloc] initWithImage:DKMTPSymbol(@"chevron.right", 12.0, UIImageSymbolWeightSemibold)];
    chevron.contentMode = UIViewContentModeScaleAspectFit;
    chevron.tintColor = [DKMTPStyleSecondaryTextColor() colorWithAlphaComponent:0.75];
    [self setAccessoryView:chevron];
}

- (void)dk_rowTapped { if (self.onTap) self.onTap(); }
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.55 : 1.0;
}
@end

@interface DKMTSliderRowView : DKMTPStyleRowBase
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *valueLabel;
@property (nonatomic, strong) UISlider *slider;
@property (nonatomic, copy) void (^onChange)(CGFloat value);
- (instancetype)initWithTitle:(NSString *)title minimum:(CGFloat)minimum maximum:(CGFloat)maximum value:(CGFloat)value;
@end

@implementation DKMTSliderRowView
- (instancetype)initWithTitle:(NSString *)title minimum:(CGFloat)minimum maximum:(CGFloat)maximum value:(CGFloat)value {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.titleLabel = [[UILabel alloc] init];
        self.titleLabel.text = title;
        self.titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightSemibold];
        self.titleLabel.textColor = DKMTPStylePrimaryTextColor();
        self.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:self.titleLabel];
        self.valueLabel = [[UILabel alloc] init];
        self.valueLabel.font = [UIFont monospacedDigitSystemFontOfSize:14.0 weight:UIFontWeightMedium];
        self.valueLabel.textColor = DKMTPStyleSecondaryTextColor();
        self.valueLabel.textAlignment = NSTextAlignmentRight;
        self.valueLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:self.valueLabel];
        self.slider = [[UISlider alloc] init];
        self.slider.minimumValue = minimum;
        self.slider.maximumValue = maximum;
        self.slider.value = value;
        self.slider.continuous = YES;
        self.slider.minimumTrackTintColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
            return trait.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithWhite:0.82 alpha:1.0] : [UIColor colorWithWhite:0.30 alpha:1.0];
        }];
        self.slider.maximumTrackTintColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
            return trait.userInterfaceStyle == UIUserInterfaceStyleDark ? [UIColor colorWithWhite:0.30 alpha:0.45] : [UIColor colorWithWhite:0.80 alpha:0.6];
        }];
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
- (void)dk_sliderChanged { if (self.onChange) self.onChange(self.slider.value); }
@end

static UIView *DKMTCardWithRows(NSArray<UIView *> *rows) {
    DKMTPStyleCardView *card = [[DKMTPStyleCardView alloc] initWithFrame:CGRectZero];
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
        if ([row isKindOfClass:DKMTPStyleRowBase.class]) [(DKMTPStyleRowBase *)row setSeparatorHidden:(index == rows.count - 1)];
    }];
    return card;
}

static UIView *DKMTInsetLabel(NSString *text, BOOL isHeader) {
    UILabel *label = [[UILabel alloc] init];
    label.text = text;
    label.numberOfLines = 0;
    label.lineBreakMode = NSLineBreakByWordWrapping;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    if (isHeader) {
        label.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
        label.textColor = DKMTPStyleSecondaryTextColor();
    } else {
        label.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightRegular];
        label.textColor = [DKMTPStyleSecondaryTextColor() colorWithAlphaComponent:0.80];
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

#pragma mark - 样式预览

static DKMTLayoutPosition DKMTPreviewPosition(void) {
    switch (DKMessageTimePosition()) {
        case 2: return DKMTLayoutAbove;
        case 1: return DKMTLayoutBelow;
        default: return DKMTLayoutRight;
    }
}

@interface DKMessageTimePreviewView : DKMTPStyleCardView
@property (nonatomic, strong) UILabel *caption;
@property (nonatomic, strong) UIImageView *avatar;
@property (nonatomic, strong) UILabel *bubble;
@property (nonatomic, strong) UILabel *recallBadge;
@property (nonatomic, strong) UILabel *hint;
@property (nonatomic, strong) UILabel *timeLabel;
- (void)refresh;
@end

@implementation DKMessageTimePreviewView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.clipsToBounds = YES;
        self.opaque = YES;
        self.caption = [[UILabel alloc] init];
        self.caption.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
        self.caption.textColor = DKMTPStyleSecondaryTextColor();
        self.avatar = [[UIImageView alloc] initWithImage:DKMTPSymbol(@"person.crop.circle.fill", 30.0, UIImageSymbolWeightRegular)];
        self.avatar.contentMode = UIViewContentModeScaleAspectFit;
        self.avatar.tintColor = DKMTPStyleSecondaryTextColor();
        self.avatar.layer.cornerRadius = 15;
        self.avatar.layer.masksToBounds = YES;
        self.bubble = [[UILabel alloc] init];
        self.bubble.text = @"  每一句，都有迹可循。 ";
        self.bubble.font = [UIFont systemFontOfSize:13 weight:UIFontWeightRegular];
        self.bubble.textColor = DKMTPStylePrimaryTextColor();
        self.bubble.textAlignment = NSTextAlignmentCenter;
        self.bubble.numberOfLines = 2;
        self.bubble.layer.cornerRadius = 12;
        self.bubble.layer.masksToBounds = YES;
        self.recallBadge = [[UILabel alloc] init];
        self.recallBadge.text = @"已撤回";
        self.recallBadge.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
        self.recallBadge.textAlignment = NSTextAlignmentCenter;
        self.recallBadge.layer.cornerRadius = 7;
        self.recallBadge.layer.masksToBounds = YES;
        self.recallBadge.layer.borderWidth = 0.5;
        self.hint = [[UILabel alloc] init];
        self.hint.font = [UIFont systemFontOfSize:10 weight:UIFontWeightRegular];
        self.hint.textColor = [DKMTPStyleSecondaryTextColor() colorWithAlphaComponent:0.75];
        self.hint.numberOfLines = 2;
        self.timeLabel = [[UILabel alloc] init];
        self.timeLabel.userInteractionEnabled = NO;
        self.timeLabel.isAccessibilityElement = NO;
        for (UIView *view in @[self.caption, self.avatar, self.bubble, self.recallBadge, self.hint, self.timeLabel])
            [self addSubview:view];
        [self refresh];
    }
    return self;
}

- (void)refresh {
    UIUserInterfaceStyle style = self.overrideUserInterfaceStyle;
    if (style == UIUserInterfaceStyleUnspecified) style = DKPluginInterfaceStyle(self);
    if (style == UIUserInterfaceStyleUnspecified) style = UIUserInterfaceStyleDark;
    if (self.overrideUserInterfaceStyle != style) self.overrideUserInterfaceStyle = style;
    self.backgroundColor = DKMTPStyleCardColor();
    BOOL enabled = DKPrefBool(DKKeyMessageTimeEnabled);
    self.caption.text = enabled ? @"样式预览" : @"样式预览 · 尚未启用";
    self.hint.text = DKMessageTimePosition() == 2 ? @"消息上方预留时间行"
        : (DKMessageTimePosition() == 1 ? @"消息下方预留时间行" : @"随收发贴边，长消息空间不足时下移一行");
    self.bubble.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
        return trait.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithRed:.23 green:.23 blue:.25 alpha:1]
            : [UIColor colorWithRed:.91 green:.91 blue:.94 alpha:1];
    }];
    UIColor *recallAccent = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
        return trait.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithRed:.86 green:.64 blue:.69 alpha:1]
            : [UIColor colorWithRed:.51 green:.28 blue:.34 alpha:1];
    }];
    self.recallBadge.textColor = recallAccent;
    self.recallBadge.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
        return trait.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithRed:.20 green:.16 blue:.18 alpha:.9]
            : [UIColor colorWithRed:.97 green:.93 blue:.94 alpha:.94];
    }];
    UIColor *resolvedAccent = [recallAccent resolvedColorWithTraitCollection:self.traitCollection];
    self.recallBadge.layer.borderColor = [[resolvedAccent colorWithAlphaComponent:.27] CGColor];
    self.timeLabel.overrideUserInterfaceStyle = style;
    DKMessageTimeConfigureLabel(self.timeLabel, DKMessageTimeFormatTimestamp(NSDate.date.timeIntervalSince1970));
    [self setNeedsLayout];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if ([self.traitCollection hasDifferentColorAppearanceComparedToTraitCollection:previous]) {
        UIColor *recallAccent = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
            return trait.userInterfaceStyle == UIUserInterfaceStyleDark
                ? [UIColor colorWithRed:.86 green:.64 blue:.69 alpha:1]
                : [UIColor colorWithRed:.51 green:.28 blue:.34 alpha:1];
        }];
        UIColor *resolved = [recallAccent resolvedColorWithTraitCollection:self.traitCollection];
        self.recallBadge.layer.borderColor = [[resolved colorWithAlphaComponent:.27] CGColor];
        self.timeLabel.overrideUserInterfaceStyle = self.traitCollection.userInterfaceStyle;
        DKMessageTimeConfigureLabel(self.timeLabel, self.timeLabel.text);
    }
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width;
    self.caption.frame = CGRectMake(16, 15, MAX(0, width - 32), 20);
    self.hint.frame = CGRectMake(16, self.bounds.size.height - 31, MAX(0, width - 32), 25);
    CGRect bubble = CGRectMake(52, 75, MAX(80, MIN(160, width - 142)), 42);
    self.avatar.frame = CGRectMake(14, bubble.origin.y + 2, 30, 30);
    self.bubble.frame = bubble;
    DKMTLayoutRect obstacle = {self.avatar.frame.origin.x, self.avatar.frame.origin.y,
        self.avatar.frame.size.width, self.avatar.frame.size.height};
    CGFloat timeWidth = MIN(200, ceil([self.timeLabel.text sizeWithAttributes:@{NSFontAttributeName:self.timeLabel.font}].width) + 10);
    DKMTLayoutItem time = {timeWidth, ceil(self.timeLabel.font.lineHeight) + 4, 1, DKMTPreviewPosition()};
    CGFloat recallWidth = MIN(156, ceil([self.recallBadge.text sizeWithAttributes:@{NSFontAttributeName:self.recallBadge.font}].width) + 12);
    DKMTLayoutItem recall = {recallWidth, ceil(self.recallBadge.font.lineHeight) + 4, 1, DKMTLayoutRight};
    DKMTLayoutItem hidden = {0, 0, 0, DKMTLayoutRight};
    DKMTLayoutRect bounds = {0, 36, width, MAX(0, self.bounds.size.height - 72)};
    DKMTLayoutRect bubbleRect = {bubble.origin.x, bubble.origin.y, bubble.size.width, bubble.size.height};
    DKMTDecorationLayoutResult layout = DKMTComputeDecorationLayout(bounds, bubbleRect, time, recall, hidden, 0, &obstacle, 1);
    self.timeLabel.hidden = !layout.visible[0];
    self.recallBadge.hidden = !layout.visible[1];
    if (layout.visible[0]) self.timeLabel.frame = DKMTPreviewRect(layout.frames[0]);
    if (layout.visible[1]) self.recallBadge.frame = DKMTPreviewRect(layout.frames[1]);
}

@end

#pragma mark - 时间标签设置页

@interface DKMessageTimePageViewController : UIViewController
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) DKMessageTimePreviewView *preview;
@property (nonatomic, strong) UISwitch *enabledSwitch;
@property (nonatomic, strong) UISwitch *hideOfficialSwitch;
@property (nonatomic, strong) UISwitch *smartDateSwitch;
@property (nonatomic, strong) UISwitch *backgroundSwitch;
@property (nonatomic, strong) DKMTTitleRowView *positionRow;
@property (nonatomic, strong) DKMTTitleRowView *formatRow;
@property (nonatomic, strong) DKMTTitleRowView *customFormatRow;
@property (nonatomic, strong) DKMTTitleRowView *colorRow;
@property (nonatomic, strong) UIView *colorSwatch;
@property (nonatomic, strong) DKMTSliderRowView *fontSizeRow;
@property (nonatomic, strong) DKMTSliderRowView *opacityRow;
@property (nonatomic, strong) UIAlertController *formatAlert;
@property (nonatomic, assign) BOOL previousNavBarHidden;
@property (nonatomic, assign) BOOL savedNavBarHidden;
@property (nonatomic, strong) id appearanceObserver;
@end

@implementation DKMessageTimePageViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = DKMTPStyleBackgroundColor();
    self.navigationItem.hidesBackButton = YES;
    [self dk_applyAppearance];
    [self dk_buildHeader];
    [self dk_buildContent];
    [self reloadPrefsUI];
    __weak DKMessageTimePageViewController *weakSelf = self;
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
    self.view.backgroundColor = DKMTPStyleBackgroundColor();
    [self.preview refresh];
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
    title.text = @"时间标签";
    title.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightSemibold];
    title.textColor = DKMTPStylePrimaryTextColor();
    title.textAlignment = NSTextAlignmentCenter;
    title.translatesAutoresizingMaskIntoConstraints = NO;
    [header addSubview:title];
    DKMessageTimeNavButton *back = [[DKMessageTimeNavButton alloc] initWithSymbol:@"chevron.left" title:@"返回"];
    [back addTarget:self action:@selector(dk_backTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:back];
    [NSLayoutConstraint activateConstraints:@[
        [header.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [header.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [header.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [header.heightAnchor constraintEqualToConstant:52.0],
        [title.centerXAnchor constraintEqualToAnchor:header.centerXAnchor],
        [title.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [back.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16.0],
        [back.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [back.heightAnchor constraintEqualToConstant:40.0],
        [back.widthAnchor constraintEqualToConstant:78.0],
    ]];
    self.scrollView = [[UIScrollView alloc] init];
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView.alwaysBounceVertical = YES;
    self.scrollView.showsVerticalScrollIndicator = YES;
    [self.view addSubview:self.scrollView];
    [NSLayoutConstraint activateConstraints:@[
        [self.scrollView.topAnchor constraintEqualToAnchor:header.bottomAnchor],
        [self.scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
}

- (UISwitch *)dk_makeSwitch:(SEL)action {
    UISwitch *toggle = [[UISwitch alloc] init];
    toggle.onTintColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
        return trait.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithWhite:0.36 alpha:1.0]
            : [UIColor colorWithWhite:0.32 alpha:1.0];
    }];
    [toggle addTarget:self action:action forControlEvents:UIControlEventValueChanged];
    return toggle;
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
    __weak DKMessageTimePageViewController *weakSelf = self;

    self.preview = [[DKMessageTimePreviewView alloc] initWithFrame:CGRectZero];
    [self.preview.heightAnchor constraintEqualToConstant:204.0].active = YES;

    self.enabledSwitch = [self dk_makeSwitch:@selector(dk_enabledChanged:)];
    DKMTTitleRowView *enabledRow = [[DKMTTitleRowView alloc] initWithSymbol:@"clock" title:@"显示消息时间"
        subtitle:@"支持文字、图片、语音、视频、表情和分享等聊天消息" subtitleLines:2 height:72.0];
    [enabledRow setAccessoryView:self.enabledSwitch];

    self.hideOfficialSwitch = [self dk_makeSwitch:@selector(dk_hideOfficialChanged:)];
    DKMTTitleRowView *hideRow = [[DKMTTitleRowView alloc] initWithSymbol:@"eye.slash" title:@"隐藏原生时间提示"
        subtitle:@"自定义时间开启时生效" subtitleLines:1 height:66.0];
    [hideRow setAccessoryView:self.hideOfficialSwitch];

    self.positionRow = [[DKMTTitleRowView alloc] initWithSymbol:@"slider.horizontal.3" title:@"标签位置"
        subtitle:@"气泡下方" subtitleLines:1 height:62.0];
    self.positionRow.onTap = ^{ [weakSelf dk_positionTapped]; };
    [self.positionRow setShowsChevron:YES];

    self.formatRow = [[DKMTTitleRowView alloc] initWithSymbol:@"slider.horizontal.3" title:@"时间样式"
        subtitle:@"14:26" subtitleLines:1 height:62.0];
    self.formatRow.onTap = ^{ [weakSelf dk_formatTapped]; };
    [self.formatRow setShowsChevron:YES];

    self.customFormatRow = [[DKMTTitleRowView alloc] initWithSymbol:@"character.cursor.ibeam" title:@"自定义格式"
        subtitle:@"编辑并实时预览效果" subtitleLines:1 height:62.0];
    self.customFormatRow.onTap = ^{ [weakSelf dk_customFormatTapped]; };
    [self.customFormatRow setShowsChevron:YES];

    self.smartDateSwitch = [self dk_makeSwitch:@selector(dk_smartDateChanged:)];
    DKMTTitleRowView *smartRow = [[DKMTTitleRowView alloc] initWithSymbol:@"calendar" title:@"智能日期"
        subtitle:@"让不同时段一眼可辨" subtitleLines:1 height:66.0];
    [smartRow setAccessoryView:self.smartDateSwitch];

    self.fontSizeRow = [[DKMTSliderRowView alloc] initWithTitle:@"文字大小" minimum:9.0 maximum:17.0
        value:(CGFloat)DKPrefInteger(DKKeyMessageTimeFontSize)];
    self.fontSizeRow.onChange = ^(CGFloat value) {
        NSInteger size = MAX(9, MIN(17, (NSInteger)llround(value)));
        DKMTPSetInteger(DKKeyMessageTimeFontSize, size);
        weakSelf.fontSizeRow.valueLabel.text = [NSString stringWithFormat:@"%ld pt", (long)size];
        [weakSelf.preview refresh];
        DKMessageTimeRefresh();
    };

    self.colorRow = [[DKMTTitleRowView alloc] initWithSymbol:@"eyedropper" title:@"文字颜色"
        subtitle:@"#474747" subtitleLines:1 height:66.0];
    self.colorSwatch = [[UIView alloc] init];
    self.colorSwatch.layer.cornerRadius = 13.0;
    self.colorSwatch.layer.borderWidth = 1.0;
    self.colorSwatch.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
    [self.colorSwatch.widthAnchor constraintEqualToConstant:26.0].active = YES;
    [self.colorSwatch.heightAnchor constraintEqualToConstant:26.0].active = YES;
    [self.colorRow setAccessoryView:self.colorSwatch];
    self.colorRow.onTap = ^{ [weakSelf dk_colorTapped]; };

    self.backgroundSwitch = [self dk_makeSwitch:@selector(dk_backgroundChanged:)];
    DKMTTitleRowView *backgroundRow = [[DKMTTitleRowView alloc] initWithSymbol:@"capsule" title:@"胶囊背景"
        subtitle:@"增强复杂聊天背景下的辨识度" subtitleLines:1 height:66.0];
    [backgroundRow setAccessoryView:self.backgroundSwitch];

    self.opacityRow = [[DKMTSliderRowView alloc] initWithTitle:@"标签不透明度" minimum:35.0 maximum:100.0
        value:(CGFloat)DKPrefInteger(DKKeyMessageTimeOpacity)];
    self.opacityRow.onChange = ^(CGFloat value) {
        NSInteger percent = MAX(35, MIN(100, (NSInteger)llround(value)));
        DKMTPSetInteger(DKKeyMessageTimeOpacity, percent);
        weakSelf.opacityRow.valueLabel.text = [NSString stringWithFormat:@"%ld%%", (long)percent];
        [weakSelf.preview refresh];
        DKMessageTimeRefresh();
    };

    UIView *card1 = DKMTCardWithRows(@[enabledRow, hideRow, self.positionRow]);
    UIView *card2 = DKMTCardWithRows(@[self.formatRow, self.customFormatRow, smartRow]);
    UIView *card3 = DKMTCardWithRows(@[self.fontSizeRow, self.colorRow, backgroundRow, self.opacityRow]);

    UIView *h1 = DKMTInsetLabel(@"显示", YES);
    UIView *f1 = DKMTInsetLabel(@"仅真实聊天消息显示时间；系统提示、商家评价和其他非消息内容不加标签。随收发贴边时，收到的在右，发出的在左。长文本或卡片旁边空间不足时单独预留一行，上下位置同样预留，不越出消息行边界。", NO);
    UIView *h2 = DKMTInsetLabel(@"时间格式", YES);
    UIView *f2 = DKMTInsetLabel(@"智能日期会区分今天、昨天和更早日期。自定义格式使用 Apple 日期格式，例如 HH:mm:ss、MM-dd HH:mm。", NO);
    UIView *h3 = DKMTInsetLabel(@"标签外观", YES);
    UIView *f3 = DKMTInsetLabel(@"上方预览会随设置更新。颜色在不同背景下会调整可读性。", NO);

    for (UIView *view in @[self.preview, h1, card1, f1, h2, card2, f2, h3, card3, f3]) [stack addArrangedSubview:view];
    [stack setCustomSpacing:18.0 afterView:self.preview];
    [stack setCustomSpacing:6.0 afterView:h1];
    [stack setCustomSpacing:6.0 afterView:card1];
    [stack setCustomSpacing:18.0 afterView:f1];
    [stack setCustomSpacing:6.0 afterView:h2];
    [stack setCustomSpacing:6.0 afterView:card2];
    [stack setCustomSpacing:18.0 afterView:f2];
    [stack setCustomSpacing:6.0 afterView:h3];
    [stack setCustomSpacing:6.0 afterView:card3];
}

- (void)reloadPrefsUI {
    if (!self.viewIfLoaded) return;
    self.enabledSwitch.on = DKPrefBool(DKKeyMessageTimeEnabled);
    self.hideOfficialSwitch.on = DKPrefBool(DKKeyMessageTimeHideOfficial);
    self.smartDateSwitch.on = DKPrefBool(DKKeyMessageTimeSmartDate);
    self.backgroundSwitch.on = DKPrefBool(DKKeyMessageTimeBackground);
    NSArray<NSString *> *positions = @[@"随收发贴边", @"气泡下方", @"气泡上方"];
    self.positionRow.subtitleLabel.text = positions[DKMessageTimePosition()];
    NSString *format = DKMTPSettingString(DKKeyMessageTimeFormat, @"HH:mm");
    self.formatRow.subtitleLabel.text = DKMTFormatDisplayName(format);
    NSInteger fontSize = MAX(9, MIN(17, DKPrefInteger(DKKeyMessageTimeFontSize)));
    if (fontSize <= 0) fontSize = 11;
    self.fontSizeRow.slider.value = (float)fontSize;
    self.fontSizeRow.valueLabel.text = [NSString stringWithFormat:@"%ld pt", (long)fontSize];
    NSInteger opacity = MAX(35, MIN(100, DKPrefInteger(DKKeyMessageTimeOpacity)));
    if (opacity <= 0) opacity = 50;
    self.opacityRow.slider.value = (float)opacity;
    self.opacityRow.valueLabel.text = [NSString stringWithFormat:@"%ld%%", (long)opacity];
    NSString *hex = DKMTColorDisplayHex();
    self.colorRow.subtitleLabel.text = hex;
    self.colorSwatch.backgroundColor = DKMTPSwatchColor(hex);
    [self.preview refresh];
}

- (void)dk_presentAlert:(UIAlertController *)alert {
    UIUserInterfaceStyle style = DKPluginInterfaceStyle(self.viewIfLoaded);
    if (style != UIUserInterfaceStyleUnspecified) alert.overrideUserInterfaceStyle = style;
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)dk_showChoices:(NSArray<NSString *> *)choices title:(NSString *)title handler:(void (^)(NSInteger index))handler {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    __weak DKMessageTimePageViewController *weakSelf = self;
    [choices enumerateObjectsUsingBlock:^(NSString *choice, NSUInteger index, __unused BOOL *stop) {
        [sheet addAction:[UIAlertAction actionWithTitle:choice style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            handler((NSInteger)index);
            [weakSelf reloadPrefsUI];
            DKMessageTimeRefresh();
        }]];
    }];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = self.view;
        sheet.popoverPresentationController.sourceRect = CGRectMake(CGRectGetMidX(self.view.bounds), CGRectGetMidY(self.view.bounds), 1, 1);
    }
    [self dk_presentAlert:sheet];
}

- (void)dk_enabledChanged:(UISwitch *)sender {
    DKMTPSetBool(DKKeyMessageTimeEnabled, sender.isOn);
    if (sender.isOn) DKMessageTimeInstallHooks();
    [self reloadPrefsUI];
    DKMessageTimeRefresh();
}

- (void)dk_hideOfficialChanged:(UISwitch *)sender {
    DKMTPSetBool(DKKeyMessageTimeHideOfficial, sender.isOn);
    DKMessageTimeRefresh();
}

- (void)dk_smartDateChanged:(UISwitch *)sender {
    DKMTPSetBool(DKKeyMessageTimeSmartDate, sender.isOn);
    [self reloadPrefsUI];
    DKMessageTimeRefresh();
}

- (void)dk_backgroundChanged:(UISwitch *)sender {
    DKMTPSetBool(DKKeyMessageTimeBackground, sender.isOn);
    [self reloadPrefsUI];
    DKMessageTimeRefresh();
}

- (void)dk_positionTapped {
    [self dk_showChoices:@[@"随收发贴边", @"气泡下方", @"气泡上方"] title:@"标签位置" handler:^(NSInteger index) {
        DKMTPSetInteger(DKKeyMessageTimePosition, index);
    }];
}

- (void)dk_formatTapped {
    [self dk_showChoices:DKMTFormatLabels() title:@"时间样式" handler:^(NSInteger index) {
        NSArray<NSString *> *patterns = DKMTFormatPatterns();
        if (index >= 0 && (NSUInteger)index < patterns.count) DKMTPSetString(DKKeyMessageTimeFormat, patterns[index]);
    }];
}

- (void)dk_customFormatTapped {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"自定义时间格式" message:@"" preferredStyle:UIAlertControllerStyleAlert];
    UIUserInterfaceStyle style = DKPluginInterfaceStyle(self.viewIfLoaded);
    if (style != UIUserInterfaceStyleUnspecified) alert.overrideUserInterfaceStyle = style;
    self.formatAlert = alert;
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.text = DKMTPSettingString(DKKeyMessageTimeFormat, @"HH:mm");
        field.placeholder = @"HH:mm:ss";
        field.autocorrectionType = UITextAutocorrectionTypeNo;
        field.autocapitalizationType = UITextAutocapitalizationTypeNone;
        field.clearButtonMode = UITextFieldViewModeWhileEditing;
        field.accessibilityLabel = @"时间格式";
        [field addTarget:self action:@selector(dk_formatFieldChanged:) forControlEvents:UIControlEventEditingChanged];
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak DKMessageTimePageViewController *weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSString *format = weakSelf.formatAlert.textFields.firstObject.text;
        NSString *sample = nil;
        if (!DKMTFormatIsValid(format, &sample)) return;
        DKMTPSetString(DKKeyMessageTimeFormat, format);
        [weakSelf reloadPrefsUI];
        DKMessageTimeRefresh();
    }]];
    [self dk_updateFormatAlert];
    [self dk_presentAlert:alert];
}

- (void)dk_formatFieldChanged:(__unused UITextField *)field {
    [self dk_updateFormatAlert];
}

- (void)dk_updateFormatAlert {
    UIAlertController *alert = self.formatAlert;
    if (!alert) return;
    UITextField *field = alert.textFields.firstObject;
    NSString *format = field.text ?: @"";
    NSString *sample = nil;
    BOOL valid = DKMTFormatIsValid(format, &sample);
    alert.message = valid
        ? [NSString stringWithFormat:@"预览：%@\nHH = 小时 · mm = 分钟 · ss = 秒\nMM = 月份 · dd = 日期", sample ?: @""]
        : @"请输入 1–64 个字符的 Apple 日期格式";
    alert.actions.lastObject.enabled = valid;
}

- (void)dk_colorTapped {
    NSString *current = DKMTColorDisplayHex();
    __weak DKMessageTimePageViewController *weakSelf = self;
    DKSettingsPresentSystemColorPicker(self, @"文字颜色", current, NO, ^(NSString *hex) {
        if (![hex isKindOfClass:NSString.class] || !hex.length) return;
        DKMTPSetString(DKKeyMessageTimeColor, hex);
        [weakSelf reloadPrefsUI];
        DKMessageTimeRefresh();
    });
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

static void DKMessageTimeSettingsOpen(UIViewController *presenter) {
    if (!presenter) return;
    DKMessageTimeInstallHooks();
    DKMessageTimePageViewController *page = [[DKMessageTimePageViewController alloc] init];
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
    DKSettingsRegister(DKKeyMessageTimePage, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeAction(DKKeyMessageTimePage, @"时间标签", nil,
            ^(__unused AWESettingItemModel *sender, UIViewController *presenter) {
                DKMessageTimeSettingsOpen(presenter);
            });
        return DKSettingsWithoutBackup(item);
    });
}
