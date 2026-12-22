//
//  DKVeilRootViewController.m
//  DYveil 设置一级页：浅色/深色极简卡片风格，按功能分区展示子页入口。
//

#import "DKSettingsInternal.h"
#import "DKSettingsLayout.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DKSearchIndex.h"
#import "DKSearchReveal.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static char kDKVeilPageKey;
static char kDKVeilItemKey;
static char kDKVeilLinkKey;

#pragma mark - 配色与图标

static UIColor *DKVeilDynamicColor(uint32_t lightHex, uint32_t darkHex, CGFloat alpha) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
        uint32_t hex = trait.userInterfaceStyle == UIUserInterfaceStyleDark ? darkHex : lightHex;
        return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0
                               green:((hex >> 8) & 0xFF) / 255.0
                                blue:(hex & 0xFF) / 255.0 alpha:alpha];
    }];
}

static UIColor *DKVeilCanvasColor(void)    { return DKVeilDynamicColor(0xF4F4F6, 0x000000, 1.0); }
static UIColor *DKVeilCardColor(void)      { return DKVeilDynamicColor(0xFFFFFF, 0x141416, 1.0); }
static UIColor *DKVeilTextColor(void)      { return DKVeilDynamicColor(0x111113, 0xF5F5F7, 1.0); }
static UIColor *DKVeilSecondaryColor(void) { return DKVeilDynamicColor(0x6E6E73, 0x8E8E93, 1.0); }
static UIColor *DKVeilBorderColor(void)    { return DKVeilDynamicColor(0x000000, 0xFFFFFF, 0.08); }
static UIColor *DKVeilPillColor(void)      { return DKVeilDynamicColor(0x000000, 0xFFFFFF, 0.06); }

static NSString *DKVeilSymbolForTitle(NSString *title, NSString *iconName) {
    static NSDictionary<NSString *, NSString *> *map;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = @{
            @"Instagram 风格": @"camera",
            @"液态玻璃": @"drop",
            @"播放页外观": @"slider.horizontal.3",
            @"底栏与 Dock": @"dock.rectangle",
            @"界面精简": @"eye.slash",
            @"消息页美化": @"message",
            @"聊天时间标签": @"clock",
            @"播放与画质": @"play.rectangle",
            @"内容过滤": @"line.3.horizontal.decrease.circle",
            @"手势与交互": @"hand.tap",
            @"直播信息": @"dot.radiowaves.left.and.right",
            @"媒体保存": @"arrow.down.to.line",
            @"数据与工具": @"archivebox",
            @"版本信息": @"info.circle",
            @"作者信息": @"person.crop.circle",
        };
    });
    NSString *symbol = map[title];
    if (symbol.length) return symbol;
    if ([iconName containsString:@"clock"]) return @"clock";
    if ([iconName containsString:@"magic"]) return @"sparkles";
    if ([iconName containsString:@"eye"]) return @"eye.slash";
    if ([iconName containsString:@"msg"]) return @"message";
    if ([iconName containsString:@"video"]) return @"play.rectangle";
    if ([iconName containsString:@"user"] || [iconName containsString:@"person"]) return @"person.crop.circle";
    return @"circle";
}

static UIImage *DKVeilSymbolImage(NSString *symbol) {
    UIImageSymbolConfiguration *config =
        [UIImageSymbolConfiguration configurationWithPointSize:18.0 weight:UIImageSymbolWeightRegular];
    UIImage *image = [UIImage systemImageNamed:symbol withConfiguration:config];
    if (!image) {
        image = [UIImage systemImageNamed:@"circle" withConfiguration:config];
    }
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

#pragma mark - 行视图

// 圆头圆角箭头，颜色与标题文字一致。
@interface DKVeilChevronView : UIView
@end

@implementation DKVeilChevronView

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.clearColor;
    self.userInteractionEnabled = NO;
    self.contentMode = UIViewContentModeRedraw;
    return self;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    UIColor *ink = [DKVeilTextColor() resolvedColorWithTraitCollection:self.traitCollection];
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(1.8, 2.1)];
    [path addLineToPoint:CGPointMake(7.0, 7.5)];
    [path addLineToPoint:CGPointMake(1.8, 12.9)];
    path.lineWidth = 2.4;
    path.lineCapStyle = kCGLineCapRound;
    path.lineJoinStyle = kCGLineJoinRound;
    [ink setStroke];
    [path stroke];
}

