//
//  DKMessageSkinView.m
//  DYKiller / Dye
//
//  消息页美化的界面：液态玻璃胶囊、筛选胶囊、分组卡片与会话行。
//

#import "DKMessageSkin.h"
#import "DKKeys.h"
#import "DKUtils.h"

#import <QuartzCore/QuartzCore.h>

@implementation DKMessageSkinItem
@end

@implementation DKMessageSkinSection
- (NSInteger)totalUnreadCount {
    NSInteger total = 0;
    for (DKMessageSkinItem *item in self.items) {
        if (item.unreadCount > 0) total += item.unreadCount;
    }
    return total;
}
- (BOOL)hasMutedUnreadDot {
    for (DKMessageSkinItem *item in self.items) {
        if (item.isMuted && (item.unreadCount > 0 || item.hasUnreadDot)) return YES;
    }
    return NO;
}
@end

static UIColor *DKMsgSkinInk(void) {
    return [UIColor colorWithWhite:1.0 alpha:0.96];
}
static UIColor *DKMsgSkinSecondaryInk(void) {
    return [UIColor colorWithWhite:1.0 alpha:0.62];
}
static UIColor *DKMsgSkinTertiaryInk(void) {
    return [UIColor colorWithWhite:1.0 alpha:0.46];
}
static BOOL DKMsgSkinGlassEnabled(void) {
    id stored = [NSUserDefaults.standardUserDefaults objectForKey:DKKeyMessageSkinGlass];
    return stored == nil ? YES : DKPrefBool(DKKeyMessageSkinGlass);
}

#pragma mark - 玻璃底

@interface DKMessageSkinGlassView : UIView
@property (nonatomic) BOOL interactive;
@property (nonatomic) BOOL clearStyle;
@property (nonatomic) CGFloat cornerRadius;
@property (nonatomic, strong) UIVisualEffectView *effectView;
@property (nonatomic, strong) UIView *tintView;
- (void)refreshGlass;
@end

@implementation DKMessageSkinGlassView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _cornerRadius = 24.0;
        _effectView = [[UIVisualEffectView alloc] initWithEffect:nil];
        _effectView.userInteractionEnabled = NO;
        [self addSubview:_effectView];
        _tintView = [UIView new];
        _tintView.userInteractionEnabled = NO;
        [self addSubview:_tintView];
        [self refreshGlass];
    }
    return self;
}

- (void)refreshGlass {
    self.backgroundColor = UIColor.clearColor;
    self.layer.cornerRadius = self.cornerRadius;
    if (@available(iOS 13.0, *)) self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.borderWidth = 0.8;
    self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;
    self.clipsToBounds = YES;
    if (!DKMsgSkinGlassEnabled()) {
        self.effectView.effect = nil;
        self.tintView.backgroundColor = [UIColor colorWithWhite:0.10 alpha:0.80];
        [self setNeedsLayout];
        return;
    }
    if (@available(iOS 26.0, *)) {
        UIGlassEffect *effect = [UIGlassEffect effectWithStyle:(self.clearStyle ? UIGlassEffectStyleClear : UIGlassEffectStyleRegular)];
        effect.interactive = self.interactive;
        self.effectView.effect = effect;
        self.tintView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:(self.clearStyle ? 0.04 : 0.06)];
    } else {
        self.effectView.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
        self.tintView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    }
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.effectView.frame = self.bounds;
    self.tintView.frame = self.bounds;
}

@end

#pragma mark - 筛选胶囊

@interface DKMessageSkinPillButton : UIButton
@property (nonatomic, strong) DKMessageSkinGlassView *glassView;
@property (nonatomic) BOOL selectedPill;
- (void)refreshPill;
@end

@implementation DKMessageSkinPillButton

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.glassView = [[DKMessageSkinGlassView alloc] initWithFrame:self.bounds];
        self.glassView.userInteractionEnabled = NO;
        self.glassView.cornerRadius = 19.0;
        self.glassView.interactive = YES;
        [self insertSubview:self.glassView atIndex:0];
        self.titleLabel.font = [UIFont systemFontOfSize:14.5 weight:UIFontWeightSemibold];
        [self setTitleColor:DKMsgSkinInk() forState:UIControlStateNormal];
        [self refreshPill];
    }
    return self;
}

- (void)setSelectedPill:(BOOL)selectedPill {
    _selectedPill = selectedPill;
    [self refreshPill];
}

