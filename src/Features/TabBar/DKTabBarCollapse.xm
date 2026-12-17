// DKTabBarCollapse.xm — 底栏动态收缩：手势判定、收缩态点击穿透、收缩底板几何拦截与设置项。

#import "DKTabBarCollapse.h"
#import "DKGlassTabBar.h"
#import "DKGlassGuard.h"
#import "DKKeys.h"
#import "DKSettings.h"
#import "DKUtils.h"
#import "DouyinHeaders.h"

@interface _TtC5UIKit20_UITabBarPlatterView : UIView
@end

// 上滑累计到这个距离收缩，下滑累计到这个距离展开。
static const CGFloat kDKCollapseDistance = 48.0;
static const CGFloat kDKExpandDistance = 12.0;
static const CGFloat kDKFlickProjection = 0.1;

static BOOL DKCollapseSupported(void) {
    return DKGlassOSAvailable() && UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPhone;
}

DKTabBarCollapseSide DKTabBarCollapseCurrentSide(void) {
    if (!DKCollapseSupported()) return DKTabBarCollapseSideOff;
    NSInteger value = DKPrefInteger(DKKeyGlassTabBarCollapse);
    if (value >= DKTabBarCollapseSideLeft && value <= DKTabBarCollapseSideCenter) {
        return (DKTabBarCollapseSide)value;
    }
    return DKTabBarCollapseSideOff;
}

#pragma mark - 上下滑判定

// 仅旁听触摸（不取消、不延迟），沿响应链向上识别可竖向滚动的 UIScrollView。
@interface DKTabBarCollapsePanTarget : NSObject <UIGestureRecognizerDelegate>
@end

@implementation DKTabBarCollapsePanTarget {
    BOOL _fired;
    CGFloat _lastTranslationY;
    CGFloat _scrollAccum;
}

- (void)handlePan:(UIPanGestureRecognizer *)pan {
    if (pan.state == UIGestureRecognizerStateBegan) {
        _fired = NO;
        _lastTranslationY = 0.0;
        _scrollAccum = 0.0;
    }
    BOOL ended = pan.state == UIGestureRecognizerStateEnded
              || pan.state == UIGestureRecognizerStateCancelled;
    if ((pan.state != UIGestureRecognizerStateChanged && !ended) || _fired) return;

    CGPoint translation = [pan translationInView:pan.view];
    // 合并收缩的滚动增量跟踪（仿 XHS 按 contentOffset 增量判定）：每帧先记增量，纵向占优时才累计。
    CGFloat scrollDelta = 0.0;
    if (pan.state == UIGestureRecognizerStateChanged) {
        scrollDelta = translation.y - _lastTranslationY;
        _lastTranslationY = translation.y;
    }
    if (fabs(translation.y) <= fabs(translation.x)) return;
    // 短促快滑移动距离不够也能翻页，松手时把速度折算成距离。
    if (ended) translation.y += [pan velocityInView:pan.view].y * kDKFlickProjection;
    // 收缩/展开只在动态收缩开启时判定；未开启时不置 _fired，否则满幅翻页滑动会被误判成已触发形变。
    if (DKTabBarCollapseCurrentSide() != DKTabBarCollapseSideOff) {
        if (translation.y <= -kDKCollapseDistance) {
            _fired = YES;
            DKGlassTabBarSetCollapsed(YES);
        } else if (translation.y >= kDKExpandDistance) {
            _fired = YES;
            DKGlassTabBarSetCollapsed(NO);
        }
    }
    // 未开动态收缩时，上下滑动松手给胶囊一次果冻回弹——上下刷视频的弹性就走这条触发路径。
    // 开着动态收缩时不叠加：形变本身和拍摄键弹簧已经在动。
    // 合并收缩开启时也不叠加：松手要走的是收缩因子恢复，两边同时写 transform 会打架。
    if (ended && DKTabBarCollapseCurrentSide() == DKTabBarCollapseSideOff
        && !DKGlassTabBarMergedShrinkEnabled()
        && fabs(translation.y) >= 28.0) {
        DKGlassTabBarPlayScrollBounce();
    }
    // 合并收缩：下滑停止（手势结束）就恢复原样，不等反向滑动（用户要求）。
    // 与 XHS 的差异点：原项目收缩后保持小胶囊、靠上滑展开；这里按用户要求停手即恢复。
    if (ended && DKTabBarCollapseCurrentSide() == DKTabBarCollapseSideOff
        && DKGlassTabBarMergedShrinkEnabled()) {
        DKGlassTabBarSetMergedShrink(NO);
    }
    // 合并收缩（仿 XHSBottomGlass）：未开动态收缩时，按滚动方向增量切换整体缩放——
    // 内容向下滚（手指上滑，增量为负）累计过 8pt 收缩，反向过 8pt 展开。与 XHS 的判定一致。
    if (pan.state == UIGestureRecognizerStateChanged
        && DKTabBarCollapseCurrentSide() == DKTabBarCollapseSideOff
        && DKGlassTabBarMergedShrinkEnabled()) {
        _scrollAccum += scrollDelta;
        if (_scrollAccum <= -8.0) {
            _scrollAccum = 0.0;
            DKGlassTabBarSetMergedShrink(YES);
        } else if (_scrollAccum >= 8.0) {
            _scrollAccum = 0.0;
            // 上滑（回看）不是简单展开：先放大一下再由手势结束收回正常——用户描述的效果。
            DKGlassTabBarPlayMergedExpandKick();
        }
    }
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer shouldReceiveTouch:(UITouch *)touch {
    UIView *bar = DKGlassBarHostCurrent().superview;
    if (!bar.window || bar.isHidden || bar.alpha < 0.01 || [touch.view isDescendantOfView:bar]) return NO;

    for (UIView *view = touch.view; view; view = view.superview) {
        if (![view isKindOfClass:UIScrollView.class]) continue;
        UIScrollView *scrollView = (UIScrollView *)view;
        if (scrollView.isScrollEnabled
            && (scrollView.alwaysBounceVertical
                || scrollView.contentSize.height > CGRectGetHeight(scrollView.bounds))) {
            return YES;
        }
    }
    return NO;
}

- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gestureRecognizer
    shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return YES;
}

