//
//  DKPublishInsEditor.m
//  DYKiller / DYveil
//
//  Ins 播放页「时间与属地」编辑页：实时预览、自定义格式与快捷元素、文字颜色、播放页实时调节。
//  草稿在点「完成」时写入；「取消」会连同实时调节改过的位置 / 缩放 / 透明度一起恢复。
//

#import "DKPublishInsEditor.h"
#import "DKPublishFormat.h"
#import "DKPublishInfo.h"
#import "DKAdjustRange.h"
#import "DKColorHex.h"
#import "DKSettings.h"
#import "DKSettingsColorEditors.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import <math.h>

#pragma mark - 小工具

static UIColor *DKPubEditorColorFromHex(NSString *hex) {
    NSString *canonical = DKColorHexNormalizeAlpha(hex);
    if (!canonical) return nil;
    unsigned int value = 0;
    [[NSScanner scannerWithString:[canonical substringFromIndex:1]] scanHexInt:&value];
    return [UIColor colorWithRed:((value >> 16) & 255) / 255.0
                            green:((value >> 8) & 255) / 255.0
                             blue:(value & 255) / 255.0
                            alpha:((value >> 24) & 255) / 255.0];
}

static NSString *DKPubEditorShortHex(NSString *hex) {
    NSString *canonical = DKColorHexNormalizeAlpha(hex);
    if (!canonical) return @"默认";
    if ([canonical hasPrefix:@"#FF"]) return [@"#" stringByAppendingString:[canonical substringFromIndex:3]];
    return canonical;
}

static UIImage *DKPubEditorSwatch(NSString *hex, CGFloat size) {
    UIColor *color = DKPubEditorColorFromHex(hex) ?: [UIColor colorWithWhite:0.55 alpha:1.0];
    UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat defaultFormat];
    format.opaque = NO;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(size, size) format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        CGRect rect = CGRectMake(1.0, 1.0, size - 2.0, size - 2.0);
        UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:rect cornerRadius:(size - 2.0) * 0.5];
        [color setFill];
        [path fill];
        [[UIColor separatorColor] setStroke];
        path.lineWidth = 1.0;
        [path stroke];
        (void)context;
    }];
}

static UILabel *DKPubEditorSectionLabel(NSString *text) {
    UILabel *label = [UILabel new];
    label.text = text;
    label.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightMedium];
    label.textColor = UIColor.secondaryLabelColor;
    label.numberOfLines = 0;
    return label;
}

static UIView *DKPubEditorCard(UIView *content, UIColor *background) {
    UIView *card = [UIView new];
    card.backgroundColor = background ?: UIColor.secondarySystemGroupedBackgroundColor;
    card.layer.cornerRadius = 14.0;
    if (@available(iOS 13.0, *)) card.layer.cornerCurve = kCACornerCurveContinuous;
    content.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:content];
    [NSLayoutConstraint activateConstraints:@[
        [content.topAnchor constraintEqualToAnchor:card.topAnchor constant:12.0],
        [content.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14.0],
        [content.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14.0],
        [content.bottomAnchor constraintEqualToAnchor:card.bottomAnchor constant:-12.0],
    ]];
    return card;
}

static NSString *DKPubEditorBackspace(NSString *text) {
    if (!text.length) return @"";
    NSArray<NSString *> *tokens = @[
        @"{weather}", @"{region}", @"{city}", @"{rel}", @"{ip}",
        @"yyyy", @"yy", @"MM", @"dd", @"HH", @"mm", @"ss", @" · ",
    ];
    for (NSString *token in tokens) {
        if ([text hasSuffix:token]) return [text substringToIndex:text.length - token.length];
    }
    NSRange range = [text rangeOfComposedCharacterSequenceAtIndex:text.length - 1];
    return [text substringToIndex:range.location];
}

#pragma mark - 实时调节滑条

@interface DKLiveSliderRow : UIView
@property (nonatomic, strong) UISlider *slider;
@property (nonatomic, copy) void (^onChange)(CGFloat value);
@property (nonatomic, copy) NSString *(^formatter)(CGFloat value);
- (instancetype)initWithTitle:(NSString *)title minimum:(CGFloat)minimum maximum:(CGFloat)maximum
                        value:(CGFloat)value formatter:(NSString *(^)(CGFloat value))formatter;
- (void)setValue:(CGFloat)value;
@end

@implementation DKLiveSliderRow {
    UILabel *_titleLabel;
    UILabel *_valueLabel;
}

