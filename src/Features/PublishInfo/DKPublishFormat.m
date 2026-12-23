//
//  DKPublishFormat.m
//  DYKiller / DYveil
//
//  Ins 播放页「时间与属地」格式解析、着色、位置 / 缩放 / 透明度与天气查询。
//

#import "DKPublishFormat.h"
#import "DKPublishInfo.h"
#import "DKAdjustRange.h"
#import "DKColorHex.h"
#import "DKColorScheme.h"
#import "DKKeys.h"
#import "DKUtils.h"
#import <math.h>

NSString *const DKPublishInsDefaultFormat = @"yyyy-MM-dd HH:mm:ss · {region}";

static NSUInteger gDKInsTimeSerial, gDKInsLocationSerial;

@interface DKPublishInsSegment : NSObject
@property (nonatomic, copy) NSString *text;
@property (nonatomic, copy) NSString *part; // nil 为普通文字
@end

@implementation DKPublishInsSegment
@end

@implementation DKPublishInsStyle
+ (instancetype)currentStyle {
    DKPublishInsStyle *style = [DKPublishInsStyle new];
    style.format = DKPublishInsFormatEffective();
    NSInteger mode = [NSUserDefaults.standardUserDefaults integerForKey:DKKeyPublishInsColorMode];
    style.colorMode = (mode >= DKPublishInsColorModeDefault && mode <= DKPublishInsColorModePerPart)
        ? (DKPublishInsColorMode)mode : DKPublishInsColorModeDefault;
    style.color1 = DKColorHexNormalizeAlpha([NSUserDefaults.standardUserDefaults stringForKey:DKKeyPublishInsColor1]) ?: @"#FFFFFFFF";
    style.color2 = DKColorHexNormalizeAlpha([NSUserDefaults.standardUserDefaults stringForKey:DKKeyPublishInsColor2]) ?: @"#FFFFFFFF";
    NSMutableDictionary<NSString *, NSString *> *parts = [NSMutableDictionary dictionary];
    for (NSString *part in DKPublishInsColorParts()) {
        NSString *hex = DKColorHexNormalizeAlpha([NSUserDefaults.standardUserDefaults stringForKey:DKPublishInsPartColorKey(part)]);
        if (hex) parts[part] = hex;
    }
    style.partColors = parts;
    return style;
}
@end

@implementation DKPublishInsPaletteCache
@end

#pragma mark - 设置读取

static NSString *DKPublishTrimmedString(id value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *text = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    return text.length ? text : nil;
}

NSString *DKPublishInsFormatStored(void) {
    return DKPublishTrimmedString([NSUserDefaults.standardUserDefaults stringForKey:DKKeyPublishInsFormat]);
}

NSString *DKPublishInsFormatEffective(void) {
    return DKPublishInsFormatStored() ?: DKPublishInsDefaultFormat;
}

NSString *DKPublishInsFormatDisplayText(void) {
    NSString *stored = DKPublishInsFormatStored();
    if (!stored.length) return @"默认（yyyy-MM-dd HH:mm:ss · 地区）";
    NSString *text = [stored stringByReplacingOccurrencesOfString:@"\n" withString:@"↵"];
    if (text.length > 42) text = [[text substringToIndex:41] stringByAppendingString:@"…"];
    return text;
}

NSArray<NSDictionary<NSString *, NSString *> *> *DKPublishInsQuickTokens(void) {
    return @[
        @{ @"title": @"年 yyyy", @"token": @"yyyy" },
        @{ @"title": @"短年 yy", @"token": @"yy" },
        @{ @"title": @"月 MM", @"token": @"MM" },
        @{ @"title": @"日 dd", @"token": @"dd" },
        @{ @"title": @"时 HH", @"token": @"HH" },
        @{ @"title": @"分 mm", @"token": @"mm" },
        @{ @"title": @"秒 ss", @"token": @"ss" },
        @{ @"title": @"相对时间", @"token": @"{rel}" },
        @{ @"title": @"IP属地", @"token": @"{ip}" },
        @{ @"title": @"城市", @"token": @"{city}" },
        @{ @"title": @"天气", @"token": @"{weather}" },
        @{ @"title": @"-", @"token": @"-" },
        @{ @"title": @"/", @"token": @"/" },
        @{ @"title": @":", @"token": @":" },
        @{ @"title": @"·", @"token": @" · " },
        @{ @"title": @"空格", @"token": @" " },
        @{ @"title": @"退格", @"token": @"__BS__" },
        @{ @"title": @"清空", @"token": @"__CLR__" },
    ];
}