- (void)refreshPill {
    self.glassView.cornerRadius = 19.0;
    self.glassView.clearStyle = NO;
    [self.glassView refreshGlass];
    self.glassView.tintView.backgroundColor = self.selectedPill
        ? [UIColor colorWithWhite:1.0 alpha:0.22] : [UIColor colorWithWhite:1.0 alpha:0.05];
    self.glassView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:(self.selectedPill ? 0.30 : 0.14)].CGColor;
    [self setTitleColor:(self.selectedPill ? DKMsgSkinInk() : DKMsgSkinSecondaryInk()) forState:UIControlStateNormal];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.glassView.frame = self.bounds;
    [self bringSubviewToFront:self.titleLabel];
}

@end

#pragma mark - 头像

static NSCache<NSString *, UIImage *> *DKMsgSkinAvatarCache(void) {
    static NSCache *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSCache new]; cache.countLimit = 200; });
    return cache;
}

@interface DKMessageSkinAvatarView : UIView
@property (nonatomic, copy, readonly) NSString *avatarURL;
@property (nonatomic, strong) UIImageView *imageView;
@property (nonatomic, strong) UILabel *placeholderLabel;
- (void)setAvatarURL:(NSString *)url placeholder:(NSString *)placeholder;
@end

@implementation DKMessageSkinAvatarView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.16];
        self.layer.cornerRadius = 22.0;
        self.clipsToBounds = YES;
        self.layer.borderWidth = 0.8;
        self.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.22].CGColor;

        _imageView = [[UIImageView alloc] initWithFrame:self.bounds];
        _imageView.contentMode = UIViewContentModeScaleAspectFill;
        _imageView.clipsToBounds = YES;
        _imageView.userInteractionEnabled = NO;
        [self addSubview:_imageView];

        _placeholderLabel = [UILabel new];
        _placeholderLabel.textAlignment = NSTextAlignmentCenter;
        _placeholderLabel.textColor = [UIColor colorWithWhite:1.0 alpha:0.82];
        _placeholderLabel.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightSemibold];
        _placeholderLabel.userInteractionEnabled = NO;
        [self addSubview:_placeholderLabel];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.imageView.frame = self.bounds;
    self.placeholderLabel.frame = self.bounds;
}

- (void)setAvatarURL:(NSString *)url placeholder:(NSString *)placeholder {
    _avatarURL = [url copy];
    NSString *text = placeholder.length ? [placeholder substringToIndex:1] : @"";
    self.placeholderLabel.text = text;
    UIImage *cached = url.length ? [DKMsgSkinAvatarCache() objectForKey:url] : nil;
    if (cached) {
        self.imageView.image = cached;
        self.placeholderLabel.hidden = YES;
        return;
    }
    self.imageView.image = nil;
    self.placeholderLabel.hidden = NO;
    NSURL *URL = url.length ? [NSURL URLWithString:url] : nil;
    if (!URL) return;
    NSString *expected = [url copy];
    __weak typeof(self) weakSelf = self;
    NSURLSessionDataTask *task = [NSURLSession.sharedSession dataTaskWithURL:URL
                                                          completionHandler:^(NSData *data, __unused NSURLResponse *response, NSError *error) {
        if (error || !data.length) return;
        UIImage *image = [UIImage imageWithData:data];
        if (!image) return;
        [DKMsgSkinAvatarCache() setObject:image forKey:expected];
        dispatch_async(dispatch_get_main_queue(), ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf || ![strongSelf.avatarURL isEqualToString:expected]) return;
            strongSelf.imageView.image = image;
            strongSelf.placeholderLabel.hidden = YES;
        });
    }];
    [task resume];
}

@end

#pragma mark - 会话行

@interface DKMessageSkinRowView : UIControl
@property (nonatomic, strong) DKMessageSkinAvatarView *avatarView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UILabel *timeLabel;
@property (nonatomic, strong) UILabel *badgeLabel;
@property (nonatomic, strong) UIView *dotView;
@property (nonatomic, strong) UIView *separator;
@property (nonatomic, copy) void (^onTap)(void);
@property (nonatomic, copy) void (^onLongPress)(CGPoint pointInWindow);
@property (nonatomic, weak) DKMessageSkinItem *item;
- (void)configureWithItem:(DKMessageSkinItem *)item;
@end