@end

static void DKVeilHaptic(void) {
    UIImpactFeedbackGenerator *gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [gen prepare];
    [gen impactOccurred];
}

@interface DKVeilRootRowView : UIControl
@property (nonatomic, copy) NSString *title;
@property (nonatomic, copy) NSString *symbol;
@property (nonatomic, copy) NSString *detail;
@property (nonatomic, assign) BOOL activeDetail;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) DKVeilChevronView *chevronView;
@property (nonatomic, strong) UIView *separator;
@end

@implementation DKVeilRootRowView

- (instancetype)initWithTitle:(NSString *)title symbol:(NSString *)symbol
                       detail:(NSString *)detail activeDetail:(BOOL)activeDetail {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _title = [title copy];
    _symbol = [symbol copy];
    _detail = [detail copy];
    _activeDetail = activeDetail;
    self.backgroundColor = UIColor.clearColor;

    _iconView = [[UIImageView alloc] initWithImage:DKVeilSymbolImage(symbol)];
    _iconView.contentMode = UIViewContentModeCenter;
    _iconView.tintColor = DKVeilTextColor();
    [self addSubview:_iconView];

    _titleLabel = [[UILabel alloc] init];
    _titleLabel.text = title;
    _titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
    _titleLabel.textColor = DKVeilTextColor();
    _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self addSubview:_titleLabel];

    if (detail.length) {
        _detailLabel = [[UILabel alloc] init];
        _detailLabel.text = detail;
        _detailLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightSemibold];
        _detailLabel.textAlignment = NSTextAlignmentCenter;
        _detailLabel.textColor = activeDetail ? DKVeilCanvasColor() : DKVeilSecondaryColor();
        _detailLabel.backgroundColor = activeDetail ? DKVeilTextColor() : DKVeilPillColor();
        _detailLabel.layer.cornerRadius = 11.0;
        if (@available(iOS 13.0, *)) _detailLabel.layer.cornerCurve = kCACornerCurveContinuous;
        _detailLabel.clipsToBounds = YES;
        [self addSubview:_detailLabel];
    }

    _chevronView = [[DKVeilChevronView alloc] init];
    [self addSubview:_chevronView];

    _separator = [[UIView alloc] init];
    _separator.backgroundColor = DKVeilBorderColor();
    [self addSubview:_separator];
    return self;
}

- (void)setLastRow:(BOOL)lastRow {
    _separator.hidden = lastRow;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds), h = CGRectGetHeight(self.bounds);
    _iconView.frame = CGRectMake(14.0, (h - 30.0) * 0.5, 30.0, 30.0);
    CGFloat right = w - 14.0;
    _chevronView.frame = CGRectMake(right - 10.0, (h - 17.0) * 0.5, 10.0, 17.0);
    CGFloat titleMaxX = right - 10.0 - 6.0;
    if (_detailLabel) {
        CGSize fit = [_detailLabel sizeThatFits:CGSizeMake(CGFLOAT_MAX, 22.0)];
        CGFloat pillW = MAX(30.0, ceil(fit.width) + 18.0);
        _detailLabel.frame = CGRectMake(CGRectGetMinX(_chevronView.frame) - 8.0 - pillW, (h - 22.0) * 0.5, pillW, 22.0);
        titleMaxX = CGRectGetMinX(_detailLabel.frame) - 8.0;
    }
    CGFloat titleX = 54.0;
    _titleLabel.frame = CGRectMake(titleX, 0.0, MAX(0.0, titleMaxX - titleX), h);
    _separator.frame = CGRectMake(58.0, 0.0, MAX(0.0, w - 58.0), 1.0 / UIScreen.mainScreen.scale);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.55 : 1.0;
}

@end

#pragma mark - 卡片视图

@interface DKVeilCardView : UIView
@property (nonatomic, copy) NSArray<DKVeilRootRowView *> *rows;
@end

@implementation DKVeilCardView

