//
//  DKOpacitySliderSheet.m
//  DYKiller
//
//  0–100 透明度调节底部面板：标尺滑块 + 加减步进 + 数字精确输入 + 重置 + 应用。
//  样式参考 dyyytest 的 DISettingsSliderSheet / DIInsRulerSlider。
//

#import "DKOpacitySliderSheet.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

@interface DKRulerSliderControl : UIControl
@property (nonatomic, assign) NSInteger minValue;
@property (nonatomic, assign) NSInteger maxValue;
@property (nonatomic, assign) NSInteger value;
@property (nonatomic, copy) void (^onValueChanged)(NSInteger value);
@property (nonatomic, strong) UIColor *activeColor;
@property (nonatomic, strong) UIColor *inactiveColor;
@property (nonatomic, strong) UIColor *trackBackgroundColor;
@end

@implementation DKRulerSliderControl {
    NSMutableArray<UIView *> *_tickViews;
    UIView *_trackBg;
    UIView *_trackFill;
    UIView *_knob;
    UISelectionFeedbackGenerator *_haptic;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.clearColor;
        self.multipleTouchEnabled = NO;
        self.exclusiveTouch = YES;
        _haptic = [[UISelectionFeedbackGenerator alloc] init];
        _tickViews = [NSMutableArray array];
        for (NSInteger i = 0; i < 26; i++) {
            UIView *tick = [[UIView alloc] initWithFrame:CGRectZero];
            tick.userInteractionEnabled = NO;
            tick.layer.cornerRadius = 0.75;
            [_tickViews addObject:tick];
            [self addSubview:tick];
        }
        _trackBg = [[UIView alloc] initWithFrame:CGRectZero];
        _trackBg.userInteractionEnabled = NO;
        _trackBg.layer.cornerRadius = 2.0;
        [self addSubview:_trackBg];
        _trackFill = [[UIView alloc] initWithFrame:CGRectZero];
        _trackFill.userInteractionEnabled = NO;
        _trackFill.layer.cornerRadius = 2.0;
        [self addSubview:_trackFill];
        _knob = [[UIView alloc] initWithFrame:CGRectZero];
        _knob.userInteractionEnabled = NO;
        _knob.backgroundColor = UIColor.whiteColor;
        _knob.layer.cornerRadius = 15.0;
        _knob.layer.shadowColor = UIColor.blackColor.CGColor;
        _knob.layer.shadowOpacity = 0.28;
        _knob.layer.shadowRadius = 6.0;
        _knob.layer.shadowOffset = CGSizeMake(0.0, 2.0);
        [self addSubview:_knob];
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = UIAccessibilityTraitAdjustable;
    }
    return self;
}

- (void)setMinValue:(NSInteger)minValue {
    _minValue = minValue;
    [self setNeedsLayout];
}

- (void)setMaxValue:(NSInteger)maxValue {
    _maxValue = maxValue;
    [self setNeedsLayout];
}

- (void)setValue:(NSInteger)value {
    NSInteger clamped = MIN(self.maxValue, MAX(self.minValue, value));
    if (_value == clamped) return;
    _value = clamped;
    [self setNeedsLayout];
}

- (CGFloat)dk_ratio {
    if (self.maxValue <= self.minValue) return 0.0;
    double r = (double)(self.value - self.minValue) / (double)(self.maxValue - self.minValue);
    return (CGFloat)MIN(1.0, MAX(0.0, r));
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat inset = 28.0;
    CGFloat trackW = MAX(1.0, w - inset * 2.0);
    CGFloat ratio = [self dk_ratio];
    NSUInteger n = _tickViews.count;
    CGFloat ticksY = 1.0;
    for (NSUInteger i = 0; i < n; i++) {
        UIView *tick = _tickViews[i];
        CGFloat p = n > 1 ? (CGFloat)i / (CGFloat)(n - 1) : 0.0;
        BOOL major = (i % 5 == 0);
        CGFloat tickW = major ? 2.0 : 1.5;
        CGFloat tickH = major ? 16.0 : 8.0;
        CGFloat x = inset + trackW * p;
        tick.frame = CGRectMake(round(x - tickW * 0.5), ticksY + (16.0 - tickH), tickW, tickH);
        tick.backgroundColor = (p <= ratio + 0.0001) ? self.activeColor : self.inactiveColor;
    }
    CGFloat trackH = 4.0;
    CGFloat trackY = 34.0;
    _trackBg.frame = CGRectMake(inset, trackY, trackW, trackH);
    _trackBg.backgroundColor = self.trackBackgroundColor;
    _trackFill.frame = CGRectMake(inset, trackY, trackW * ratio, trackH);
    _trackFill.backgroundColor = self.activeColor;
    CGFloat knobSize = 30.0;
    _knob.frame = CGRectMake(inset + trackW * ratio - knobSize * 0.5,
                             trackY + trackH * 0.5 - knobSize * 0.5, knobSize, knobSize);
    _knob.layer.cornerRadius = knobSize * 0.5;
}