@implementation DKMessageSkinRowView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _avatarView = [[DKMessageSkinAvatarView alloc] initWithFrame:CGRectZero];
        [self addSubview:_avatarView];

        _titleLabel = [UILabel new];
        _titleLabel.font = [UIFont systemFontOfSize:15.5 weight:UIFontWeightSemibold];
        _titleLabel.textColor = DKMsgSkinInk();
        _titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _titleLabel.userInteractionEnabled = NO;
        [self addSubview:_titleLabel];

        _subtitleLabel = [UILabel new];
        _subtitleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightRegular];
        _subtitleLabel.textColor = DKMsgSkinSecondaryInk();
        _subtitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _subtitleLabel.userInteractionEnabled = NO;
        [self addSubview:_subtitleLabel];

        _timeLabel = [UILabel new];
        _timeLabel.font = [UIFont monospacedDigitSystemFontOfSize:11.5 weight:UIFontWeightRegular];
        _timeLabel.textColor = DKMsgSkinTertiaryInk();
        _timeLabel.textAlignment = NSTextAlignmentRight;
        _timeLabel.userInteractionEnabled = NO;
        [self addSubview:_timeLabel];

        _badgeLabel = [UILabel new];
        _badgeLabel.font = [UIFont monospacedDigitSystemFontOfSize:11.5 weight:UIFontWeightSemibold];
        _badgeLabel.textColor = UIColor.whiteColor;
        _badgeLabel.textAlignment = NSTextAlignmentCenter;
        _badgeLabel.backgroundColor = [UIColor colorWithRed:1.0 green:0.17 blue:0.27 alpha:1.0];
        _badgeLabel.layer.cornerRadius = 9.0;
        _badgeLabel.clipsToBounds = YES;
        _badgeLabel.hidden = YES;
        _badgeLabel.userInteractionEnabled = NO;
        [self addSubview:_badgeLabel];

        _dotView = [UIView new];
        _dotView.backgroundColor = [UIColor colorWithRed:1.0 green:0.17 blue:0.27 alpha:1.0];
        _dotView.layer.cornerRadius = 4.0;
        _dotView.hidden = YES;
        _dotView.userInteractionEnabled = NO;
        [self addSubview:_dotView];

        _separator = [UIView new];
        _separator.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
        _separator.userInteractionEnabled = NO;
        [self addSubview:_separator];

        [self addTarget:self action:@selector(handleTap) forControlEvents:UIControlEventTouchUpInside];

        UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
        longPress.minimumPressDuration = 0.42;
        longPress.allowableMovement = 14.0;
        longPress.cancelsTouchesInView = YES;
        [self addGestureRecognizer:longPress];
    }
    return self;
}

- (void)handleTap {
    if (self.onTap) self.onTap();
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)recognizer {
    if (recognizer.state != UIGestureRecognizerStateBegan) return;
    if (self.onLongPress) self.onLongPress([recognizer locationInView:self.window]);
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.backgroundColor = highlighted ? [UIColor colorWithWhite:1.0 alpha:0.08] : UIColor.clearColor;
}

- (void)configureWithItem:(DKMessageSkinItem *)item {
    self.item = item;
    [self.avatarView setAvatarURL:item.avatarURL placeholder:item.title];
    self.titleLabel.text = item.title.length ? item.title : @"抖音会话";
    self.subtitleLabel.text = item.subtitle ?: @"";
    self.timeLabel.text = item.timeText ?: @"";
    NSInteger unread = item.unreadCount;
    if (unread > 0) {
        self.badgeLabel.hidden = NO;
        self.dotView.hidden = YES;
        self.badgeLabel.text = unread > 99 ? @"99+" : [NSString stringWithFormat:@"%ld", (long)unread];
    } else if (item.hasUnreadDot) {
        self.badgeLabel.hidden = YES;
        self.dotView.hidden = NO;
    } else {
        self.badgeLabel.hidden = YES;
        self.dotView.hidden = YES;
    }
    self.titleLabel.alpha = item.isMuted ? 0.78 : 1.0;
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat h = CGRectGetHeight(self.bounds);
    self.avatarView.frame = CGRectMake(14.0, (h - 44.0) * 0.5, 44.0, 44.0);
    CGFloat right = w - 16.0;
    CGFloat timeW = 54.0;
    self.timeLabel.frame = CGRectMake(right - timeW, 14.0, timeW, 16.0);
    CGFloat badgeW = 0.0;
    if (!self.badgeLabel.hidden) {
        CGSize fit = [self.badgeLabel sizeThatFits:CGSizeMake(60.0, 18.0)];
        badgeW = MIN(54.0, MAX(20.0, ceil(fit.width) + 10.0));
        self.badgeLabel.frame = CGRectMake(right - badgeW, 35.0, badgeW, 18.0);
    } else {
        self.badgeLabel.frame = CGRectZero;
    }
    if (!self.dotView.hidden) {
        self.dotView.frame = CGRectMake(right - 8.0, 40.0, 8.0, 8.0);
    } else {
        self.dotView.frame = CGRectZero;
    }
    CGFloat textX = CGRectGetMaxX(self.avatarView.frame) + 12.0;
    CGFloat textW = MAX(0.0, right - timeW - 8.0 - textX);
    self.titleLabel.frame = CGRectMake(textX, 13.0, textW, 20.0);
    self.subtitleLabel.frame = CGRectMake(textX, 37.0, MAX(0.0, right - textX), 18.0);
    self.separator.frame = CGRectMake(textX, h - 0.5, MAX(0.0, w - textX - 14.0), 0.5);
}