@end

static DKTabBarCollapsePanTarget *gPanTarget = nil;
static UIPanGestureRecognizer *gPan = nil;

void DKTabBarCollapseAttach(UIView *view) {
    if (gPan.view == view) return;
    if (!gPan) {
        gPanTarget = [[DKTabBarCollapsePanTarget alloc] init];
        gPan = [[UIPanGestureRecognizer alloc] initWithTarget:gPanTarget action:@selector(handlePan:)];
        gPan.delegate = gPanTarget;
        gPan.maximumNumberOfTouches = 1;
        gPan.cancelsTouchesInView = NO;
        gPan.delaysTouchesBegan = NO;
        gPan.delaysTouchesEnded = NO;
    }
    [view addGestureRecognizer:gPan];
}

void DKTabBarCollapseDetach(void) {
    [gPan.view removeGestureRecognizer:gPan];
}

#pragma mark - Hook

%group DKTabBarCollapseHooks

// 收缩后只有圆键接收触摸，其余位置交给底栏下方的内容。圆键可能在 UITabBar 之外，直接问它。
// 抖音隐藏底栏（如清屏）时按 UIView 默认规则不接收触摸，避免看不见的圆键挡住下方按钮。
%hook AWENormalModeTabBar

- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *circle = DKGlassTabBarCollapsedHitView();
    if (!circle || self.isHidden || self.alpha <= 0.01 || !self.userInteractionEnabled) return %orig;
    return [circle hitTest:[self convertPoint:point toView:circle] withEvent:event];
}

%end

%hook _TtC5UIKit20_UITabBarPlatterView

// 收缩底板的尺寸与位置由 UIKit 按内部常量写入，这里换成实际值，系统形变以它为终点。
- (void)setBounds:(CGRect)bounds {
    if (self == DKGlassTabBarCollapsePlatter()) bounds.size = DKGlassTabBarCollapseFrame().size;
    %orig(bounds);
}

- (void)setCenter:(CGPoint)center {
    if (self == DKGlassTabBarCollapsePlatter()) {
        CGRect frame = DKGlassTabBarCollapseFrame();
        center = CGPointMake(CGRectGetMidX(frame), CGRectGetMidY(frame));
    }
    %orig(center);
}

- (void)setFrame:(CGRect)frame {
    %orig(self == DKGlassTabBarCollapsePlatter() ? DKGlassTabBarCollapseFrame() : frame);
}

// 系统展开时先显示胶囊再开始形变，收缩过程不会显示胶囊。
- (void)setHidden:(BOOL)hidden {
    %orig;
    if (!hidden) DKGlassTabBarPlatterDidShow(self);
}

%end

%end

#pragma mark - 设置项注册

%ctor {
    DKSettingsRegister(DKKeyGlassTabBarCollapse, ^AWESettingItemModel *{
        AWESettingItemModel *item = DKMakeChoice(DKKeyGlassTabBarCollapse, @"动态收缩底栏",
                                                 @[ @"关闭", @"左侧", @"右侧", @"中间" ]);
        DKSettingsOnChange(item, ^{ DKGlassTabBarRefresh(); });
        return DKSettingsWithInfo(item,
            @"上滑时底栏收缩为一颗系统圆键，可选左侧、右侧或屏幕水平中心。"
            @"圆键显示当前页面的图标，略微下滑或点圆键展开。"
            @"收缩后圆键以外的位置不拦截点击，拍摄键一起隐藏。需开启「悬浮玻璃底栏」，仅 iPhone 可用。");
    });

    if (DKCollapseSupported()) {
        %init(DKTabBarCollapseHooks);
    }
}