- (instancetype)initWithRows:(NSArray<DKVeilRootRowView *> *)rows {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _rows = rows;
    self.backgroundColor = DKVeilCardColor();
    self.layer.cornerRadius = 18.0;
    if (@available(iOS 13.0, *)) self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.borderWidth = 0.5;
    self.layer.borderColor = DKVeilBorderColor().CGColor;
    self.clipsToBounds = YES;
    [rows enumerateObjectsUsingBlock:^(DKVeilRootRowView *row, NSUInteger idx, __unused BOOL *stop) {
        [row setLastRow:idx == rows.count - 1];
        [self addSubview:row];
    }];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat y = 0.0;
    for (DKVeilRootRowView *row in self.rows) {
        row.frame = CGRectMake(0.0, y, w, 39.2);
        y += 39.2;
    }
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    self.layer.borderColor = DKVeilBorderColor().CGColor;
}

@end

#pragma mark - 搜索胶囊

@interface DKVeilSearchControl : UIControl
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *label;
@end

@implementation DKVeilSearchControl

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = DKVeilCardColor();
    self.layer.cornerRadius = 21.0;
    if (@available(iOS 13.0, *)) self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.borderWidth = 0.5;
    self.layer.borderColor = DKVeilBorderColor().CGColor;
    self.layer.shadowColor = UIColor.blackColor.CGColor;
    self.layer.shadowOpacity = 0.06;
    self.layer.shadowRadius = 6.0;
    self.layer.shadowOffset = CGSizeMake(0.0, 2.0);

    UIImageSymbolConfiguration *config =
        [UIImageSymbolConfiguration configurationWithPointSize:15.0 weight:UIImageSymbolWeightMedium];
    UIImage *icon = [UIImage systemImageNamed:@"magnifyingglass" withConfiguration:config];
    _iconView = [[UIImageView alloc] initWithImage:[icon imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
    _iconView.tintColor = DKVeilSecondaryColor();
    _iconView.contentMode = UIViewContentModeCenter;
    [self addSubview:_iconView];

    _label = [[UILabel alloc] init];
    _label.text = @"搜索";
    _label.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightRegular];
    _label.textColor = DKVeilDynamicColor(0xA1A1A6, 0x5A5A5E, 1.0);
    [self addSubview:_label];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = CGRectGetHeight(self.bounds);
    _iconView.frame = CGRectMake(14.0, (h - 18.0) * 0.5, 18.0, 18.0);
    _label.frame = CGRectMake(40.0, 0.0, CGRectGetWidth(self.bounds) - 54.0, h);
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    self.layer.borderColor = DKVeilBorderColor().CGColor;
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.6 : 1.0;
}

@end

#pragma mark - 搜索页

@interface DKVeilSearchViewController : UIViewController <UITextFieldDelegate, UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, weak) UIViewController *rootPage;
@property (nonatomic, strong) UITextField *field;
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) DKSearchIndex *index;
@property (nonatomic, copy) NSArray<DKSearchEntry *> *results;
@property (nonatomic, assign) BOOL previousNavBarHidden;
@end

