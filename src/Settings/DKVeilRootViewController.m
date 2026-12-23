//
//  DKVeilRootViewController.m
//  DYveil 设置界面：一级页 Hero + 内联搜索，子页大标题，统一卡片行样式。
//

#import "DKSettingsInternal.h"
#import "DKSettingsLayout.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import "DKSearchIndex.h"
#import "DKSearchReveal.h"
#import <QuartzCore/QuartzCore.h>
#import <objc/message.h>
#import <objc/runtime.h>

#pragma mark - 配色与尺寸

static UIColor *DKVeilDynamicColor(uint32_t lightHex, uint32_t darkHex, CGFloat alpha) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
        uint32_t hex = trait.userInterfaceStyle == UIUserInterfaceStyleDark ? darkHex : lightHex;
        return [UIColor colorWithRed:((hex >> 16) & 0xFF) / 255.0
                               green:((hex >> 8) & 0xFF) / 255.0
                                blue:(hex & 0xFF) / 255.0 alpha:alpha];
    }];
}

static UIColor *DKVeilCanvasColor(void)      { return DKVeilDynamicColor(0xF4F4F6, 0x000000, 1.0); }
static UIColor *DKVeilCardColor(void)        { return DKVeilDynamicColor(0xFFFFFF, 0x141416, 1.0); }
static UIColor *DKVeilHighlightColor(void)   { return DKVeilDynamicColor(0xECECEF, 0x1F1F23, 1.0); }
static UIColor *DKVeilTextColor(void)        { return DKVeilDynamicColor(0x111113, 0xF5F5F7, 1.0); }
static UIColor *DKVeilSecondaryColor(void)   { return DKVeilDynamicColor(0x6E6E73, 0x8E8E93, 1.0); }
static UIColor *DKVeilTertiaryColor(void)    { return DKVeilDynamicColor(0xA1A1A6, 0x5A5A5E, 1.0); }
static UIColor *DKVeilBorderColor(void)      { return DKVeilDynamicColor(0x000000, 0xFFFFFF, 0.07); }
static UIColor *DKVeilSeparatorColor(void)   { return DKVeilDynamicColor(0x000000, 0xFFFFFF, 0.04); }
static UIColor *DKVeilPillColor(void)        { return DKVeilDynamicColor(0x000000, 0xFFFFFF, 0.07); }
static UIColor *DKVeilButtonColor(void)      { return DKVeilDynamicColor(0xFFFFFF, 0x1C1C1E, 1.0); }
static UIColor *DKVeilSegmentBgColor(void)   { return DKVeilDynamicColor(0xEEEFF0, 0x222226, 1.0); }
static UIColor *DKVeilSegmentSelColor(void)  { return DKVeilDynamicColor(0xFFFFFF, 0x3A3A40, 1.0); }
static UIColor *DKVeilSearchColor(void)      { return DKVeilDynamicColor(0xFFFFFF, 0x1A1A1C, 1.0); }
static UIColor *DKVeilSwitchOnColor(void)    { return DKVeilDynamicColor(0x111113, 0x48484A, 1.0); }
static UIColor *DKVeilChevronColor(void)     { return DKVeilDynamicColor(0xA1A1A6, 0x6E6E73, 1.0); }

static UIImageSymbolConfiguration *DKVeilSymbolConfig(CGFloat size, UIFontWeight weight) {
    UIFont *font = [UIFont systemFontOfSize:size weight:weight];
    UIFontDescriptor *descriptor = [font.fontDescriptor fontDescriptorWithDesign:UIFontDescriptorSystemDesignRounded];
    if (descriptor) font = [UIFont fontWithDescriptor:descriptor size:size];
    return [UIImageSymbolConfiguration configurationWithFont:font];
}


static void DKVeilHapticLight(void) {
    UIImpactFeedbackGenerator *gen = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [gen prepare];
    [gen impactOccurred];
}

static void DKVeilHapticSelection(void) {
    UISelectionFeedbackGenerator *gen = [[UISelectionFeedbackGenerator alloc] init];
    [gen prepare];
    [gen selectionChanged];
}

static NSString *DKVeilMappedSymbol(NSString *title, NSString *iconName) {
    static NSDictionary<NSString *, NSString *> *map;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        map = @{
            @"Instagram 风格": @"sparkles",
            @"液态玻璃": @"drop",
            @"播放页外观": @"slider.horizontal.3",
            @"底栏与 Dock": @"dock.rectangle",
            @"界面精简": @"eye.slash",
            @"消息页美化": @"message",
            @"聊天时间标签": @"clock",
            @"播放与画质": @"play.rectangle",
            @"内容过滤": @"funnel",
            @"手势与交互": @"hand.tap",
            @"直播信息": @"dot.radiowaves.left.and.right",
            @"媒体保存": @"arrow.down.to.line",
            @"数据与工具": @"archivebox",
            @"版本信息": @"info.circle",
            @"作者信息": @"person.crop.circle",
            @"总开关": @"power",
            @"外观明暗模式": @"circle.lefthalf.filled",
            @"背景壁纸模糊度": @"drop.triangle",
            @"顶部星光粒子": @"sparkles",
            @"渐隐效果": @"circle.hexagongrid",
            @"设置全局共享壁纸": @"photo",
            @"清除全局共享壁纸": @"photo.badge.minus",
            @"分页面独立壁纸": @"square.grid.2x2",
            @"开启消息页装扮": @"message",
            @"隐藏快捷入口图标": @"line.3.horizontal.decrease",
            @"消息列表顶部卡片与预览": @"rectangle.topthird.inset.filled",
            @"消息列表样式": @"text.alignleft",
            @"液态玻璃材质": @"drop",
            @"外观跟随": @"circle.lefthalf.filled",
            @"动态壁纸": @"photo",
            @"壁纸压暗": @"sun.max",
            @"筛选胶囊": @"capsule",
            @"卡片玻璃": @"square.stack.3d.up",
            @"自定义格式": @"textformat",
            @"显示消息时间": @"clock",
            @"隐藏原生时间提示": @"eye.slash",
            @"标签位置": @"arrow.up.and.down",
            @"时间样式": @"clock.arrow.circlepath",
            @"智能日期": @"calendar",
            @"文字大小": @"textformat.size",
            @"文字颜色": @"paintpalette",
            @"胶囊背景": @"capsule",
            @"标签不透明度": @"circle.lefthalf.filled",
            @"显示在线人数": @"person.2",
            @"人数格式": @"number",
            @"人数刷新间隔": @"arrow.clockwise",
            @"显示开播时长": @"timer",
            @"胶囊不透明度": @"circle.lefthalf.filled",
            @"恢复默认位置": @"arrow.counterclockwise",
        };
    });
    NSString *symbol = map[title];
    if (symbol.length) return symbol;
    NSString *lower = iconName.lowercaseString ?: @"";
    if ([lower containsString:@"clock"] || [lower containsString:@"timer"]) return @"clock";
    if ([lower containsString:@"magic"]) return @"sparkles";
    if ([lower containsString:@"eye"]) return @"eye.slash";
    if ([lower containsString:@"msg"] || [lower containsString:@"message"] || [lower containsString:@"comment"]) return @"message";
    if ([lower containsString:@"video"] || [lower containsString:@"play"]) return @"play.rectangle";
    if ([lower containsString:@"user"] || [lower containsString:@"person"]) return @"person.crop.circle";
    if ([lower containsString:@"tv"]) return @"tv";
    if ([lower containsString:@"star"]) return @"star";
    if ([lower containsString:@"heart"]) return @"heart";
    if ([lower containsString:@"share"]) return @"square.and.arrow.up";
    if ([lower containsString:@"image"] || [lower containsString:@"photo"]) return @"photo";
    if ([lower containsString:@"text"]) return @"text.alignleft";
    if ([lower containsString:@"tag"]) return @"tag";
    if ([lower containsString:@"location"]) return @"location";
    if ([lower containsString:@"bell"]) return @"bell.slash";
    if ([lower containsString:@"search"]) return @"magnifyingglass";
    if ([lower containsString:@"funnel"] || [lower containsString:@"filter"]) return @"funnel";
    if ([lower containsString:@"gear"]) return @"gearshape";
    if ([lower containsString:@"box"] || [lower containsString:@"archive"] || [lower containsString:@"backup"]) return @"archivebox";
    if ([lower containsString:@"switch"]) return @"switch.2";
    if ([lower containsString:@"zoom"]) return @"arrow.up.left.and.arrow.down.right";
    if ([lower containsString:@"fullscreen"]) return @"arrow.up.left.and.arrow.down.right";
    if ([lower containsString:@"trash"]) return @"trash";
    if ([lower containsString:@"plus"]) return @"plus.circle";
    if ([lower containsString:@"xmark"] || [lower containsString:@"close"]) return @"xmark";
    if ([lower containsString:@"quaver"] || [lower containsString:@"music"]) return @"music.note";
    if ([lower containsString:@"arrow"]) return @"arrow.right";
    return nil;
}