@end

#pragma mark - 分组标题

@interface DKMessageSkinHeaderView : UIControl
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *badgeLabel;
@property (nonatomic, strong) UIView *mutedDot;
@property (nonatomic, strong) UIImageView *chevronView;
@property (nonatomic, copy) void (^onTap)(void);
- (void)configureWithSection:(DKMessageSkinSection *)section expanded:(BOOL)expanded;
@end

@implementation DKMessageSkinHeaderView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _iconView = [UIImageView new];
        _iconView.contentMode = UIViewContentModeScaleAspectFit;
        _iconView.tintColor = DKMsgSkinInk();
        _iconView.userInteractionEnabled = NO;
        [self addSubview:_iconView];

        _titleLabel = [UILabel new];
        _titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightRegular];
        _titleLabel.textColor = DKMsgSkinInk();
        _titleLabel.userInteractionEnabled = NO;
        [self addSubview:_titleLabel];

        _badgeLabel = [UILabel new];
        _badgeLabel.font = [UIFont monospacedDigitSystemFontOfSize:11.5 weight:UIFontWeightSemibold];
        _badgeLabel.textColor = UIColor.whiteColor;
        _badgeLabel.textAlignment = NSTextAlignmentCenter;
        _badgeLabel.backgroundColor = [UIColor colorWithRed:1.0 green:0.17 blue:0.27 alpha:1.0];
        _badgeLabel.layer.cornerRadius = 9.0;
        _badgeLabel.clipsToBounds = YES;
        _badgeLabel.hidden = YES;
        _badgeLabel.userInteractionEnabled = NO;
        [self addSubview:_badgeLabel];

        _mutedDot = [UIView new];
        _mutedDot.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.5];
        _mutedDot.layer.cornerRadius = 4.0;
        _mutedDot.hidden = YES;
        _mutedDot.userInteractionEnabled = NO;
        [self addSubview:_mutedDot];

        _chevronView = [UIImageView new];
        _chevronView.contentMode = UIViewContentModeCenter;
        _chevronView.tintColor = DKMsgSkinSecondaryInk();
        _chevronView.userInteractionEnabled = NO;
        [self addSubview:_chevronView];

        [self addTarget:self action:@selector(handleTap) forControlEvents:UIControlEventTouchUpInside];

        UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(handleLongPress:)];
        longPress.minimumPressDuration = 0.42;
        longPress.allowableMovement = 14.0;
        longPress.cancelsTouchesInView = YES;
        [self addGestureRecognizer:longPress];
    }
    return self;
}

- (void)handleTap {
    if (self.onTap) self.onTap();
}

- (void)handleLongPress:(UILongPressGestureRecognizer *)recognizer {
    if (recognizer.state != UIGestureRecognizerStateBegan) return;
    if (self.onLongPress) self.onLongPress([recognizer locationInView:self.window]);
}

