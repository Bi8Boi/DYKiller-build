// DKCacheManager.xm — 缓存管理（参考 DY778 DY778CacheCleaner.m，MIT）。
// 统计 Library/Caches、tmp、gurd_cache、BDByteCast、kitelog 占用；支持手动清理、
// 启动/后台返回清理，以及按容量上限、时间上限自动清理最旧文件。

#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DKPrompt.h"
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <dispatch/dispatch.h>
#import <QuartzCore/QuartzCore.h>

static dispatch_queue_t gDKCacheQueue;
static dispatch_source_t gDKCacheTimer;
static uint64_t gDKCacheTotalBytes;
static NSUInteger gDKCacheFileCount;
static BOOL gDKCacheScanning;
static BOOL gDKCacheSeenActive;
static BOOL gDKCacheBackgrounded;
static __weak UIViewController *gDKCachePage;
static __weak AWESettingItemModel *gDKCacheStatsItem;
static BOOL gDKCacheHooksInstalled;
static BOOL gDKCacheHasStats;

@protocol DKCachePageStatsDelegate <NSObject>
- (void)dkCacheReloadStats;
@end
@class DKCachePageViewController;
static __weak id<DKCachePageStatsDelegate> gDKCachePageVC;

static NSString *const kDKCacheLastCleanTimeKey = @"DYKillerCacheLastCleanTime";
static NSString *const kDKCacheLastCleanBytesKey = @"DYKillerCacheLastCleanBytes";
static NSString *const kDKCacheLastCleanCountKey = @"DYKillerCacheLastCleanCount";

static void DKCacheInstallHooks(void);
static void DKCacheHandleLaunchOrReturn(void);
static void DKCacheConfirmClean(UIViewController *presenter);

static NSString *DKCacheFormatBytes(uint64_t bytes) {
    if (!bytes) return @"0 MB";
    if (bytes < 104858ULL) return @"<0.1 MB";
    if (bytes < 1073741824ULL) return [NSString stringWithFormat:@"%.1f MB", (double)bytes / 1048576.0];
    return [NSString stringWithFormat:@"%.2f GB", (double)bytes / 1073741824.0];
}

static void DKCacheRecordLastClean(uint64_t bytes, NSUInteger count) {
    if (!count) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setDouble:NSDate.date.timeIntervalSince1970 forKey:kDKCacheLastCleanTimeKey];
    [defaults setObject:@(bytes) forKey:kDKCacheLastCleanBytesKey];
    [defaults setInteger:(NSInteger)count forKey:kDKCacheLastCleanCountKey];
}

static NSTimeInterval DKCacheLastCleanTime(void) {
    return [NSUserDefaults.standardUserDefaults doubleForKey:kDKCacheLastCleanTimeKey];
}

static uint64_t DKCacheLastCleanBytes(void) {
    return [[NSUserDefaults.standardUserDefaults objectForKey:kDKCacheLastCleanBytesKey] unsignedLongLongValue];
}

static NSUInteger DKCacheLastCleanCount(void) {
    NSInteger value = [NSUserDefaults.standardUserDefaults integerForKey:kDKCacheLastCleanCountKey];
    return value > 0 ? (NSUInteger)value : 0;
}

static NSArray<NSString *> *DKCacheRootPaths(void) {
    NSString *home = NSHomeDirectory();
    NSArray *relative = @[@"Library/Caches", @"tmp", @"Library/Application Support/gurd_cache",
                          @"Library/BDByteCast", @"Library/kitelog"];
    NSMutableArray *roots = [NSMutableArray array];
    for (NSString *path in relative) {
        NSString *full = [home stringByAppendingPathComponent:path];
        if ([NSFileManager.defaultManager fileExistsAtPath:full]) [roots addObject:full];
    }
    return roots;
}

static BOOL DKCacheIsProtectedPath(NSString *path) {
    if (!path.length) return YES;
    NSString *lower = path.lowercaseString;
    if ([lower containsString:@"/dykiller"] || [lower containsString:@"/dy778"]
        || [lower containsString:@"/com.dy778"] || [lower containsString:@"/com.dykiller"]) return YES;
    NSString *name = path.lastPathComponent.lowercaseString;
    if ([name hasPrefix:@"dykiller"] || [name hasPrefix:@"dy778"]) return YES;
    return NO;
}

static NSDictionary *DKCacheScan(void) {
    NSMutableArray<NSDictionary *> *files = [NSMutableArray array];
    uint64_t total = 0;
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *root in DKCacheRootPaths()) {
        NSURL *rootURL = [NSURL fileURLWithPath:root isDirectory:YES];
        NSDirectoryEnumerator<NSURL *> *enumerator =
            [fm enumeratorAtURL:rootURL includingPropertiesForKeys:@[NSURLIsRegularFileKey, NSURLFileSizeKey,
                                                                       NSURLContentModificationDateKey]
                         options:0 errorHandler:^BOOL(__unused NSURL *url, __unused NSError *error) { return YES; }];
        for (NSURL *url in enumerator) {
            NSNumber *isRegular = nil;
            if (![url getResourceValue:&isRegular forKey:NSURLIsRegularFileKey error:nil] || !isRegular.boolValue) continue;
            NSString *path = url.path;
            if (DKCacheIsProtectedPath(path)) continue;
            NSNumber *sizeNumber = nil;
            if (![url getResourceValue:&sizeNumber forKey:NSURLFileSizeKey error:nil]) continue;
            uint64_t size = sizeNumber.unsignedLongLongValue;
            NSDate *date = nil;
            [url getResourceValue:&date forKey:NSURLContentModificationDateKey error:nil];
            total += size;
            [files addObject:@{@"url": url, @"path": path, @"size": @(size),
                               @"date": date ?: NSDate.date}];
        }
    }
    return @{@"totalBytes": @(total), @"count": @(files.count), @"files": files};
}