@implementation DKVeilSearchViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = DKVeilCanvasColor();
    self.title = @"搜索";
    self.index = [DKSearchIndex indexForPage:nil pagePath:@[]];

    self.field = [[UITextField alloc] init];
    self.field.placeholder = @"搜索设置";
    self.field.font = [UIFont systemFontOfSize:15.0];
    self.field.textColor = DKVeilTextColor();
    self.field.tintColor = DKVeilTextColor();
    self.field.backgroundColor = DKVeilCardColor();
    self.field.layer.cornerRadius = 21.0;
    self.field.layer.borderWidth = 0.5;
    self.field.layer.borderColor = DKVeilBorderColor().CGColor;
    self.field.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 14, 42)];
    self.field.leftViewMode = UITextFieldViewModeAlways;
    self.field.clearButtonMode = UITextFieldViewModeWhileEditing;
    self.field.returnKeyType = UIReturnKeySearch;
    self.field.delegate = self;
    self.field.translatesAutoresizingMaskIntoConstraints = NO;
    [self.field addTarget:self action:@selector(dk_queryChanged) forControlEvents:UIControlEventEditingChanged];
    [self.view addSubview:self.field];

    self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.table.backgroundColor = UIColor.clearColor;
    self.table.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.table.rowHeight = 52.0;
    self.table.dataSource = self;
    self.table.delegate = self;
    self.table.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.table];

    [NSLayoutConstraint activateConstraints:@[
        [self.field.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor constant:10.0],
        [self.field.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16.0],
        [self.field.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16.0],
        [self.field.heightAnchor constraintEqualToConstant:42.0],
        [self.table.topAnchor constraintEqualToAnchor:self.field.bottomAnchor constant:8.0],
        [self.table.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.table.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.table.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
    dispatch_async(dispatch_get_main_queue(), ^{
        [self.field becomeFirstResponder];
    });
}

- (void)dk_queryChanged {
    self.results = [self.index resultsForQuery:self.field.text ?: @""];
    [self.table reloadData];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return (NSInteger)self.results.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *const cellID = @"dkveil_search_cell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:cellID];
        cell.backgroundColor = UIColor.clearColor;
        cell.selectionStyle = UITableViewCellSelectionStyleDefault;
        cell.textLabel.textColor = DKVeilTextColor();
        cell.detailTextLabel.textColor = DKVeilSecondaryColor();
        cell.textLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
        cell.detailTextLabel.font = [UIFont systemFontOfSize:12.0];
        cell.tintColor = DKVeilTextColor();
    }
    DKSearchEntry *entry = self.results[indexPath.row];
    cell.textLabel.text = entry.title;
    cell.detailTextLabel.text = entry.lockReason.length ? entry.lockReason : (entry.pageTitle ?: entry.sectionHeader ?: @"");
    cell.textLabel.alpha = entry.lockReason.length ? 0.45 : 1.0;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    DKSearchEntry *entry = self.results[indexPath.row];
    if (entry.lockReason.length) return;
    UIViewController *root = self.rootPage ?: self.navigationController.viewControllers.firstObject;
    [self.view endEditing:YES];
    if (root) DKSearchRevealTarget(root, entry);
}

@end

#pragma mark - 一级页

@interface DKVeilRootViewController : UIViewController
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIView *headerView;
@property (nonatomic, strong) UIButton *backButton;
@property (nonatomic, strong) UILabel *brandLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) DKVeilSearchControl *searchControl;
@property (nonatomic, strong) UIStackView *contentStack;
@property (nonatomic, strong) id appearanceObserver;
@property (nonatomic, assign) BOOL previousNavBarHidden;
@property (nonatomic, assign) BOOL savedNavBarHidden;
@end

@implementation DKVeilRootViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.hidesBackButton = YES;
    [self dk_applyAppearance];
    [self dk_buildHeader];
    [self dk_buildContent];

    __weak DKVeilRootViewController *weakSelf = self;
    self.appearanceObserver = [NSNotificationCenter.defaultCenter addObserverForName:DKPluginAppearanceDidChangeNotification
                                                                               object:nil
                                                                                queue:NSOperationQueue.mainQueue
                                                                           usingBlock:^(__unused NSNotification *note) {
        [weakSelf dk_applyAppearance];
    }];
}

- (void)dealloc {
    if (self.appearanceObserver) {
        [NSNotificationCenter.defaultCenter removeObserver:self.appearanceObserver];
    }
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    UIUserInterfaceStyle style = self.overrideUserInterfaceStyle;
    if (style == UIUserInterfaceStyleUnspecified) style = self.traitCollection.userInterfaceStyle;
    return style == UIUserInterfaceStyleDark ? UIStatusBarStyleLightContent : UIStatusBarStyleDarkContent;
}

- (void)dk_applyAppearance {
    if (!self.isViewLoaded) return;
    UIUserInterfaceStyle style = DKPluginInterfaceStyle(self.view);
    if (style != UIUserInterfaceStyleUnspecified && self.overrideUserInterfaceStyle != style) {
        self.overrideUserInterfaceStyle = style;
    }
    self.view.backgroundColor = DKVeilCanvasColor();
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
    DKSearchSetPagePath(self, @[]);
    DKSettingsSetCurrentPage(self);
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.savedNavBarHidden && self.navigationController) {
        [self.navigationController setNavigationBarHidden:self.previousNavBarHidden animated:animated];
    }
    self.savedNavBarHidden = NO;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self dk_applyAppearance];
    self.backButton.layer.borderColor = DKVeilBorderColor().CGColor;
    self.searchControl.layer.borderColor = DKVeilBorderColor().CGColor;
}