- (instancetype)initWithTitle:(NSString *)title minimum:(CGFloat)minimum maximum:(CGFloat)maximum
                        value:(CGFloat)value formatter:(NSString *(^)(CGFloat))formatter {
    if ((self = [super initWithFrame:CGRectZero])) {
        _formatter = [formatter copy];
        _titleLabel = [UILabel new];
        _titleLabel.text = title;
        _titleLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightMedium];
        _titleLabel.textColor = UIColor.labelColor;
        _titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_titleLabel];

        _slider = [UISlider new];
        _slider.minimumValue = minimum;
        _slider.maximumValue = maximum;
        _slider.value = value;
        _slider.translatesAutoresizingMaskIntoConstraints = NO;
        [_slider addTarget:self action:@selector(sliderChanged:) forControlEvents:UIControlEventValueChanged];
        [self addSubview:_slider];

        _valueLabel = [UILabel new];
        _valueLabel.font = [UIFont monospacedDigitSystemFontOfSize:13.0 weight:UIFontWeightRegular];
        _valueLabel.textAlignment = NSTextAlignmentRight;
        _valueLabel.textColor = UIColor.secondaryLabelColor;
        _valueLabel.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:_valueLabel];

        [NSLayoutConstraint activateConstraints:@[
            [_titleLabel.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
            [_titleLabel.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [_titleLabel.widthAnchor constraintEqualToConstant:72.0],
            [_valueLabel.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
            [_valueLabel.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [_valueLabel.widthAnchor constraintEqualToConstant:62.0],
            [_slider.leadingAnchor constraintEqualToAnchor:_titleLabel.trailingAnchor constant:8.0],
            [_slider.trailingAnchor constraintEqualToAnchor:_valueLabel.leadingAnchor constant:-8.0],
            [_slider.centerYAnchor constraintEqualToAnchor:self.centerYAnchor],
            [self.heightAnchor constraintEqualToConstant:50.0],
        ]];
        [self updateValueLabel];
    }
    return self;
}

- (void)sliderChanged:(UISlider *)slider {
    [self updateValueLabel];
    if (self.onChange) self.onChange(slider.value);
}

- (void)updateValueLabel {
    _valueLabel.text = self.formatter ? self.formatter(self.slider.value)
                                      : [NSString stringWithFormat:@"%.0f", self.slider.value];
}

- (void)setValue:(CGFloat)value {
    self.slider.value = value;
    [self updateValueLabel];
}

@end

#pragma mark - 实时预览行（仿播放页作者行）

@interface DKInsLivePreviewView : UIView
@property (nonatomic, strong) DKPublishInsStyle *style;
@end

@implementation DKInsLivePreviewView {
    UIView *_avatar;
    UILabel *_nameLabel;
    UIButton *_followButton;
    UILabel *_publishLabel;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor colorWithWhite:0.10 alpha:1.0];
        self.layer.cornerRadius = 14.0;
        if (@available(iOS 13.0, *)) self.layer.cornerCurve = kCACornerCurveContinuous;
        self.clipsToBounds = YES;

        _avatar = [UIView new];
        _avatar.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.18];
        _avatar.layer.cornerRadius = 17.0;
        _avatar.layer.borderWidth = 0.85;
        _avatar.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.32].CGColor;
        [self addSubview:_avatar];

        _nameLabel = [UILabel new];
        _nameLabel.text = @"作者昵称";
        _nameLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightBold];
        _nameLabel.textColor = UIColor.whiteColor;
        [self addSubview:_nameLabel];

        _followButton = [UIButton buttonWithType:UIButtonTypeCustom];
        [_followButton setTitle:@"关注" forState:UIControlStateNormal];
        _followButton.titleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
        [_followButton setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        _followButton.layer.cornerRadius = 7.5;
        _followButton.layer.borderWidth = 1.0;
        _followButton.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.62].CGColor;
        _followButton.userInteractionEnabled = NO;
        [self addSubview:_followButton];

        _publishLabel = [UILabel new];
        _publishLabel.numberOfLines = 2;
        _publishLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _publishLabel.userInteractionEnabled = NO;
        [self addSubview:_publishLabel];
    }
    return self;
}

- (void)setStyle:(DKPublishInsStyle *)style {
    _style = style;
    UIFont *font = [UIFont systemFontOfSize:10.5 weight:UIFontWeightMedium];
    BOOL timeOn = DKPrefBool(DKKeyPublishTimeEnabled);
    BOOL locationOn = DKPrefBool(DKKeyPublishLocationEnabled);
    NSAttributedString *text = DKPublishInsRenderPreview(style, timeOn, locationOn, font,
                                                         [UIColor colorWithWhite:1.0 alpha:0.84],
                                                         UIScreen.mainScreen.scale);
    _publishLabel.attributedText = text.length ? text : nil;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat h = CGRectGetHeight(self.bounds);
    _avatar.frame = CGRectMake(14.0, (h - 34.0) * 0.5, 34.0, 34.0);
    CGSize nameSize = [_nameLabel sizeThatFits:CGSizeMake(180.0, 24.0)];
    CGFloat nameW = MIN(180.0, ceil(nameSize.width));
    _nameLabel.frame = CGRectMake(CGRectGetMaxX(_avatar.frame) + 9.0, (h - 24.0) * 0.5, nameW, 24.0);
    _followButton.frame = CGRectMake(CGRectGetMaxX(_nameLabel.frame) + 8.0, (h - 26.0) * 0.5, 52.0, 26.0);
    CGFloat infoX = CGRectGetMaxX(_followButton.frame) + 8.0;
    CGFloat infoW = MAX(0.0, w - infoX - 14.0);
    if (_publishLabel.attributedText.length && infoW > 8.0) {
        CGSize fit = [_publishLabel sizeThatFits:CGSizeMake(infoW, h)];
        CGFloat labelW = MIN(infoW, MAX(1.0, ceil(fit.width)));
        CGFloat labelH = MIN(h, MAX(16.0, ceil(fit.height)));
        DKPublishInsClearLabelAppearance(_publishLabel);
        _publishLabel.frame = CGRectMake(infoX, (h - labelH) * 0.5, labelW, labelH);
        DKPublishInsApplyLabelAppearance(_publishLabel);
    } else {
        _publishLabel.frame = CGRectZero;
    }
}

@end

#pragma mark - 播放页实时调节