static UIImage *DKVeilSymbolImageForTitle(NSString *title, NSString *iconName) {
    NSString *symbol = DKVeilMappedSymbol(title, iconName);
    UIImageSymbolConfiguration *config = DKVeilSymbolConfig(19.0, UIFontWeightMedium);
    UIImage *image = symbol.length ? [UIImage systemImageNamed:symbol withConfiguration:config] : nil;
    if (!image) image = [UIImage systemImageNamed:@"circle" withConfiguration:config];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

static UIImage *DKVeilIconImageForItem(AWESettingItemModel *item) {
    NSString *symbol = DKVeilMappedSymbol(item.title, item.svgIconImageName);
    if (symbol.length) {
        UIImage *image = [UIImage systemImageNamed:symbol withConfiguration:DKVeilSymbolConfig(19.0, UIFontWeightMedium)];
        if (image) return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }
    if (item.svgIconImageName.length) {
        UIImage *asset = [UIImage imageNamed:item.svgIconImageName];
        if (asset) return [asset imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }
    return DKVeilSymbolImageForTitle(item.title, item.svgIconImageName);
}

#pragma mark - 圆润箭头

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
    UIColor *ink = [DKVeilChevronColor() resolvedColorWithTraitCollection:self.traitCollection];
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

#pragma mark - 分段胶囊

@interface DKVeilSegmentedControl : UIControl
@property (nonatomic, copy) NSArray<NSString *> *options;
@property (nonatomic, assign) NSInteger selectedIndex;
@property (nonatomic, copy) void (^onChange)(NSInteger index);
@end

@implementation DKVeilSegmentedControl {
    NSMutableArray<UIButton *> *_buttons;
    UIView *_selectionView;
}

- (instancetype)initWithOptions:(NSArray<NSString *> *)options {
    if (!(self = [super initWithFrame:CGRectZero])) return nil;
    _options = [options copy];
    _buttons = [NSMutableArray array];
    self.backgroundColor = DKVeilSegmentBgColor();
    self.layer.cornerRadius = 9.0;
    if (@available(iOS 13.0, *)) self.layer.cornerCurve = kCACornerCurveContinuous;
    self.clipsToBounds = YES;

    _selectionView = [[UIView alloc] init];
    _selectionView.backgroundColor = DKVeilSegmentSelColor();
    _selectionView.layer.cornerRadius = 7.0;
    if (@available(iOS 13.0, *)) _selectionView.layer.cornerCurve = kCACornerCurveContinuous;
    _selectionView.userInteractionEnabled = NO;
    [self addSubview:_selectionView];

    [_options enumerateObjectsUsingBlock:^(NSString *title, NSUInteger idx, __unused BOOL *stop) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
        button.tag = (NSInteger)idx;
        [button setTitle:title forState:UIControlStateNormal];
        button.titleLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightMedium];
        button.titleLabel.adjustsFontSizeToFitWidth = YES;
        button.titleLabel.minimumScaleFactor = 0.78;
        button.titleLabel.lineBreakMode = NSLineBreakByClipping;
        [button addTarget:self action:@selector(dk_tapped:) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:button];
        [self->_buttons addObject:button];
    }];
    [self dk_updateColors];
    return self;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self dk_updateColors];
}

- (void)dk_updateColors {
    for (NSUInteger idx = 0; idx < _buttons.count; idx++) {
        UIColor *color = idx == (NSUInteger)self.selectedIndex ? DKVeilTextColor() : DKVeilSecondaryColor();
        [_buttons[idx] setTitleColor:color forState:UIControlStateNormal];
    }
}

- (void)setSelectedIndex:(NSInteger)selectedIndex {
    if (selectedIndex < 0 || selectedIndex >= (NSInteger)_options.count) selectedIndex = 0;
    _selectedIndex = selectedIndex;
    [self dk_updateColors];
    [self setNeedsLayout];
}

- (void)dk_tapped:(UIButton *)sender {
    NSInteger index = sender.tag;
    if (index == self.selectedIndex) return;
    self.selectedIndex = index;
    DKVeilHapticSelection();
    if (self.onChange) self.onChange(index);
}

- (CGSize)sizeThatFits:(CGSize)size {
    UIFont *font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightMedium];
    CGFloat width = 8.0;
    for (NSString *option in _options) {
        CGSize fit = [option sizeWithAttributes:@{ NSFontAttributeName: font }];
        width += MAX(34.0, ceil(fit.width) + 12.0);
    }
    return CGSizeMake(MIN(190.0, width), 30.0);
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds), h = CGRectGetHeight(self.bounds);
    if (_buttons.count == 0) return;
    CGFloat buttonW = w / (CGFloat)_buttons.count;
    [_buttons enumerateObjectsUsingBlock:^(UIButton *button, NSUInteger idx, __unused BOOL *stop) {
        button.frame = CGRectMake(buttonW * idx, 0.0, buttonW, h);
    }];
    _selectionView.frame = CGRectMake(buttonW * self.selectedIndex + 2.0, 2.0,
                                      MAX(0.0, buttonW - 4.0), MAX(0.0, h - 4.0));
}
@end

#pragma mark - 当前用户信息（Hero）

#pragma mark - Hero

static id DKVeilSafeValue(id object, NSArray<NSString *> *keys) {
    if (!object) return nil;
    for (NSString *key in keys) {
        @try {
            id value = [object valueForKey:key];
            if (value && value != NSNull.null) return value;
        } @catch (__unused NSException *exception) {}
    }
    return nil;
}

static NSString *DKVeilStringValue(id object, NSArray<NSString *> *keys) {
    id value = DKVeilSafeValue(object, keys);
    if ([value isKindOfClass:NSString.class]) return value;
    if ([value isKindOfClass:NSNumber.class]) return [value stringValue];
    return nil;
}

static NSString *DKVeilAvatarURLFromValue(id value) {
    if ([value isKindOfClass:NSString.class]) {
        return [(NSString *)value hasPrefix:@"http"] ? value : nil;
    }
    if ([value isKindOfClass:NSArray.class]) {
        for (id item in (NSArray *)value) {
            NSString *url = DKVeilAvatarURLFromValue(item);
            if (url.length) return url;
        }
        return nil;
    }
    if ([value isKindOfClass:NSDictionary.class]) {
        for (NSString *key in @[ @"urlList", @"originURLList", @"URLList", @"url", @"uri" ]) {
            NSString *url = DKVeilAvatarURLFromValue(((NSDictionary *)value)[key]);
            if (url.length) return url;
        }
        return nil;
    }
    if (value) {
        for (NSString *key in @[ @"originURLList", @"URLList", @"urlList", @"url", @"uri" ]) {
            @try {
                id inner = [value valueForKey:key];
                NSString *url = DKVeilAvatarURLFromValue(inner);
                if (url.length) return url;
            } @catch (__unused NSException *exception) {}
        }
    }
    return nil;
}