- (void)dk_buildHeader {
    self.headerView = [[UIView alloc] init];
    self.headerView.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:self.headerView];

    self.backButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.backButton.translatesAutoresizingMaskIntoConstraints = NO;
    self.backButton.backgroundColor = DKVeilCardColor();
    self.backButton.layer.cornerRadius = 18.0;
    self.backButton.layer.borderWidth = 0.5;
    self.backButton.layer.borderColor = DKVeilBorderColor().CGColor;
    self.backButton.tintColor = DKVeilTextColor();
    UIImageSymbolConfiguration *config =
        [UIImageSymbolConfiguration configurationWithPointSize:15.0 weight:UIImageSymbolWeightSemibold];
    UIImage *chevron = [UIImage systemImageNamed:@"chevron.left" withConfiguration:config];
    [self.backButton setImage:[chevron imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] forState:UIControlStateNormal];
    [self.backButton addTarget:self action:@selector(dk_backTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.headerView addSubview:self.backButton];

    self.brandLabel = [[UILabel alloc] init];
    self.brandLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.brandLabel.text = @"DYveil";
    self.brandLabel.font = [UIFont systemFontOfSize:20.0 weight:UIFontWeightSemibold];
    self.brandLabel.textColor = DKVeilTextColor();
    self.brandLabel.textAlignment = NSTextAlignmentCenter;
    [self.headerView addSubview:self.brandLabel];

    self.subtitleLabel = [[UILabel alloc] init];
    self.subtitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.subtitleLabel.text = @"让抖音变得更简单";
    self.subtitleLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightRegular];
    self.subtitleLabel.textColor = DKVeilSecondaryColor();
    self.subtitleLabel.textAlignment = NSTextAlignmentCenter;
    [self.headerView addSubview:self.subtitleLabel];

    self.searchControl = [[DKVeilSearchControl alloc] initWithFrame:CGRectZero];
    self.searchControl.translatesAutoresizingMaskIntoConstraints = NO;
    [self.searchControl addTarget:self action:@selector(dk_searchTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:self.searchControl];

    self.scrollView = [[UIScrollView alloc] init];
    self.scrollView.translatesAutoresizingMaskIntoConstraints = NO;
    self.scrollView.showsVerticalScrollIndicator = NO;
    self.scrollView.alwaysBounceVertical = YES;
    [self.view addSubview:self.scrollView];

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.headerView.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [self.headerView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.headerView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.headerView.heightAnchor constraintEqualToConstant:46.0],

        [self.backButton.leadingAnchor constraintEqualToAnchor:self.headerView.leadingAnchor constant:16.0],
        [self.backButton.centerYAnchor constraintEqualToAnchor:self.headerView.centerYAnchor],
        [self.backButton.widthAnchor constraintEqualToConstant:36.0],
        [self.backButton.heightAnchor constraintEqualToConstant:36.0],

        [self.brandLabel.topAnchor constraintEqualToAnchor:self.headerView.topAnchor constant:1.0],
        [self.brandLabel.centerXAnchor constraintEqualToAnchor:self.headerView.centerXAnchor],
        [self.subtitleLabel.topAnchor constraintEqualToAnchor:self.brandLabel.bottomAnchor constant:1.0],
        [self.subtitleLabel.centerXAnchor constraintEqualToAnchor:self.headerView.centerXAnchor],

        [self.searchControl.topAnchor constraintEqualToAnchor:self.headerView.bottomAnchor constant:2.0],
        [self.searchControl.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor constant:16.0],
        [self.searchControl.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor constant:-16.0],
        [self.searchControl.heightAnchor constraintEqualToConstant:42.0],

        [self.scrollView.topAnchor constraintEqualToAnchor:self.searchControl.bottomAnchor constant:6.0],
        [self.scrollView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.scrollView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.scrollView.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
    ]];
}

- (NSString *)dk_detailForPageTitle:(NSString *)title {
    if ([title isEqualToString:@"Instagram 风格"]) {
        return DKPrefInteger(DKKeyFeedStyleMode) == 1 ? @"已开启" : @"原生";
    }
    if ([title isEqualToString:@"消息页美化"]) {
        return DKPrefBool(DKKeyMessageSkinEnabled) ? @"已开启" : @"未开启";
    }
    if ([title isEqualToString:@"内容过滤"]) {
        BOOL on = DKPrefBool(DKKeyFilterLowLikes) || DKPrefBool(DKKeyFilterAds)
            || DKPrefBool(DKKeyFilterRecommendedSpecialCard) || DKPrefBool(DKKeyRemoveRecommendedLive)
            || DKPrefBool(DKKeyFilterRecommendedMusic) || DKPrefBool(DKKeyFilterRecommendedArticle)
            || DKPrefBool(DKKeyFilterRecommendedMerchantNote);
        return on ? @"已启用" : nil;
    }
    return nil;
}

