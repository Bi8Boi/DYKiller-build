//
//  DKMessageSkinMenuGlass.xm
//  DYKiller / Dye
//
//  消息页美化：把会话长按弹出的原生 AWEPopoverActionSheet 卡片改为液态玻璃材质。
//

#import "DKKeys.h"
#import "DKUtils.h"

#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <objc/runtime.h>

static const NSInteger kDKMsgMenuGlassTag = 0x51A55;
static NSString *gDKMsgMenuGlassDiag;

static UIView *DKMsgMenuCardContainer(UIView *sheet) {
    if (!sheet) return nil;
    CGFloat sheetW = CGRectGetWidth(sheet.bounds);
    CGFloat sheetH = CGRectGetHeight(sheet.bounds);
    UIView *fallback = nil;
    for (UIView *sub in sheet.subviews) {
        CGFloat w = CGRectGetWidth(sub.bounds);
        CGFloat h = CGRectGetHeight(sub.bounds);
        if (w < 60.0 || h < 60.0) continue;
        if (sheetW > 10.0 && sheetH > 10.0 && w >= sheetW - 1.0 && h >= sheetH - 1.0) continue; // 全屏遮罩/容器
        NSInteger buttons = 0;
        for (UIView *child in sub.subviews) {
            if ([child isKindOfClass:UIButton.class]) buttons++;
        }
        if (buttons >= 2) return sub;
        if (buttons >= 1 && !fallback) fallback = sub;
    }
    return fallback;
}

static void DKMsgMenuApplyGlass(id sheetObject) {
    if (!DKPrefBool(DKKeyMessageSkinEnabled)) return;
    UIView *sheet = (UIView *)sheetObject;
    if (![sheet isKindOfClass:UIView.class]) return;
    UIView *container = DKMsgMenuCardContainer(sheet);
    if (!container) return;

    container.backgroundColor = UIColor.clearColor;
    container.layer.backgroundColor = UIColor.clearColor.CGColor;
    container.clipsToBounds = YES;
    container.layer.cornerRadius = 20.0;
    if (@available(iOS 13.0, *)) container.layer.cornerCurve = kCACornerCurveContinuous;
    container.layer.borderWidth = 0.8;
    container.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;

    // 原生卡片可能还有独立的背景 sublayer，全部隐藏，避免盖住玻璃。
    NSMutableSet<NSValue *> *viewLayers = [NSMutableSet set];
    for (UIView *sub in container.subviews) {
        if (sub.layer) [viewLayers addObject:[NSValue valueWithPointer:(__bridge void *)sub.layer]];
    }
    for (CALayer *layer in container.layer.sublayers) {
        if (![viewLayers containsObject:[NSValue valueWithPointer:(__bridge void *)layer]]) {
            layer.hidden = YES;
        }
    }

    UIVisualEffectView *glass = [container viewWithTag:kDKMsgMenuGlassTag];
    if (![glass isKindOfClass:UIVisualEffectView.class]) {
        glass = [[UIVisualEffectView alloc] initWithEffect:nil];
        glass.tag = kDKMsgMenuGlassTag;
        glass.userInteractionEnabled = NO;
        glass.clipsToBounds = YES;
        glass.layer.cornerRadius = 20.0;
        if (@available(iOS 13.0, *)) glass.layer.cornerCurve = kCACornerCurveContinuous;
        glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        glass.overrideUserInterfaceStyle = UIUserInterfaceStyleLight;
        [container insertSubview:glass atIndex:0];
    }
    if (!CGRectEqualToRect(glass.frame, container.bounds)) glass.frame = container.bounds;

    if (@available(iOS 26.0, *)) {
        UIGlassEffect *effect = [UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular];
        effect.interactive = YES;
        glass.effect = effect;
        glass.contentView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
    } else {
        glass.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
        glass.contentView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    }

    NSMutableString *layersDesc = [NSMutableString string];
    for (CALayer *layer in container.layer.sublayers) {
        if (layersDesc.length) [layersDesc appendString:@","];
        [layersDesc appendFormat:@"%@%@", NSStringFromClass([layer class]), layer.hidden ? @"(隐)" : @""];
    }
    gDKMsgMenuGlassDiag = [NSString stringWithFormat:@"菜单玻璃：容器=%@ 底色=%@ 层底=%@ 层=[%@] 玻璃=%p 效果=%@ 亮=%.2f 描边=%.2f 帧=%@",
        NSStringFromClass([container class]),
        container.backgroundColor ?: @"nil",
        container.layer.backgroundColor ? (__bridge id)container.layer.backgroundColor : @"nil",
        layersDesc, (__bridge void *)glass, glass.effect ? NSStringFromClass([glass.effect class]) : @"nil",
        glass.contentView.backgroundColor ? 1.0 : 0.0, container.layer.borderWidth,
        NSStringFromCGRect(glass.frame)];
}

NSString *DKMsgMenuGlassStatus(void) {
    return gDKMsgMenuGlassDiag ?: @"菜单玻璃：未出现";
}

@interface AWEPopoverActionSheet : UIView
@end

%group DKMsgSkinMenuHooks

%hook AWEPopoverActionSheet

- (void)layoutSubviews {
    %orig;
    DKMsgMenuApplyGlass(self);
}

- (void)didMoveToWindow {
    %orig;
    DKMsgMenuApplyGlass(self);
}

%end

%end

%ctor {
    if (NSClassFromString(@"AWEPopoverActionSheet")) {
        %init(DKMsgSkinMenuHooks);
    }
}