- (void)dk_updateForPoint:(CGPoint)point notify:(BOOL)notify {
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat inset = 28.0;
    CGFloat trackW = MAX(1.0, w - inset * 2.0);
    CGFloat ratio = MIN(1.0, MAX(0.0, (point.x - inset) / trackW));
    NSInteger next = (NSInteger)lround((double)self.minValue + ratio * (double)(self.maxValue - self.minValue));
    next = MIN(self.maxValue, MAX(self.minValue, next));
    if (next == _value) return;
    _value = next;
    [_haptic selectionChanged];
    [self setNeedsLayout];
    if (notify && self.onValueChanged) self.onValueChanged(next);
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesBegan:touches withEvent:event];
    UITouch *touch = touches.anyObject;
    if (!touch) return;
    [_haptic prepare];
    [self dk_updateForPoint:[touch locationInView:self] notify:YES];
}

- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesMoved:touches withEvent:event];
    UITouch *touch = touches.anyObject;
    if (!touch) return;
    [self dk_updateForPoint:[touch locationInView:self] notify:YES];
}

- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesEnded:touches withEvent:event];
}

- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [super touchesCancelled:touches withEvent:event];
}

- (BOOL)accessibilityIncrement {
    if (self.value >= self.maxValue) return NO;
    NSInteger next = self.value + 1;
    _value = next;
    [self setNeedsLayout];
    if (self.onValueChanged) self.onValueChanged(next);
    return YES;
}

- (BOOL)accessibilityDecrement {
    if (self.value <= self.minValue) return NO;
    NSInteger next = self.value - 1;
    _value = next;
    [self setNeedsLayout];
    if (self.onValueChanged) self.onValueChanged(next);
    return YES;
}

@end

@interface DKOpacitySliderSheet ()
@property (nonatomic, copy) NSString *sheetTitle;
@property (nonatomic, assign) NSInteger minVal;
@property (nonatomic, assign) NSInteger maxVal;
@property (nonatomic, assign) NSInteger defaultVal;
@property (nonatomic, assign) NSInteger currentVal;
@property (nonatomic, copy) void (^liveChange)(NSInteger value);
@property (nonatomic, copy) void (^applyBlock)(NSInteger value);
@property (nonatomic, assign) BOOL finished;
@property (nonatomic, strong) UIView *dimView;
@property (nonatomic, strong) UIView *panelView;
@property (nonatomic, strong) UIView *handleBar;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, strong) UILabel *minLabel;
@property (nonatomic, strong) UILabel *maxLabel;
@property (nonatomic, strong) UIButton *resetButton;
@property (nonatomic, strong) UIButton *minusButton;
@property (nonatomic, strong) UIButton *plusButton;
@property (nonatomic, strong) UIButton *valueButton;
@property (nonatomic, strong) UIButton *applyButton;
@property (nonatomic, strong) DKRulerSliderControl *ruler;
@end

@implementation DKOpacitySliderSheet

- (instancetype)initWithTitle:(NSString *)title
                     minValue:(NSInteger)minValue
                     maxValue:(NSInteger)maxValue
                 defaultValue:(NSInteger)defaultValue
                 currentValue:(NSInteger)currentValue
                   liveChange:(void (^)(NSInteger value))liveChange
                      onApply:(void (^)(NSInteger value))onApply {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _sheetTitle = [title copy] ?: @"";
        _minVal = minValue;
        _maxVal = MAX(minValue, maxValue);
        _defaultVal = MIN(_maxVal, MAX(_minVal, defaultValue));
        _currentVal = MIN(_maxVal, MAX(_minVal, currentValue));
        _liveChange = [liveChange copy];
        _applyBlock = [onApply copy];
        self.modalPresentationStyle = UIModalPresentationOverFullScreen;
        self.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    }
    return self;
}