- (void)configureWithSection:(DKMessageSkinSection *)section expanded:(BOOL)expanded {
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:13.0 weight:UIImageSymbolWeightMedium];
    self.iconView.image = [UIImage systemImageNamed:section.symbolName ?: @"bubble.left" withConfiguration:config];
    self.titleLabel.text = [NSString stringWithFormat:@"%@ (%lu)", section.title ?: @"", (unsigned long)section.items.count];
    self.chevronView.image = [UIImage systemImageNamed:(expanded ? @"chevron.up" : @"chevron.down") withConfiguration:config];
    NSInteger unread = section.totalUnreadCount;
    if (unread > 0) {
        self.badgeLabel.hidden = NO;
        self.mutedDot.hidden = YES;
        self.badgeLabel.text = unread > 99 ? @"99+" : [NSString stringWithFormat:@"%ld", (long)unread];
    } else {
        self.badgeLabel.hidden = YES;
        self.mutedDot.hidden = !section.hasMutedUnreadDot;
    }
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds);
    CGFloat h = CGRectGetHeight(self.bounds);
    self.iconView.frame = CGRectMake(16.0, (h - 20.0) * 0.5, 20.0, 20.0);
    self.chevronView.frame = CGRectMake(w - 16.0 - 16.0, (h - 16.0) * 0.5, 16.0, 16.0);
    CGFloat badgeRight = CGRectGetMinX(self.chevronView.frame) - 8.0;
    if (!self.badgeLabel.hidden) {
        CGSize fit = [self.badgeLabel sizeThatFits:CGSizeMake(60.0, 18.0)];
        CGFloat badgeW = MIN(54.0, MAX(20.0, ceil(fit.width) + 10.0));
        self.badgeLabel.frame = CGRectMake(badgeRight - badgeW, (h - 18.0) * 0.5, badgeW, 18.0);
    } else {
        self.badgeLabel.frame = CGRectZero;
    }
    if (!self.mutedDot.hidden) {
        self.mutedDot.frame = CGRectMake(badgeRight - 8.0, (h - 8.0) * 0.5, 8.0, 8.0);
    } else {
        self.mutedDot.frame = CGRectZero;
    }
    CGFloat titleX = CGRectGetMaxX(self.iconView.frame) + 10.0;
    CGFloat titleW = MAX(0.0, badgeRight - titleX - 4.0);
    self.titleLabel.frame = CGRectMake(titleX, (h - 20.0) * 0.5, titleW, 20.0);
}

@end

#pragma mark - 分组卡片

@interface DKMessageSkinCardView : UIView
@property (nonatomic, strong) DKMessageSkinGlassView *glassView;
@property (nonatomic, strong) UIStackView *contentStack;
@property (nonatomic, strong) DKMessageSkinHeaderView *headerView;
@property (nonatomic, strong) UIStackView *rowsStack;
@property (nonatomic, copy) DKMessageSkinSection *section;
@property (nonatomic) BOOL expanded;
@property (nonatomic, copy) void (^onToggle)(void);
@property (nonatomic, copy) void (^onSelectItem)(DKMessageSkinItem *item);
@property (nonatomic, copy) void (^onLongPressItem)(DKMessageSkinItem *item, CGPoint pointInWindow);
- (void)configureWithSection:(DKMessageSkinSection *)section expanded:(BOOL)expanded;
- (void)refreshAppearance;
@end

@implementation DKMessageSkinCardView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.glassView = [[DKMessageSkinGlassView alloc] initWithFrame:self.bounds];
        self.glassView.cornerRadius = 24.0;
        self.glassView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:self.glassView];

        self.contentStack = [UIStackView new];
        self.contentStack.axis = UILayoutConstraintAxisVertical;
        self.contentStack.spacing = 0.0;
        self.contentStack.alignment = UIStackViewAlignmentFill;
        self.contentStack.translatesAutoresizingMaskIntoConstraints = NO;
        [self addSubview:self.contentStack];
        [NSLayoutConstraint activateConstraints:@[
            [self.contentStack.topAnchor constraintEqualToAnchor:self.topAnchor],
            [self.contentStack.leadingAnchor constraintEqualToAnchor:self.leadingAnchor],
            [self.contentStack.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
            [self.contentStack.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        ]];

        self.headerView = [[DKMessageSkinHeaderView alloc] initWithFrame:CGRectZero];
        [self.headerView.heightAnchor constraintEqualToConstant:54.0].active = YES;
        [self.contentStack addArrangedSubview:self.headerView];

        self.rowsStack = [UIStackView new];
        self.rowsStack.axis = UILayoutConstraintAxisVertical;
        self.rowsStack.spacing = 0.0;
        self.rowsStack.alignment = UIStackViewAlignmentFill;
        [self.contentStack addArrangedSubview:self.rowsStack];

        __weak typeof(self) weakSelf = self;
        self.headerView.onTap = ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            if (strongSelf.onToggle) strongSelf.onToggle();
        };
    }
    return self;
}