static void DKCacheUpdateStats(uint64_t bytes, NSUInteger count) {
    gDKCacheTotalBytes = bytes;
    gDKCacheFileCount = count;
    gDKCacheHasStats = YES;
    AWESettingItemModel *item = gDKCacheStatsItem;
    if (item) {
        item.detail = [NSString stringWithFormat:@"占用 %@ · %lu 个文件",
                       DKCacheFormatBytes(bytes), (unsigned long)count];
    }
    id<DKCachePageStatsDelegate> page = gDKCachePageVC;
    if (page) [page dkCacheReloadStats];
}

static void DKCacheShowPrompt(NSString *title, NSString *subtitle, BOOL success) {
    DKPromptContent *content = [DKPromptContent new];
    content.icon = [UIImage systemImageNamed:success ? @"checkmark" : @"internaldrive"
                          withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:15
                                                                                              weight:UIImageSymbolWeightSemibold]];
    content.title = title;
    content.subtitle = subtitle;
    content.capsule = YES;
    content.tone = success ? DKPromptToneSuccess : DKPromptToneInformation;
    UIWindowScene *scene = nil;
    for (UIScene *candidate in UIApplication.sharedApplication.connectedScenes) {
        if ([candidate isKindOfClass:UIWindowScene.class] && candidate.activationState == UISceneActivationStateForegroundActive) {
            scene = (UIWindowScene *)candidate;
            break;
        }
    }
    if (!scene) {
        for (UIScene *candidate in UIApplication.sharedApplication.connectedScenes) {
            if ([candidate isKindOfClass:UIWindowScene.class]) { scene = (UIWindowScene *)candidate; break; }
        }
    }
    DKPromptDismissOwner(@"cache", scene);
    DKPromptPostResult(content, scene, @"cache");
}

static void DKCacheRemoveFiles(NSArray<NSDictionary *> *files, void (^completion)(uint64_t, NSUInteger, BOOL)) {
    NSFileManager *fm = NSFileManager.defaultManager;
    uint64_t deleted = 0;
    NSUInteger count = 0;
    BOOL partial = NO;
    for (NSDictionary *file in files) {
        NSString *path = file[@"path"];
        if (!path.length || DKCacheIsProtectedPath(path)) continue;
        NSError *error = nil;
        if ([fm removeItemAtPath:path error:&error]) {
            deleted += [file[@"size"] unsignedLongLongValue];
            count++;
        } else if (error) {
            partial = YES;
        }
    }
    if (completion) completion(deleted, count, partial);
}

static void DKCacheCleanAllAsync(NSString *reason, void (^completion)(NSDictionary *)) {
    if (!gDKCacheQueue) gDKCacheQueue = dispatch_queue_create("com.dykiller.cache", DISPATCH_QUEUE_SERIAL);
    dispatch_async(gDKCacheQueue, ^{
        NSDictionary *before = DKCacheScan();
        __block uint64_t deleted = 0;
        __block NSUInteger deletedCount = 0;
        __block BOOL partial = NO;
        DKCacheRemoveFiles(before[@"files"], ^(uint64_t bytes, NSUInteger count, BOOL skipped) {
            deleted = bytes; deletedCount = count; partial = skipped;
        });
        NSDictionary *after = DKCacheScan();
        NSDictionary *result = @{@"deletedBytes": @(deleted), @"deletedCount": @(deletedCount),
                                 @"totalBytes": after[@"totalBytes"], @"count": after[@"count"],
                                 @"partial": @(partial), @"reason": reason ?: @""};
        dispatch_async(dispatch_get_main_queue(), ^{
            if (deletedCount > 0) DKCacheRecordLastClean(deleted, deletedCount);
            DKCacheUpdateStats([after[@"totalBytes"] unsignedLongLongValue],
                               [after[@"count"] unsignedIntegerValue]);
            if (completion) completion(result);
        });
    });
}

static void DKCacheCleanByRulesAsync(void (^completion)(NSDictionary *)) {
    if (!DKPrefBool(DKKeyCacheEnabled)) return;
    NSInteger maxMB = DKPrefInteger(DKKeyCacheMaxMB);
    NSInteger maxAgeHours = DKPrefInteger(DKKeyCacheMaxAgeHours);
    if (maxMB <= 0 && maxAgeHours <= 0) return;
    if (!gDKCacheQueue) gDKCacheQueue = dispatch_queue_create("com.dykiller.cache", DISPATCH_QUEUE_SERIAL);
    dispatch_async(gDKCacheQueue, ^{
        NSDictionary *before = DKCacheScan();
        NSArray<NSDictionary *> *files = before[@"files"];
        NSArray *sorted = [files sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
            return [a[@"date"] compare:b[@"date"]];
        }];
        uint64_t total = [before[@"totalBytes"] unsignedLongLongValue];
        NSTimeInterval now = NSDate.date.timeIntervalSince1970;
        NSMutableArray<NSDictionary *> *toDelete = [NSMutableArray array];
        for (NSDictionary *file in sorted) {
            BOOL over = maxMB > 0 && total > (uint64_t)maxMB * 1024ULL * 1024ULL;
            BOOL old = maxAgeHours > 0
                && now - [file[@"date"] timeIntervalSince1970] > (double)maxAgeHours * 3600.0;
            if (!over && !old) {
                if (!old && !over) break;
                continue;
            }
            if (DKCacheIsProtectedPath(file[@"path"])) continue;
            [toDelete addObject:file];
            total -= MIN(total, [file[@"size"] unsignedLongLongValue]);
        }
        __block uint64_t deleted = 0;
        __block NSUInteger deletedCount = 0;
        __block BOOL partial = NO;
        DKCacheRemoveFiles(toDelete, ^(uint64_t bytes, NSUInteger count, BOOL skipped) {
            deleted = bytes; deletedCount = count; partial = skipped;
        });
        NSDictionary *after = DKCacheScan();
        NSDictionary *result = @{@"deletedBytes": @(deleted), @"deletedCount": @(deletedCount),
                                 @"totalBytes": after[@"totalBytes"], @"count": after[@"count"],
                                 @"partial": @(partial), @"reason": @"rules"};
        dispatch_async(dispatch_get_main_queue(), ^{
            if (deletedCount > 0) DKCacheRecordLastClean(deleted, deletedCount);
            DKCacheUpdateStats([after[@"totalBytes"] unsignedLongLongValue],
                               [after[@"count"] unsignedIntegerValue]);
            if (completion) completion(result);
        });
    });
}