NSArray<NSString *> *DKPublishInsColorParts(void) {
    return @[ @"year", @"month", @"day", @"time", @"rel", @"ip", @"city", @"region", @"weather" ];
}

NSString *DKPublishInsPartTitle(NSString *part) {
    static NSDictionary<NSString *, NSString *> *titles;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        titles = @{
            @"year": @"年", @"month": @"月", @"day": @"日", @"time": @"时分秒",
            @"rel": @"相对时间", @"ip": @"IP属地", @"city": @"城市", @"region": @"地区", @"weather": @"天气",
        };
    });
    return titles[part] ?: part;
}

NSString *DKPublishInsPartColorKey(NSString *part) {
    return part.length ? [DKKeyPublishInsPartColorPrefix stringByAppendingString:part] : nil;
}

#pragma mark - 颜色

static UIColor *DKPublishColorFromHex(NSString *hex) {
    NSString *canonical = DKColorHexNormalizeAlpha(hex);
    if (!canonical) return nil;
    unsigned int value = 0;
    [[NSScanner scannerWithString:[canonical substringFromIndex:1]] scanHexInt:&value];
    return [UIColor colorWithRed:((value >> 16) & 255) / 255.0
                            green:((value >> 8) & 255) / 255.0
                             blue:(value & 255) / 255.0
                            alpha:((value >> 24) & 255) / 255.0];
}

// 默认模式沿用「文字颜色」页的时间 / 地区改色；按作品缓存配色，随机与旋转彩虹每件作品只生成一次。
static NSArray<UIColor *> *DKPublishInsPalette(BOOL location, DKPublishInsPaletteCache *cache) {
    NSString *enabledKey = location ? DKKeyPublishLocationColorEnabled : DKKeyPublishTimeColorEnabled;
    if (!DKPrefBool(enabledKey)) return nil;
    DKColorSchemeMode mode = DKColorSchemeStoredMode(location ? DKKeyPublishLocationColorMode : DKKeyPublishTimeColorMode);
    NSString *fixed = DKColorSchemeStoredColor(location ? DKKeyPublishLocationFixedColor : DKKeyPublishTimeFixedColor, NO);
    NSString *gradient = DKColorSchemeStoredColor(location ? DKKeyPublishLocationGradientColors : DKKeyPublishTimeGradientColors, YES);
    NSString *signature = DKColorSchemeSignature(mode, fixed, gradient);
    if (!cache) cache = [DKPublishInsPaletteCache new];
    NSString *oldSignature = location ? cache.locationSignature : cache.timeSignature;
    NSArray<UIColor *> *colors = location ? cache.locationColors : cache.timeColors;
    if (![oldSignature isEqualToString:signature] || !colors.count) {
        colors = DKColorSchemePalette(mode, fixed, gradient, location ? gDKInsLocationSerial++ : gDKInsTimeSerial++);
        if (location) {
            cache.locationSignature = signature;
            cache.locationColors = colors;
        } else {
            cache.timeSignature = signature;
            cache.timeColors = colors;
        }
    }
    return colors;
}

#pragma mark - 格式解析