- (BOOL)dk_isLight {
    UIUserInterfaceStyle style = self.overrideUserInterfaceStyle;
    if (style == UIUserInterfaceStyleUnspecified) style = self.traitCollection.userInterfaceStyle;
    return style == UIUserInterfaceStyleLight;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.clearColor;
    [self dk_buildViews];
    [self dk_applyTheme];
    [self dk_updateValue:self.currentVal notify:NO];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (previousTraitCollection.userInterfaceStyle != self.traitCollection.userInterfaceStyle) {
        [self dk_applyTheme];
    }
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    return UIStatusBarStyleLightContent;
}

- (void)dk_buildViews {
    self.dimView = [[UIView alloc] initWithFrame:CGRectZero];
    self.dimView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.58];
    [self.view addSubview:self.dimView];
    UITapGestureRecognizer *dimTap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(dk_dimTapped)];
    [self.dimView addGestureRecognizer:dimTap];

    self.panelView = [[UIView alloc] initWithFrame:CGRectZero];
    self.panelView.layer.cornerRadius = 36.0;
    self.panelView.layer.cornerCurve = kCACornerCurveContinuous;
    self.panelView.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    self.panelView.clipsToBounds = YES;
    [self.view addSubview:self.panelView];

    self.handleBar = [[UIView alloc] initWithFrame:CGRectZero];
    self.handleBar.layer.cornerRadius = 2.5;
    [self.panelView addSubview:self.handleBar];

    self.titleLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.titleLabel.text = self.sheetTitle;
    self.titleLabel.font = [UIFont systemFontOfSize:20.0 weight:UIFontWeightBold];
    self.titleLabel.textAlignment = NSTextAlignmentCenter;
    self.titleLabel.adjustsFontSizeToFitWidth = YES;
    self.titleLabel.minimumScaleFactor = 0.72;
    [self.panelView addSubview:self.titleLabel];

    self.resetButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.resetButton.layer.cornerRadius = 16.0;
    self.resetButton.layer.cornerCurve = kCACornerCurveContinuous;
    self.resetButton.titleLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightMedium];
    [self.resetButton setTitle:@"重置" forState:UIControlStateNormal];
    [self.resetButton addTarget:self action:@selector(dk_resetTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.panelView addSubview:self.resetButton];

    self.minusButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.minusButton.layer.cornerRadius = 23.0;
    self.minusButton.layer.cornerCurve = kCACornerCurveContinuous;
    UIImageSymbolConfiguration *minusCfg = [UIImageSymbolConfiguration configurationWithPointSize:21.0 weight:UIImageSymbolWeightBold];
    [self.minusButton setImage:[UIImage systemImageNamed:@"minus" withConfiguration:minusCfg] forState:UIControlStateNormal];
    self.minusButton.imageView.contentMode = UIViewContentModeCenter;
    [self.minusButton addTarget:self action:@selector(dk_minusTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.panelView addSubview:self.minusButton];

    self.plusButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.plusButton.layer.cornerRadius = 23.0;
    self.plusButton.layer.cornerCurve = kCACornerCurveContinuous;
    UIImageSymbolConfiguration *plusCfg = [UIImageSymbolConfiguration configurationWithPointSize:21.0 weight:UIImageSymbolWeightBold];
    [self.plusButton setImage:[UIImage systemImageNamed:@"plus" withConfiguration:plusCfg] forState:UIControlStateNormal];
    self.plusButton.imageView.contentMode = UIViewContentModeCenter;
    [self.plusButton addTarget:self action:@selector(dk_plusTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.panelView addSubview:self.plusButton];

    self.valueButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.valueButton.layer.cornerRadius = 25.0;
    self.valueButton.layer.cornerCurve = kCACornerCurveContinuous;
    self.valueButton.titleLabel.font = [UIFont systemFontOfSize:31.0 weight:UIFontWeightBold];
    [self.valueButton addTarget:self action:@selector(dk_valueTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.panelView addSubview:self.valueButton];

    self.hintLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.hintLabel.text = @"拖动标尺或轻点数字精确输入";
    self.hintLabel.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightRegular];
    self.hintLabel.textAlignment = NSTextAlignmentCenter;
    [self.panelView addSubview:self.hintLabel];

    self.ruler = [[DKRulerSliderControl alloc] initWithFrame:CGRectZero];
    self.ruler.minValue = self.minVal;
    self.ruler.maxValue = self.maxVal;
    __weak DKOpacitySliderSheet *weakSelf = self;
    self.ruler.onValueChanged = ^(NSInteger value) {
        [weakSelf dk_updateValue:value notify:YES];
    };
    [self.panelView addSubview:self.ruler];

    self.minLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.minLabel.text = [NSString stringWithFormat:@"%ld%%", (long)self.minVal];
    self.minLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightMedium];
    [self.panelView addSubview:self.minLabel];

    self.maxLabel = [[UILabel alloc] initWithFrame:CGRectZero];
    self.maxLabel.text = [NSString stringWithFormat:@"%ld%%", (long)self.maxVal];
    self.maxLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightMedium];
    self.maxLabel.textAlignment = NSTextAlignmentRight;
    [self.panelView addSubview:self.maxLabel];

    self.applyButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.applyButton.layer.cornerRadius = 25.0;
    self.applyButton.layer.cornerCurve = kCACornerCurveContinuous;
    self.applyButton.titleLabel.font = [UIFont systemFontOfSize:18.5 weight:UIFontWeightSemibold];
    [self.applyButton setTitle:@"应用" forState:UIControlStateNormal];
    [self.applyButton addTarget:self action:@selector(dk_applyTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.panelView addSubview:self.applyButton];
}

- (void)dk_applyTheme {
    BOOL light = [self dk_isLight];
    UIColor *panel = light ? [UIColor colorWithWhite:0.965 alpha:1.0] : [UIColor colorWithWhite:0.086 alpha:1.0];
    UIColor *pill = light ? [UIColor colorWithWhite:0.90 alpha:1.0] : [UIColor colorWithWhite:0.172 alpha:1.0];
    UIColor *primary = light ? [UIColor colorWithWhite:0.08 alpha:1.0] : UIColor.whiteColor;
    UIColor *secondary = light ? [UIColor colorWithWhite:0.42 alpha:1.0] : [UIColor colorWithWhite:0.58 alpha:1.0];
    UIColor *handle = light ? [UIColor colorWithWhite:0.78 alpha:1.0] : [UIColor colorWithWhite:0.29 alpha:1.0];
    self.panelView.backgroundColor = panel;
    self.handleBar.backgroundColor = handle;
    self.titleLabel.textColor = primary;
    self.hintLabel.textColor = secondary;
    self.minLabel.textColor = secondary;
    self.maxLabel.textColor = secondary;
    self.resetButton.backgroundColor = pill;
    [self.resetButton setTitleColor:secondary forState:UIControlStateNormal];
    self.minusButton.backgroundColor = pill;
    self.minusButton.tintColor = primary;
    self.plusButton.backgroundColor = pill;
    self.plusButton.tintColor = primary;
    self.valueButton.backgroundColor = pill;
    [self.valueButton setTitleColor:primary forState:UIControlStateNormal];
    self.applyButton.backgroundColor = light ? [UIColor colorWithWhite:0.08 alpha:1.0] : UIColor.whiteColor;
    [self.applyButton setTitleColor:light ? UIColor.whiteColor : [UIColor colorWithWhite:0.06 alpha:1.0] forState:UIControlStateNormal];
    self.ruler.activeColor = primary;
    self.ruler.inactiveColor = light ? [UIColor colorWithWhite:0.76 alpha:1.0] : [UIColor colorWithWhite:0.24 alpha:1.0];
    self.ruler.trackBackgroundColor = light ? [UIColor colorWithWhite:0.86 alpha:1.0] : [UIColor colorWithWhite:0.22 alpha:1.0];
    [self.ruler setNeedsLayout];
    [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = CGRectGetWidth(self.view.bounds);
    CGFloat h = CGRectGetHeight(self.view.bounds);
    self.dimView.frame = self.view.bounds;
    CGFloat safeBottom = self.view.safeAreaInsets.bottom;
    CGFloat panelH = 306.0 + safeBottom;
    self.panelView.frame = CGRectMake(0.0, h - panelH, w, panelH);
    self.handleBar.frame = CGRectMake(round((w - 36.0) * 0.5), 8.0, 36.0, 5.0);
    CGFloat resetW = 58.0;
    self.resetButton.frame = CGRectMake(w - 20.0 - resetW, 30.0, resetW, 32.0);
    self.titleLabel.frame = CGRectMake(72.0, 32.0, MAX(80.0, w - 144.0), 28.0);
    CGFloat rowY = 72.0;
    CGFloat circle = 46.0;
    self.minusButton.frame = CGRectMake(24.0, rowY, circle, circle);
    self.plusButton.frame = CGRectMake(w - 24.0 - circle, rowY, circle, circle);
    CGFloat pillW = MIN(156.0, MAX(112.0, w - 2.0 * (24.0 + circle + 18.0)));
    self.valueButton.frame = CGRectMake(round((w - pillW) * 0.5), 70.0, pillW, 50.0);
    self.hintLabel.frame = CGRectMake(20.0, 130.0, w - 40.0, 18.0);
    self.ruler.frame = CGRectMake(0.0, 154.0, w, 56.0);
    self.minLabel.frame = CGRectMake(28.0, 212.0, 80.0, 18.0);
    self.maxLabel.frame = CGRectMake(w - 28.0 - 80.0, 212.0, 80.0, 18.0);
    self.applyButton.frame = CGRectMake(20.0, 244.0, w - 40.0, 50.0);
}

- (void)dk_updateValue:(NSInteger)value notify:(BOOL)notify {
    value = MIN(self.maxVal, MAX(self.minVal, value));
    self.currentVal = value;
    self.ruler.value = value;
    [self.valueButton setTitle:[NSString stringWithFormat:@"%ld%%", (long)value] forState:UIControlStateNormal];
    if (notify && self.liveChange) self.liveChange(value);
}

- (void)dk_minusTapped {
    if (self.currentVal <= self.minVal) return;
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    [self dk_updateValue:self.currentVal - 1 notify:YES];
}

- (void)dk_plusTapped {
    if (self.currentVal >= self.maxVal) return;
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight] impactOccurred];
    [self dk_updateValue:self.currentVal + 1 notify:YES];
}