@interface DKPublishInsLiveAdjustController : UIViewController
- (instancetype)initWithStyle:(DKPublishInsStyle *)style;
@property (nonatomic, strong) DKPublishInsStyle *style;
@property (nonatomic, strong) DKInsLivePreviewView *previewView;
@property (nonatomic, strong) DKLiveSliderRow *xRow;
@property (nonatomic, strong) DKLiveSliderRow *yRow;
@property (nonatomic, strong) DKLiveSliderRow *scaleRow;
@property (nonatomic, strong) DKLiveSliderRow *opacityRow;
@end

@implementation DKPublishInsLiveAdjustController

- (instancetype)initWithStyle:(DKPublishInsStyle *)style {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _style = style;
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"播放页实时调节";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;

    UIScrollView *scrollView = [UIScrollView new];
    scrollView.alwaysBounceVertical = YES;
    scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:scrollView];

    UIStackView *stack = [UIStackView new];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10.0;
    stack.alignment = UIStackViewAlignmentFill;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [scrollView addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [scrollView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [stack.topAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.topAnchor constant:16.0],
        [stack.leadingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.leadingAnchor constant:16.0],
        [stack.trailingAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.trailingAnchor constant:-16.0],
        [stack.bottomAnchor constraintEqualToAnchor:scrollView.contentLayoutGuide.bottomAnchor constant:-24.0],
        [stack.widthAnchor constraintEqualToAnchor:scrollView.frameLayoutGuide.widthAnchor constant:-32.0],
    ]];

    UILabel *previewHeader = DKPubEditorSectionLabel(@"实时预览（作者行）");
    self.previewView = [[DKInsLivePreviewView alloc] initWithFrame:CGRectZero];
    self.previewView.style = self.style;
    self.previewView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.previewView.heightAnchor constraintEqualToConstant:92.0].active = YES;
    [stack addArrangedSubview:previewHeader];
    [stack setCustomSpacing:6.0 afterView:previewHeader];
    [stack addArrangedSubview:self.previewView];
    [stack setCustomSpacing:18.0 afterView:self.previewView];

    DKAdjustBounds xBounds = DKAdjustEffectiveBounds(DKKeyPublishInsOffsetX);
    DKAdjustBounds yBounds = DKAdjustEffectiveBounds(DKKeyPublishInsOffsetY);
    DKAdjustBounds scaleBounds = DKAdjustEffectiveBounds(DKKeyPublishInsScale);
    NSInteger opacityValue = (NSInteger)lround(DKPrefFraction(DKKeyPublishInsOpacity, 100) * 100.0);
    __weak typeof(self) weakSelf = self;

    self.xRow = [[DKLiveSliderRow alloc] initWithTitle:@"左右位置" minimum:xBounds.minimum maximum:xBounds.maximum
                                                 value:DKAdjustValue(DKKeyPublishInsOffsetX)
                                             formatter:^NSString *(CGFloat value) {
        return [NSString stringWithFormat:@"%+ld pt", (long)lround(value)];
    }];
    self.xRow.onChange = ^(CGFloat value) {
        [weakSelf commitInteger:(NSInteger)lround(value) forKey:DKKeyPublishInsOffsetX];
    };

    self.yRow = [[DKLiveSliderRow alloc] initWithTitle:@"上下位置" minimum:yBounds.minimum maximum:yBounds.maximum
                                                 value:DKAdjustValue(DKKeyPublishInsOffsetY)
                                             formatter:^NSString *(CGFloat value) {
        return [NSString stringWithFormat:@"%+ld pt", (long)lround(value)];
    }];
    self.yRow.onChange = ^(CGFloat value) {
        [weakSelf commitInteger:(NSInteger)lround(value) forKey:DKKeyPublishInsOffsetY];
    };

    self.scaleRow = [[DKLiveSliderRow alloc] initWithTitle:@"缩放" minimum:scaleBounds.minimum maximum:scaleBounds.maximum
                                                     value:DKAdjustValue(DKKeyPublishInsScale)
                                                 formatter:^NSString *(CGFloat value) {
        return [NSString stringWithFormat:@"%ld%%", (long)lround(value)];
    }];
    self.scaleRow.onChange = ^(CGFloat value) {
        [weakSelf commitInteger:(NSInteger)lround(value) forKey:DKKeyPublishInsScale];
    };

    self.opacityRow = [[DKLiveSliderRow alloc] initWithTitle:@"透明度" minimum:0.0 maximum:100.0
                                                       value:opacityValue
                                                   formatter:^NSString *(CGFloat value) {
        return [NSString stringWithFormat:@"%ld%%", (long)lround(value)];
    }];
    self.opacityRow.onChange = ^(CGFloat value) {
        [weakSelf commitInteger:(NSInteger)lround(value) forKey:DKKeyPublishInsOpacity];
    };

    UIStackView *sliderStack = [[UIStackView alloc] initWithArrangedSubviews:@[
        self.xRow, self.yRow, self.scaleRow, self.opacityRow,
    ]];
    sliderStack.axis = UILayoutConstraintAxisVertical;
    sliderStack.spacing = 2.0;
    [stack addArrangedSubview:DKPubEditorCard(sliderStack, nil)];
    [stack setCustomSpacing:10.0 afterView:stack.arrangedSubviews.lastObject];

    UILabel *hint = DKPubEditorSectionLabel(@"左右 / 上下位置以 pt 为单位，正值向右或向上；缩放 25%–100%；透明度 0% 完全透明，100% 保持原样。调整即时生效并保存。");
    [stack addArrangedSubview:hint];
    [stack setCustomSpacing:14.0 afterView:hint];

    UIButton *resetButton = [UIButton buttonWithType:UIButtonTypeCustom];
    [resetButton setTitle:@"恢复默认位置 / 缩放 / 透明度" forState:UIControlStateNormal];
    [resetButton setTitleColor:UIColor.labelColor forState:UIControlStateNormal];
    resetButton.titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightSemibold];
    resetButton.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    resetButton.layer.cornerRadius = 12.0;
    if (@available(iOS 13.0, *)) resetButton.layer.cornerCurve = kCACornerCurveContinuous;
    [resetButton addTarget:self action:@selector(resetAppearance) forControlEvents:UIControlEventTouchUpInside];
    [resetButton.heightAnchor constraintEqualToConstant:48.0].active = YES;
    [stack addArrangedSubview:resetButton];
}