static NSString *DKPublishRelativeText(NSTimeInterval seconds) {
    if (seconds <= 0) return nil;
    NSTimeInterval delta = [NSDate date].timeIntervalSince1970 - seconds;
    if (delta < 0) delta = 0;
    if (delta < 60) return @"刚刚";
    if (delta < 3600) return [NSString stringWithFormat:@"%ld分钟前", (long)(delta / 60)];
    if (delta < 86400) return [NSString stringWithFormat:@"%ld小时前", (long)(delta / 3600)];
    if (delta < 604800) return [NSString stringWithFormat:@"%ld天前", (long)(delta / 86400)];
    if (delta < 2592000) return [NSString stringWithFormat:@"%ld周前", (long)(delta / 604800)];
    if (delta < 31536000) return [NSString stringWithFormat:@"%ld个月前", (long)(delta / 2592000)];
    return [NSString stringWithFormat:@"%ld年前", (long)(delta / 31536000)];
}

static NSArray<DKPublishInsSegment *> *DKPublishInsTidy(NSArray<DKPublishInsSegment *> *segments) {
    NSMutableArray<DKPublishInsSegment *> *merged = [NSMutableArray array];
    for (DKPublishInsSegment *segment in segments) {
        if (!segment.text.length) continue;
        DKPublishInsSegment *last = merged.lastObject;
        if (last && !segment.part && !last.part) {
            last.text = [last.text stringByAppendingString:segment.text];
        } else {
            [merged addObject:segment];
        }
    }
    static NSCharacterSet *edge;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableCharacterSet *set = [NSCharacterSet.whitespaceAndNewlineCharacterSet mutableCopy];
        [set addCharactersInString:@"·"];
        edge = [set copy];
    });
    while (merged.count) {
        DKPublishInsSegment *first = merged.firstObject;
        NSString *trimmed = [first.text stringByTrimmingCharactersInSet:edge];
        if (trimmed.length == first.text.length) break;
        if (trimmed.length == 0) { [merged removeObjectAtIndex:0]; continue; }
        first.text = trimmed;
        break;
    }
    while (merged.count) {
        DKPublishInsSegment *last = merged.lastObject;
        NSString *trimmed = [last.text stringByTrimmingCharactersInSet:edge];
        if (trimmed.length == last.text.length) break;
        if (trimmed.length == 0) { [merged removeObjectAtIndex:merged.count - 1]; continue; }
        last.text = trimmed;
        break;
    }
    NSMutableArray<DKPublishInsSegment *> *result = [NSMutableArray array];
    for (DKPublishInsSegment *segment in merged) {
        if (!segment.part) {
            NSString *text = segment.text;
            while ([text containsString:@"  "]) text = [text stringByReplacingOccurrencesOfString:@"  " withString:@" "];
            while ([text containsString:@"· ·"]) text = [text stringByReplacingOccurrencesOfString:@"· ·" withString:@"·"];
            while ([text containsString:@"·  ·"]) text = [text stringByReplacingOccurrencesOfString:@"·  ·" withString:@"·"];
            if (!text.length) continue;
            segment.text = text;
        }
        [result addObject:segment];
    }
    return result;
}