- (BOOL)dk_detailIsActiveForTitle:(NSString *)title {
    if ([title isEqualToString:@"Instagram 风格"]) return DKPrefInteger(DKKeyFeedStyleMode) == 1;
    if ([title isEqualToString:@"消息页美化"]) return DKPrefBool(DKKeyMessageSkinEnabled);
    if ([title isEqualToString:@"内容过滤"]) return YES;
    return NO;
}

- (void)dk_buildContent {
    self.contentStack = [[UIStackView alloc] init];
    self.contentStack.axis = UILayoutConstraintAxisVertical;
    self.contentStack.spacing = 0.0;
    self.contentStack.alignment = UIStackViewAlignmentFill;
    self.contentStack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.scrollView addSubview:self.contentStack];

    UILayoutGuide *content = self.scrollView.contentLayoutGuide;
    [NSLayoutConstraint activateConstraints:@[
        [self.contentStack.topAnchor constraintEqualToAnchor:content.topAnchor],
        [self.contentStack.leadingAnchor constraintEqualToAnchor:content.leadingAnchor constant:16.0],
        [self.contentStack.trailingAnchor constraintEqualToAnchor:content.trailingAnchor constant:-16.0],
        [self.contentStack.bottomAnchor constraintEqualToAnchor:content.bottomAnchor constant:-18.0],
        [self.contentStack.widthAnchor constraintEqualToAnchor:self.scrollView.frameLayoutGuide.widthAnchor constant:-32.0],
    ]];

    BOOL firstSection = YES;
    for (DKSettingsSection *section in DKSettingsLayoutMain()) {
        NSMutableArray<DKVeilRootRowView *> *rows = [NSMutableArray array];
        for (id row in section.rows) {
            DKVeilRootRowView *view = [self dk_rowViewForLayoutRow:row];
            if (view) [rows addObject:view];
        }
        if (rows.count == 0) continue;

        if (!firstSection) {
            UIView *gap = [[UIView alloc] init];
            gap.translatesAutoresizingMaskIntoConstraints = NO;
            [gap.heightAnchor constraintEqualToConstant:6.0].active = YES;
            [self.contentStack addArrangedSubview:gap];
        }
        firstSection = NO;

        UIView *header = [[UIView alloc] init];
        header.translatesAutoresizingMaskIntoConstraints = NO;
        UILabel *label = [[UILabel alloc] init];
        label.text = section.header;
        label.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
        label.textColor = DKVeilSecondaryColor();
        label.translatesAutoresizingMaskIntoConstraints = NO;
        [header addSubview:label];
        [NSLayoutConstraint activateConstraints:@[
            [header.heightAnchor constraintEqualToConstant:34.0],
            [label.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:4.0],
            [label.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-4.0],
            [label.bottomAnchor constraintEqualToAnchor:header.bottomAnchor constant:-7.0],
        ]];
        [self.contentStack addArrangedSubview:header];

        DKVeilCardView *card = [[DKVeilCardView alloc] initWithRows:rows];
        card.translatesAutoresizingMaskIntoConstraints = NO;
        [card.heightAnchor constraintEqualToConstant:39.2 * rows.count].active = YES;
        [self.contentStack addArrangedSubview:card];
    }

    UILabel *footer = [[UILabel alloc] init];
    footer.text = [NSString stringWithFormat:@"DYveil · v%@ · @bi8boa", DK_VERSION];
    footer.font = [UIFont monospacedDigitSystemFontOfSize:12.0 weight:UIFontWeightRegular];
    footer.textColor = DKVeilSecondaryColor();
    footer.textAlignment = NSTextAlignmentCenter;
    footer.translatesAutoresizingMaskIntoConstraints = NO;
    [footer.heightAnchor constraintEqualToConstant:30.0].active = YES;
    [self.contentStack addArrangedSubview:footer];
}