- (void)configureWithSection:(DKMessageSkinSection *)section expanded:(BOOL)expanded {
    self.section = section;
    self.expanded = expanded;
    [self.headerView configureWithSection:section expanded:expanded];
    for (UIView *view in [NSArray arrayWithArray:self.rowsStack.arrangedSubviews]) {
        [self.rowsStack removeArrangedSubview:view];
        [view removeFromSuperview];
    }
    self.rowsStack.hidden = !expanded || section.items.count == 0;
    if (!self.rowsStack.hidden) {
        __weak typeof(self) weakSelf = self;
        for (DKMessageSkinItem *item in section.items) {
            DKMessageSkinRowView *row = [[DKMessageSkinRowView alloc] initWithFrame:CGRectZero];
            [row.heightAnchor constraintEqualToConstant:72.0].active = YES;
            [row configureWithItem:item];
            row.onTap = ^{
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf) return;
                if (strongSelf.onSelectItem) strongSelf.onSelectItem(item);
            };
            row.onLongPress = ^(CGPoint pointInWindow) {
                __strong typeof(weakSelf) strongSelf = weakSelf;
                if (!strongSelf) return;
                if (strongSelf.onLongPressItem) strongSelf.onLongPressItem(item, pointInWindow);
            };
            [self.rowsStack addArrangedSubview:row];
        }
    }
}

- (void)refreshAppearance {
    [self.glassView refreshGlass];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.glassView.frame = self.bounds;
}

@end

#pragma mark - 消息页美化主视图

@interface DKMessageSkinView () <UIScrollViewDelegate>
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIStackView *contentStack;
@property (nonatomic, strong) UIStackView *pillsStack;
@property (nonatomic, strong) NSMutableArray<DKMessageSkinPillButton *> *pillButtons;
@property (nonatomic, strong) UIStackView *sectionsStack;
@property (nonatomic, strong) NSMutableDictionary<NSString *, NSNumber *> *expandedState;
@end

@implementation DKMessageSkinView

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.clearColor;
        _expandedState = [NSMutableDictionary dictionary];

        _scrollView = [[UIScrollView alloc] initWithFrame:self.bounds];
        _scrollView.backgroundColor = UIColor.clearColor;
        _scrollView.alwaysBounceVertical = YES;
        _scrollView.showsVerticalScrollIndicator = NO;
        _scrollView.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
        _scrollView.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [self addSubview:_scrollView];

        _contentStack = [UIStackView new];
        _contentStack.axis = UILayoutConstraintAxisVertical;
        _contentStack.spacing = 12.0;
        _contentStack.alignment = UIStackViewAlignmentFill;
        _contentStack.translatesAutoresizingMaskIntoConstraints = NO;
        [_scrollView addSubview:_contentStack];
        [NSLayoutConstraint activateConstraints:@[
            [_contentStack.topAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.topAnchor constant:8.0],
            [_contentStack.leadingAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.leadingAnchor constant:16.0],
            [_contentStack.trailingAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.trailingAnchor constant:-16.0],
            [_contentStack.bottomAnchor constraintEqualToAnchor:_scrollView.contentLayoutGuide.bottomAnchor constant:-130.0],
            [_contentStack.widthAnchor constraintEqualToAnchor:_scrollView.frameLayoutGuide.widthAnchor constant:-32.0],
        ]];

        _pillsStack = [UIStackView new];
        _pillsStack.axis = UILayoutConstraintAxisHorizontal;
        _pillsStack.spacing = 8.0;
        _pillsStack.distribution = UIStackViewDistributionFillEqually;
        _pillsStack.alignment = UIStackViewAlignmentFill;
        [_pillsStack.heightAnchor constraintEqualToConstant:38.0].active = YES;
        _pillButtons = [NSMutableArray array];
        NSArray<NSString *> *titles = @[ @"全部", @"未读", @"置顶", @"群聊" ];
        for (NSUInteger i = 0; i < titles.count; i++) {
            DKMessageSkinPillButton *button = [[DKMessageSkinPillButton alloc] initWithFrame:CGRectZero];
            [button setTitle:titles[i] forState:UIControlStateNormal];
            button.tag = (NSInteger)i;
            [button addTarget:self action:@selector(pillTapped:) forControlEvents:UIControlEventTouchUpInside];
            [_pillButtons addObject:button];
            [_pillsStack addArrangedSubview:button];
        }
        [_contentStack addArrangedSubview:_pillsStack];

        _sectionsStack = [UIStackView new];
        _sectionsStack.axis = UILayoutConstraintAxisVertical;
        _sectionsStack.spacing = 12.0;
        _sectionsStack.alignment = UIStackViewAlignmentFill;
        [_contentStack addArrangedSubview:_sectionsStack];
    }
    return self;
}