static NSArray<DKPublishInsSegment *> *DKPublishInsParse(NSString *format, NSTimeInterval seconds,
                                                         NSString *ip, NSString *city, NSString *region,
                                                         NSString *weather, BOOL timeOn, BOOL locationOn) {
    if (!format.length) format = DKPublishInsDefaultFormat;
    NSInteger year = 0, month = 0, day = 0, hour = 0, minute = 0, second = 0;
    BOOL hasDate = seconds > 0 && isfinite(seconds);
    if (hasDate) {
        NSDateComponents *components = [NSCalendar.currentCalendar
            components:NSCalendarUnitYear | NSCalendarUnitMonth | NSCalendarUnitDay
                       | NSCalendarUnitHour | NSCalendarUnitMinute | NSCalendarUnitSecond
              fromDate:[NSDate dateWithTimeIntervalSince1970:seconds]];
        year = components.year;
        month = components.month;
        day = components.day;
        hour = components.hour;
        minute = components.minute;
        second = components.second;
    }
    // 长占位符在前，避免 yy 抢先匹配 yyyy 的前两个字符。
    NSArray<NSString *> *tokens = @[
        @"{weather}", @"{region}", @"{city}", @"{rel}", @"{ip}",
        @"yyyy", @"yy", @"MM", @"dd", @"HH", @"mm", @"ss",
    ];
    NSMutableArray<DKPublishInsSegment *> *segments = [NSMutableArray array];
    NSMutableString *literal = [NSMutableString string];
    NSUInteger index = 0;
    while (index < format.length) {
        NSString *matched = nil;
        for (NSString *token in tokens) {
            if (index + token.length <= format.length
                && [[format substringWithRange:NSMakeRange(index, token.length)] isEqualToString:token]) {
                matched = token;
                break;
            }
        }
        if (!matched) {
            [literal appendString:[format substringWithRange:NSMakeRange(index, 1)]];
            index++;
            continue;
        }
        if (literal.length) {
            DKPublishInsSegment *segment = [DKPublishInsSegment new];
            segment.text = [literal copy];
            [segments addObject:segment];
            [literal setString:@""];
        }
        NSString *value = nil;
        NSString *part = nil;
        if ([matched isEqualToString:@"yyyy"]) {
            part = @"year";
            if (timeOn && hasDate) value = [NSString stringWithFormat:@"%04ld", (long)year];
        } else if ([matched isEqualToString:@"yy"]) {
            part = @"year";
            if (timeOn && hasDate) value = [NSString stringWithFormat:@"%02ld", (long)(year % 100)];
        } else if ([matched isEqualToString:@"MM"]) {
            part = @"month";
            if (timeOn && hasDate) value = [NSString stringWithFormat:@"%02ld", (long)month];
        } else if ([matched isEqualToString:@"dd"]) {
            part = @"day";
            if (timeOn && hasDate) value = [NSString stringWithFormat:@"%02ld", (long)day];
        } else if ([matched isEqualToString:@"HH"]) {
            part = @"time";
            if (timeOn && hasDate) value = [NSString stringWithFormat:@"%02ld", (long)hour];
        } else if ([matched isEqualToString:@"mm"]) {
            part = @"time";
            if (timeOn && hasDate) value = [NSString stringWithFormat:@"%02ld", (long)minute];
        } else if ([matched isEqualToString:@"ss"]) {
            part = @"time";
            if (timeOn && hasDate) value = [NSString stringWithFormat:@"%02ld", (long)second];
        } else if ([matched isEqualToString:@"{rel}"]) {
            part = @"rel";
            if (timeOn) value = DKPublishRelativeText(seconds);
        } else if ([matched isEqualToString:@"{ip}"]) {
            part = @"ip";
            if (locationOn) value = DKPublishTrimmedString(ip);
        } else if ([matched isEqualToString:@"{city}"]) {
            part = @"city";
            if (locationOn) value = DKPublishTrimmedString(city);
        } else if ([matched isEqualToString:@"{region}"]) {
            part = @"region";
            if (locationOn) value = DKPublishTrimmedString(region);
        } else if ([matched isEqualToString:@"{weather}"]) {
            part = @"weather";
            if (locationOn) value = DKPublishTrimmedString(weather);
        }
        if (value.length) {
            DKPublishInsSegment *segment = [DKPublishInsSegment new];
            segment.text = value;
            segment.part = part;
            [segments addObject:segment];
        }
        index += matched.length;
    }
    if (literal.length) {
        DKPublishInsSegment *segment = [DKPublishInsSegment new];
        segment.text = [literal copy];
        [segments addObject:segment];
    }
    return DKPublishInsTidy(segments);
}

#pragma mark - 渲染