static NSString *DKVeilTrimmedString(NSString *text) {
    return [text isKindOfClass:NSString.class]
        ? [text stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet] : @"";
}

static NSDictionary<NSString *, NSString *> *DKVeilCurrentUserInfo(void) {
    NSMutableDictionary<NSString *, NSString *> *info = [NSMutableDictionary dictionary];
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    id user = nil;
    NSArray<NSString *> *classNames = @[ @"AWEUserService", @"DYUserServiceImp", @"AWEAccountManager", @"IESLiveUserServiceImpl" ];
    NSArray<NSString *> *singletons = @[ @"sharedService", @"sharedInstance", @"sharedManager", @"defaultManager" ];
    for (NSString *className in classNames) {
        Class cls = NSClassFromString(className);
        if (!cls) continue;
        for (NSString *singleton in singletons) {
            SEL sel = NSSelectorFromString(singleton);
            if (![cls respondsToSelector:sel]) continue;
            id service = ((id (*)(id, SEL))objc_msgSend)(cls, sel);
            if (!service) continue;
            user = DKVeilSafeValue(service, @[ @"currentLoginUser", @"currentUser", @"user" ]);
            if (user) break;
        }
        if (user) break;
    }
    NSString *nickname = user ? DKVeilStringValue(user, @[ @"nickname", @"nickName" ]) : nil;
    NSString *avatar = nil;
    if (user) {
        id avatarValue = DKVeilSafeValue(user, @[ @"avatarLarger", @"avatar300", @"avatarMedium", @"avatarThumb", @"avatar" ]);
        avatar = DKVeilAvatarURLFromValue(avatarValue);
    }
    NSString *overrideNickname = DKVeilTrimmedString([defaults stringForKey:@"DYveilHeroNickname"]);
    NSString *overrideAvatar = DKVeilTrimmedString([defaults stringForKey:@"DYveilHeroAvatar"]);
    if (overrideNickname.length) nickname = overrideNickname;
    if (overrideAvatar.length) avatar = overrideAvatar;
    info[@"nickname"] = nickname.length ? nickname : @"DYveil";
    info[@"avatar"] = avatar.length ? avatar : @"";
    return info;
}

@interface DKVeilHeroView : UIView
@property (nonatomic, strong) UIView *avatarContainer;
@property (nonatomic, strong) UIImageView *avatarView;
@property (nonatomic, strong) UIImageView *placeholderView;
@property (nonatomic, strong) UILabel *nameLabel;
@property (nonatomic, strong) UILabel *bioLabel;
@property (nonatomic, copy) NSString *avatarURLString;
@end

@implementation DKVeilHeroView

- (instancetype)initWithFrame:(CGRect)frame {
    if (!(self = [super initWithFrame:frame])) return nil;
    self.backgroundColor = UIColor.clearColor;

    _avatarContainer = [[UIView alloc] init];
    _avatarContainer.layer.cornerRadius = 40.0;
    _avatarContainer.clipsToBounds = YES;
    _avatarContainer.backgroundColor = DKVeilDynamicColor(0xE5E5EA, 0x1C1C1E, 1.0);
    _avatarContainer.layer.borderWidth = 0.5;
    _avatarContainer.layer.borderColor = DKVeilBorderColor().CGColor;
    [self addSubview:_avatarContainer];

    CAGradientLayer *gradient = [CAGradientLayer layer];
    gradient.colors = @[ (id)[UIColor colorWithRed:0.56 green:0.38 blue:1.0 alpha:1.0].CGColor,
                         (id)[UIColor colorWithRed:0.18 green:0.66 blue:1.0 alpha:1.0].CGColor ];
    gradient.startPoint = CGPointMake(0.0, 0.0);
    gradient.endPoint = CGPointMake(1.0, 1.0);
    gradient.frame = CGRectMake(0.0, 0.0, 80.0, 80.0);
    [_avatarContainer.layer addSublayer:gradient];

    _placeholderView = [[UIImageView alloc] initWithImage:DKVeilSymbolImageForTitle(@"DYveil", @"sparkles")];
    _placeholderView.tintColor = UIColor.whiteColor;
    _placeholderView.contentMode = UIViewContentModeCenter;
    [_avatarContainer addSubview:_placeholderView];

    _avatarView = [[UIImageView alloc] init];
    _avatarView.contentMode = UIViewContentModeScaleAspectFill;
    _avatarView.clipsToBounds = YES;
    _avatarView.hidden = YES;
    [_avatarContainer addSubview:_avatarView];

    _nameLabel = [[UILabel alloc] init];
    _nameLabel.font = [UIFont systemFontOfSize:20.0 weight:UIFontWeightBold];
    _nameLabel.textColor = DKVeilTextColor();
    _nameLabel.textAlignment = NSTextAlignmentCenter;
    _nameLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self addSubview:_nameLabel];

    _bioLabel = [[UILabel alloc] init];
    _bioLabel.text = @"让抖音变得更简单";
    _bioLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightRegular];
    _bioLabel.textColor = DKVeilSecondaryColor();
    _bioLabel.textAlignment = NSTextAlignmentCenter;
    _bioLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [self addSubview:_bioLabel];
    return self;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    _avatarContainer.layer.borderColor = DKVeilBorderColor().CGColor;
}

- (void)configureWithInfo:(NSDictionary<NSString *, NSString *> *)info {
    self.nameLabel.text = info[@"nickname"] ?: @"DYveil";
    NSString *url = info[@"avatar"] ?: @"";
    if (![url isEqualToString:self.avatarURLString ?: @""]) {
        self.avatarURLString = url;
        self.avatarView.hidden = YES;
        self.placeholderView.hidden = NO;
        if (url.length) [self dk_loadAvatarURL:url];
    }
}

- (void)dk_loadAvatarURL:(NSString *)urlString {
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) return;
    __weak DKVeilHeroView *weakSelf = self;
    NSURLSessionDataTask *task = [NSURLSession.sharedSession dataTaskWithURL:url
        completionHandler:^(NSData *data, __unused NSURLResponse *response, __unused NSError *error) {
        if (!data.length) return;
        UIImage *image = [UIImage imageWithData:data];
        if (!image) return;
        dispatch_async(dispatch_get_main_queue(), ^{
            DKVeilHeroView *strongSelf = weakSelf;
            if (!strongSelf || ![strongSelf.avatarURLString isEqualToString:urlString]) return;
            strongSelf.avatarView.image = image;
            strongSelf.avatarView.hidden = NO;
            strongSelf.placeholderView.hidden = YES;
        });
    }];
    [task resume];
}

- (CGFloat)heightForWidth:(CGFloat)width {
    return 6.0 + 80.0 + 10.0 + 26.0 + 4.0 + 18.0 + 6.0;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat y = 6.0;
    _avatarContainer.frame = CGRectMake((w - 80.0) * 0.5, y, 80.0, 80.0);
    _placeholderView.frame = _avatarContainer.bounds;
    _avatarView.frame = _avatarContainer.bounds;
    y += 80.0 + 10.0;
    _nameLabel.frame = CGRectMake(16.0, y, w - 32.0, 26.0);
    y += 26.0 + 4.0;
    _bioLabel.frame = CGRectMake(24.0, y, w - 48.0, 18.0);
}
@end