- (void)dk_resetTapped {
    [[[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleMedium] impactOccurred];
    [self dk_updateValue:self.defaultVal notify:YES];
}

- (void)dk_valueTapped {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"精确输入"
                                                                   message:[NSString stringWithFormat:@"请输入 %ld–%ld 之间的数值", (long)self.minVal, (long)self.maxVal]
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.keyboardType = UIKeyboardTypeNumberPad;
        textField.textAlignment = NSTextAlignmentCenter;
        textField.font = [UIFont systemFontOfSize:20.0 weight:UIFontWeightSemibold];
        textField.text = [NSString stringWithFormat:@"%ld", (long)self.currentVal];
        textField.clearButtonMode = UITextFieldViewModeWhileEditing;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak UIAlertController *weakAlert = alert;
    __weak DKOpacitySliderSheet *weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        UITextField *field = weakAlert.textFields.firstObject;
        if (!field) return;
        NSString *trimmed = [field.text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceCharacterSet];
        if (trimmed.length == 0) return;
        NSInteger v = trimmed.integerValue;
        [weakSelf dk_updateValue:v notify:YES];
    }]];
    alert.overrideUserInterfaceStyle = self.overrideUserInterfaceStyle;
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)dk_dimTapped {
    [self dk_finishWithApply:YES];
}

- (void)dk_applyTapped {
    [self dk_finishWithApply:YES];
}

- (void)dk_finishWithApply:(BOOL)apply {
    if (self.finished) return;
    self.finished = YES;
    NSInteger value = self.currentVal;
    void (^block)(NSInteger) = self.applyBlock;
    self.applyBlock = nil;
    self.liveChange = nil;
    if (apply && block) block(value);
    [self dismissViewControllerAnimated:YES completion:nil];
}

@end
