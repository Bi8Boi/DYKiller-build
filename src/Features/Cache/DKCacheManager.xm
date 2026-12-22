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

static void DKCacheInstallHooks(void);
static void DKCacheHandleLaunchOrReturn(void);

static NSString *DKCacheFormatBytes(uint64_t bytes) {
    if (!bytes) return @"0 MB";
    if (bytes < 104858ULL) return @"<0.1 MB";
    if (bytes < 1073741824ULL) return [NSString stringWithFormat:@"%.1f MB", (double)bytes / 1048576.0];
    return [NSString stringWithFormat:@"%.2f GB", (double)bytes / 1073741824.0];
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
    AWESettingItemModel *item = gDKCacheStatsItem;
    if (item) {
        NSString *text = [NSString stringWithFormat:@"占用 %@ · %lu 个文件",
                          DKCacheFormatBytes(bytes), (unsigned long)count];
        item.detail = text;
        DKSettingsReloadCurrentPage();
    }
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
            DKCacheUpdateStats([after[@"totalBytes"] unsignedLongLongValue],
                               [after[@"count"] unsignedIntegerValue]);
            if (completion) completion(result);
        });
    });
}

static void DKCacheRefreshStatsAsync(dispatch_block_t completion) {
    if (!gDKCacheQueue) gDKCacheQueue = dispatch_queue_create("com.dykiller.cache", DISPATCH_QUEUE_SERIAL);
    if (gDKCacheScanning) return;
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

static void DKCacheOpenPage(UIViewController *presenter) {
    DKCacheInstallHooks();
    gDKCachePage = presenter;
    NSString *stats = gDKCacheTotalBytes || gDKCacheFileCount
        ? [NSString stringWithFormat:@"占用 %@ · %lu 个文件", DKCacheFormatBytes(gDKCacheTotalBytes), (unsigned long)gDKCacheFileCount]
        : @"点击查看并清理";
    AWESettingItemModel *clean = DKMakeAction(@"DYKillerCacheCleanNow", @"清理全部缓存", stats,
        ^(__unused AWESettingItemModel *item, UIViewController *page) { DKCacheConfirmClean(page); });
    clean = DKSettingsWithoutBackup(clean);
    gDKCacheStatsItem = clean;

    AWESettingItemModel *refresh = DKMakeAction(@"DYKillerCacheRefreshNow", @"重新统计", nil,
        ^(__unused AWESettingItemModel *item, __unused UIViewController *page) {
            DKCacheRefreshStatsAsync(nil);
        });
    refresh = DKSettingsWithoutBackup(refresh);

    AWESettingItemModel *enabled = DKMakeSwitch(DKKeyCacheEnabled, @"自动清理缓存",
        @"开启后按容量上限/时间上限自动清理；启动清理和后台返回清理可单独开启。");
    enabled = DKSettingsOnChange(enabled, ^{ DKCacheCleanByRulesAsync(nil); });

    AWESettingItemModel *launch = DKMakeSwitch(DKKeyCacheOnLaunch, @"启动时清理",
        @"抖音启动后延迟清空缓存，不依赖容量或时间规则。");
    AWESettingItemModel *ret = DKMakeSwitch(DKKeyCacheOnReturn, @"从后台返回时清理",
        @"从后台回到抖音时清空缓存；短暂打开控制中心不算后台返回。");

    AWESettingItemModel *maxMB = DKMakeUnitSlider(DKKeyCacheMaxMB, @"容量上限",
        @"缓存总量超过该值时先清理最旧文件；设为 0 关闭容量限制。", 0, 8192, 0, @" MB", nil);
    AWESettingItemModel *maxAge = DKMakeUnitSlider(DKKeyCacheMaxAgeHours, @"时间上限",
        @"删除超过该时长的缓存文件；设为 0 关闭时间限制。", 0, 720, 0, @" 小时", nil);

    NSArray *sections = @[
        DKSettingsMakeSection(@"清理", @"清理范围：Library/Caches、tmp、gurd_cache、BDByteCast、kitelog。清理只删除普通缓存文件，保留插件配置。", @[clean, refresh]),
        DKSettingsMakeSection(@"自动清理", nil, @[enabled, maxMB, maxAge]),
        DKSettingsMakeSection(@"触发时机", @"启动与后台返回清理会直接清空缓存，不依赖容量或时间规则。", @[launch, ret]),
    ];
    DKSettingsPushNotedSections(presenter, @"缓存管理",
        @"显示当前缓存占用与文件数量；清理完成后会重新统计实际剩余用量。此处统计的是上述缓存目录，不是系统设置中的抖音全部占用。", sections);
    DKCacheRefreshStatsAsync(nil);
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
    DKSettingsRegister(DKKeyCacheEnabled, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyCacheEnabled, @"自动清理缓存",
            @"开启后按容量上限/时间上限自动清理；启动清理和后台返回清理可单独开启。");
        return DKSettingsOnChange(item, ^{ DKCacheCleanByRulesAsync(nil); });
    });
    DKSettingsRegister(DKKeyCacheOnLaunch, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyCacheOnLaunch, @"启动时清理",
            @"抖音启动后延迟清空缓存，不依赖容量或时间规则。");
        return DKSettingsOnChange(item, ^{ DKCacheInstallHooks(); });
    });
    DKSettingsRegister(DKKeyCacheOnReturn, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeSwitch(DKKeyCacheOnReturn, @"从后台返回时清理",
            @"从后台回到抖音时清空缓存；短暂打开控制中心不算后台返回。");
        return DKSettingsOnChange(item, ^{ DKCacheInstallHooks(); });
    });
    DKSettingsRegister(DKKeyCacheMaxMB, ^AWESettingItemModel *{
        return DKMakeUnitSlider(DKKeyCacheMaxMB, @"容量上限",
            @"缓存总量超过该值时先清理最旧文件；设为 0 关闭容量限制。", 0, 8192, 0, @" MB", nil);
    });
    DKSettingsRegister(DKKeyCacheMaxAgeHours, ^AWESettingItemModel *{
        return DKMakeUnitSlider(DKKeyCacheMaxAgeHours, @"时间上限",
            @"删除超过该时长的缓存文件；设为 0 关闭时间限制。", 0, 720, 0, @" 小时", nil);
    });

    // 默认全部关闭时不安装观察者、不启动定时器、不扫描缓存，避免影响开屏。
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (DKPrefBool(DKKeyCacheEnabled) || DKPrefBool(DKKeyCacheOnLaunch) || DKPrefBool(DKKeyCacheOnReturn))
            DKCacheInstallHooks();
    });
}