#pragma mark - 设置行

@interface DKVeilRowCell : UITableViewCell
@property (nonatomic, strong) AWESettingItemModel *item;
@property (nonatomic, strong) UIView *cardView;
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UIButton *infoButton;
@property (nonatomic, strong) UILabel *detailLabel;
@property (nonatomic, strong) DKVeilChevronView *chevronView;
@property (nonatomic, strong) UISwitch *switchView;
@property (nonatomic, strong) DKVeilSegmentedControl *segmentedControl;
@property (nonatomic, strong) UIView *separator;
@property (nonatomic, assign) BOOL firstRow;
@property (nonatomic, assign) BOOL lastRow;
@end

@implementation DKVeilRowCell

- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)reuseIdentifier {
    if (!(self = [super initWithStyle:style reuseIdentifier:reuseIdentifier])) return nil;
    self.selectionStyle = UITableViewCellSelectionStyleNone;
    self.backgroundColor = UIColor.clearColor;
    self.contentView.backgroundColor = UIColor.clearColor;
    self.clipsToBounds = NO;

    _cardView = [[UIView alloc] init];
    _cardView.backgroundColor = DKVeilCardColor();
    _cardView.layer.borderWidth = 0.5;
    _cardView.layer.borderColor = DKVeilBorderColor().CGColor;
    _cardView.clipsToBounds = YES;
    [self.contentView addSubview:_cardView];

    _iconView = [[UIImageView alloc] init];
    _iconView.contentMode = UIViewContentModeCenter;
    _iconView.tintColor = DKVeilTextColor();
    [_cardView addSubview:_iconView];

    _titleLabel = [[UILabel alloc] init];
    _titleLabel.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightMedium];
    _titleLabel.textColor = DKVeilTextColor();
    _titleLabel.numberOfLines = 2;
    _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    [_cardView addSubview:_titleLabel];

    _infoButton = [UIButton buttonWithType:UIButtonTypeCustom];
    UIImageSymbolConfiguration *infoConfig = DKVeilSymbolConfig(13.0, UIFontWeightMedium);
    [_infoButton setImage:[UIImage systemImageNamed:@"info.circle" withConfiguration:infoConfig]
                 forState:UIControlStateNormal];
    _infoButton.tintColor = [DKVeilSecondaryColor() colorWithAlphaComponent:0.65];
    _infoButton.hidden = YES;
    [_infoButton addTarget:self action:@selector(dk_infoTapped) forControlEvents:UIControlEventTouchUpInside];
    [_cardView addSubview:_infoButton];

    _detailLabel = [[UILabel alloc] init];
    _detailLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightMedium];
    _detailLabel.textColor = DKVeilSecondaryColor();
    _detailLabel.textAlignment = NSTextAlignmentCenter;
    _detailLabel.backgroundColor = DKVeilPillColor();
    _detailLabel.layer.cornerRadius = 11.0;
    if (@available(iOS 13.0, *)) _detailLabel.layer.cornerCurve = kCACornerCurveContinuous;
    _detailLabel.clipsToBounds = YES;
    _detailLabel.hidden = YES;
    [_cardView addSubview:_detailLabel];

    _chevronView = [[DKVeilChevronView alloc] init];
    [_cardView addSubview:_chevronView];

    _separator = [[UIView alloc] init];
    _separator.backgroundColor = DKVeilSeparatorColor();
    [_cardView addSubview:_separator];

    _switchView = [[UISwitch alloc] init];
    _switchView.onTintColor = DKVeilSwitchOnColor();
    _switchView.hidden = YES;
    [_switchView addTarget:self action:@selector(dk_switchChanged) forControlEvents:UIControlEventValueChanged];
    [_cardView addSubview:_switchView];
    return self;
}

- (void)prepareForReuse {
    [super prepareForReuse];
    [self.segmentedControl removeFromSuperview];
    self.segmentedControl = nil;
    self.item = nil;
    self.chevronView.hidden = NO;
    self.detailLabel.hidden = YES;
    self.switchView.hidden = YES;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    self.cardView.layer.borderColor = DKVeilBorderColor().CGColor;
    self.iconView.tintColor = DKSettingsItemIsDestructive(self.item) ? UIColor.systemRedColor : DKVeilTextColor();
    self.titleLabel.textColor = DKSettingsItemIsDestructive(self.item) ? UIColor.systemRedColor : DKVeilTextColor();
}

- (void)configureWithItem:(AWESettingItemModel *)item first:(BOOL)first last:(BOOL)last {
    self.item = item;
    self.firstRow = first;
    self.lastRow = last;

    self.cardView.backgroundColor = DKVeilCardColor();
    self.iconView.image = DKVeilIconImageForItem(item);
    BOOL destructive = DKSettingsItemIsDestructive(item);
    UIColor *ink = destructive ? UIColor.systemRedColor : DKVeilTextColor();
    self.iconView.tintColor = ink;
    self.titleLabel.textColor = ink;
    self.titleLabel.text = item.title ?: @"";
    self.infoButton.hidden = (DKSettingsItemInfo(item).length == 0);

    BOOL isSwitch = item.cellType == 6;
    self.switchView.hidden = !isSwitch;
    if (isSwitch) {
        self.switchView.on = item.isSwitchOn;
        self.switchView.enabled = item.isEnable;
    }

    NSArray<NSString *> *options = DKSettingsItemIsChoice(item) ? DKSettingsItemChoiceOptions(item) : nil;
    NSUInteger optionChars = 0;
    for (NSString *option in options) optionChars += option.length;
    BOOL inlineChoice = !isSwitch && options.count >= 2 && options.count <= 3
        && !DKSettingsItemChoiceHasConfirm(item) && optionChars <= 16;
    if (inlineChoice) {
        DKVeilSegmentedControl *segmented = [[DKVeilSegmentedControl alloc] initWithOptions:options];
        segmented.selectedIndex = DKSettingsItemChoiceIndex(item);
        segmented.userInteractionEnabled = item.isEnable;
        segmented.alpha = item.isEnable ? 1.0 : 0.42;
        __weak AWESettingItemModel *weakItem = item;
        segmented.onChange = ^(NSInteger index) {
            AWESettingItemModel *strongItem = weakItem;
            if (strongItem && strongItem.isEnable) DKSettingsItemApplyChoice(strongItem, index);
        };
        [self.cardView addSubview:segmented];
        self.segmentedControl = segmented;
    }

    BOOL showChevron = !isSwitch && !inlineChoice && item.cellType == 26;
    self.chevronView.hidden = !showChevron;
    self.detailLabel.hidden = !(showChevron && item.detail.length > 0);
    self.detailLabel.text = item.detail;

    CGFloat alpha = item.isEnable ? 1.0 : 0.34;
    self.iconView.alpha = alpha;
    self.titleLabel.alpha = alpha;
    self.chevronView.alpha = alpha;
    self.detailLabel.alpha = alpha;
    self.infoButton.enabled = item.isEnable;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds), h = CGRectGetHeight(self.bounds);
    CGFloat cardX = 16.0, cardW = MAX(0.0, w - 32.0);
    self.cardView.frame = CGRectMake(cardX, 0.0, cardW, h);

    BOOL roundTop = self.firstRow;
    BOOL roundBottom = self.lastRow;
    if (roundTop || roundBottom) {
        self.cardView.layer.cornerRadius = 18.0;
        if (@available(iOS 13.0, *)) self.cardView.layer.cornerCurve = kCACornerCurveContinuous;
        CACornerMask mask = 0;
        if (roundTop) mask |= kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
        if (roundBottom) mask |= kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner;
        self.cardView.layer.maskedCorners = mask;
    } else {
        self.cardView.layer.cornerRadius = 0.0;
        self.cardView.layer.maskedCorners = 0;
    }

    self.iconView.frame = CGRectMake(18.0, (h - 24.0) * 0.5, 24.0, 24.0);
    CGFloat titleX = 53.0;
    CGFloat rightLimit = cardW - 14.0;

    if (!self.switchView.hidden) {
        self.switchView.frame = CGRectMake(cardW - 14.0 - 51.0, (h - 31.0) * 0.5, 51.0, 31.0);
        rightLimit = CGRectGetMinX(self.switchView.frame);
    }
    if (self.segmentedControl) {
        CGSize fit = [self.segmentedControl sizeThatFits:CGSizeZero];
        CGFloat maxSegW = MAX(112.0, cardW - titleX - 14.0 - 104.0);
        CGFloat segW = MIN(MIN(190.0, maxSegW), fit.width);
        self.segmentedControl.frame = CGRectMake(cardW - 14.0 - segW, (h - 30.0) * 0.5, segW, 30.0);
        rightLimit = CGRectGetMinX(self.segmentedControl.frame);
    } else if (!self.chevronView.hidden) {
        self.chevronView.frame = CGRectMake(cardW - 14.0 - 10.0, (h - 17.0) * 0.5, 10.0, 17.0);
        rightLimit = CGRectGetMinX(self.chevronView.frame);
    }

    CGFloat infoReserve = self.infoButton.hidden ? 0.0 : 24.0;
    if (!self.detailLabel.hidden) {
        CGFloat maxDetailW = MAX(40.0, rightLimit - 8.0 - titleX - infoReserve - 100.0);
        CGSize fit = [self.detailLabel sizeThatFits:CGSizeMake(CGFLOAT_MAX, 22.0)];
        CGFloat pillW = MIN(maxDetailW, MAX(30.0, ceil(fit.width) + 16.0));
        CGFloat pillX = rightLimit - 8.0 - pillW;
        self.detailLabel.frame = CGRectMake(pillX, (h - 22.0) * 0.5, pillW, 22.0);
        rightLimit = pillX;
    }

    CGFloat titleMaxX = rightLimit - 8.0 - infoReserve;
    CGFloat titleW = MAX(0.0, titleMaxX - titleX);
    self.titleLabel.frame = CGRectMake(titleX, 0.0, titleW, h);

    if (!self.infoButton.hidden) {
        CGSize fit = [self.titleLabel sizeThatFits:CGSizeMake(CGFLOAT_MAX, h)];
        CGFloat textW = MIN(ceil(fit.width), titleW);
        CGFloat infoX = MIN(titleX + textW + 2.0, rightLimit - 22.0);
        self.infoButton.frame = CGRectMake(infoX, (h - 22.0) * 0.5, 22.0, 22.0);
    } else {
        self.infoButton.frame = CGRectZero;
    }

    CGFloat lineH = 1.0 / UIScreen.mainScreen.scale;
    self.separator.frame = CGRectMake(52.0, h - lineH, MAX(0.0, cardW - 52.0 - 14.0), lineH);
    self.separator.hidden = self.lastRow;
}