- (BOOL)pillsEnabled {
    id stored = [NSUserDefaults.standardUserDefaults objectForKey:DKKeyMessageSkinPills];
    return stored == nil ? YES : DKPrefBool(DKKeyMessageSkinPills);
}

- (void)setSections:(NSArray<DKMessageSkinSection *> *)sections {
    _sections = [sections copy];
    [self rebuildCards];
}

- (void)setFilterIndex:(NSInteger)filterIndex {
    filterIndex = MAX(0, MIN(3, filterIndex));
    if (_filterIndex == filterIndex) return;
    _filterIndex = filterIndex;
    [self rebuildCards];
}

- (void)pillTapped:(DKMessageSkinPillButton *)sender {
    self.filterIndex = sender.tag;
}

- (BOOL)isSectionExpanded:(NSString *)identifier {
    NSNumber *value = self.expandedState[identifier];
    return value ? value.boolValue : YES;
}

- (NSArray<DKMessageSkinSection *> *)filteredSections {
    NSMutableArray<DKMessageSkinSection *> *out = [NSMutableArray array];
    NSInteger filter = self.filterIndex;
    for (DKMessageSkinSection *section in self.sections) {
        if (filter == 2 && ![section.identifier isEqualToString:@"pinned"]) continue;
        if (filter == 3 && ![section.identifier isEqualToString:@"groups"]) continue;
        NSArray<DKMessageSkinItem *> *items = section.items;
        if (filter == 1) {
            NSMutableArray *unread = [NSMutableArray array];
            for (DKMessageSkinItem *item in items) {
                if (item.unreadCount > 0 || item.hasUnreadDot) [unread addObject:item];
            }
            if (!unread.count) continue;
            items = unread;
        }
        DKMessageSkinSection *copy = [DKMessageSkinSection new];
        copy.identifier = section.identifier;
        copy.title = section.title;
        copy.symbolName = section.symbolName;
        copy.items = items;
        [out addObject:copy];
    }
    return out;
}

- (void)rebuildCards {
    self.pillsStack.hidden = ![self pillsEnabled];
    for (NSUInteger i = 0; i < self.pillButtons.count; i++) {
        self.pillButtons[i].selectedPill = ((NSInteger)i == self.filterIndex);
    }
    for (UIView *view in [NSArray arrayWithArray:self.sectionsStack.arrangedSubviews]) {
        [self.sectionsStack removeArrangedSubview:view];
        [view removeFromSuperview];
    }
    NSArray<DKMessageSkinSection *> *sections = [self filteredSections];
    __weak typeof(self) weakSelf = self;
    for (DKMessageSkinSection *section in sections) {
        DKMessageSkinCardView *card = [[DKMessageSkinCardView alloc] initWithFrame:CGRectZero];
        BOOL expanded = [self isSectionExpanded:section.identifier];
        [card configureWithSection:section expanded:expanded];
        card.onToggle = ^{
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (!strongSelf) return;
            BOOL now = ![strongSelf isSectionExpanded:section.identifier];
            strongSelf.expandedState[section.identifier ?: @""] = @(now);
            [strongSelf rebuildCards];
        };
        card.onSelectItem = ^(DKMessageSkinItem *item) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (strongSelf.onSelectItem) strongSelf.onSelectItem(item);
        };
        card.onLongPressItem = ^(DKMessageSkinItem *item, CGPoint pointInWindow) {
            __strong typeof(weakSelf) strongSelf = weakSelf;
            if (strongSelf.onLongPressItem) strongSelf.onLongPressItem(item, pointInWindow);
        };
        [self.sectionsStack addArrangedSubview:card];
    }
    if (self.sectionsStack.arrangedSubviews.count == 0) {
        UILabel *empty = [UILabel new];
        empty.text = self.filterIndex == 1 ? @"没有未读消息" : @"暂无会话";
        empty.textAlignment = NSTextAlignmentCenter;
        empty.font = [UIFont systemFontOfSize:14.0 weight:UIFontWeightMedium];
        empty.textColor = DKMsgSkinSecondaryInk();
        empty.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
        empty.layer.cornerRadius = 16.0;
        empty.clipsToBounds = YES;
        [empty.heightAnchor constraintEqualToConstant:72.0].active = YES;
        [self.sectionsStack addArrangedSubview:empty];
    }
}