- (DKVeilRootRowView *)dk_rowViewForLayoutRow:(id)row {
    if ([row isKindOfClass:DKSettingsPage.class]) {
        DKSettingsPage *page = row;
        NSString *detail = [self dk_detailForPageTitle:page.title];
        DKVeilRootRowView *view = [[DKVeilRootRowView alloc] initWithTitle:page.title
                                                                   symbol:DKVeilSymbolForTitle(page.title, page.icon)
                                                                   detail:detail
                                                             activeDetail:[self dk_detailIsActiveForTitle:page.title]];
        [view addTarget:self action:@selector(dk_pageRowTapped:) forControlEvents:UIControlEventTouchUpInside];
        objc_setAssociatedObject(view, &kDKVeilPageKey, page, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return view;
    }
    if ([row isKindOfClass:DKSettingsRow.class]) {
        DKSettingsRow *spec = row;
        AWESettingItemModel *item = DKSettingsBuildItem(spec.key);
        if (!item) return nil;
        NSString *title = item.title.length ? item.title : spec.key;
        if ([spec.key isEqualToString:DKKeyMessageTimePage]) title = @"聊天时间标签";
        NSString *detail = nil;
        DKVeilRootRowView *view = [[DKVeilRootRowView alloc] initWithTitle:title
                                                                   symbol:DKVeilSymbolForTitle(title, spec.icon)
                                                                   detail:detail activeDetail:NO];
        [view addTarget:self action:@selector(dk_actionRowTapped:) forControlEvents:UIControlEventTouchUpInside];
        objc_setAssociatedObject(view, &kDKVeilItemKey, item, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return view;
    }
    if ([row isKindOfClass:DKSettingsLink.class]) {
        DKSettingsLink *link = row;
        NSString *detail = link.action == DKSettingsLinkVersion ? DKVersionDisplayText() : @"@bi8boa";
        DKVeilRootRowView *view = [[DKVeilRootRowView alloc] initWithTitle:link.title
                                                                   symbol:DKVeilSymbolForTitle(link.title, link.icon)
                                                                   detail:detail activeDetail:NO];
        [view addTarget:self action:@selector(dk_linkRowTapped:) forControlEvents:UIControlEventTouchUpInside];
        objc_setAssociatedObject(view, &kDKVeilLinkKey, @(link.action), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return view;
    }
    return nil;
}

- (void)dk_pageRowTapped:(UIControl *)sender {
    DKVeilHaptic();
    DKSettingsPage *page = objc_getAssociatedObject(sender, &kDKVeilPageKey);
    if (!page || !self.navigationController) return;
    DKSettingsSetCurrentPage(self);
    AWESettingBaseViewController *vc = DKSettingsBuildPage(page);
    if (!vc) return;
    if (page.identifier.length) DKSearchSetPagePath(vc, @[ page.identifier ]);
    vc.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:vc animated:YES];
}

- (void)dk_actionRowTapped:(UIControl *)sender {
    DKVeilHaptic();
    AWESettingItemModel *item = objc_getAssociatedObject(sender, &kDKVeilItemKey);
    if (!item || !item.cellTappedBlock) return;
    DKSettingsSetCurrentPage(self);
    item.cellTappedBlock();
}

- (void)dk_linkRowTapped:(UIControl *)sender {
    DKVeilHaptic();
    NSNumber *action = objc_getAssociatedObject(sender, &kDKVeilLinkKey);
    if (!action) return;
    if (action.integerValue == DKSettingsLinkAuthor) DKSettingsShowAuthorCard(self.view);
    else DKSettingsShowVersionCard(self.view);
}

- (void)dk_backTapped {
    DKVeilHaptic();
    UINavigationController *nav = self.navigationController;
    if (nav && nav.viewControllers.count > 1) {
        [nav popViewControllerAnimated:YES];
    } else if (self.presentingViewController) {
        [self.presentingViewController dismissViewControllerAnimated:YES completion:nil];
    }
}

- (void)dk_searchTapped {
    DKVeilHaptic();
    if (!self.navigationController) return;
    DKVeilSearchViewController *search = [[DKVeilSearchViewController alloc] init];
    search.rootPage = self;
    search.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:search animated:YES];
}

@end

UIViewController *DKVeilMakeRootPage(void) {
    return [[DKVeilRootViewController alloc] init];
}