- (void)commitInteger:(NSInteger)value forKey:(NSString *)key {
    [NSUserDefaults.standardUserDefaults setInteger:value forKey:key];
    DKInvalidatePreferences();
    [self.previewView setNeedsLayout];
    DKPublishInfoRefresh();
}

- (void)syncSliders {
    [self.xRow setValue:(CGFloat)DKAdjustValue(DKKeyPublishInsOffsetX)];
    [self.yRow setValue:(CGFloat)DKAdjustValue(DKKeyPublishInsOffsetY)];
    [self.scaleRow setValue:(CGFloat)DKAdjustValue(DKKeyPublishInsScale)];
    [self.opacityRow setValue:MIN(100.0, MAX(0.0, DKPrefFraction(DKKeyPublishInsOpacity, 100) * 100.0))];
}

- (void)resetAppearance {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    for (NSString *key in @[ DKKeyPublishInsOffsetX, DKKeyPublishInsOffsetY,
                             DKKeyPublishInsScale, DKKeyPublishInsOpacity ]) {
        [defaults removeObjectForKey:key];
    }
    DKInvalidatePreferences();
    [self syncSliders];
    [self.previewView setNeedsLayout];
    DKPublishInfoRefresh();
}

@end

#pragma mark - 编辑页

@interface DKPublishInsEditorController () <UITextFieldDelegate>
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UITextField *field;
@property (nonatomic, strong) UILabel *previewLabel;
@property (nonatomic, strong) UISegmentedControl *colorSegment;
@property (nonatomic, strong) UIStackView *colorDetailStack;
@property (nonatomic) DKPublishInsColorMode colorMode;
@property (nonatomic, copy) NSString *color1Hex;
@property (nonatomic, copy) NSString *color2Hex;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSString *> *partColors;
@property (nonatomic, strong) NSArray<NSDictionary<NSString *, NSString *> *> *quickTokens;
@property (nonatomic, copy) NSDictionary<NSString *, id> *snapshot;
@end

@implementation DKPublishInsEditorController

+ (void)presentFrom:(UIViewController *)presenter {
    if (!presenter) return;
    DKPublishInsEditorController *editor = [DKPublishInsEditorController new];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:editor];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    DKSettingsApplyAppearance(navigation, presenter);
    [presenter presentViewController:navigation animated:YES completion:nil];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"时间与属地";
    self.view.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"取消"
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self action:@selector(handleCancel)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"完成"
                                                                              style:UIBarButtonItemStyleDone
                                                                             target:self action:@selector(handleSave)];

    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    self.snapshot = [self captureSnapshot];
    NSString *stored = [defaults stringForKey:DKKeyPublishInsFormat];
    stored = [stored stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    self.quickTokens = DKPublishInsQuickTokens();
    NSInteger mode = [defaults integerForKey:DKKeyPublishInsColorMode];
    self.colorMode = (mode >= DKPublishInsColorModeDefault && mode <= DKPublishInsColorModePerPart)
        ? (DKPublishInsColorMode)mode : DKPublishInsColorModeDefault;
    self.color1Hex = DKColorHexNormalizeAlpha([defaults stringForKey:DKKeyPublishInsColor1]) ?: @"#FFFFFFFF";
    self.color2Hex = DKColorHexNormalizeAlpha([defaults stringForKey:DKKeyPublishInsColor2]) ?: @"#FFFFFFFF";
    self.partColors = [NSMutableDictionary dictionary];
    for (NSString *part in DKPublishInsColorParts()) {
        NSString *hex = DKColorHexNormalizeAlpha([defaults stringForKey:DKPublishInsPartColorKey(part)]);
        if (hex) self.partColors[part] = hex;
    }

    self.scrollView = [UIScrollView new];
    self.scrollView.alwaysBounceVertical = YES;
    self.scrollView.keyboardDismissMode = UIScrollViewKeyboardDismissModeInteractive;
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.scrollView];

    UIStackView *stack = [UIStackView new];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = 10.0;
    stack.alignment = UIStackViewAlignmentFill;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.scrollView addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [self.scrollView.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [self.scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [stack.topAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.topAnchor constant:16.0],
        [stack.leadingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.leadingAnchor constant:16.0],
        [stack.trailingAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.trailingAnchor constant:-16.0],
        [stack.bottomAnchor constraintEqualToAnchor:self.scrollView.contentLayoutGuide.bottomAnchor constant:-24.0],
        [stack.widthAnchor constraintEqualToAnchor:self.scrollView.frameLayoutGuide.widthAnchor constant:-32.0],
    ]];

    // 实时预览
    UILabel *previewHeader = DKPubEditorSectionLabel(@"实时预览");
    UIView *previewCard = [self buildPreviewCard];
    [stack addArrangedSubview:previewHeader];
    [stack setCustomSpacing:6.0 afterView:previewHeader];
    [stack addArrangedSubview:previewCard];
    [stack setCustomSpacing:18.0 afterView:previewCard];

    // 自定义格式
    UILabel *formatHeader = DKPubEditorSectionLabel(@"自定义格式（支持手动输入或点击下方元素组合）");
    UIView *formatCard = [self buildFormatCardWithText:(stored.length ? stored : DKPublishInsDefaultFormat)];
    [stack addArrangedSubview:formatHeader];
    [stack setCustomSpacing:6.0 afterView:formatHeader];
    [stack addArrangedSubview:formatCard];
    [stack setCustomSpacing:18.0 afterView:formatCard];

    // 快捷元素
    UILabel *quickHeader = DKPubEditorSectionLabel(@"快捷元素");
    UIView *quickCard = [self buildQuickCard];
    [stack addArrangedSubview:quickHeader];
    [stack setCustomSpacing:6.0 afterView:quickHeader];
    [stack addArrangedSubview:quickCard];
    [stack setCustomSpacing:18.0 afterView:quickCard];

    // 文字颜色
    UILabel *colorHeader = DKPubEditorSectionLabel(@"文字颜色");
    UIView *colorCard = [self buildColorCard];
    [stack addArrangedSubview:colorHeader];
    [stack setCustomSpacing:6.0 afterView:colorHeader];
    [stack addArrangedSubview:colorCard];
    [stack setCustomSpacing:18.0 afterView:colorCard];

    // 播放页实时调节
    UIButton *liveButton = [UIButton buttonWithType:UIButtonTypeCustom];
    [liveButton setTitle:@"播放页实时调节（位置 / 缩放 / 透明）" forState:UIControlStateNormal];
    [liveButton setTitleColor:UIColor.labelColor forState:UIControlStateNormal];
    liveButton.titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightSemibold];
    liveButton.backgroundColor = UIColor.secondarySystemGroupedBackgroundColor;
    liveButton.layer.cornerRadius = 14.0;
    if (@available(iOS 13.0, *)) liveButton.layer.cornerCurve = kCACornerCurveContinuous;
    [liveButton addTarget:self action:@selector(openLiveAdjust) forControlEvents:UIControlEventTouchUpInside];
    [liveButton.heightAnchor constraintEqualToConstant:50.0].active = YES;
    [stack addArrangedSubview:liveButton];

    [self rebuildColorDetail];
    [self updatePreview];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(keyboardChanged:)
                                               name:UIKeyboardWillChangeFrameNotification object:nil];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(keyboardWillHide:)
                                               name:UIKeyboardWillHideNotification object:nil];
}