static void DKCacheRefreshStatsAsync(dispatch_block_t completion) {
    if (!gDKCacheQueue) gDKCacheQueue = dispatch_queue_create("com.dykiller.cache", DISPATCH_QUEUE_SERIAL);
    if (gDKCacheScanning) {
        if (completion) dispatch_async(dispatch_get_main_queue(), completion);
        return;
    }
    gDKCacheScanning = YES;
    dispatch_async(gDKCacheQueue, ^{
        NSDictionary *scan = DKCacheScan();
        dispatch_async(dispatch_get_main_queue(), ^{
            gDKCacheScanning = NO;
            DKCacheUpdateStats([scan[@"totalBytes"] unsignedLongLongValue],
                               [scan[@"count"] unsignedIntegerValue]);
            if (completion) completion();
        });
    });
}

static void DKCacheConfirmClean(UIViewController *presenter) {
    NSString *message = [NSString stringWithFormat:@"将清理应用缓存、临时文件、页面资源、投屏缓存和日志（当前约 %@）。插件配置会被保留。",
                         DKCacheFormatBytes(gDKCacheTotalBytes)];
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"清理全部缓存"
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    UIUserInterfaceStyle style = DKPluginInterfaceStyle(presenter.isViewLoaded ? presenter.view : nil);
    if (style != UIUserInterfaceStyleUnspecified) alert.overrideUserInterfaceStyle = style;
    [alert addAction:[UIAlertAction actionWithTitle:@"清理" style:UIAlertActionStyleDestructive
                                               handler:^(__unused UIAlertAction *action) {
        DKCacheCleanAllAsync(@"manual", ^(NSDictionary *result) {
            uint64_t deleted = [result[@"deletedBytes"] unsignedLongLongValue];
            NSUInteger count = [result[@"deletedCount"] unsignedIntegerValue];
            NSString *subtitle = count
                ? [NSString stringWithFormat:@"已清理 %@ · 剩余 %@",
                   DKCacheFormatBytes(deleted), DKCacheFormatBytes([result[@"totalBytes"] unsignedLongLongValue])]
                : @"暂无需要清理的缓存";
            if ([result[@"partial"] boolValue]) subtitle = [subtitle stringByAppendingString:@"（部分文件已跳过）"];
            DKCacheShowPrompt(@"清理完成", subtitle, YES);
        });
    }]];
    [presenter presentViewController:alert animated:YES completion:nil];
}

#pragma mark - 自定义缓存管理页

static UIColor *DKCacheDynamicColor(CGFloat dr, CGFloat dg, CGFloat db,
                                    CGFloat lr, CGFloat lg, CGFloat lb) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
        if (trait.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithRed:dr green:dg blue:db alpha:1.0];
        }
        return [UIColor colorWithRed:lr green:lg blue:lb alpha:1.0];
    }];
}

static UIColor *DKCachePageBackgroundColor(void) {
    return DKCacheDynamicColor(0.039, 0.043, 0.055, 0.949, 0.953, 0.965);
}

static UIColor *DKCacheCardBackgroundColor(void) {
    return DKCacheDynamicColor(0.106, 0.110, 0.133, 1.0, 1.0, 1.0);
}

static UIColor *DKCachePrimaryTextColor(void) {
    return DKCacheDynamicColor(0.96, 0.96, 0.97, 0.07, 0.08, 0.10);
}

static UIColor *DKCacheSecondaryTextColor(void) {
    return DKCacheDynamicColor(0.62, 0.63, 0.68, 0.42, 0.44, 0.50);
}

static UIColor *DKCacheIconTintColor(void) {
    return DKCacheDynamicColor(0.82, 0.83, 0.86, 0.25, 0.27, 0.32);
}

static UIColor *DKCacheSeparatorColor(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
        if (trait.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithWhite:1.0 alpha:0.075];
        }
        return [UIColor colorWithWhite:0.0 alpha:0.065];
    }];
}

static UIColor *DKCacheBorderColor(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
        if (trait.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithWhite:1.0 alpha:0.065];
        }
        return [UIColor colorWithWhite:0.0 alpha:0.045];
    }];
}

static UIColor *DKCacheNavTintColor(void) {
    return [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *trait) {
        if (trait.userInterfaceStyle == UIUserInterfaceStyleDark) {
            return [UIColor colorWithWhite:1.0 alpha:0.10];
        }
        return [UIColor colorWithWhite:0.0 alpha:0.06];
    }];
}

static UIImage *DKCacheSymbolImage(NSString *symbol, CGFloat pointSize, UIImageSymbolWeight weight) {
    UIImageSymbolConfiguration *configuration =
        [UIImageSymbolConfiguration configurationWithPointSize:pointSize weight:weight];
    UIImage *image = [UIImage systemImageNamed:symbol withConfiguration:configuration];
    if (!image) image = [UIImage systemImageNamed:@"circle" withConfiguration:configuration];
    return image;
}

static NSString *DKCacheLastCleanSummary(void) {
    NSUInteger count = DKCacheLastCleanCount();
    if (!count) return @"尚未清理缓存";
    return [NSString stringWithFormat:@"已释放 %@ · %lu 个文件",
            DKCacheFormatBytes(DKCacheLastCleanBytes()), (unsigned long)count];
}