- (void)reloadWithSections:(NSArray<DKMessageSkinSection *> *)sections {
    CGPoint offset = self.scrollView.contentOffset;
    self.sections = sections;
    [self layoutIfNeeded];
    self.scrollView.contentOffset = offset;
}

- (void)refreshAppearance {
    for (UIView *view in self.sectionsStack.arrangedSubviews) {
        if ([view isKindOfClass:DKMessageSkinCardView.class]) [(DKMessageSkinCardView *)view refreshAppearance];
    }
    for (DKMessageSkinPillButton *button in self.pillButtons) [button refreshPill];
}

@end

#pragma mark - 顶部胶囊与壁纸

@implementation DKMessageSkinCapsuleView {
    DKMessageSkinGlassView *_glassView;
    UILabel *_titleLabel;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.clearColor;
        _glassView = [[DKMessageSkinGlassView alloc] initWithFrame:self.bounds];
        _glassView.cornerRadius = 18.0;
        _glassView.interactive = NO;
        _glassView.userInteractionEnabled = NO;
        [self addSubview:_glassView];

        _titleLabel = [UILabel new];
        _titleLabel.text = @"消息";
        _titleLabel.textAlignment = NSTextAlignmentCenter;
        _titleLabel.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightBold];
        _titleLabel.textColor = DKMsgSkinInk();
        _titleLabel.userInteractionEnabled = NO;
        [self addSubview:_titleLabel];
        [self refreshAppearance];
    }
    return self;
}

- (UILabel *)titleLabel {
    return _titleLabel;
}

- (void)refreshAppearance {
    _glassView.clearStyle = DKPrefBool(DKKeyMessageSkinGlassClear);
    [_glassView refreshGlass];
    _titleLabel.textColor = DKMsgSkinInk();
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _glassView.frame = self.bounds;
    _titleLabel.frame = self.bounds;
}

@end

@implementation DKMessageSkinBackdropView {
    CAGradientLayer *_gradientLayer;
    UIView *_dimView;
    UIImageView *_imageView;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = [UIColor colorWithRed:0.03 green:0.05 blue:0.10 alpha:1.0];
        self.clipsToBounds = YES;

        _gradientLayer = [CAGradientLayer layer];
        _gradientLayer.colors = @[
            (__bridge id)[UIColor colorWithRed:0.06 green:0.11 blue:0.20 alpha:1.0].CGColor,
            (__bridge id)[UIColor colorWithRed:0.02 green:0.04 blue:0.09 alpha:1.0].CGColor,
            (__bridge id)[UIColor colorWithRed:0.01 green:0.02 blue:0.05 alpha:1.0].CGColor,
        ];
        _gradientLayer.startPoint = CGPointMake(0.0, 0.0);
        _gradientLayer.endPoint = CGPointMake(1.0, 1.0);
        [self.layer addSublayer:_gradientLayer];

        _imageView = [[UIImageView alloc] initWithFrame:self.bounds];
        _imageView.contentMode = UIViewContentModeScaleAspectFill;
        _imageView.clipsToBounds = YES;
        _imageView.hidden = YES;
        [self addSubview:_imageView];

        _dimView = [UIView new];
        _dimView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.35];
        _dimView.userInteractionEnabled = NO;
        [self addSubview:_dimView];
    }
    return self;
}

- (UIImageView *)imageView {
    return _imageView;
}

- (void)setDimAlpha:(CGFloat)dimAlpha {
    _dimAlpha = MAX(0.0, MIN(0.9, dimAlpha));
    [self updateDim];
}

- (void)setWallpaperImage:(UIImage *)image {
    _imageView.image = image;
    _imageView.hidden = (image == nil);
    _gradientLayer.hidden = (image != nil);
    [self updateDim];
    [self setNeedsLayout];
}

- (void)updateDim {
    _dimView.backgroundColor = [UIColor colorWithWhite:0.0 alpha:(_imageView.image ? _dimAlpha : 0.15)];
}

- (void)refreshAppearance {
    [self updateDim];
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _gradientLayer.frame = self.bounds;
    _imageView.frame = self.bounds;
    _dimView.frame = self.bounds;
}

@end