- (void)dealloc {
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

#pragma mark 构建界面

- (UIView *)buildPreviewCard {
    UIView *card = [UIView new];
    card.backgroundColor = [UIColor colorWithWhite:0.10 alpha:1.0];
    card.layer.cornerRadius = 14.0;
    if (@available(iOS 13.0, *)) card.layer.cornerCurve = kCACornerCurveContinuous;

    UILabel *pill = [UILabel new];
    pill.text = @"预览";
    pill.textAlignment = NSTextAlignmentCenter;
    pill.font = [UIFont systemFontOfSize:11.0 weight:UIFontWeightSemibold];
    pill.textColor = [UIColor colorWithWhite:1.0 alpha:0.62];
    pill.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.14];
    pill.layer.cornerRadius = 6.0;
    pill.clipsToBounds = YES;
    pill.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:pill];

    self.previewLabel = [UILabel new];
    self.previewLabel.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightMedium];
    self.previewLabel.textColor = UIColor.whiteColor;
    self.previewLabel.numberOfLines = 2;
    self.previewLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    self.previewLabel.translatesAutoresizingMaskIntoConstraints = NO;
    [card addSubview:self.previewLabel];

    [NSLayoutConstraint activateConstraints:@[
        [card.heightAnchor constraintGreaterThanOrEqualToConstant:84.0],
        [pill.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:14.0],
        [pill.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        [pill.widthAnchor constraintEqualToConstant:42.0],
        [pill.heightAnchor constraintEqualToConstant:24.0],
        [self.previewLabel.leadingAnchor constraintEqualToAnchor:pill.trailingAnchor constant:12.0],
        [self.previewLabel.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-14.0],
        [self.previewLabel.centerYAnchor constraintEqualToAnchor:card.centerYAnchor],
        [self.previewLabel.topAnchor constraintGreaterThanOrEqualToAnchor:card.topAnchor constant:12.0],
        [self.previewLabel.bottomAnchor constraintLessThanOrEqualToAnchor:card.bottomAnchor constant:-12.0],
    ]];
    return card;
}