static NSString *DKCacheRecentCleanSummary(void) {
    NSTimeInterval timestamp = DKCacheLastCleanTime();
    NSUInteger count = DKCacheLastCleanCount();
    if (timestamp <= 0 || !count) return @"暂无清理记录";
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateFormat = @"MM-dd HH:mm";
    NSString *dateText = [formatter stringFromDate:[NSDate dateWithTimeIntervalSince1970:timestamp]];
    return [NSString stringWithFormat:@"%@ · 释放 %@ · %lu 个文件",
            dateText, DKCacheFormatBytes(DKCacheLastCleanBytes()), (unsigned long)count];
}

static NSString *DKCacheMaxMBSummary(void) {
    NSInteger mb = DKPrefInteger(DKKeyCacheMaxMB);
    if (mb <= 0) return @"不限制 · 点击自定义";
    if (mb >= 1024) {
        return [NSString stringWithFormat:@"上限 %.1f GB · 点击自定义", (double)mb / 1024.0];
    }
    return [NSString stringWithFormat:@"上限 %ld MB · 点击自定义", (long)mb];
}

static NSString *DKCacheAgePresetSummary(void) {
    NSInteger hours = DKPrefInteger(DKKeyCacheMaxAgeHours);
    if (hours <= 0) return @"从不";
    if (hours == 24) return @"1 天";
    if (hours == 72) return @"3 天";
    if (hours == 168) return @"7 天";
    if (hours == 720) return @"30 天";
    return [NSString stringWithFormat:@"自定义 %ld 小时", (long)hours];
}

static NSString *DKCacheAgeCustomSummary(void) {
    NSInteger hours = DKPrefInteger(DKKeyCacheMaxAgeHours);
    if (hours <= 0) return @"从不按时间清理 · 点击输入";
    return [NSString stringWithFormat:@"当前 %ld 小时 · 点击修改", (long)hours];
}

static void DKCacheSetBoolPref(NSString *key, BOOL value) {
    [NSUserDefaults.standardUserDefaults setBool:value forKey:key];
    DKInvalidatePreferences();
}

static void DKCacheSetIntegerPref(NSString *key, NSInteger value) {
    [NSUserDefaults.standardUserDefaults setInteger:value forKey:key];
    DKInvalidatePreferences();
}

@interface DKCacheNavButton : UIControl
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
- (instancetype)initWithSymbol:(NSString *)symbol title:(NSString *)title;
@end

@implementation DKCacheNavButton {
    UIVisualEffectView *_blurView;
    UIView *_tintView;
}

- (instancetype)initWithSymbol:(NSString *)symbol title:(NSString *)title {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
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
    _tintView.backgroundColor = DKCacheNavTintColor();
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

    _iconView = [[UIImageView alloc] initWithImage:DKCacheSymbolImage(symbol, 15.0, UIImageSymbolWeightSemibold)];
    _iconView.contentMode = UIViewContentModeScaleAspectFit;
    _iconView.tintColor = title.length ? DKCacheSecondaryTextColor() : DKCachePrimaryTextColor();
    _iconView.userInteractionEnabled = NO;

    NSMutableArray<UIView *> *items = [NSMutableArray arrayWithObject:_iconView];
    if (title.length) {
        _titleLabel = [[UILabel alloc] init];
        _titleLabel.text = title;
        _titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightMedium];
        _titleLabel.textColor = DKCacheSecondaryTextColor();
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
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.layer.borderColor = [DKCacheBorderColor() resolvedColorWithTraitCollection:self.traitCollection].CGColor;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (previousTraitCollection.userInterfaceStyle != self.traitCollection.userInterfaceStyle) {
        [self setNeedsLayout];
    }
}

- (void)dk_handleTap {
    // 由外部 addTarget 处理。
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.55 : 1.0;
}

@end

@interface DKCacheCardView : UIView
@end

@implementation DKCacheCardView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.translatesAutoresizingMaskIntoConstraints = NO;
    self.backgroundColor = DKCacheCardBackgroundColor();
    self.layer.cornerRadius = 20.0;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    self.layer.borderWidth = 0.7;
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    self.layer.borderColor = [DKCacheBorderColor() resolvedColorWithTraitCollection:self.traitCollection].CGColor;
}

- (void)traitCollectionDidChange:(UITraitCollection *)previousTraitCollection {
    [super traitCollectionDidChange:previousTraitCollection];
    if (previousTraitCollection.userInterfaceStyle != self.traitCollection.userInterfaceStyle) {
        [self setNeedsLayout];
    }
}

@end

@interface DKCacheRowView : UIControl
@property (nonatomic, strong) UIImageView *iconView;
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *subtitleLabel;
@property (nonatomic, strong) UIView *rightContainer;
@property (nonatomic, strong) UIView *separator;
@property (nonatomic, copy) void (^onTap)(void);
- (instancetype)initWithSymbol:(NSString *)symbol title:(NSString *)title subtitle:(NSString *)subtitle;
- (void)setAccessoryView:(UIView *)view;
- (void)setShowsChevron:(BOOL)show;
@end

@implementation DKCacheRowView {
    NSLayoutConstraint *_rightZeroWidthConstraint;
}