NSAttributedString *DKPublishInsRenderText(NSString *format, DKPublishInsStyle *style,
                                           NSTimeInterval seconds, NSString *ipText, NSString *cityText,
                                           NSString *regionText, NSString *weatherText,
                                           BOOL timeOn, BOOL locationOn,
                                           UIFont *font, UIColor *baseColor, CGFloat displayScale,
                                           DKPublishInsPaletteCache *cache) {
    DKPublishInsStyle *st = style ?: [DKPublishInsStyle currentStyle];
    UIFont *renderFont = font ?: [UIFont systemFontOfSize:12.0];
    UIColor *ink = baseColor ?: UIColor.whiteColor;
    NSArray<DKPublishInsSegment *> *segments = DKPublishInsParse(format ?: st.format, seconds, ipText, cityText,
                                                                 regionText, weatherText, timeOn, locationOn);
    if (!segments.count) return [NSAttributedString new];

    NSMutableString *plain = [NSMutableString string];
    for (DKPublishInsSegment *segment in segments) [plain appendString:segment.text];
    CGFloat totalWidth = ceil([plain sizeWithAttributes:@{ NSFontAttributeName: renderFont }].width);
    if (!(totalWidth > 0)) totalWidth = 1;
    CGFloat scale = (displayScale > 0 && isfinite(displayScale)) ? displayScale : 1.0;

    NSArray<UIColor *> *timeColors = nil;
    NSArray<UIColor *> *locationColors = nil;
    if (st.colorMode == DKPublishInsColorModeDefault) {
        timeColors = DKPublishInsPalette(NO, cache);
        locationColors = DKPublishInsPalette(YES, cache);
    }
    UIColor *solid = DKPublishColorFromHex(st.color1) ?: UIColor.whiteColor;
    UIColor *color2 = DKPublishColorFromHex(st.color2) ?: solid;
    UIColor *gradientColor = (st.colorMode == DKPublishInsColorModeGradient)
        ? DKColorSchemeRender(@[ solid, color2 ], 0, totalWidth, scale) : nil;
    UIColor *timePattern = timeColors.count ? DKColorSchemeRender(timeColors, 0, totalWidth, scale) : nil;
    UIColor *locationPattern = locationColors.count ? DKColorSchemeRender(locationColors, 0, totalWidth, scale) : nil;

    NSMutableAttributedString *line = [NSMutableAttributedString new];
    NSString *lastPart = nil;
    for (DKPublishInsSegment *segment in segments) {
        UIColor *color = ink;
        NSString *part = segment.part;
        if (st.colorMode == DKPublishInsColorModeSolid) {
            color = solid;
        } else if (st.colorMode == DKPublishInsColorModeGradient) {
            color = gradientColor ?: ink;
        } else if (st.colorMode == DKPublishInsColorModePerPart) {
            NSString *hex = part ? st.partColors[part] : nil;
            color = DKPublishColorFromHex(hex) ?: ink;
        } else {
            NSString *colorPart = part ?: lastPart;
            BOOL isLocation = [@[ @"ip", @"city", @"region", @"weather" ] containsObject:colorPart ?: @""];
            UIColor *pattern = isLocation ? locationPattern : timePattern;
            if (pattern) color = pattern;
        }
        if (part) lastPart = part;
        [line appendAttributedString:[[NSAttributedString alloc] initWithString:segment.text attributes:@{
            NSFontAttributeName: renderFont,
            NSForegroundColorAttributeName: color,
        }]];
    }
    return line;
}

NSAttributedString *DKPublishInsRenderPreview(DKPublishInsStyle *style, BOOL timeOn, BOOL locationOn,
                                              UIFont *font, UIColor *baseColor, CGFloat displayScale) {
    DKPublishInsStyle *st = style ?: [DKPublishInsStyle currentStyle];
    NSTimeInterval now = [NSDate date].timeIntervalSince1970;
    return DKPublishInsRenderText(st.format, st, now - 2 * 3600, @"广东", @"深圳", @"广东 深圳", @"晴",
                                  timeOn, locationOn, font, baseColor, displayScale, nil);
}

#pragma mark - 位置 / 缩放 / 透明度