- (UIView *)buildFormatCardWithText:(NSString *)text {
    self.field = [UITextField new];
    self.field.text = text;
    self.field.placeholder = @"点击下方元素组合或直接输入";
    self.field.borderStyle = UITextBorderStyleNone;
    self.field.backgroundColor = UIColor.tertiarySystemFillColor;
    self.field.layer.cornerRadius = 10.0;
    if (@available(iOS 13.0, *)) self.field.layer.cornerCurve = kCACornerCurveContinuous;
    self.field.font = [UIFont monospacedSystemFontOfSize:15.0 weight:UIFontWeightRegular];
    self.field.textColor = UIColor.labelColor;
    self.field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.field.autocorrectionType = UITextAutocorrectionTypeNo;
    self.field.spellCheckingType = UITextSpellCheckingTypeNo;
    self.field.returnKeyType = UIReturnKeyDone;
    self.field.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.field.delegate = self;
    self.field.leftView = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, 12.0, 44.0)];
    self.field.leftViewMode = UITextFieldViewModeAlways;
    [self.field addTarget:self action:@selector(fieldChanged:) forControlEvents:UIControlEventEditingChanged];
    [self.field.heightAnchor constraintEqualToConstant:44.0].active = YES;

    UILabel *hint = DKPubEditorSectionLabel(@"yyyy 年 · yy 短年 · MM 月 · dd 日 · HH 时 · mm 分 · ss 秒 · {rel} 相对时间 · {ip} IP属地 · {city} 城市 · {region} 完整地区 · {weather} 天气");
    hint.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightRegular];

    UIStackView *content = [[UIStackView alloc] initWithArrangedSubviews:@[ self.field, hint ]];
    content.axis = UILayoutConstraintAxisVertical;
    content.spacing = 8.0;
    return DKPubEditorCard(content, nil);
}

- (UIView *)buildQuickCard {
    UIStackView *grid = [UIStackView new];
    grid.axis = UILayoutConstraintAxisVertical;
    grid.spacing = 6.0;
    grid.alignment = UIStackViewAlignmentFill;
    NSInteger count = (NSInteger)self.quickTokens.count;
    NSInteger columns = 5;
    for (NSInteger start = 0; start < count; start += columns) {
        UIStackView *row = [UIStackView new];
        row.axis = UILayoutConstraintAxisHorizontal;
        row.spacing = 6.0;
        row.distribution = UIStackViewDistributionFillEqually;
        row.alignment = UIStackViewAlignmentFill;
        for (NSInteger i = 0; i < columns; i++) {
            NSInteger index = start + i;
            if (index < count) {
                NSDictionary<NSString *, NSString *> *item = self.quickTokens[index];
                UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
                [button setTitle:item[@"title"] forState:UIControlStateNormal];
                button.titleLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
                [button setTitleColor:UIColor.labelColor forState:UIControlStateNormal];
                button.backgroundColor = UIColor.tertiarySystemFillColor;
                button.layer.cornerRadius = 9.0;
                if (@available(iOS 13.0, *)) button.layer.cornerCurve = kCACornerCurveContinuous;
                button.tag = index;
                [button addTarget:self action:@selector(tokenTapped:) forControlEvents:UIControlEventTouchUpInside];
                [button.heightAnchor constraintEqualToConstant:34.0].active = YES;
                [row addArrangedSubview:button];
            } else {
                UIView *placeholder = [UIView new];
                [placeholder.heightAnchor constraintEqualToConstant:34.0].active = YES;
                [row addArrangedSubview:placeholder];
            }
        }
        [grid addArrangedSubview:row];
    }
    return DKPubEditorCard(grid, nil);
}

- (UIView *)buildColorCard {
    self.colorSegment = [[UISegmentedControl alloc] initWithItems:@[ @"默认", @"纯色", @"双色渐变", @"分项配色" ]];
    self.colorSegment.selectedSegmentIndex = (NSInteger)self.colorMode;
    [self.colorSegment addTarget:self action:@selector(colorModeChanged:) forControlEvents:UIControlEventValueChanged];
    [self.colorSegment.heightAnchor constraintEqualToConstant:32.0].active = YES;

    self.colorDetailStack = [UIStackView new];
    self.colorDetailStack.axis = UILayoutConstraintAxisVertical;
    self.colorDetailStack.spacing = 8.0;
    self.colorDetailStack.alignment = UIStackViewAlignmentFill;

    UIStackView *content = [[UIStackView alloc] initWithArrangedSubviews:@[ self.colorSegment, self.colorDetailStack ]];
    content.axis = UILayoutConstraintAxisVertical;
    content.spacing = 10.0;
    return DKPubEditorCard(content, nil);
}

#pragma mark 颜色编辑

- (UIButton *)colorButtonWithTitle:(NSString *)title hex:(NSString *)hex tag:(NSInteger)tag action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:UIColor.labelColor forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightMedium];
    [button setImage:DKPubEditorSwatch(hex, 18.0) forState:UIControlStateNormal];
    button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    button.contentEdgeInsets = UIEdgeInsetsMake(0.0, 12.0, 0.0, 12.0);
    button.titleEdgeInsets = UIEdgeInsetsMake(0.0, 8.0, 0.0, -8.0);
    button.backgroundColor = UIColor.tertiarySystemFillColor;
    button.layer.cornerRadius = 10.0;
    if (@available(iOS 13.0, *)) button.layer.cornerCurve = kCACornerCurveContinuous;
    button.tag = tag;
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [button.heightAnchor constraintEqualToConstant:42.0].active = YES;
    return button;
}