- (instancetype)initWithSymbol:(NSString *)symbol title:(NSString *)title subtitle:(NSString *)subtitle {
    self = [super initWithFrame:CGRectZero];
    if (!self) return nil;
    self.translatesAutoresizingMaskIntoConstraints = NO;

    self.iconView = [[UIImageView alloc] initWithImage:DKCacheSymbolImage(symbol, 18.0, UIImageSymbolWeightMedium)];
    self.iconView.contentMode = UIViewContentModeScaleAspectFit;
    self.iconView.tintColor = DKCacheIconTintColor();
    self.iconView.translatesAutoresizingMaskIntoConstraints = NO;
    self.iconView.userInteractionEnabled = NO;
    [self addSubview:self.iconView];

    self.titleLabel = [[UILabel alloc] init];
    self.titleLabel.text = title;
    self.titleLabel.font = [UIFont systemFontOfSize:15.0 weight:UIFontWeightSemibold];
    self.titleLabel.textColor = DKCachePrimaryTextColor();
    self.titleLabel.numberOfLines = 1;
    self.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    self.titleLabel.userInteractionEnabled = NO;

    self.subtitleLabel = [[UILabel alloc] init];
    self.subtitleLabel.text = subtitle;
    self.subtitleLabel.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightRegular];
    self.subtitleLabel.textColor = DKCacheSecondaryTextColor();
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

    self.separator = [[UIView alloc] init];
    self.separator.backgroundColor = DKCacheSeparatorColor();
    self.separator.translatesAutoresizingMaskIntoConstraints = NO;
    self.separator.userInteractionEnabled = NO;
    [self addSubview:self.separator];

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
        [self.separator.leadingAnchor constraintEqualToAnchor:self.leadingAnchor constant:47.0],
        [self.separator.trailingAnchor constraintEqualToAnchor:self.trailingAnchor],
        [self.separator.bottomAnchor constraintEqualToAnchor:self.bottomAnchor],
        [self.separator.heightAnchor constraintEqualToConstant:0.5],
    ]];

    [self addTarget:self action:@selector(dk_rowTapped) forControlEvents:UIControlEventTouchUpInside];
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
    if (!show) {
        [self setAccessoryView:nil];
        return;
    }
    UIImageView *chevron = [[UIImageView alloc] initWithImage:DKCacheSymbolImage(@"chevron.right", 12.0, UIImageSymbolWeightSemibold)];
    chevron.contentMode = UIViewContentModeScaleAspectFit;
    chevron.tintColor = [DKCacheSecondaryTextColor() colorWithAlphaComponent:0.75];
    [self setAccessoryView:chevron];
}

- (void)dk_rowTapped {
    if (self.onTap) self.onTap();
}

- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? 0.55 : 1.0;
}

@end

static UIView *DKCacheCardWithRows(NSArray<DKCacheRowView *> *rows) {
    DKCacheCardView *card = [[DKCacheCardView alloc] initWithFrame:CGRectZero];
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
    [rows enumerateObjectsUsingBlock:^(DKCacheRowView *row, NSUInteger index, __unused BOOL *stop) {
        row.separator.hidden = (index == rows.count - 1);
    }];
    return card;
}