void DKPublishInsApplyLabelAppearance(UILabel *label) {
    if (!label) return;
    CGFloat offsetX = (CGFloat)DKAdjustValue(DKKeyPublishInsOffsetX);
    CGFloat offsetY = (CGFloat)DKAdjustValue(DKKeyPublishInsOffsetY);
    CGFloat scale = (CGFloat)DKAdjustValue(DKKeyPublishInsScale) / 100.0;
    CGFloat opacity = DKPrefFraction(DKKeyPublishInsOpacity, 100);
    if (!isfinite(scale) || scale <= 0.01) scale = 1.0;
    if (fabs(offsetX) < 0.01 && fabs(offsetY) < 0.01 && fabs(scale - 1.0) < 0.001) {
        label.transform = CGAffineTransformIdentity;
    } else {
        label.transform = CGAffineTransformConcat(CGAffineTransformMakeScale(scale, scale),
                                                  CGAffineTransformMakeTranslation(offsetX, -offsetY));
    }
    label.alpha = opacity;
}

void DKPublishInsClearLabelAppearance(UILabel *label) {
    if (!label) return;
    label.transform = CGAffineTransformIdentity;
    label.alpha = 1.0;
}

#pragma mark - 天气

static NSMutableSet<NSString *> *DKWeatherInFlight(void) {
    static NSMutableSet *set;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ set = [NSMutableSet set]; });
    return set;
}

static NSMutableDictionary<NSString *, NSDate *> *DKWeatherFailures(void) {
    static NSMutableDictionary *map;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ map = [NSMutableDictionary dictionary]; });
    return map;
}

static NSString *DKWeatherCacheKey(NSString *city) {
    return [@"DYKillerPublishWeather_" stringByAppendingString:city];
}

static NSString *DKWeatherCached(NSString *city) {
    NSDictionary *entry = [NSUserDefaults.standardUserDefaults dictionaryForKey:DKWeatherCacheKey(city)];
    if (![entry isKindOfClass:NSDictionary.class]) return nil;
    NSString *text = entry[@"text"];
    NSNumber *ts = entry[@"ts"];
    if (![text isKindOfClass:NSString.class] || !text.length) return nil;
    if (![ts respondsToSelector:@selector(doubleValue)]) return nil;
    if (CFAbsoluteTimeGetCurrent() - ts.doubleValue > 1800) return nil;
    return text;
}

static void DKWeatherFetch(NSString *city, void (^resolved)(void)) {
    [DKWeatherInFlight() addObject:city];
    NSString *encoded = [city stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLPathAllowedCharacterSet];
    NSString *urlString = [NSString stringWithFormat:@"https://wttr.in/%@?format=%%C&lang=zh", encoded ?: @""];
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        [DKWeatherInFlight() removeObject:city];
        return;
    }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url
                                                           cachePolicy:NSURLRequestReloadIgnoringLocalCacheData
                                                       timeoutInterval:10];
    [request setValue:@"curl/8.0" forHTTPHeaderField:@"User-Agent"];
    void (^done)(void) = [resolved copy];
    NSURLSessionDataTask *task = [NSURLSession.sharedSession dataTaskWithRequest:request
                                                             completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        NSString *text = nil;
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (!error && status == 200 && data.length) {
            NSString *raw = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
            NSString *clean = [raw stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
            if (clean.length > 0 && clean.length <= 24) text = clean;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            [DKWeatherInFlight() removeObject:city];
            if (text.length) {
                [NSUserDefaults.standardUserDefaults setObject:@{ @"text": text, @"ts": @(CFAbsoluteTimeGetCurrent()) }
                                                        forKey:DKWeatherCacheKey(city)];
                if (done) done();
            } else {
                DKWeatherFailures()[city] = [NSDate date];
            }
        });
    }];
    [task resume];
}

NSString *DKPublishWeatherText(NSString *city, void (^resolved)(void)) {
    NSString *name = DKPublishTrimmedString(city);
    if (!name.length) return nil;
    NSString *cached = DKWeatherCached(name);
    if (cached) return cached;
    if (![DKWeatherInFlight() containsObject:name]) {
        NSDate *failed = DKWeatherFailures()[name];
        if (!failed || -failed.timeIntervalSinceNow >= 600) DKWeatherFetch(name, resolved);
    }
    return nil;
}