- (void)rebuildColorDetail {
    for (UIView *view in [NSArray arrayWithArray:self.colorDetailStack.arrangedSubviews]) {
        [self.colorDetailStack removeArrangedSubview:view];
        [view removeFromSuperview];
    }
    if (self.colorMode == DKPublishInsColorModeDefault) {
        UILabel *hint = DKPubEditorSectionLabel(@"使用默认文字颜色：沿用「文字颜色」页面里时间 / 地区的改色设置；未启用改色时为页面默认白色。");
        hint.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightRegular];
        [self.colorDetailStack addArrangedSubview:hint];
    } else if (self.colorMode == DKPublishInsColorModeSolid) {
        UIButton *button = [self colorButtonWithTitle:[NSString stringWithFormat:@"文字颜色   %@", DKPubEditorShortHex(self.color1Hex)]
                                                  hex:self.color1Hex tag:1 action:@selector(colorButtonTapped:)];
        [self.colorDetailStack addArrangedSubview:button];
    } else if (self.colorMode == DKPublishInsColorModeGradient) {
        UIButton *start = [self colorButtonWithTitle:[NSString stringWithFormat:@"起始色   %@", DKPubEditorShortHex(self.color1Hex)]
                                                 hex:self.color1Hex tag:1 action:@selector(colorButtonTapped:)];
        UIButton *end = [self colorButtonWithTitle:[NSString stringWithFormat:@"结束色   %@", DKPubEditorShortHex(self.color2Hex)]
                                               hex:self.color2Hex tag:2 action:@selector(colorButtonTapped:)];
        [self.colorDetailStack addArrangedSubview:start];
        [self.colorDetailStack addArrangedSubview:end];
    } else {
        NSArray<NSString *> *parts = DKPublishInsColorParts();
        for (NSUInteger i = 0; i < parts.count; i += 2) {
            UIStackView *row = [UIStackView new];
            row.axis = UILayoutConstraintAxisHorizontal;
            row.spacing = 6.0;
            row.distribution = UIStackViewDistributionFillEqually;
            row.alignment = UIStackViewAlignmentFill;
            for (NSUInteger j = i; j < MIN(i + 2, parts.count); j++) {
                NSString *part = parts[j];
                NSString *hex = self.partColors[part];
                NSString *title = [NSString stringWithFormat:@"%@ · %@", DKPublishInsPartTitle(part),
                                   hex ? DKPubEditorShortHex(hex) : @"默认"];
                UIButton *button = [self colorButtonWithTitle:title hex:hex tag:(NSInteger)j action:@selector(partColorTapped:)];
                button.titleLabel.font = [UIFont systemFontOfSize:12.5 weight:UIFontWeightMedium];
                [row addArrangedSubview:button];
            }
            if (row.arrangedSubviews.count == 1) {
                UIView *placeholder = [UIView new];
                [placeholder.heightAnchor constraintEqualToConstant:42.0].active = YES;
                [row addArrangedSubview:placeholder];
            }
            [self.colorDetailStack addArrangedSubview:row];
        }
        UIButton *reset = [UIButton buttonWithType:UIButtonTypeCustom];
        [reset setTitle:@"恢复全部分项为默认颜色" forState:UIControlStateNormal];
        [reset setTitleColor:UIColor.systemRedColor forState:UIControlStateNormal];
        reset.titleLabel.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightMedium];
        reset.backgroundColor = UIColor.tertiarySystemFillColor;
        reset.layer.cornerRadius = 10.0;
        [reset addTarget:self action:@selector(resetPartColors) forControlEvents:UIControlEventTouchUpInside];
        [reset.heightAnchor constraintEqualToConstant:42.0].active = YES;
        [self.colorDetailStack addArrangedSubview:reset];
    }
}

- (void)colorModeChanged:(UISegmentedControl *)sender {
    NSInteger index = MAX(0, MIN(3, sender.selectedSegmentIndex));
    self.colorMode = (DKPublishInsColorMode)index;
    [self rebuildColorDetail];
    [self updatePreview];
}

- (void)colorButtonTapped:(UIButton *)sender {
    BOOL second = sender.tag == 2;
    BOOL gradient = self.colorMode == DKPublishInsColorModeGradient;
    NSString *title = gradient ? (second ? @"选择渐变结束色" : @"选择渐变起始色") : @"选择文字颜色";
    NSString *current = second ? self.color2Hex : self.color1Hex;
    __weak typeof(self) weakSelf = self;
    DKSettingsPresentSystemColorPicker(self, title, current, YES, ^(NSString *hex) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        NSString *canonical = DKColorHexNormalizeAlpha(hex);
        if (!canonical) return;
        if (second) self.color2Hex = canonical;
        else self.color1Hex = canonical;
        [self rebuildColorDetail];
        [self updatePreview];
    });
}

- (void)partColorTapped:(UIButton *)sender {
    NSArray<NSString *> *parts = DKPublishInsColorParts();
    if (sender.tag < 0 || sender.tag >= (NSInteger)parts.count) return;
    NSString *part = parts[sender.tag];
    NSString *current = self.partColors[part] ?: @"#FFFFFFFF";
    NSString *title = [NSString stringWithFormat:@"选择「%@」颜色", DKPublishInsPartTitle(part)];
    __weak typeof(self) weakSelf = self;
    DKSettingsPresentSystemColorPicker(self, title, current, YES, ^(NSString *hex) {
        __strong typeof(weakSelf) self = weakSelf;
        if (!self) return;
        NSString *canonical = DKColorHexNormalizeAlpha(hex);
        if (!canonical) return;
        self.partColors[part] = canonical;
        [self rebuildColorDetail];
        [self updatePreview];
    });
}

- (void)resetPartColors {
    [self.partColors removeAllObjects];
    [self rebuildColorDetail];
    [self updatePreview];
}

#pragma mark 格式与预览