static UIView *DKCacheInsetLabel(NSString *text, BOOL isHeader) {
    UILabel *label = [[UILabel alloc] init];
    label.text = text;
    label.numberOfLines = 0;
    label.lineBreakMode = NSLineBreakByWordWrapping;
    label.translatesAutoresizingMaskIntoConstraints = NO;
    if (isHeader) {
        label.font = [UIFont systemFontOfSize:13.5 weight:UIFontWeightSemibold];
        label.textColor = DKCacheSecondaryTextColor();
    } else {
        label.font = [UIFont systemFontOfSize:11.5 weight:UIFontWeightRegular];
        label.textColor = [DKCacheSecondaryTextColor() colorWithAlphaComponent:0.80];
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

@interface DKCachePageViewController : UIViewController <DKCachePageStatsDelegate>
@property (nonatomic, strong) UIScrollView *scrollView;
@property (nonatomic, strong) UIRefreshControl *refreshControl;
@property (nonatomic, strong) DKCacheNavButton *refreshButton;
@property (nonatomic, strong) DKCacheRowView *statsRow;
@property (nonatomic, strong) DKCacheRowView *recentRow;
@property (nonatomic, strong) DKCacheRowView *maxRow;
@property (nonatomic, strong) DKCacheRowView *agePresetRow;
@property (nonatomic, strong) DKCacheRowView *ageCustomRow;
@property (nonatomic, strong) UISwitch *launchSwitch;
@property (nonatomic, strong) UISwitch *returnSwitch;
@property (nonatomic, strong) UISwitch *autoSwitch;
@property (nonatomic, assign) BOOL previousNavBarHidden;
@property (nonatomic, assign) BOOL savedNavBarHidden;
@property (nonatomic, assign) BOOL refreshing;
@property (nonatomic, strong) id appearanceObserver;
@end

@implementation DKCachePageViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = DKCachePageBackgroundColor();
    self.navigationItem.hidesBackButton = YES;
    [self dk_applyAppearance];
    [self dk_buildHeader];
    [self dk_buildContent];
    [self reloadPrefsUI];
    [self reloadStatsUI];
    __weak DKCachePageViewController *weakSelf = self;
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
    UIUserInterfaceStyle style = DKPluginInterfaceStyle(self.viewIfLoaded);
    return style == UIUserInterfaceStyleLight ? UIStatusBarStyleDarkContent : UIStatusBarStyleLightContent;
}

- (void)dk_applyAppearance {
    if (!self.isViewLoaded) return;
    UIUserInterfaceStyle style = DKPluginInterfaceStyle(self.view);
    if (style == UIUserInterfaceStyleUnspecified) style = UIUserInterfaceStyleDark;
    if (self.overrideUserInterfaceStyle != style) {
        self.overrideUserInterfaceStyle = style;
    }
    self.view.backgroundColor = DKCachePageBackgroundColor();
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
    [self reloadStatsUI];
    DKCacheRefreshStatsAsync(nil);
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
    title.text = @"缓存管理";
    title.font = [UIFont systemFontOfSize:17.0 weight:UIFontWeightSemibold];
    title.textColor = DKCachePrimaryTextColor();
    title.textAlignment = NSTextAlignmentCenter;
    title.translatesAutoresizingMaskIntoConstraints = NO;
    [header addSubview:title];

    DKCacheNavButton *back = [[DKCacheNavButton alloc] initWithSymbol:@"chevron.left" title:@"返回"];
    [back addTarget:self action:@selector(dk_backTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:back];

    self.refreshButton = [[DKCacheNavButton alloc] initWithSymbol:@"arrow.clockwise" title:nil];
    [self.refreshButton addTarget:self action:@selector(dk_refreshTapped) forControlEvents:UIControlEventTouchUpInside];
    [header addSubview:self.refreshButton];

    [NSLayoutConstraint activateConstraints:@[
        [header.topAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.topAnchor],
        [header.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [header.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [header.heightAnchor constraintEqualToConstant:46.0],
        [back.leadingAnchor constraintEqualToAnchor:header.leadingAnchor constant:16.0],
        [back.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [back.widthAnchor constraintEqualToConstant:72.0],
        [back.heightAnchor constraintEqualToConstant:40.0],
        [self.refreshButton.trailingAnchor constraintEqualToAnchor:header.trailingAnchor constant:-16.0],
        [self.refreshButton.centerYAnchor constraintEqualToAnchor:header.centerYAnchor],
        [self.refreshButton.widthAnchor constraintEqualToConstant:40.0],
        [self.refreshButton.heightAnchor constraintEqualToConstant:40.0],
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
    self.refreshControl = [[UIRefreshControl alloc] init];
    self.refreshControl.tintColor = DKCacheSecondaryTextColor();
    [self.refreshControl addTarget:self action:@selector(dk_pullRefresh) forControlEvents:UIControlEventValueChanged];
    self.scrollView.refreshControl = self.refreshControl;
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

    __weak DKCachePageViewController *weakSelf = self;

    self.statsRow = [[DKCacheRowView alloc] initWithSymbol:@"internaldrive" title:@"缓存用量 计算中…" subtitle:@"尚未清理缓存"];
    self.statsRow.titleLabel.font = [UIFont systemFontOfSize:16.0 weight:UIFontWeightSemibold];
    DKCacheRowView *cleanRow = [[DKCacheRowView alloc] initWithSymbol:@"sparkles" title:@"清理全部缓存" subtitle:@"清空缓存目录，仅保留插件配置"];
    cleanRow.onTap = ^{ [weakSelf dk_cleanTapped]; };
    self.recentRow = [[DKCacheRowView alloc] initWithSymbol:@"clock.arrow.circlepath" title:@"最近清理" subtitle:@"暂无清理记录"];
    UIView *cacheCard = DKCacheCardWithRows(@[self.statsRow, cleanRow, self.recentRow]);

    self.launchSwitch = [self dk_makeSwitch:@selector(dk_launchChanged:)];
    DKCacheRowView *launchRow = [[DKCacheRowView alloc] initWithSymbol:@"power" title:@"启动抖音时清理" subtitle:@"抖音重新启动后执行一次"];
    [launchRow setAccessoryView:self.launchSwitch];

    self.returnSwitch = [self dk_makeSwitch:@selector(dk_returnChanged:)];
    DKCacheRowView *returnRow = [[DKCacheRowView alloc] initWithSymbol:@"arrow.uturn.backward.circle" title:@"从后台返回时清理" subtitle:@"从其他应用返回抖音后执行一次"];
    [returnRow setAccessoryView:self.returnSwitch];
    UIView *launchCard = DKCacheCardWithRows(@[launchRow, returnRow]);

    self.autoSwitch = [self dk_makeSwitch:@selector(dk_autoChanged:)];
    DKCacheRowView *autoRow = [[DKCacheRowView alloc] initWithSymbol:@"arrow.triangle.2.circlepath" title:@"按规则自动清理" subtitle:@"按容量与时间整理，最旧文件优先"];
    [autoRow setAccessoryView:self.autoSwitch];

    self.maxRow = [[DKCacheRowView alloc] initWithSymbol:@"internaldrive" title:@"可管理缓存上限" subtitle:DKCacheMaxMBSummary()];
    self.maxRow.onTap = ^{ [weakSelf dk_maxTapped]; };
    [self.maxRow setShowsChevron:YES];
    UIView *autoCard = DKCacheCardWithRows(@[autoRow, self.maxRow]);

    self.agePresetRow = [[DKCacheRowView alloc] initWithSymbol:@"slider.horizontal.3" title:@"超过多久清理" subtitle:DKCacheAgePresetSummary()];
    self.agePresetRow.onTap = ^{ [weakSelf dk_agePresetTapped]; };
    [self.agePresetRow setShowsChevron:YES];

    self.ageCustomRow = [[DKCacheRowView alloc] initWithSymbol:@"clock.badge.checkmark" title:@"自定义小时数" subtitle:DKCacheAgeCustomSummary()];
    self.ageCustomRow.onTap = ^{ [weakSelf dk_ageCustomTapped]; };
    [self.ageCustomRow setShowsChevron:YES];
    UIView *ageCard = DKCacheCardWithRows(@[self.agePresetRow, self.ageCustomRow]);

    UIView *h1 = DKCacheInsetLabel(@"本机缓存", YES);
    UIView *f1 = DKCacheInsetLabel(@"清空应用缓存、临时文件、页面资源、投屏缓存和日志，仅保留识别到的插件配置。下拉刷新用量。", NO);
    UIView *h2 = DKCacheInsetLabel(@"打开时清理", YES);
    UIView *f2 = DKCacheInsetLabel(@"两个开关独立生效，每次触发都会清空上述缓存，顶部显示本次清理量。与下方容量、时间规则无关。", NO);
    UIView *h3 = DKCacheInsetLabel(@"自动整理", YES);
    UIView *f3 = DKCacheInsetLabel(@"上限针对上述目录中的缓存，插件配置不计入。超限时先清理最旧文件；手动清空无需开启此项。", NO);
    UIView *h4 = DKCacheInsetLabel(@"文件存放时间", YES);
    UIView *f4 = DKCacheInsetLabel(@"时间与容量分别生效。“从不”只关闭按时间清理，容量超限仍会整理。使用抖音时新产生的缓存会计入下一次检查。", NO);

    for (UIView *view in @[h1, cacheCard, f1, h2, launchCard, f2, h3, autoCard, f3, h4, ageCard, f4]) {
        [stack addArrangedSubview:view];
    }
    [stack setCustomSpacing:6.0 afterView:h1];
    [stack setCustomSpacing:6.0 afterView:cacheCard];
    [stack setCustomSpacing:18.0 afterView:f1];
    [stack setCustomSpacing:6.0 afterView:h2];
    [stack setCustomSpacing:6.0 afterView:launchCard];
    [stack setCustomSpacing:18.0 afterView:f2];
    [stack setCustomSpacing:6.0 afterView:h3];
    [stack setCustomSpacing:6.0 afterView:autoCard];
    [stack setCustomSpacing:18.0 afterView:f3];
    [stack setCustomSpacing:6.0 afterView:h4];
    [stack setCustomSpacing:6.0 afterView:ageCard];
}

- (void)reloadPrefsUI {
    if (!self.viewIfLoaded) return;
    self.launchSwitch.on = DKPrefBool(DKKeyCacheOnLaunch);
    self.returnSwitch.on = DKPrefBool(DKKeyCacheOnReturn);
    self.autoSwitch.on = DKPrefBool(DKKeyCacheEnabled);
    self.maxRow.subtitleLabel.text = DKCacheMaxMBSummary();
    self.agePresetRow.subtitleLabel.text = DKCacheAgePresetSummary();
    self.ageCustomRow.subtitleLabel.text = DKCacheAgeCustomSummary();
}

- (void)reloadStatsUI {
    if (!self.viewIfLoaded) return;
    self.statsRow.titleLabel.text = gDKCacheHasStats
        ? [NSString stringWithFormat:@"缓存用量 %@", DKCacheFormatBytes(gDKCacheTotalBytes)]
        : @"缓存用量 计算中…";
    self.statsRow.subtitleLabel.text = DKCacheLastCleanSummary();
    self.recentRow.subtitleLabel.text = DKCacheRecentCleanSummary();
}

- (void)dkCacheReloadStats {
    if (!NSThread.isMainThread) {
        __weak DKCachePageViewController *weakSelf = self;
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf reloadStatsUI]; });
        return;
    }
    [self reloadStatsUI];
}

- (void)dk_startRefreshAnimation {
    self.refreshButton.userInteractionEnabled = NO;
    if ([self.refreshButton.iconView.layer animationForKey:@"dk.spin"]) return;
    CABasicAnimation *spin = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
    spin.fromValue = @0.0;
    spin.toValue = @(M_PI * 2.0);
    spin.duration = 0.8;
    spin.repeatCount = HUGE_VALF;
    [self.refreshButton.iconView.layer addAnimation:spin forKey:@"dk.spin"];
}

- (void)dk_stopRefreshAnimation {
    self.refreshButton.userInteractionEnabled = YES;
    [self.refreshButton.iconView.layer removeAnimationForKey:@"dk.spin"];
}

- (void)dk_refreshWithCompletion:(dispatch_block_t)completion {
    if (self.refreshing) {
        if (completion) completion();
        return;
    }
    self.refreshing = YES;
    [self dk_startRefreshAnimation];
    __weak DKCachePageViewController *weakSelf = self;
    DKCacheRefreshStatsAsync(^{
        DKCachePageViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        strongSelf.refreshing = NO;
        [strongSelf dk_stopRefreshAnimation];
        [strongSelf reloadStatsUI];
        if (completion) completion();
    });
}

- (void)dk_refreshTapped {
    [self dk_refreshWithCompletion:nil];
}

- (void)dk_pullRefresh {
    [self dk_refreshWithCompletion:^{
        [self.refreshControl endRefreshing];
    }];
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

- (void)dk_cleanTapped {
    DKCacheConfirmClean(self);
}

- (void)dk_launchChanged:(UISwitch *)sender {
    DKCacheSetBoolPref(DKKeyCacheOnLaunch, sender.isOn);
    if (sender.isOn) DKCacheInstallHooks();
}

- (void)dk_returnChanged:(UISwitch *)sender {
    DKCacheSetBoolPref(DKKeyCacheOnReturn, sender.isOn);
    if (sender.isOn) DKCacheInstallHooks();
}

- (void)dk_autoChanged:(UISwitch *)sender {
    DKCacheSetBoolPref(DKKeyCacheEnabled, sender.isOn);
    if (sender.isOn) {
        DKCacheInstallHooks();
        DKCacheCleanByRulesAsync(nil);
    }
}

- (void)dk_setMaxMB:(NSInteger)mb {
    mb = MAX(0, MIN(mb, 8192));
    DKCacheSetIntegerPref(DKKeyCacheMaxMB, mb);
    [self reloadPrefsUI];
    if (DKPrefBool(DKKeyCacheEnabled)) DKCacheCleanByRulesAsync(nil);
}

- (void)dk_setMaxAge:(NSInteger)hours {
    hours = MAX(0, MIN(hours, 720));
    DKCacheSetIntegerPref(DKKeyCacheMaxAgeHours, hours);
    [self reloadPrefsUI];
    if (DKPrefBool(DKKeyCacheEnabled)) DKCacheCleanByRulesAsync(nil);
}

- (void)dk_presentAlert:(UIAlertController *)alert {
    UIUserInterfaceStyle style = DKPluginInterfaceStyle(self.viewIfLoaded);
    if (style != UIUserInterfaceStyleUnspecified) alert.overrideUserInterfaceStyle = style;
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)dk_maxTapped {
    NSInteger current = DKPrefInteger(DKKeyCacheMaxMB);
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"可管理缓存上限"
                                                                   message:@"输入缓存上限（MB），0 表示不限制。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.keyboardType = UIKeyboardTypeNumberPad;
        textField.placeholder = @"0 = 不限制";
        textField.text = current > 0 ? [NSString stringWithFormat:@"%ld", (long)current] : @"";
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak DKCachePageViewController *weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"不限制" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [weakSelf dk_setMaxMB:0];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        NSInteger value = alert.textFields.firstObject.text.integerValue;
        [weakSelf dk_setMaxMB:value];
    }]];
    [self dk_presentAlert:alert];
}

- (void)dk_agePresetTapped {
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"超过多久清理" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray<NSNumber *> *values = @[@0, @24, @72, @168, @720];
    NSArray<NSString *> *titles = @[@"从不", @"1 天", @"3 天", @"7 天", @"30 天"];
    __weak DKCachePageViewController *weakSelf = self;
    for (NSUInteger i = 0; i < values.count; i++) {
        [sheet addAction:[UIAlertAction actionWithTitle:titles[i] style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
            [weakSelf dk_setMaxAge:values[i].integerValue];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"自定义…" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [weakSelf dk_ageCustomTapped];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = self.agePresetRow;
        sheet.popoverPresentationController.sourceRect = self.agePresetRow.bounds;
    }
    [self dk_presentAlert:sheet];
}

- (void)dk_ageCustomTapped {
    NSInteger current = DKPrefInteger(DKKeyCacheMaxAgeHours);
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"自定义小时数"
                                                                   message:@"输入超过多少小时后清理，0 表示不按时间清理。"
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *textField) {
        textField.keyboardType = UIKeyboardTypeNumberPad;
        textField.placeholder = @"小时";
        textField.text = current > 0 ? [NSString stringWithFormat:@"%ld", (long)current] : @"";
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    __weak DKCachePageViewController *weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"不按时间清理" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        [weakSelf dk_setMaxAge:0];
    }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"保存" style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *action) {
        NSInteger value = alert.textFields.firstObject.text.integerValue;
        [weakSelf dk_setMaxAge:value];
    }]];
    [self dk_presentAlert:alert];
}