- (void)setHighlighted:(BOOL)highlighted animated:(BOOL)animated {
    [super setHighlighted:highlighted animated:animated];
    UIColor *color = highlighted ? DKVeilHighlightColor() : DKVeilCardColor();
    if (animated) {
        [UIView animateWithDuration:0.12 animations:^{ self.cardView.backgroundColor = color; }];
    } else {
        self.cardView.backgroundColor = color;
    }
}

- (void)setSelected:(BOOL)selected animated:(BOOL)animated {
    [super setSelected:selected animated:animated];
    if (!selected) self.cardView.backgroundColor = DKVeilCardColor();
}

- (void)dk_infoTapped {
    NSString *info = DKSettingsItemInfo(self.item);
    if (!info.length) return;
    DKVeilHapticLight();
    NSString *reason = self.item.isEnable ? nil : DKSettingsLockReason(self.item);
    DKSettingsShowTip(self.infoButton, reason.length ? [NSString stringWithFormat:@"%@\n%@", info, reason] : info);
}

- (void)dk_switchChanged {
    AWESettingItemModel *item = self.item;
    if (!item || !item.isEnable) return;
    DKVeilHapticLight();
    void (^block)(void) = item.switchChangedBlock;
    if (block) block();
    __weak DKVeilRowCell *weakSelf = self;
    dispatch_async(dispatch_get_main_queue(), ^{
        DKVeilRowCell *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (strongSelf.item.isSwitchOn != strongSelf.switchView.isOn) {
            [strongSelf.switchView setOn:strongSelf.item.isSwitchOn animated:YES];
        }
        DKSettingsReloadCurrentPage();
    });
}

@end

#pragma mark - 分区头尾

@interface DKVeilSectionHeaderView : UITableViewHeaderFooterView
@property (nonatomic, strong) UILabel *label;
@end
@implementation DKVeilSectionHeaderView
- (instancetype)initWithReuseIdentifier:(NSString *)reuseIdentifier {
    if (!(self = [super initWithReuseIdentifier:reuseIdentifier])) return nil;
    self.contentView.backgroundColor = UIColor.clearColor;
    self.backgroundColor = UIColor.clearColor;
    _label = [[UILabel alloc] init];
    _label.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightRegular];
    _label.textColor = DKVeilSecondaryColor();
    [self.contentView addSubview:_label];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat h = CGRectGetHeight(self.contentView.bounds);
    _label.frame = CGRectMake(16.0, h - 6.0 - 18.0, MAX(0.0, CGRectGetWidth(self.contentView.bounds) - 32.0), 18.0);
}
@end

@interface DKVeilSectionFooterView : UITableViewHeaderFooterView
@property (nonatomic, strong) UILabel *label;
@end
@implementation DKVeilSectionFooterView
- (instancetype)initWithReuseIdentifier:(NSString *)reuseIdentifier {
    if (!(self = [super initWithReuseIdentifier:reuseIdentifier])) return nil;
    self.contentView.backgroundColor = UIColor.clearColor;
    self.backgroundColor = UIColor.clearColor;
    _label = [[UILabel alloc] init];
    _label.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightRegular];
    _label.textColor = DKVeilSecondaryColor();
    _label.numberOfLines = 0;
    [self.contentView addSubview:_label];
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.contentView.bounds);
    _label.frame = CGRectMake(16.0, 4.0, MAX(0.0, w - 32.0), MAX(0.0, CGRectGetHeight(self.contentView.bounds) - 8.0));
}
@end

#pragma mark - 设置页

@interface DKVeilSettingsPageViewController : UIViewController <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate>
@property (nonatomic, copy) NSString *pageTitle;
@property (nonatomic, copy) NSString *pageNote;
@property (nonatomic, assign) BOOL isRoot;
@property (nonatomic, strong) UITableView *table;
@property (nonatomic, strong) UIVisualEffectView *topBarBlur;
@property (nonatomic, strong) UIView *topBar;
@property (nonatomic, strong) UIButton *backButton;
@property (nonatomic, strong) UIButton *wrenchButton;
@property (nonatomic, strong) UILabel *navTitleLabel;
@property (nonatomic, strong) UIView *headerView;
@property (nonatomic, strong) DKVeilHeroView *heroView;
@property (nonatomic, strong) UITextField *searchField;
@property (nonatomic, strong) DKSearchIndex *searchIndex;
@property (nonatomic, strong) NSArray<DKSearchEntry *> *searchResults;
@property (nonatomic, assign) BOOL searching;
@property (nonatomic, assign) CGFloat heroHeight;
@property (nonatomic, assign) CGFloat lastHeaderWidth;
@property (nonatomic, assign) CGFloat tableTopInset;
@property (nonatomic, assign) BOOL didSetInitialOffset;
@property (nonatomic, assign) BOOL previousNavBarHidden;
@property (nonatomic, assign) BOOL savedNavBarHidden;
@property (nonatomic, strong) id appearanceObserver;
@end

