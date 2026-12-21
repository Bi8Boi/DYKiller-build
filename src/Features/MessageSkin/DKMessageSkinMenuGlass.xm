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
    container.clipsToBounds = YES;
    container.layer.cornerRadius = 20.0;
    if (@available(iOS 13.0, *)) container.layer.cornerCurve = kCACornerCurveContinuous;
    container.layer.borderWidth = 0.8;
    container.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.18].CGColor;

    UIVisualEffectView *glass = [container viewWithTag:kDKMsgMenuGlassTag];
    if (![glass isKindOfClass:UIVisualEffectView.class]) {
        glass = [[UIVisualEffectView alloc] initWithEffect:nil];
        glass.tag = kDKMsgMenuGlassTag;
        glass.userInteractionEnabled = NO;
        glass.clipsToBounds = YES;
        glass.layer.cornerRadius = 20.0;
        if (@available(iOS 13.0, *)) glass.layer.cornerCurve = kCACornerCurveContinuous;
        glass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [container insertSubview:glass atIndex:0];
    }
    if (!CGRectEqualToRect(glass.frame, container.bounds)) glass.frame = container.bounds;

    if (@available(iOS 26.0, *)) {
        UIGlassEffect *effect = [UIGlassEffect effectWithStyle:UIGlassEffectStyleRegular];
        effect.interactive = YES;
        glass.effect = effect;
        glass.contentView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.06];
    } else {
        glass.effect = [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemUltraThinMaterialDark];
        glass.contentView.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
    }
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