@end

static void DKCacheOpenPage(UIViewController *presenter) {
    DKCacheInstallHooks();
    if (!presenter) return;
    DKCachePageViewController *page = [[DKCachePageViewController alloc] init];
    page.hidesBottomBarWhenPushed = YES;
    gDKCachePageVC = page;
    if (presenter.navigationController) {
        [presenter.navigationController pushViewController:page animated:YES];
    } else {
        UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:page];
        navigation.modalPresentationStyle = UIModalPresentationFullScreen;
        [presenter presentViewController:navigation animated:YES completion:nil];
    }
}

static void DKCacheHandleLaunchOrReturn(void) {
    if (!gDKCacheQueue) gDKCacheQueue = dispatch_queue_create("com.dykiller.cache", DISPATCH_QUEUE_SERIAL);
    BOOL launchEvent = !gDKCacheSeenActive;
    gDKCacheSeenActive = YES;
    BOOL should = launchEvent ? DKPrefBool(DKKeyCacheOnLaunch) : (gDKCacheBackgrounded && DKPrefBool(DKKeyCacheOnReturn));
    if (gDKCacheBackgrounded) gDKCacheBackgrounded = NO;
    if (!should) return;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(3.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (UIApplication.sharedApplication.applicationState != UIApplicationStateActive) return;
        DKCacheCleanAllAsync(launchEvent ? @"launch" : @"return", ^(NSDictionary *result) {
            uint64_t deleted = [result[@"deletedBytes"] unsignedLongLongValue];
            NSUInteger count = [result[@"deletedCount"] unsignedIntegerValue];
            NSString *title = launchEvent ? @"启动清理完成" : @"自动清理完成";
            NSString *subtitle = count ? [NSString stringWithFormat:@"已清理 %@", DKCacheFormatBytes(deleted)]
                                       : @"暂无需要清理的缓存";
            DKCacheShowPrompt(title, subtitle, YES);
        });
    });
}