@implementation DKVeilSettingsPageViewController

- (instancetype)initWithTitle:(NSString *)title sections:(NSArray *)sections note:(NSString *)note root:(BOOL)root {
    if (!(self = [super initWithNibName:nil bundle:nil])) return nil;
    _pageTitle = [title copy] ?: @"";
    _pageNote = [note copy] ?: @"";
    _isRoot = root;
    DKSettingsAttachPageViewModel(self, sections);
    return self;
}

- (void)dealloc {
    if (self.appearanceObserver) {
        [NSNotificationCenter.defaultCenter removeObserver:self.appearanceObserver];
    }
    [NSNotificationCenter.defaultCenter removeObserver:self];
}

- (UITableView *)tableView {
    return self.table;
}

- (UIStatusBarStyle)preferredStatusBarStyle {
    UIUserInterfaceStyle style = self.overrideUserInterfaceStyle;
    if (style == UIUserInterfaceStyleUnspecified) style = self.traitCollection.userInterfaceStyle;
    return style == UIUserInterfaceStyleDark ? UIStatusBarStyleLightContent : UIStatusBarStyleDarkContent;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.hidesBackButton = YES;
    self.view.backgroundColor = DKVeilCanvasColor();

    UIVisualEffect *barEffect = nil;
    if (@available(iOS 26.0, *)) {
        UIGlassEffect *glass = [UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular];
        glass.interactive = NO;
        barEffect = glass;
    } else {
        barEffect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterial];
    }
    self.topBarBlur = [[UIVisualEffectView alloc] initWithEffect:barEffect];
    self.topBarBlur.userInteractionEnabled = NO;
    self.topBarBlur.clipsToBounds = YES;
    [self.view addSubview:self.topBarBlur];

    self.topBar = [[UIView alloc] init];
    self.topBar.backgroundColor = UIColor.clearColor;
    [self.view addSubview:self.topBar];
    UIView *barLine = [[UIView alloc] init];
    barLine.tag = 8899;
    barLine.backgroundColor = DKVeilSeparatorColor();
    [self.topBar addSubview:barLine];

    self.backButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.backButton.backgroundColor = DKVeilButtonColor();
    self.backButton.layer.cornerRadius = 18.0;
    self.backButton.layer.borderWidth = 0.5;
    self.backButton.layer.borderColor = DKVeilBorderColor().CGColor;
    UIImageSymbolConfiguration *backConfig = DKVeilSymbolConfig(15.0, UIFontWeightSemibold);
    UIImage *backImage = [UIImage systemImageNamed:@"arrow.uturn.backward" withConfiguration:backConfig]
        ?: [UIImage systemImageNamed:@"arrow.left" withConfiguration:backConfig];
    [self.backButton setImage:[backImage imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] forState:UIControlStateNormal];
    self.backButton.tintColor = DKVeilTextColor();
    [self.backButton addTarget:self action:@selector(dk_backTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.topBar addSubview:self.backButton];

    self.wrenchButton = [UIButton buttonWithType:UIButtonTypeCustom];
    self.wrenchButton.backgroundColor = DKVeilButtonColor();
    self.wrenchButton.layer.cornerRadius = 18.0;
    self.wrenchButton.layer.borderWidth = 0.5;
    self.wrenchButton.layer.borderColor = DKVeilBorderColor().CGColor;
    UIImageSymbolConfiguration *wrenchConfig = DKVeilSymbolConfig(15.0, UIFontWeightMedium);
    UIImage *wrenchImage = [UIImage systemImageNamed:@"wrench.adjustable" withConfiguration:wrenchConfig]
        ?: [UIImage systemImageNamed:@"wrench" withConfiguration:wrenchConfig];
    [self.wrenchButton setImage:[wrenchImage imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate] forState:UIControlStateNormal];
    self.wrenchButton.tintColor = DKVeilTextColor();
    [self.wrenchButton addTarget:self action:@selector(dk_wrenchTapped) forControlEvents:UIControlEventTouchUpInside];
    [self.topBar addSubview:self.wrenchButton];

    self.navTitleLabel = [[UILabel alloc] init];
    self.navTitleLabel.text = @"DYveil";
    self.navTitleLabel.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightSemibold];
    self.navTitleLabel.textColor = DKVeilTextColor();
    self.navTitleLabel.textAlignment = NSTextAlignmentCenter;
    self.navTitleLabel.alpha = 1.0;
    [self.topBar addSubview:self.navTitleLabel];

    self.table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    self.table.backgroundColor = UIColor.clearColor;
    self.table.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.table.dataSource = self;
    self.table.delegate = self;
    self.table.rowHeight = 52.0;
    self.table.estimatedRowHeight = 0.0;
    self.table.estimatedSectionHeaderHeight = 0.0;
    self.table.estimatedSectionFooterHeight = 0.0;
    self.table.showsVerticalScrollIndicator = NO;
    self.table.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    if (@available(iOS 13.0, *)) self.table.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    if (@available(iOS 15.0, *)) self.table.sectionHeaderTopPadding = 0.0;
    [self.view addSubview:self.table];
    [self.view bringSubviewToFront:self.topBarBlur];
    [self.view bringSubviewToFront:self.topBar];

    self.headerView = [[UIView alloc] initWithFrame:CGRectZero];
    self.headerView.backgroundColor = UIColor.clearColor;
    if (self.isRoot) {
        self.heroView = [[DKVeilHeroView alloc] init];
        [self.heroView configureWithInfo:DKVeilCurrentUserInfo()];
        [self.headerView addSubview:self.heroView];
        self.searchField = [self dk_makeSearchField];
        [self.headerView addSubview:self.searchField];
    } else {
        UILabel *largeTitle = [[UILabel alloc] init];
        largeTitle.tag = 8801;
        largeTitle.text = self.pageTitle;
        largeTitle.font = [UIFont systemFontOfSize:28.0 weight:UIFontWeightBold];
        largeTitle.textColor = DKVeilTextColor();
        largeTitle.lineBreakMode = NSLineBreakByTruncatingTail;
        [self.headerView addSubview:largeTitle];
        if (self.pageNote.length) {
            UILabel *noteLabel = [[UILabel alloc] init];
            noteLabel.tag = 8802;
            noteLabel.text = self.pageNote;
            noteLabel.font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightRegular];
            noteLabel.textColor = DKVeilSecondaryColor();
            noteLabel.numberOfLines = 0;
            [self.headerView addSubview:noteLabel];
        }
    }
    self.table.tableHeaderView = self.headerView;

    [self dk_applyAppearance];

    __weak DKVeilSettingsPageViewController *weakSelf = self;
    self.appearanceObserver = [NSNotificationCenter.defaultCenter addObserverForName:DKPluginAppearanceDidChangeNotification
                                                                               object:nil
                                                                                queue:NSOperationQueue.mainQueue
                                                                           usingBlock:^(__unused NSNotification *note) {
        DKVeilSettingsPageViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf dk_applyAppearance];
        [strongSelf.tableView reloadData];
        [strongSelf.view setNeedsLayout];
    }];

    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(dk_keyboardWillChange:)
                                               name:UIKeyboardWillChangeFrameNotification object:nil];
}