- (DKPublishInsStyle *)draftStyle {
    DKPublishInsStyle *style = [DKPublishInsStyle new];
    NSString *text = [self.field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    style.format = text.length ? text : DKPublishInsDefaultFormat;
    style.colorMode = self.colorMode;
    style.color1 = self.color1Hex;
    style.color2 = self.color2Hex;
    style.partColors = [self.partColors copy];
    return style;
}

- (void)updatePreview {
    if (!self.previewLabel) return;
    DKPublishInsStyle *style = [self draftStyle];
    BOOL timeOn = DKPrefBool(DKKeyPublishTimeEnabled);
    BOOL locationOn = DKPrefBool(DKKeyPublishLocationEnabled);
    UIFont *font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightMedium];
    NSAttributedString *text = nil;
    if (timeOn || locationOn) {
        text = DKPublishInsRenderPreview(style, timeOn, locationOn, font, UIColor.whiteColor, UIScreen.mainScreen.scale);
    }
    if (!text.length) {
        text = [[NSAttributedString alloc] initWithString:@"（预览为空，请检查格式与显示开关）" attributes:@{
            NSFontAttributeName: [UIFont systemFontOfSize:13.0 weight:UIFontWeightRegular],
            NSForegroundColorAttributeName: [UIColor colorWithWhite:1.0 alpha:0.5],
        }];
    }
    self.previewLabel.attributedText = text;
}

- (void)fieldChanged:(UITextField *)field {
    [self updatePreview];
}

- (void)tokenTapped:(UIButton *)sender {
    if (sender.tag < 0 || sender.tag >= (NSInteger)self.quickTokens.count) return;
    NSString *token = self.quickTokens[sender.tag][@"token"] ?: @"";
    NSString *text = self.field.text ?: @"";
    if ([token isEqualToString:@"__CLR__"]) {
        text = @"";
    } else if ([token isEqualToString:@"__BS__"]) {
        text = DKPubEditorBackspace(text);
    } else {
        text = [text stringByAppendingString:token];
    }
    self.field.text = text;
    [self updatePreview];
}

#pragma mark 键盘

- (void)keyboardChanged:(NSNotification *)note {
    NSDictionary *info = note.userInfo;
    CGRect endFrame = [info[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGRect local = [self.view convertRect:endFrame fromView:nil];
    CGFloat overlap = MAX(0.0, CGRectGetMaxY(self.view.bounds) - CGRectGetMinY(local));
    UIEdgeInsets inset = self.scrollView.contentInset;
    inset.bottom = overlap + 16.0;
    self.scrollView.contentInset = inset;
    self.scrollView.verticalScrollIndicatorInsets = inset;
    if (self.field && self.field.isFirstResponder) {
        [self.scrollView scrollRectToVisible:[self.field convertRect:self.field.bounds toView:self.scrollView] animated:YES];
    }
}

- (void)keyboardWillHide:(NSNotification *)__unused note {
    UIEdgeInsets inset = self.scrollView.contentInset;
    inset.bottom = 0.0;
    self.scrollView.contentInset = inset;
    self.scrollView.verticalScrollIndicatorInsets = inset;
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

#pragma mark 保存 / 取消

- (NSDictionary<NSString *, id> *)captureSnapshot {
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSMutableArray<NSString *> *keys = [NSMutableArray arrayWithObjects:
        DKKeyPublishInsFormat, DKKeyPublishInsColorMode, DKKeyPublishInsColor1, DKKeyPublishInsColor2,
        DKKeyPublishInsOffsetX, DKKeyPublishInsOffsetY, DKKeyPublishInsScale, DKKeyPublishInsOpacity, nil];
    for (NSString *part in DKPublishInsColorParts()) [keys addObject:DKPublishInsPartColorKey(part)];
    NSMutableDictionary<NSString *, id> *snapshot = [NSMutableDictionary dictionary];
    for (NSString *key in keys) {
        id value = [defaults objectForKey:key];
        snapshot[key] = value ?: NSNull.null;
    }
    return snapshot;
}

- (void)restoreSnapshot {
    if (!self.snapshot) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    for (NSString *key in self.snapshot) {
        id value = self.snapshot[key];
        if (value == NSNull.null) [defaults removeObjectForKey:key];
        else [defaults setObject:value forKey:key];
    }
}

- (void)handleSave {
    [self.view endEditing:YES];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSString *text = [self.field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (text.length) [defaults setObject:text forKey:DKKeyPublishInsFormat];
    else [defaults removeObjectForKey:DKKeyPublishInsFormat];
    [defaults setInteger:(NSInteger)self.colorMode forKey:DKKeyPublishInsColorMode];
    [defaults setObject:(self.color1Hex ?: @"#FFFFFFFF") forKey:DKKeyPublishInsColor1];
    [defaults setObject:(self.color2Hex ?: @"#FFFFFFFF") forKey:DKKeyPublishInsColor2];
    for (NSString *part in DKPublishInsColorParts()) {
        NSString *key = DKPublishInsPartColorKey(part);
        NSString *hex = self.partColors[part];
        if (hex.length) [defaults setObject:hex forKey:key];
        else [defaults removeObjectForKey:key];
    }
    DKInvalidatePreferences();
    DKPublishInfoRefresh();
    DKSettingsReloadCurrentPage();
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)handleCancel {
    [self.view endEditing:YES];
    [self restoreSnapshot];
    DKInvalidatePreferences();
    DKPublishInfoRefresh();
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (void)openLiveAdjust {
    [self.view endEditing:YES];
    DKPublishInsLiveAdjustController *panel = [[DKPublishInsLiveAdjustController alloc] initWithStyle:[self draftStyle]];
    if (self.navigationController) [self.navigationController pushViewController:panel animated:YES];
    else [self presentViewController:panel animated:YES completion:nil];
}

@end