static void DKCacheInstallHooks(void) {
    if (gDKCacheHooksInstalled) return;
    gDKCacheHooksInstalled = YES;
    if (!gDKCacheQueue) gDKCacheQueue = dispatch_queue_create("com.dykiller.cache", DISPATCH_QUEUE_SERIAL);
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification
                                                     object:nil queue:nil
                                                 usingBlock:^(__unused NSNotification *note) {
        gDKCacheBackgrounded = YES;
    }];
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification
                                                     object:nil queue:nil
                                                 usingBlock:^(__unused NSNotification *note) {
        if (!NSThread.isMainThread) {
            dispatch_async(dispatch_get_main_queue(), ^{ DKCacheHandleLaunchOrReturn(); DKCacheCleanByRulesAsync(nil); });
            return;
        }
        DKCacheHandleLaunchOrReturn();
        DKCacheCleanByRulesAsync(nil);
    }];
    [NSNotificationCenter.defaultCenter addObserverForName:NSUserDefaultsDidChangeNotification
                                                     object:nil queue:nil
                                                 usingBlock:^(__unused NSNotification *note) {
        if (!NSThread.isMainThread) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (DKPrefBool(DKKeyCacheEnabled)) DKCacheCleanByRulesAsync(nil);
            });
            return;
        }
        if (DKPrefBool(DKKeyCacheEnabled)) DKCacheCleanByRulesAsync(nil);
    }];
    gDKCacheTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(gDKCacheTimer, dispatch_time(DISPATCH_TIME_NOW, 300 * NSEC_PER_SEC),
                              300 * NSEC_PER_SEC, 30 * NSEC_PER_SEC);
    dispatch_source_set_event_handler(gDKCacheTimer, ^{ DKCacheCleanByRulesAsync(nil); });
    dispatch_resume(gDKCacheTimer);
    if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) {
        dispatch_async(dispatch_get_main_queue(), ^{
            DKCacheHandleLaunchOrReturn();
            DKCacheCleanByRulesAsync(nil);
        });
    }
}

%ctor {
    DKSettingsRegister(DKKeyCacheCleaner, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeAction(DKKeyCacheCleaner, @"缓存管理", nil,
            ^(__unused AWESettingItemModel *it, UIViewController *presenter) {
                DKCacheOpenPage(presenter);
            });
        return DKSettingsWithoutBackup(item);
    });
    // 默认全部关闭时不安装观察者、不启动定时器、不扫描缓存，避免影响开屏。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (DKPrefBool(DKKeyCacheEnabled) || DKPrefBool(DKKeyCacheOnLaunch) || DKPrefBool(DKKeyCacheOnReturn))
            DKCacheInstallHooks();
    });
}