- (UITextField *)dk_makeSearchField {
    UITextField *field = [[UITextField alloc] init];
    field.backgroundColor = DKVeilSearchColor();
    field.layer.cornerRadius = 21.0;
    field.layer.borderWidth = 0.5;
    field.layer.borderColor = DKVeilBorderColor().CGColor;
    field.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightRegular];
    field.textColor = DKVeilTextColor();
    field.tintColor = DKVeilTextColor();
    field.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"搜索"
        attributes:@{ NSForegroundColorAttributeName: DKVeilTertiaryColor(),
                      NSFontAttributeName: [UIFont systemFontOfSize:15.0 weight:UIFontWeightRegular] }];
    field.returnKeyType = UIReturnKeySearch;
    field.clearButtonMode = UITextFieldViewModeWhileEditing;
    field.delegate = self;
    field.autocorrectionType = UITextAutocorrectionTypeNo;
    field.autocapitalizationType = UITextAutocapitalizationTypeNone;

    UIView *left = [[UIView alloc] initWithFrame:CGRectMake(0.0, 0.0, 42.0, 42.0)];
    UIImageView *magnifier = [[UIImageView alloc] initWithImage:
        [UIImage systemImageNamed:@"magnifyingglass" withConfiguration:DKVeilSymbolConfig(16.0, UIFontWeightMedium)]];
    magnifier.tintColor = DKVeilSecondaryColor();
    magnifier.contentMode = UIViewContentModeCenter;
    magnifier.frame = CGRectMake(14.0, 11.0, 22.0, 20.0);
    [left addSubview:magnifier];
    field.leftView = left;
    field.leftViewMode = UITextFieldViewModeAlways;
    [field addTarget:self action:@selector(dk_searchChanged) forControlEvents:UIControlEventEditingChanged];
    return field;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    if (self.navigationController) {
        self.savedNavBarHidden = YES;
        self.previousNavBarHidden = self.navigationController.navigationBarHidden;
        [self.navigationController setNavigationBarHidden:YES animated:animated];
    }
    if (self.isRoot) DKSearchSetPagePath(self, @[]);
    DKSettingsSetCurrentPage(self);
    [self dk_applyAppearance];
    if (self.isRoot && self.heroView) [self.heroView configureWithInfo:DKVeilCurrentUserInfo()];
    DKSettingsReloadCurrentPage();
    [self.view setNeedsLayout];
}

- (void)viewWillDisappear:(BOOL)animated {
    [super viewWillDisappear:animated];
    if (self.savedNavBarHidden && self.navigationController) {
        [self.navigationController setNavigationBarHidden:self.previousNavBarHidden animated:animated];
    }
    self.savedNavBarHidden = NO;
}

- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    DKSearchConsumePendingReveal(self);
}

- (void)dk_applyAppearance {
    if (!self.isViewLoaded) return;
    UIUserInterfaceStyle style = DKPluginInterfaceStyle(self.view);
    if (style != UIUserInterfaceStyleUnspecified && self.overrideUserInterfaceStyle != style) {
        self.overrideUserInterfaceStyle = style;
    }
    self.view.backgroundColor = DKVeilCanvasColor();
    self.backButton.layer.borderColor = DKVeilBorderColor().CGColor;
    self.wrenchButton.layer.borderColor = DKVeilBorderColor().CGColor;
    self.searchField.layer.borderColor = DKVeilBorderColor().CGColor;
    [self setNeedsStatusBarAppearanceUpdate];
}

- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self dk_applyAppearance];
    [self.table reloadData];
    [self.view setNeedsLayout];
}

- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat w = CGRectGetWidth(self.view.bounds), h = CGRectGetHeight(self.view.bounds);
    CGFloat safeTop = self.view.safeAreaInsets.top;
    CGFloat barH = 44.0;
    self.topBarBlur.frame = CGRectMake(0.0, 0.0, w, safeTop + barH);
    self.topBar.frame = CGRectMake(0.0, safeTop, w, barH);
    self.backButton.frame = CGRectMake(16.0, (barH - 36.0) * 0.5, 36.0, 36.0);
    self.wrenchButton.frame = CGRectMake(w - 16.0 - 36.0, (barH - 36.0) * 0.5, 36.0, 36.0);
    self.navTitleLabel.frame = CGRectMake(70.0, 0.0, MAX(0.0, w - 140.0), barH);
    UIView *barLine = [self.topBar viewWithTag:8899];
    CGFloat lineH = 1.0 / UIScreen.mainScreen.scale;
    barLine.frame = CGRectMake(0.0, barH - lineH, w, lineH);
    self.table.frame = self.view.bounds;
    self.tableTopInset = safeTop + barH;
    CGFloat bottomInset = MAX(0.0, self.table.contentInset.bottom);
    self.table.contentInset = UIEdgeInsetsMake(self.tableTopInset, 0.0, bottomInset, 0.0);
    self.table.scrollIndicatorInsets = UIEdgeInsetsMake(self.tableTopInset, 0.0, bottomInset, 0.0);
    if (!self.didSetInitialOffset) {
        self.didSetInitialOffset = YES;
        self.table.contentOffset = CGPointMake(0.0, -self.tableTopInset);
    }
    [self dk_layoutHeaderForWidth:w];
}

- (void)dk_layoutHeaderForWidth:(CGFloat)width {
    if (width <= 0.0) return;
    CGFloat height = 0.0;
    if (self.isRoot) {
        self.heroHeight = [self.heroView heightForWidth:width];
        self.heroView.frame = CGRectMake(0.0, 0.0, width, self.heroHeight);
        self.searchField.frame = CGRectMake(16.0, self.heroHeight + 4.0, MAX(0.0, width - 32.0), 42.0);
        height = self.heroHeight + 4.0 + 42.0 + 12.0;
    } else {
        UILabel *title = [self.headerView viewWithTag:8801];
        title.frame = CGRectMake(16.0, 8.0, MAX(0.0, width - 32.0), 38.0);
        height = 8.0 + 38.0 + 4.0;
        UILabel *note = [self.headerView viewWithTag:8802];
        if (note) {
            CGFloat noteH = ceil([note sizeThatFits:CGSizeMake(MAX(0.0, width - 32.0), CGFLOAT_MAX)].height);
            note.frame = CGRectMake(16.0, height, MAX(0.0, width - 32.0), noteH);
            height += noteH + 4.0;
        }
        height += 6.0;
    }
    CGRect frame = CGRectMake(0.0, 0.0, width, height);
    if (CGRectEqualToRect(self.headerView.frame, frame) && self.table.tableHeaderView == self.headerView) return;
    self.headerView.frame = frame;
    self.table.tableHeaderView = self.headerView;
}

#pragma mark - 数据源

- (NSArray<AWESettingSectionModel *> *)dk_sections {
    NSArray *sections = DKSettingsPageSections(self);
    return [sections isKindOfClass:NSArray.class] ? sections : @[];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    if (self.searching) return 1;
    return (NSInteger)self.dk_sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (self.searching) return (NSInteger)self.searchResults.count;
    NSArray *sections = self.dk_sections;
    if (section < 0 || section >= (NSInteger)sections.count) return 0;
    AWESettingSectionModel *model = sections[(NSUInteger)section];
    return (NSInteger)model.itemArray.count;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    return 52.0;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    if (self.searching) return 8.0;
    NSArray *sections = self.dk_sections;
    if (section < 0 || section >= (NSInteger)sections.count) return 0.1;
    AWESettingSectionModel *model = sections[(NSUInteger)section];
    return model.sectionHeaderTitle.length ? 34.0 : 8.0;
}

- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    if (self.searching) return nil;
    NSArray *sections = self.dk_sections;
    if (section < 0 || section >= (NSInteger)sections.count) return nil;
    AWESettingSectionModel *model = sections[(NSUInteger)section];
    if (!model.sectionHeaderTitle.length) return nil;
    DKVeilSectionHeaderView *header = [tableView dequeueReusableHeaderFooterViewWithIdentifier:@"DKVeilSectionHeader"];
    if (!header) header = [[DKVeilSectionHeaderView alloc] initWithReuseIdentifier:@"DKVeilSectionHeader"];
    header.label.text = model.sectionHeaderTitle;
    return header;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    if (self.searching) return 0.1;
    NSArray *sections = self.dk_sections;
    if (section < 0 || section >= (NSInteger)sections.count) return 0.1;
    AWESettingSectionModel *model = sections[(NSUInteger)section];
    NSString *footer = model.sectionFooterTitle;
    if (!footer.length) return 0.1;
    CGFloat width = MAX(0.0, CGRectGetWidth(tableView.bounds) - 32.0);
    UIFont *font = [UIFont systemFontOfSize:12.0 weight:UIFontWeightRegular];
    CGRect rect = [footer boundingRectWithSize:CGSizeMake(width, CGFLOAT_MAX)
                                       options:NSStringDrawingUsesLineFragmentOrigin
                                    attributes:@{ NSFontAttributeName: font } context:nil];
    return ceil(rect.size.height) + 12.0;
}

- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section {
    if (self.searching) return nil;
    NSArray *sections = self.dk_sections;
    if (section < 0 || section >= (NSInteger)sections.count) return nil;
    AWESettingSectionModel *model = sections[(NSUInteger)section];
    if (!model.sectionFooterTitle.length) return nil;
    DKVeilSectionFooterView *footer = [tableView dequeueReusableHeaderFooterViewWithIdentifier:@"DKVeilSectionFooter"];
    if (!footer) footer = [[DKVeilSectionFooterView alloc] initWithReuseIdentifier:@"DKVeilSectionFooter"];
    footer.label.text = model.sectionFooterTitle;
    return footer;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *const cellID = @"DKVeilRowCell";
    DKVeilRowCell *cell = [tableView dequeueReusableCellWithIdentifier:cellID];
    if (!cell) cell = [[DKVeilRowCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:cellID];
    if (self.searching) {
        DKSearchEntry *entry = self.searchResults[(NSUInteger)indexPath.row];
        Class itemClass = NSClassFromString(@"AWESettingItemModel");
        AWESettingItemModel *item = itemClass ? (AWESettingItemModel *)[[itemClass alloc] init] : nil;
        item.identifier = entry.identifier;
        item.title = entry.title;
        item.svgIconImageName = entry.icon;
        item.detail = entry.lockReason.length ? @"不可用" : (entry.pageTitle.length ? entry.pageTitle : (entry.sectionHeader ?: @""));
        item.cellType = 26;
        item.isEnable = entry.lockReason.length == 0;
        [cell configureWithItem:item
                          first:indexPath.row == 0
                           last:indexPath.row == (NSInteger)self.searchResults.count - 1];
        return cell;
    }
    NSArray *sections = self.dk_sections;
    if (indexPath.section >= (NSInteger)sections.count) return cell;
    AWESettingSectionModel *model = sections[(NSUInteger)indexPath.section];
    if (indexPath.row >= (NSInteger)model.itemArray.count) return cell;
    AWESettingItemModel *item = model.itemArray[(NSUInteger)indexPath.row];
    [cell configureWithItem:item first:indexPath.row == 0 last:indexPath.row == (NSInteger)model.itemArray.count - 1];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:NO];
    if (self.searching) {
        if (indexPath.row >= (NSInteger)self.searchResults.count) return;
        DKSearchEntry *entry = self.searchResults[(NSUInteger)indexPath.row];
        if (entry.lockReason.length) return;
        DKVeilHapticLight();
        [self dk_clearSearch];
        DKSearchRevealTarget(self, entry);
        return;
    }
    NSArray *sections = self.dk_sections;
    if (indexPath.section >= (NSInteger)sections.count) return;
    AWESettingSectionModel *model = sections[(NSUInteger)indexPath.section];
    if (indexPath.row >= (NSInteger)model.itemArray.count) return;
    AWESettingItemModel *item = model.itemArray[(NSUInteger)indexPath.row];
    if (!item.isEnable) return;
    DKVeilHapticLight();
    if (item.cellTappedBlock) {
        DKSettingsSetCurrentPage(self);
        item.cellTappedBlock();
    }
}

#pragma mark - 搜索

- (void)dk_searchChanged {
    NSString *query = self.searchField.text ?: @"";
    if (query.length == 0) {
        self.searching = NO;
        self.searchResults = nil;
        [self.table reloadData];
        return;
    }
    if (!self.searchIndex) {
        self.searchIndex = [DKSearchIndex indexForPage:self pagePath:@[]];
    }
    self.searching = YES;
    self.searchResults = [self.searchIndex resultsForQuery:query] ?: @[];
    [self.table reloadData];
}

- (void)dk_clearSearch {
    self.searchField.text = @"";
    self.searching = NO;
    self.searchResults = nil;
    [self.table reloadData];
}

- (BOOL)textFieldShouldReturn:(UITextField *)textField {
    [textField resignFirstResponder];
    return YES;
}

- (BOOL)textFieldShouldClear:(UITextField *)textField {
    self.searching = NO;
    self.searchResults = nil;
    [self.table reloadData];
    return YES;
}

- (void)textFieldDidBeginEditing:(UITextField *)textField {
    [self.table setContentOffset:CGPointMake(0.0, -self.table.adjustedContentInset.top) animated:YES];
}

- (void)dk_keyboardWillChange:(NSNotification *)note {
    if (!self.searchField.isFirstResponder) return;
    CGRect frame = [note.userInfo[UIKeyboardFrameEndUserInfoKey] CGRectValue];
    CGRect local = [self.view convertRect:frame fromView:nil];
    CGFloat overlap = MAX(0.0, CGRectGetMaxY(self.table.frame) - CGRectGetMinY(local));
    self.table.contentInset = UIEdgeInsetsMake(self.tableTopInset, 0.0, overlap, 0.0);
    self.table.scrollIndicatorInsets = self.table.contentInset;
}

#pragma mark - 滚动与按钮

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {
}

- (void)dk_backTapped {
    DKVeilHapticLight();
    UINavigationController *nav = self.navigationController;
    if (nav && nav.viewControllers.count > 1) {
        [nav popViewControllerAnimated:YES];
    } else if (self.presentingViewController) {
        [self.presentingViewController dismissViewControllerAnimated:YES completion:nil];
    }
}

- (void)dk_wrenchTapped {
    DKVeilHapticLight();
    DKSettingsPage *target = nil;
    for (DKSettingsSection *section in DKSettingsLayoutMain()) {
        for (id row in section.rows) {
            if ([row isKindOfClass:DKSettingsPage.class] && [((DKSettingsPage *)row).title isEqualToString:@"数据与工具"]) {
                target = row;
                break;
            }
        }
        if (target) break;
    }
    if (!target || !self.navigationController) return;
    UIViewController *page = DKSettingsBuildPage(target);
    if (!page) return;
    if (target.identifier.length) DKSearchSetPagePath(page, @[ target.identifier ]);
    page.hidesBottomBarWhenPushed = YES;
    [self.navigationController pushViewController:page animated:YES];
}

@end

UIViewController *DKVeilMakePage(NSString *title, NSArray *sections, NSString *note, BOOL root) {
    return [[DKVeilSettingsPageViewController alloc] initWithTitle:title sections:sections ?: @[] note:note root:root];
}

UIViewController *DKVeilMakeRootPage(void) {
    return DKVeilMakePage(@"DYveil", DKSettingsMainSections(), nil, YES);
}
