#import "TweakCommon.h"
#import <objc/runtime.h>
#import <objc/message.h>
#import <QuartzCore/QuartzCore.h>

typedef struct SBIconCoordinate {
    NSInteger row;
    NSInteger col;
} SBIconCoordinate;

//Gestures
@interface SBHomeGesturePanGestureRecognizer
-(void)reset;
-(void)touchesEnded:(id)arg1 withEvent:(id)arg2;
@end

//Lockscreen shortcuts
@interface CSQuickActionsView : UIView
- (UIEdgeInsets)_buttonOutsets;
@property (nonatomic, retain) UIControl *flashlightButton;
@property (nonatomic, retain) UIControl *cameraButton;
@end

// Home Indicator 深浅色透明度（MaterialKit 私有样式对象）
@interface MTLumaDodgePillStyleSettings : NSObject
- (double)colorAddOpacity;
- (double)lumaMapPlusColorOpacity;
- (void)setColorAddOpacity:(double)arg1;
- (void)setLumaMapPlusColorOpacity:(double)arg1;
@end

@interface MTLumaDodgePillSettings : NSObject
+ (instancetype)sharedInstance;
- (MTLumaDodgePillStyleSettings *)whiteSettings;
- (MTLumaDodgePillStyleSettings *)blackSettings;
- (MTLumaDodgePillStyleSettings *)graySettings;
- (double)edgeSpacing;
- (void)setEdgeSpacing:(double)arg1;
@end

NSInteger screenRound, appDockRound, appSwitcherRound;
NSInteger HomeBarWidth, HomeBarHeight, HomeBarRadius;
NSInteger batteryColorMode, gesturesMode;

// 小白条距底部距离(pt) 与深浅色透明度(0.0~1.0)
NSInteger HomeBarEdgeSpacing;
double HomeBarDarkAlpha, HomeBarLightAlpha;

// 说明：透明度改为 hook getter 纯读取返回，不再主动写 MaterialKit 样式对象。
// 之前在 MTLumaDodgePillView _updateStyle 里主动 setOpacity，系统样式刷新会把值重置，
// 于是「写属性 -> 触发 _updateStyle -> 又写属性」无限递归，导致 SpringBoard 卡死。
// 系统取透明度靠读 lumaMapPlusColorOpacity getter，故直接在该 getter 返回自定义值：
// 零写入、零递归，且每次刷新样式即时生效。用关联对象区分该 StyleSettings 属于白条还是黑条。
static char kHFStyleKind;
static int HFStyleKind(MTLumaDodgePillStyleSettings *s) {
    int k = [objc_getAssociatedObject(s, &kHFStyleKind) intValue];
    if (k != 0) return k;
    // 兜底：getter 尚未打标记时，用指针比较确定归属（只读，不写属性，不会触发刷新）
    Class pillClass = objc_getClass("MTLumaDodgePillSettings");
    id settings = [(id)pillClass sharedInstance];
    if (settings) {
        if ([settings whiteSettings] == s) k = 1;
        else if ([settings blackSettings] == s) k = 2;
        else if ([settings graySettings] == s) k = 3;
        if (k != 0) objc_setAssociatedObject(s, &kHFStyleKind, @(k), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return k;
}

//iPad features
BOOL isiPadDock, isInAppDock, isRecentApp;
BOOL isiPadMultitask, isNewGridSwitcher;

//General
BOOL isEdgeProtect, isHomeBarAutoHide, isHomeBarSB, isHomeBarLS, isHomeBarCustom;
BOOL isCCStatusbar, isCCGrabber, isCCAnimation, isNoBreadcrumb;
BOOL isiPXCombination, isReachability, isLSShortcuts, isPadLock;

//Battery Percent - BP
BOOL isBatteryPercent, isPercentChargingCC;
BOOL isHideChargingIndicator, isHideStockPercent;

//Keyboard options
BOOL isNoSwipeKeyboard, isNoGesturesKeyboard;

//More options
BOOL isFastOpenApp, isNoIconsFly, isLandscapeLock, isNoDockBackgroud;
BOOL isMakeSBClean, isMoreIconDock, isReduceRows, isSwipeScreenshot;

// Fix icons list ios 14
%group FixiOS14
%hook SBHDefaultIconListLayoutProvider
-(NSUInteger)screenType {
    CGFloat const screenHeight = UIScreen.mainScreen.bounds.size.height;
	if (screenHeight == 568) {
		return 0;
	} else if (screenHeight == 667) {
		return 1;
	} else if (screenHeight == 736) {
		return 2;
	}
    return %orig;
}
%end
%end

// Fix Alarm screen for Modern gesture on iOS 14
%hook CSFullscreenNotificationView
- (void)setFrame:(CGRect)frame {
    if(@available(iOS 14.0, *)) {
        %orig(CGRectSetY(frame, -44));
    }
}
%end

%group initEnable

//Enable Gestures
%hook BSPlatform
- (NSInteger)homeButtonType {
    if (gesturesMode == 4 || gesturesMode == 0) return %orig;
    return 2;
}
%end

// LockScreen Shortcuts
%hook CSQuickActionsViewController
+ (BOOL)deviceSupportsButtons {
	return isLSShortcuts;
}

- (BOOL)hasCamera {
	return isLSShortcuts;
}

- (BOOL)hasFlashlight {
	return isLSShortcuts;
}
%end

%hook CSQuickActionsView
- (void)_layoutQuickActionButtons {
    CGRect const screenBounds = [UIScreen mainScreen].bounds;
    int const y = screenBounds.size.height - 70 - [self _buttonOutsets].top;
    [self flashlightButton].frame = CGRectMake(46, y, 50, 50);
    [self cameraButton].frame = CGRectMake(screenBounds.size.width - 96, y, 50, 50);
}
%end

// ============ CC 状态栏过程动画（不动表层状态栏；只接管控制中心自己的 CCUIStatusBar） ============
// 目标（非全面屏 + 精简手势顶部下拉控制中心，iOS 15.4.1）：
//  1) 不动桌面/应用表层状态栏（overlayLeadingStatusBar / 系统状态栏）的任何逻辑，交还系统原生；
//  2) 屏蔽右上角电池/图标在 compact<->expanded 之间的过渡过程动画：把 CCUIStatusBar 内部固定为
//     展开态（leadingAlpha=1、expandedTrailingAlpha=1、compactTrailingAlpha=0、compactScaleTransform=I、
//     expandedStatusBarTranslation=0、leadingState/trailingState=1），不再做联动变形；
//  3) 控制中心自己的状态栏整体透明度随下拉进度、按与按钮相同的门槛渐显渐隐（(p-0.88)/0.07），
//     并带细微收缩/回弹（scale 0.94~1.0，非交互吸附时 CASpringAnimation 300/22）；
//  4) 关闭动画修复保留：dismissAnimated 只认用户的「控制中心动画」开关。
// 诊断：把状态摘要写入偏好域 hfCCDiag，设置页「CC 动画诊断」一行可见（隐根无 syslog）。
//  格式 P(1=StatusBar provider,2=SlideUp) p进度*100 i交互 f透明度*100 b拿到bar u_updateAlpha次数
//       o setOverlayStatusBarHidden 参数 s statusBarMode g gesturesMode e 错误计数

@interface CCUIStatusBar : UIView
- (double)leadingAlpha;
- (double)compactTrailingAlpha;
- (double)expandedTrailingAlpha;
- (double)expandedStatusBarTranslation;
- (CGAffineTransform)compactScaleTransform;
- (void)setLeadingAlpha:(double)arg1;
- (void)setCompactTrailingAlpha:(double)arg1;
- (void)setExpandedTrailingAlpha:(double)arg1;
- (void)setExpandedStatusBarTranslation:(double)arg1;
- (void)setCompactScaleTransform:(CGAffineTransform)arg1;
@end

@interface CCUIHeaderPocketView : UIView
@property(readonly, nonatomic) CCUIStatusBar *statusBar;
@property(nonatomic) double contentAlphaMultiplier;
@property(nonatomic) double sensorStatusViewAlpha;
@property(nonatomic) double statusBarAlpha;
- (void)_updateAlpha;
@end

@interface CCUIOverlayTransitionState : NSObject
@property(readonly, nonatomic) double clampedPresentationProgress;
@property(readonly, nonatomic) double presentationProgress;
@property(readonly, nonatomic) double snappedPresentationProgress;
@property(readonly, nonatomic, getter=isInteractive) BOOL interactive;
@end

@interface CCUIOverlayStatusBarPresentationProvider : NSObject
@property(nonatomic, weak) id viewProvider;
- (id)animationBatchForTransitionState:(id)arg1 previousTransitionState:(id)arg2;
@end

@interface CCUIOverlaySlideUpPresentationProvider : NSObject
@property(nonatomic, weak) id viewProvider;
- (id)animationBatchForTransitionState:(id)arg1 previousTransitionState:(id)arg2;
@end

@interface CCUIModularControlCenterOverlayViewController : UIViewController
- (id)overlayHeaderView;
- (UIView *)overlayLeadingStatusBar;
- (void)setOverlayStatusBarHidden:(BOOL)arg1;
- (void)dismissAnimated:(bool)arg1 withCompletionHandler:(id)arg2;
@end

static __weak CCUIStatusBar *gHFCCBar = nil;
static CGFloat gHFCCF = 0.0;
static CGFloat gHFCCLastP = -1.0;

// ---- 临时诊断（写入偏好域，设置页直读；不动日志） ----
static double gHFDiagLast = 0;
static int gHFDiagProv = 0, gHFDiagUpd = 0, gHFDiagOv = -1, gHFDiagBar = -1;
static int gHFDiagInter = -1, gHFDiagF = -1, gHFDiagP = -1, gHFDiagErr = 0;
static void HFCCDiagFlush(BOOL force) {
    double now = CACurrentMediaTime();
    if (!force && now - gHFDiagLast < 0.25) return;
    gHFDiagLast = now;
    NSString *s = [NSString stringWithFormat:@"P%d p%d i%d f%d b%d u%d o%d s%ld g%ld e%d",
        gHFDiagProv, gHFDiagP, gHFDiagInter, gHFDiagF, gHFDiagBar, gHFDiagUpd, gHFDiagOv,
        (long)statusBarMode, (long)gesturesMode, gHFDiagErr];
    CFPreferencesSetValue(CFSTR("hfCCDiag"), (__bridge CFStringRef)s, CFSTR("com.hius.HalFiPadPrefs"),
                          kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFPreferencesSynchronize(CFSTR("com.hius.HalFiPadPrefs"), kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
}

static BOOL HFCCAnimEnabled(void) {
    // 不再依赖 statusBarMode：控制中心状态栏动画与系统状态栏样式模式无关
    return enabled && isCCStatusbar;
}

// 从 provider 或 overlay VC 拿到控制中心自己的状态栏视图
static CCUIStatusBar *HFCCStatusBarView(id ctx) {
    id vp = ctx;
    if ([ctx respondsToSelector:@selector(viewProvider)]) {
        id p = [ctx viewProvider];
        if (p) vp = p;
    }
    if (![vp respondsToSelector:@selector(overlayHeaderView)]) return nil;
    id header = [vp overlayHeaderView];
    if (![header respondsToSelector:@selector(statusBar)]) return nil;
    id bar = [header statusBar];
    return [bar isKindOfClass:[UIView class]] ? (CCUIStatusBar *)bar : nil;
}

// 只在值变化时写 double，避免每帧重复触发布局
static void HFCCSetDouble(UIView *bar, SEL getSel, SEL setSel, double val) {
    if (![bar respondsToSelector:setSel]) return;
    if ([bar respondsToSelector:getSel]) {
        double cur = ((double (*)(id, SEL))objc_msgSend)(bar, getSel);
        double d = cur - val;
        if (d < 0) d = -d;
        if (d < 0.0001) return;
    }
    ((void (*)(id, SEL, double))objc_msgSend)(bar, setSel, val);
}

// 把状态栏内部固定为“展开态”，压掉 compact<->expanded 电池/图标联动过程动画
static void HFCCStaticInternal(CCUIStatusBar *bar) {
    if (!bar) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    HFCCSetDouble(bar, @selector(leadingAlpha), @selector(setLeadingAlpha:), 1.0);
    HFCCSetDouble(bar, @selector(compactTrailingAlpha), @selector(setCompactTrailingAlpha:), 0.0);
    HFCCSetDouble(bar, @selector(expandedTrailingAlpha), @selector(setExpandedTrailingAlpha:), 1.0);
    HFCCSetDouble(bar, @selector(expandedStatusBarTranslation), @selector(setExpandedStatusBarTranslation:), 0.0);
    if ([bar respondsToSelector:@selector(setCompactScaleTransform:)]) {
        CGAffineTransform want = CGAffineTransformIdentity;
        BOOL need = YES;
        if ([bar respondsToSelector:@selector(compactScaleTransform)]) {
            CGAffineTransform cur = ((CGAffineTransform (*)(id, SEL))objc_msgSend)(bar, @selector(compactScaleTransform));
            need = !CGAffineTransformEqualToTransform(cur, want);
        }
        if (need) ((void (*)(id, SEL, CGAffineTransform))objc_msgSend)(bar, @selector(setCompactScaleTransform:), want);
    }
    [CATransaction commit];
}

static void HFCCAddSpring(UIView *v, NSString *key, CGFloat from, CGFloat to) {
    if (!v.layer) return;
    CASpringAnimation *a = [CASpringAnimation animationWithKeyPath:key];
    a.fromValue = @(from);
    a.toValue = @(to);
    a.mass = 1.0;
    a.stiffness = 300.0;
    a.damping = 22.0;
    a.initialVelocity = 0.0;
    a.duration = [a settlingDuration];
    [v.layer addAnimation:a forKey:[@"hfCC_" stringByAppendingString:key]];
}

// 把状态栏整体设到 f(0~1)：alpha=f，scale=0.94+0.06f；非交互切换时从呈现层值弹性过渡
static void HFCCSetBar(CGFloat f, BOOL animated) {
    if (f < 0) f = 0;
    if (f > 1) f = 1;
    CGFloat oldF = gHFCCF;
    gHFCCF = f;
    CCUIStatusBar *bar = gHFCCBar;
    if (!bar) return;
    CGFloat fromA = oldF, fromS = 0.94 + 0.06 * oldF;
    if (animated && bar.layer) {
        CALayer *pl = (CALayer *)[bar.layer presentationLayer];
        if (pl) {
            fromA = pl.opacity;
            CGFloat m11 = pl.transform.m11;
            if (m11 > 0.05 && m11 < 2.0) fromS = m11;
        }
    }
    CGFloat targetS = 0.94 + 0.06 * f;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    bar.alpha = f;
    bar.transform = CGAffineTransformMakeScale(targetS, targetS);
    [CATransaction commit];
    HFCCStaticInternal(bar);
    if (animated && bar.layer) {
        CGFloat da = f - fromA;
        if (da < 0) da = -da;
        CGFloat ds = targetS - fromS;
        if (ds < 0) ds = -ds;
        if (da > 0.01) HFCCAddSpring(bar, @"opacity", fromA, f);
        if (ds > 0.005) HFCCAddSpring(bar, @"transform.scale", fromS, targetS);
    }
}

// 由进度算门槛透明度（与系统按钮/头部元素一致的 0.88→0.95 门槛）
static CGFloat HFCCAlphaForProgress(double p) {
    // 若系统把 snapped 做 0/1 门槛：snapped 到位直接 1；否则用连续门槛
    CGFloat f = (CGFloat)((p - 0.88) / 0.07);
    if (f < 0) f = 0;
    if (f > 1) f = 1;
    return f;
}

// CC 状态栏显隐：保持原函数语义（让系统正常隐藏桌面/应用表层状态栏），
// 但控制中心自己的状态栏 alpha 由我们按进度接管（不动 overlayLeadingStatusBar）
%hook CCUIModularControlCenterOverlayViewController
- (void)setOverlayStatusBarHidden:(BOOL)arg1 {
    %orig;
    if (!HFCCAnimEnabled()) return;
    gHFDiagOv = arg1 ? 1 : 0;
    CCUIStatusBar *bar = [[self overlayHeaderView] statusBar];
    if ([bar isKindOfClass:[UIView class]]) gHFCCBar = bar;
    if (!arg1) {
        // 准备呈现：进度归零，状态栏先隐藏，等下拉进度随按钮渐显
        gHFCCF = 0.0;
        gHFCCLastP = -1.0;
        HFCCSetBar(0.0, NO);
    } else {
        gHFCCF = 0.0;
        HFCCSetBar(0.0, NO);
    }
    HFCCDiagFlush(YES);
}
%end

// CC StatusBar —— 保留关闭动画修复：仅当用户关闭「控制中心动画」时才去动画
%hook CCUIModularControlCenterOverlayViewController
- (void)dismissAnimated:(bool)arg1 withCompletionHandler:(id)arg2 {
    if (!isCCAnimation) arg1 = 0;
    %orig(arg1, arg2);
}
%end

// 状态栏容器透明度/缩放：原生 _updateAlpha 会用 statusBarAlpha(恒1) 覆写，这里改回我们的 f
%hook CCUIHeaderPocketView
- (void)_updateAlpha {
    %orig;
    if (!enabled || !isCCStatusbar) return;
    CCUIStatusBar *bar = [self statusBar];
    if (![bar isKindOfClass:[UIView class]]) { gHFDiagErr++; HFCCDiagFlush(NO); return; }
    gHFCCBar = bar;
    gHFDiagUpd++;
    gHFDiagBar = 1;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    bar.alpha = gHFCCF;
    CGFloat s = 0.94 + 0.06 * gHFCCF;
    CGAffineTransform tf = CGAffineTransformMakeScale(s, s);
    if (!CGAffineTransformEqualToTransform(bar.transform, tf)) bar.transform = tf;
    [CATransaction commit];
    HFCCStaticInternal(bar);
    HFCCDiagFlush(NO);
}
%end

// 控制中心状态栏内部状态固定为展开态（压掉 compact<->expanded 变形/过渡动画）
%hook CCUIStatusBar
- (NSUInteger)leadingState {
    if (HFCCAnimEnabled()) return 1;
    return %orig;
}
- (NSUInteger)trailingState {
    if (HFCCAnimEnabled()) return 1;
    return %orig;
}
%end

// 状态栏呈现提供器（顶部下拉，StatusBar 样式）：按进度门槛驱动状态栏整体渐显渐隐
%hook CCUIOverlayStatusBarPresentationProvider
- (void)_addStatusBarStateAnimationToBatch:(id)arg1 transitionState:(id)arg2 {
    if (HFCCAnimEnabled()) return;   // 压掉 leadingState/trailingState 过程动画
    %orig;
}
- (void)_addStatusBarAlphaAnimationToBatch:(id)arg1 transitionState:(id)arg2 {
    if (HFCCAnimEnabled()) return;   // 压掉三路 alpha 的联动过程动画
    %orig;
}
- (void)_addReducedMotionStatusBarStateAnimationToBatch:(id)arg1 transitionState:(id)arg2 {
    if (HFCCAnimEnabled()) return;
    %orig;
}
- (id)animationBatchForTransitionState:(id)arg1 previousTransitionState:(id)arg2 {
    id batch = %orig;
    if (HFCCAnimEnabled()) {
        gHFDiagProv = 1;
        CCUIStatusBar *bar = HFCCStatusBarView(self);
        if (bar) gHFCCBar = bar;
        gHFDiagBar = bar ? 1 : 0;
        if ([arg1 respondsToSelector:@selector(clampedPresentationProgress)]) {
            CCUIOverlayTransitionState *st = (CCUIOverlayTransitionState *)arg1;
            double p = st.clampedPresentationProgress;
            BOOL inter = [arg1 respondsToSelector:@selector(isInteractive)] ? st.interactive : YES;
            CGFloat f = HFCCAlphaForProgress(p);
            gHFCCLastP = p;
            gHFDiagP = (int)(p * 100);
            gHFDiagInter = inter ? 1 : 0;
            gHFDiagF = (int)(f * 100);
            HFCCSetBar(f, !inter);
            HFCCDiagFlush(f <= 0.001 || f >= 0.999);
        } else {
            gHFDiagErr++;
        }
    }
    return batch;
}
%end

// 兜底：SlideUp 样式（底部上滑样式 provider）也按同一进度门槛驱动
%hook CCUIOverlaySlideUpPresentationProvider
- (id)animationBatchForTransitionState:(id)arg1 previousTransitionState:(id)arg2 {
    id batch = %orig;
    if (HFCCAnimEnabled()) {
        gHFDiagProv = 2;
        CCUIStatusBar *bar = HFCCStatusBarView(self);
        if (bar) gHFCCBar = bar;
        gHFDiagBar = bar ? 1 : 0;
        if ([arg1 respondsToSelector:@selector(clampedPresentationProgress)]) {
            CCUIOverlayTransitionState *st = (CCUIOverlayTransitionState *)arg1;
            double p = st.clampedPresentationProgress;
            BOOL inter = [arg1 respondsToSelector:@selector(isInteractive)] ? st.interactive : YES;
            CGFloat f = HFCCAlphaForProgress(p);
            gHFCCLastP = p;
            gHFDiagP = (int)(p * 100);
            gHFDiagInter = inter ? 1 : 0;
            gHFDiagF = (int)(f * 100);
            HFCCSetBar(f, !inter);
            HFCCDiagFlush(f <= 0.001 || f >= 0.999);
        } else {
            gHFDiagErr++;
        }
    }
    return batch;
}
%end

// Edge Protect
%hook SBDeviceApplicationSceneHandle
-(BOOL)isEdgeProtectEnabledForHomeGesture {
    if (isEdgeProtect) return YES;
    return %orig;
}

// HomeBar Auto Hide
-(BOOL)isAutoHideEnabledForHomeAffordance {
    return isHomeBarAutoHide;
}
%end

// No Gestures Keyboard
%hook SBHomeGesturePanGestureRecognizer
void resetTouch(SBHomeGesturePanGestureRecognizer *self, NSSet *touches, id event) {
    [self touchesEnded: touches withEvent: event];
    [self reset];
}

- (void)touchesBegan:(NSSet *)touches withEvent:(id)event {
    UITouch *touch = [touches anyObject];
    BOOL reset = NO;
    if(gesturesMode == 2)
        reset = [touch locationInView:touch.view].x > touch.view.bounds.size.width / 2;
    else if(gesturesMode == 3)
        reset = [touch locationInView:touch.view].x < touch.view.bounds.size.width / 2;
    if (reset || isNoGesturesKeyboard || gesturesMode == 5) {
        resetTouch(self, touches, event);
        return;
    }
    return %orig;
}
%end

// No icon Fly
%hook CSCoverSheetTransitionSettings
-(BOOL)iconsFlyIn {
    return !isNoIconsFly;
}
%end

// No Reachability
%hook SBReachabilityManager
-(BOOL)gestureRecognizerShouldBegin:(id)arg1 {
    return isReachability;
}
%end
%end

// Mini Gestures
%group MiniatureGesture
%hook SBControlCenterController
-(NSUInteger)presentingEdge {
    return 1;
}
%end

%hook CCSControlCenterDefaults
-(NSUInteger)_defaultPresentationGesture {
    return 1;
}
%end

%hook SBHomeGestureSettings
-(BOOL)isHomeGestureEnabled {
    return YES;
}
%end
%end

// Switch Status Bar
// iOS 15 适配：目标 provider 类若在当前系统不存在，回退到原生实现，避免状态栏失效/崩溃。

%group LegacyStatusBar
%hook _UIStatusBarVisualProvider_iOS
+(Class)class {
    Class c = NSClassFromString(@"_UIStatusBarVisualProvider_LegacyPhone");
    return c ?: %orig;
}
%end
%end

%group iPhoneStatusBar
%hook _UIStatusBarVisualProvider_iOS
+ (Class)class {
    Class c = statusBarMode == 5
        ? NSClassFromString(@"_UIStatusBarVisualProvider_Split61")
        : NSClassFromString(@"_UIStatusBarVisualProvider_Split58");
    return c ?: %orig;
}
%end
%end

%group iPadStatusBar
%hook _UIStatusBarVisualProvider_iOS
+ (Class)class {
    Class c = (statusBarMode == 2 || (statusBarMode == 1 && screenRound > 15))
        ? NSClassFromString(@"_UIStatusBarVisualProvider_RoundedPad_ForcedCellular")
        : NSClassFromString(@"_UIStatusBarVisualProvider_Pad_ForcedCellular");
    return c ?: %orig;
}
%end
%end

// Fix StatusBar X
%group StatusBarXFix
%hook SBIconListGridLayoutConfiguration
- (UIEdgeInsets)portraitLayoutInsets {
    UIEdgeInsets const x = %orig;
    NSUInteger const rows = MSHookIvar<NSUInteger>(self, "_numberOfPortraitRows");
    if (rows <= 3) return %orig;
    return UIEdgeInsetsMake(x.top + 12, x.left, x.bottom, x.right);
}
%end
%end

// Split 58 Calibrate
%group StatusBarCalibrate58
%hook _UIStatusBarVisualProvider_Split58
+(double)height {
    return 20;
}

+(CGSize)notchSize{
    CGSize const notSize = %orig;
    return CGSizeMake(notSize.width, 18);
}

+(CGSize)pillSize {
    return CGSizeMake(48, 18);
}
%end
%end

// Split 61 Calibrate
%group StatusBarCalibrate61
%hook _UIStatusBarVisualProvider_Split61
+(double)height {
    return 20;
}

+(CGSize)notchSize{
    CGSize const notSize = %orig;
    return CGSizeMake(notSize.width, 18);
}

+(CGSize)pillSize {
    return CGSizeMake(48, 18);
}
%end
%end

// Fix CCSB >= 13.4
%group FixCC134
%hook CCUIStatusBar
-(NSUInteger)leadingState {
    return 1;
}

-(NSUInteger)trailingState {
    return 1;
}
%end
%end

// CC Grabber
%group ccGrabber
@interface CSTeachableMomentsContainerView : UIView
@property(retain, nonatomic) UIView *controlCenterGrabberView;
@property(retain, nonatomic) UIView *controlCenterGrabberEffectContainerView;
@property (retain, nonatomic) UIImageView * controlCenterGlyphView;
@end

%hook CSTeachableMomentsContainerView
- (void)_layoutControlCenterGrabberAndGlyph {
    %orig;
    if (statusBarMode == 3) {
        self.controlCenterGrabberEffectContainerView.frame = CGRectMake(self.frame.size.width - 73,36,46,2.5);
        self.controlCenterGrabberView.frame = CGRectMake(0,0,46,2.5);
        self.controlCenterGlyphView.frame = CGRectMake(315,45,16.6,19.3);
    } else {
        self.controlCenterGrabberEffectContainerView.frame = CGRectMake(self.frame.size.width - 75.5,24,60.5,2.5);
        self.controlCenterGrabberView.frame = CGRectMake(0,0,60.5,2.5);
        self.controlCenterGlyphView.frame = CGRectMake(320,35,16.6,19.3);
    }
}
%end
%end

// No CCSB
%group NoCCStatusBar
%hook CCUIStatusBar
-(id)initWithFrame:(CGRect)arg1 {
    return nil;
}
%end

// NoBlurCC
%hook CCUIHeaderPocketView
-(void)setBackgroundAlpha:(double)arg1 {
    %orig(0.0);
}
%end
%end

// Fix CC Padding
%group CCStatusBar
%hook CCUIHeaderPocketView
- (void)setFrame:(CGRect)frame {
    if (gesturesMode != 4) {
        if(statusBarMode == 2 || (statusBarMode == 1 && screenRound > 15))
            %orig(CGRectSetY(frame, -20));
        else if (statusBarMode == 0)
            %orig(CGRectSetY(frame, -42));
        else if (statusBarMode == 3)
            %orig;
        else
            %orig(CGRectSetY(frame, -24));
    }
    %orig;
}
%end
%end

// Battery Percentage
%group BatteryPercentage
@interface _UIBatteryView : UIView
@property (nonatomic, copy, readwrite) UIColor *fillColor;
@property (nonatomic,retain) UILabel * percentageLabel;
@property CGFloat chargePercent;
- (UIColor *)_batteryColor;
@end

%hook _UIBatteryView
-(void)setShowsPercentage:(BOOL)arg1 {
    %orig(YES);
}

%new
- (UIColor *)_batteryColor {
    if (batteryColorMode == 1) {
        CGFloat chargePercent = self.chargePercent;
	    if(chargePercent >= 0.95) {
	    	return [UIColor colorWithRed:0.08 green:0.71 blue:1.00 alpha:1.0];
	    }
	    else if(chargePercent >= 0.90) {
	    	return [UIColor colorWithRed:0.43 green:0.78 blue:1.00 alpha:1.0];
	    }
	    else if(chargePercent >= 0.85) {
	    	return [UIColor colorWithRed:0.59 green:0.91 blue:1.00 alpha:1.0];
	    }
	    else if(chargePercent >= 0.80) {
	    	return [UIColor colorWithRed:0.47 green:1.00 blue:0.99 alpha:1.0];
	    }
	    else if(chargePercent >= 0.75) {
	    	return [UIColor colorWithRed:0.38 green:1.00 blue:0.79 alpha:1.0];
	    }
	    else if(chargePercent >= 0.70) {
	    	return [UIColor colorWithRed:0.40 green:0.90 blue:0.71 alpha:1.0];
	    }
	    else if(chargePercent >= 0.65) {
	    	return [UIColor colorWithRed:0.26 green:0.96 blue:0.54 alpha:1.0];
	    }
	    else if(chargePercent >= 0.60) {
	    	return [UIColor colorWithRed:0.26 green:1.00 blue:0.45 alpha:1.0];
	    }
	    else if(chargePercent >= 0.55) {
	    	return [UIColor colorWithRed:0.56 green:0.87 blue:0.21 alpha:1.0];
	    }
	    else if(chargePercent >= 0.50) {
	    	return [UIColor colorWithRed:0.84 green:0.95 blue:0.22 alpha:1.0];
	    }
	    else if(chargePercent >= 0.45) {
	    	return [UIColor colorWithRed:0.93 green:0.96 blue:0.21 alpha:1.0];
	    }
	    else if(chargePercent >= 0.40) {
	    	return [UIColor colorWithRed:0.97 green:0.92 blue:0.20 alpha:1.0];
	    }
	    else if(chargePercent >= 0.35) {
	    	return [UIColor colorWithRed:0.95 green:0.77 blue:0.19 alpha:1.0];
	    }
	    else if(chargePercent >= 0.30) {
	    	return [UIColor colorWithRed:1.00 green:0.76 blue:0.18 alpha:1.0];
	    }
	    else if(chargePercent >= 0.25) {
	    	return [UIColor colorWithRed:0.98 green:0.68 blue:0.19 alpha:1.0];
	    }
	    else if(chargePercent >= 0.20) {
	    	return [UIColor colorWithRed:0.96 green:0.57 blue:0.20 alpha:1.0];
	    }
	    else if(chargePercent >= 0.15) {
	    	return [UIColor colorWithRed:0.95 green:0.48 blue:0.20 alpha:1.0];
	    }
	    else if(chargePercent >= 0.10) {
	    	return [UIColor colorWithRed:0.93 green:0.39 blue:0.21 alpha:1.0];
	    }
	    else if(chargePercent >= 0.5) {
	    	return [UIColor colorWithRed:0.91 green:0.31 blue:0.22 alpha:1.0];
	    }
	    else {
	    	return [UIColor colorWithRed:0.89 green:0.24 blue:0.22 alpha:1.0];
	    }
    }
    return self.fillColor;
}

-(UIColor *)bodyColor {
    if (batteryColorMode == 0) return %orig;
    return [self _batteryColor];
}

-(UIColor *)pinColor {
    if (batteryColorMode == 0) return %orig;
    return [self _batteryColor];
}

-(void)setShowsInlineChargingIndicator:(BOOL)arg1 {
    if(isHideChargingIndicator) {
        arg1 = NO;
    }
    %orig(arg1);
}
%end

%hook _UIStatusBarStringView
-(void)setText:(NSString *)text {
    if ([text containsString:@"%"]) {
        if (isPercentChargingCC) {
            if (!([[UIDevice currentDevice] batteryState]==2)) return;
            else %orig;
        } else if (isHideStockPercent) return;
        else %orig;
    }
    else %orig(text);
}
%end
%end

// Original Buttons
%group OriginalButtons
%hook SBLockHardwareButtonActions
-(id)initWithHomeButtonType:(NSInteger)arg1 proximitySensorManager:(id)arg2 {
    return %orig(1, arg2);
}
%end

%hook SBHomeHardwareButtonActions
-(id)initWitHomeButtonType:(NSInteger)arg1 {
     return %orig(1);
}
%end

int applicationDidFinishLaunching;
%hook SpringBoard
-(void)applicationDidFinishLaunching:(id)application {
    applicationDidFinishLaunching = 2;
    %orig;
}
%end

%hook SBPressGestureRecognizer
- (void)setAllowedPressTypes:(NSArray *)arg1 {
    NSArray * lockHome = @[@104, @101];
    NSArray * lockVol = @[@104, @102, @103];
    if (applicationDidFinishLaunching == 2 && [arg1 isEqual:lockVol]) {
        %orig(lockHome);
        applicationDidFinishLaunching--;
        return;
    }
    %orig;
}
%end

%hook SBClickGestureRecognizer
- (void)addShortcutWithPressTypes:(id)arg1 {
    if (applicationDidFinishLaunching == 1) {
        applicationDidFinishLaunching--;
        return;
    }
    %orig;
}
%end

%hook SBHomeHardwareButton
- (id)initWithScreenshotGestureRecognizer:(id)arg1 homeButtonType:(NSInteger)arg2 {
    return %orig(arg1, 1);
}
%end

%hook SBLockHardwareButton
- (id)initWithScreenshotGestureRecognizer:(id)arg1 shutdownGestureRecognizer:(id)arg2 proximitySensorManager:(id)arg3 homeHardwareButton:(id)arg4 volumeHardwareButton:(id)arg5 buttonActions:(id)arg6 homeButtonType:(NSInteger)arg7 createGestures:(_Bool)arg8 {
    return %orig(arg1,arg2,arg3,arg4,arg5,arg6,1,arg8);
}
- (id)initWithScreenshotGestureRecognizer:(id)arg1 shutdownGestureRecognizer:(id)arg2 proximitySensorManager:(id)arg3 homeHardwareButton:(id)arg4 volumeHardwareButton:(id)arg5 homeButtonType:(NSInteger)arg6 {
    return %orig(arg1,arg2,arg3,arg4,arg5,1);
}
%end

%hook SBVolumeHardwareButton
- (id)initWithScreenshotGestureRecognizer:(id)arg1 shutdownGestureRecognizer:(id)arg2 homeButtonType:(NSInteger)arg3 {
    return %orig(arg1,arg2,1);
}
%end
%end

// HomeBar SB
%group HomeBar
%hook SBFHomeGrabberSettings
- (BOOL)isEnabled {
    return isHomeBarSB;
}
%end
%end

// No HomeBar LS
%group NoHomeBarLS
%hook CSTeachableMomentsContainerView
-(void)setHomeAffordanceContainerView:(UIView *)arg1 {
    return;
}

-(void)setHomeAffordanceView:(UIView *)arg1 {
    return;
}
%end
%end

// No HomeBar
%group NoHomeBar
%hook MTLumaDodgePillSettings
-(void)setHeight:(double)arg1 {
    return %orig(0);
}
%end
%end

// No breadcum
%group NoBreadcrumb
%hook _UIStatusBarData
-(void)setBackNavigationEntry:(id)arg1 {
    return;
}
%end
%end

// HomeBar Custom
%group HomeBarCustom
%hook MTLumaDodgePillSettings
-(void)setMinWidth:(double)arg1 {
    arg1 = HomeBarWidth;
    %orig;
}

-(void)setMaxWidth:(double)arg1 {
    arg1 = HomeBarWidth;
    %orig;
}

-(void)setCornerRadius:(double)arg1 {
    arg1 = HomeBarRadius;
    %orig;
}

-(void)setHeight:(double)arg1 {
    arg1 = HomeBarHeight;
    %orig;
}

// 距底部距离
-(void)setEdgeSpacing:(double)arg1 {
    if (HomeBarEdgeSpacing > 0) arg1 = (double)HomeBarEdgeSpacing;
    %orig;
}

// 给三套样式对象打标记：1=白条(深色背景), 2=黑条(浅色背景), 3=灰条(跟随浅色)
-(MTLumaDodgePillStyleSettings *)whiteSettings {
    MTLumaDodgePillStyleSettings *s = %orig;
    if (s) objc_setAssociatedObject(s, &kHFStyleKind, @(1), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return s;
}
-(MTLumaDodgePillStyleSettings *)blackSettings {
    MTLumaDodgePillStyleSettings *s = %orig;
    if (s) objc_setAssociatedObject(s, &kHFStyleKind, @(2), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return s;
}
-(MTLumaDodgePillStyleSettings *)graySettings {
    MTLumaDodgePillStyleSettings *s = %orig;
    if (s) objc_setAssociatedObject(s, &kHFStyleKind, @(3), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return s;
}
%end

// 透明度：hook getter 直接返回自定义值 —— 纯读取、零写入，从根本上杜绝递归死机。
// 系统每次刷新样式时都会调这个 getter 取透明度写到 layer filter，因此新值即时生效。
// kind=1 白条(深色背景)用 HomeBarDarkAlpha；kind=2/3 黑/灰条(浅色背景)用 HomeBarLightAlpha。
%hook MTLumaDodgePillStyleSettings
-(double)lumaMapPlusColorOpacity {
    int kind = HFStyleKind(self);
    if (kind == 1) return HomeBarDarkAlpha;
    if (kind == 2 || kind == 3) return HomeBarLightAlpha;
    return %orig;
}
%end
%end

// Round Dock/AppSwitcher
%hook UITraitCollection
-(CGFloat)displayCornerRadius {
    if (enabled) return appSwitcherRound;
    return %orig;
}
%end

// Dock Background Fix
@interface UIView (HalFiPad)
@property (setter=_setContinuousCornerRadius:, nonatomic, assign) double _continuousCornerRadius;
@end

@interface SBDockView : UIView
@end


%hook SBDockView
-(void)layoutSubviews {
    %orig;
    if (enabled) {
        UIView *bgView = MSHookIvar<UIView *>(self, "_backgroundView");
        if (bgView) {
            bgView._continuousCornerRadius = appDockRound;
            bgView.clipsToBounds = YES;
        }
    }
}
%end

// Rounded Screen Corner
%group RoundCorner
@interface _UIRootWindow : UIView
@property (setter=_setContinuousCornerRadius:, nonatomic) double _continuousCornerRadius;
@end

%hook _UIRootWindow
-(id)initWithDisplay:(id)arg1 {
    %orig;
    self.clipsToBounds = YES;
    self._continuousCornerRadius = screenRound;
    return self;
}
%end

%hook SBReachabilityBackgroundView
- (double)_displayCornerRadius {
    return screenRound;
}
%end
%end

// Floating Dock
%group FloatingDock
%hook SBFloatingDockController
+ (BOOL)isFloatingDockSupported {
    return YES;
}
%end

// Recent Aplication
%hook SBFloatingDockSuggestionsModel
-(void)_setRecentsEnabled:(BOOL)arg1 {
    return %orig(isRecentApp);
}
%end

// In-App Dock
%hook SBFloatingDockBehaviorAssertion
-(BOOL)gesturePossible {
    if(!isInAppDock) return NO;
    return %orig;
}
%end

// Fix icon rows
%hook SBIconListView
-(NSUInteger)iconRowsForCurrentOrientation {
    if (%orig < 4) return %orig;
    return %orig+1;
}
%end
%end

// iPad Multitask
%group iPadMultitask
@interface FBApplicationInfo
@property (nonatomic,retain,readonly) NSURL *executableURL;
@end

@interface SBApplicationInfo : FBApplicationInfo
@end

@interface SBApplication
@property (nonatomic,readonly) SBApplicationInfo *info;
@end

%hook SBPlatformController
-(NSInteger)medusaCapabilities {
    return 2;
}
%end

%hook SBMainWorkspace
-(BOOL)isMedusaEnabled {
    return YES;
}
%end

%hook SBApplication
-(BOOL)isMedusaCapable {
    // Fix app only landscape
    NSString *pathURL = [self.info.executableURL.path stringByDeletingLastPathComponent];
    NSMutableDictionary *infoDict = [NSMutableDictionary dictionaryWithContentsOfFile:[pathURL stringByAppendingString:@"/Info.plist"]];
    NSArray *orientations = [infoDict objectForKey:@"UISupportedInterfaceOrientations"];
    if ([orientations indexOfObject:@"UIInterfaceOrientationPortrait"] == NSNotFound) {
        return NO;
    }
    return YES;
}
-(BOOL)mainSceneWantsFullscreen {
    return screenMode;
}
%end
%end

// New Grid Switcher
%group NewGridSwitcher
%hook SBAppSwitcherSettings
-(void)setSwitcherStyle:(NSInteger)arg1 {
    return %orig(2);
}
%end
%end

// Fast Open App
%group FastOpenApp
%hook SBFFluidBehaviorSettings
-(void)setResponse:(double)arg1 {
        %orig(0.1);
}
%end
%end

// Reduce Rows
%group ReduceRows
%hook SBIconListGridLayoutConfiguration
- (NSUInteger)numberOfPortraitRows {
    if (%orig < 4) return %orig;
    return 5;
}
%end
%end

//Swipe To Screenshot
%group SwipeToScreenshot
@interface UIWindow(SS)
@property (nonatomic, retain) UIPanGestureRecognizer *ssGestureRecognizer;
- (void)ssScreenshot;
@end

@interface UIStatusBar_Modern : UIWindow
@end

@interface SpringBoard
-(void)takeScreenshot;
@end

%hook UIStatusBar_Modern
%property (nonatomic, retain) UIPanGestureRecognizer *ssGestureRecognizer;
%new
-(void)ssScreenshot {
    if (self.ssGestureRecognizer.state != UIGestureRecognizerStateBegan) return;
    [(SpringBoard *)[UIApplication sharedApplication] takeScreenshot];
}

-(void)layoutSubviews {
    %orig;
    if (self.ssGestureRecognizer) return;
    self.ssGestureRecognizer = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(ssScreenshot)];
    self.ssGestureRecognizer.minimumNumberOfTouches = 2;
    self.ssGestureRecognizer.cancelsTouchesInView = YES;
    [self addGestureRecognizer:self.ssGestureRecognizer];
}
%end
%end

// Force Orientation Landscape Lock
%group LandscapeLock
@interface SBOrientationLockManager : NSObject
-(void)lock:(UIInterfaceOrientation)orientation;
@end

@interface UIApplication (Private)
-(UIInterfaceOrientation)activeInterfaceOrientation;
@end

%hook SBOrientationLockManager
-(void)lock {
    [self lock:[[UIApplication sharedApplication] activeInterfaceOrientation]];
}
%end
%end

// No Dock Background : Normal Dock
%group NoNomalDockBG
%hook SBDockView
-(void)setBackgroundAlpha:(double)arg1 {
    %orig(0);
}
-(void)setBackgroundView:(UIView *)view {
    %orig;
    view.hidden = YES;
}
%end
%end

// No Dock Background : Floating Dock
%group NoFloatingDockBG
%hook SBFloatingDockPlatterView
-(void)setBackgroundView:(UIView *)view {
    %orig;
    view.hidden = YES;
}
%end
%end

// More Icon Dock
%group MoreIconDock
%hook SBIconListGridLayoutConfiguration
- (NSUInteger)numberOfPortraitColumns {
    NSUInteger rows = MSHookIvar<NSUInteger>(self, "_numberOfPortraitRows");
    if (rows==1) {
        if (!isiPadDock) return 5;
        return 6;
    }
    return %orig;
}
%end

%hook SBDockIconListView
-(CGPoint)originForIconAtCoordinate:(struct SBIconCoordinate)arg1 numberOfIcons:(NSInteger)arg2 {
    if (arg2==5) {
            struct SBIconCoordinate cor1;
            cor1.row = 1;   cor1.col = 1;
            struct SBIconCoordinate cor2;
            cor2.row = 1;   cor2.col = 2;
            struct SBIconCoordinate cor3;
            cor3.row = 1;   cor3.col = 3;
            struct SBIconCoordinate cor4;
            cor4.row = 1;   cor4.col = 4;
            CGPoint originalPointForIcon1 = %orig(cor1, 4);
            CGPoint originalPointForIcon2 = %orig(cor2, 4);
            CGPoint originalPointForIcon3 = %orig(cor3, 4);
            CGPoint originalPointForIcon4 = %orig(cor4, 4);
            int defaultY  = originalPointForIcon1.y;
            int newIcon1X = originalPointForIcon1.x - (int)(originalPointForIcon1.x * 0.21);
            int newIcon2X = originalPointForIcon2.x - (int)(originalPointForIcon2.x * 0.21);
            int newIcon3X = originalPointForIcon3.x - (int)(originalPointForIcon3.x * 0.21);
            int newIcon4X = originalPointForIcon4.x - (int)(originalPointForIcon4.x * 0.21);
            int newIcon5X = originalPointForIcon4.x + (int)(originalPointForIcon4.x * 0.03);
            if (arg1.col == 1) return CGPointMake(newIcon1X, defaultY);else
            if (arg1.col == 2) return CGPointMake(newIcon2X, defaultY);else
            if (arg1.col == 3) return CGPointMake(newIcon3X, defaultY);else
            if (arg1.col == 4) return CGPointMake(newIcon4X, defaultY);else
            return CGPointMake(newIcon5X, defaultY);
    }
    return %orig;
}
%end
%end

// PadLock for iOS 13
%group PadLockiOS13
@interface WGWidgetGroupViewController : UIViewController
@end

@interface SBDashBoardMesaUnlockBehaviorConfiguration : NSObject
- (BOOL)_isAccessibilityRestingUnlockPreferenceEnabled;
@end

@interface SBDashBoardBiometricUnlockController : NSObject
@end

@interface SBLockScreenManager : NSObject
+ (id)sharedInstance;
- (BOOL)_finishUIUnlockFromSource:(int)arg1 withOptions:(id)arg2;
@end

static CGFloat offset = 0;

%hook SBFLockScreenDateView
-(id)initWithFrame:(CGRect)arg1 {
    CGFloat const screenWidth = UIScreen.mainScreen.bounds.size.width;
	if (screenWidth <= 320) {
		offset = 20;
	} else if (screenWidth <= 375) {
		offset = 35;
	} else if (screenWidth <= 414) {
		offset = 28;
	}
    return %orig;
}

-(void)layoutSubviews {
	%orig;
	UIView* timeView = MSHookIvar<UIView*>(self, "_timeLabel");
	UIView* dateSubtitleView = MSHookIvar<UIView*>(self, "_dateSubtitleView");
	UIView* customSubtitleView = MSHookIvar<UIView*>(self, "_customSubtitleView");
	[timeView setFrame:CGRectSetY(timeView.frame, timeView.frame.origin.y + offset)];
	[dateSubtitleView setFrame:CGRectSetY(dateSubtitleView.frame, dateSubtitleView.frame.origin.y + offset)];
	[customSubtitleView setFrame:CGRectSetY(customSubtitleView.frame, customSubtitleView.frame.origin.y + offset)];
}
%end

%hook SBDashBoardLockScreenEnvironment
-(void)handleBiometricEvent:(NSInteger)arg1 {
	%orig;
	if (arg1 == 4) {
		SBDashBoardBiometricUnlockController* biometricUnlockController = MSHookIvar<SBDashBoardBiometricUnlockController*>(self, "_biometricUnlockController");
		SBDashBoardMesaUnlockBehaviorConfiguration* unlockBehavior = MSHookIvar<SBDashBoardMesaUnlockBehaviorConfiguration*>(biometricUnlockController, "_biometricUnlockBehaviorConfiguration");
		if ([unlockBehavior _isAccessibilityRestingUnlockPreferenceEnabled]) {
			dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
				[[%c(SBLockScreenManager) sharedInstance] _finishUIUnlockFromSource:12 withOptions:nil];
			});
		}
	}
}
%end

%hook BSUICAPackageView
- (id)initWithPackageName:(id)arg1 inBundle:(id)arg2 {
	if (![arg1 hasPrefix:@"lock"]) return %orig;
	NSString* packageName = [arg1 stringByAppendingString:@"-896h"];
	return %orig(packageName, [NSBundle bundleWithPath:@"/System/Library/PrivateFrameworks/SpringBoardUIServices.framework"]);
}
%end

%hook CSCombinedListViewController
-(UIEdgeInsets)_listViewDefaultContentInsets {
    UIEdgeInsets orig = %orig;
    orig.top += offset;
    return orig;
}
%end

%hook WGWidgetGroupViewController
-(void)updateViewConstraints {
    %orig;
	[self.view setFrame:CGRectSetY(self.view.frame, self.view.frame.origin.y + (offset/2))];
}
%end

%hook SBUIBiometricResource
-(id)init {
	id r = %orig;
	MSHookIvar<BOOL>(r, "_hasMesaHardware") = NO;
	MSHookIvar<BOOL>(r, "_hasPearlHardware") = YES;
	return r;
}
%end
%end

//PadLock for iOS 14
%group PadLockiOS14
%hook UIMorphingLabel
-(void)layoutSubviews {
    %orig;
    UIView* colorView = MSHookIvar<UIView*>(self, "_colorView");
    [colorView setFrame:CGRectSetY(colorView.frame, colorView.frame.origin.y + 25)];
}
%end

%hook SBUIProudLockIconView
-(void)layoutSubviews {
    %orig;
    UIView* lockView = MSHookIvar<UIView*>(self, "_lockView");
    [lockView setFrame:CGRectSetY(lockView.frame, lockView.frame.origin.y + 45)];
}
%end

%hook SBUIBiometricResource
-(id)init {
	id r = %orig;
	MSHookIvar<BOOL>(r, "_hasMesaHardware") = NO;
	MSHookIvar<BOOL>(r, "_hasPearlHardware") = YES;
	return r;
}
%end
%end

%group MakeSBClean
// No Page Dot
%hook CSPageControl
-(id)initWithFrame:(struct CGRect)arg1 {
	return nil;
}
%end

// No App Labels
%hook SBMutableIconLabelImageParameters
-(void)setTextColor:(id)arg1 {
    %orig([UIColor clearColor]);
}
%end

// No Press/Swipe to Unlock Text
@interface SBUILegibilityLabel : UIView
@end
%hook CSTeachableMomentsContainerView
- (void)didMoveToWindow{
    if(@available(iOS 14.0, *)) {
	    self.controlCenterGrabberEffectContainerView.hidden = YES;
    }
	%orig;
}
- (void)_layoutCallToActionLabel{
    SBUILegibilityLabel* label = MSHookIvar<SBUILegibilityLabel *>(self, "_callToActionLabel");
    label.hidden = YES;
	%orig;
}
%end

%hook SBUICallToActionLabel
-(id)initWithFrame:(struct CGRect)arg1 {
	return nil;
}
%end
%end

%group MakeSBClean13
// NoWidgetFooter
@interface WGWidgetAttributionView
@property (nonatomic, assign, readwrite, getter=isHidden) BOOL hidden;
@end

%hook WGWidgetAttributionView
-(void)didMoveToWindow {
    %orig;
    self.hidden = YES;
}
%end

%hook SBIconListPageControl
- (id)initWithFrame:(struct CGRect)arg1 {
	return nil;
}
%end
%end

%group MakeSBClean14
%hook _UIPageControlIndicatorContentView
-(id)initWithFrame:(struct CGRect)arg1 {
	return nil;
}
%end
%end

// Modern Launch Blur
// iOS 15 的“主屏背景模糊”由转场 modifier 的 homeScreenBackdropBlurType 决定：
//   1 = 老 Home 键机型（无那层模糊），3 = 全面屏手势的模糊，2 = 分屏/Deck。
// 上滑回桌面用的是 SBHomeGestureToHomeSwitcherModifier，硬编码 3，所以已经有模糊；
// 而打开应用 / Home 键返回用的是下面这些 modifier，它们返回 hasHomeButton ? 1 : 3。
// HalFiPad 虽然把 BSPlatform 的 homeButtonType 改成了 2，但 SBFEffectiveHomeButtonType()
// 仍返回物理 Home 键，于是 hasHomeButton = YES，这些转场就落到了 1，完全没有模糊。
// 这里只把模糊类型强制成 3，不动手势判定、安全区、状态栏，避免影响已经正常的部分。
@interface NSObject (HFBlurTypeQuery)
- (long long)homeScreenBackdropBlurType;
- (double)homeScreenBackdropBlurProgress;
@end

%group ModernLaunchBlur

// 只改"模糊类型"，不动"模糊进度"。
// 进度的 0→1 渐变由系统原生驱动，强制定值会让模糊硬切出现/消失。
// 从主屏点图标打开应用（icon zoom）
%hook SBHomeScreenZoomSwitcherModifier
- (long long)homeScreenBackdropBlurType { return 3; }
%end

// 图标缩放进入/退出全屏（Home 键返回也会走这里）
%hook SBFullScreenToHomeIconZoomSwitcherModifier
- (long long)homeScreenBackdropBlurType { return 3; }
%end

// 上滑过程中居中的缩放回桌面
%hook SBFullScreenToHomeCenterZoomDownSwitcherModifier
- (long long)homeScreenBackdropBlurType { return 3; }
%end

// 用力按 Home 键/长按回桌面
%hook SBForcePressToHomeSwitcherModifier
- (long long)homeScreenBackdropBlurType { return 3; }
%end

// 从多任务卡片进入应用
%hook SBDeckToFullScreenSwitcherModifier
- (long long)homeScreenBackdropBlurType { return 3; }
%end

// 守门员：直接修正聚合后的查询结果。所有转场最终都经过这里，
// 只把"老 Home 键无模糊"的 1 改成全面屏模糊 3，其余值(0/2/3)原样放行。
// 注意同样不改 progress，保留系统原生的渐变动画。
%hook SBSwitcherModifierQuerySnapshot
- (long long)homeScreenBackdropBlurType {
    long long t = %orig;
    return (t == 1) ? 3 : t;
}
%end

%end

static void updatePrefs() {
    @autoreleasepool {
        NSString *path = HFPREFS_PATH;
        NSString *pathDefault = HFBundleResource(@"defaults.plist");
        NSFileManager *fileManager = [NSFileManager defaultManager];
        if (![fileManager fileExistsAtPath:path]) {
            [fileManager copyItemAtPath:pathDefault toPath:path error:nil];
        }
        NSDictionary const *prefs = [[NSDictionary alloc] initWithContentsOfFile:path];
        if (prefs) {
            enabled = boolValueForKey(@"Enabled", prefs);
            batteryColorMode = intValueForKey(@"batteryColorMode", prefs);
            gesturesMode = intValueForKey(@"gesturesMode", prefs);
            statusBarMode = intValueForKey(@"statusBarMode", prefs);
            screenMode = intValueForKey(@"screenMode", prefs);
            screenRound = intValueForKey(@"screenRound", prefs);
            appDockRound = intValueForKey(@"roundAppDock", prefs);
            appSwitcherRound = intValueForKey(@"appSwitcherRound", prefs);
            HomeBarWidth = intValueForKey(@"homeBarWidth", prefs);
            HomeBarHeight = intValueForKey(@"homeBarHeight", prefs);
            HomeBarRadius = intValueForKey(@"homeBarRadius", prefs);
            // 小白条距底部距离(pt) 与深浅透明度(0~1)，默认等价系统原生
            HomeBarEdgeSpacing = (NSInteger)doubleValueForKeyOrDefault(@"homeBarEdgeSpacing", prefs, 8);
            HomeBarDarkAlpha = doubleValueForKeyOrDefault(@"homeBarDarkAlpha", prefs, 1.0);
            HomeBarLightAlpha = doubleValueForKeyOrDefault(@"homeBarLightAlpha", prefs, 1.0);
            //iPad features:
            isiPadDock = boolValueForKey(@"ipadDock", prefs);
            isiPadMultitask = boolValueForKey(@"iPadMultitask", prefs);
            isRecentApp = boolValueForKey(@"recentApp", prefs);
            isNewGridSwitcher = boolValueForKey(@"newSwitcher", prefs);
            isInAppDock = boolValueForKey(@"inAppDock", prefs);
            //General options:
            isCCAnimation = boolValueForKey(@"ccAnimation", prefs);
            isCCStatusbar = boolValueForKey(@"ccStatusBar", prefs);
            isCCGrabber = boolValueForKey(@"ccGrabber", prefs);
            //HomeBar
            isEdgeProtect = boolValueForKey(@"edgeProtect", prefs);
            isHomeBarAutoHide = boolValueForKey(@"homeBarAutoHide", prefs);
            isHomeBarSB = boolValueForKey(@"homeBarSB", prefs);
            isHomeBarLS = boolValueForKey(@"homeBarLS", prefs);
            isHomeBarCustom = boolValueForKey(@"homeBarCustom", prefs);
            isLSShortcuts = boolValueForKey(@"lsShortcuts", prefs);
            isNoBreadcrumb = boolValueForKey(@"noBreadcrumb", prefs);
            isReachability = boolValueForKey(@"noReachability", prefs);
            isiPXCombination = boolValueForKey(@"ipxCombination", prefs);
            //Battery Customization:
            isBatteryPercent = boolValueForKey(@"batteryPercent", prefs);
            isHideChargingIndicator = boolValueForKey(@"hideChargingIndicator", prefs);
            isHideStockPercent = boolValueForKey(@"hideStockPercent", prefs);
            isPercentChargingCC = boolValueForKey(@"percentChargingCC", prefs);
            //Keyboard options:
            isNoSwipeKeyboard = boolValueForKey(@"noSwipeKeyboard", prefs);
            // More options:
            isMakeSBClean = boolValueForKey(@"makeSBClean", prefs);
            isMoreIconDock = boolValueForKey(@"moreIconDock", prefs);
            isNoDockBackgroud = boolValueForKey(@"noDockBackground", prefs);
            isNoIconsFly = boolValueForKey(@"noIconsFly", prefs);
            isFastOpenApp = boolValueForKey(@"fastOpenApp", prefs);
            isSwipeScreenshot = boolValueForKey(@"swipeScreenshot", prefs);
            isLandscapeLock = boolValueForKey(@"landscapeLock", prefs);
            isReduceRows = boolValueForKey(@"reduceRows", prefs);
            isPadLock = boolValueForKey(@"padLock", prefs);
        }
    }
}

// Tweak handle
%ctor {
    @autoreleasepool {
        %init;
        updatePrefs();
        if (enabled && isCCStatusbar) {
            gHFDiagProv = 0; gHFDiagP = -1; gHFDiagF = -1; gHFDiagInter = -1;
            HFCCDiagFlush(YES);
        }
        CFNotificationCenterAddObserver(
            CFNotificationCenterGetDarwinNotifyCenter(), NULL, (CFNotificationCallback)updatePrefs,
            CFSTR("com.hius.HalFiPadPrefs.settingschanged"), NULL, CFNotificationSuspensionBehaviorCoalesce
        );

        if (enabled) {
            %init(initEnable);
            
            // StatusBar Style
            if (statusBarMode != 0) {
                if (statusBarMode == 1 || statusBarMode == 2) {
                    %init(iPadStatusBar);
                } else {
                    %init(iPhoneStatusBar);
                    if (statusBarMode == 5) {
                        if(@available(iOS 14.0, *))
                            statusBarMode = 4;
                        else
                            %init(StatusBarCalibrate61);
                    }
                    if (statusBarMode == 4)
                        %init(StatusBarCalibrate58);
                    else
                        %init(StatusBarXFix);
                }
            } else {
                %init(LegacyStatusBar);
            }// end

            // Gestures Style
            if (gesturesMode != 0) {
                %init(CCStatusBar);
                // 所有手势模式都补上打开应用 / Home 键返回的主屏模糊
                //精简手势=4、现代=1、仅左=2、仅右=3、关闭=5 都需要，避免漏装
                %init(ModernLaunchBlur);
                if (gesturesMode == 4) {
                    %init(MiniatureGesture);
                } else {
                    if(@available(iOS 14.0, *)) {
                        %init(FixiOS14);
                    }
                }
            } else {
                %init(FixCC134);
                isiPadMultitask = NO;
            }//

            // iPad features
            if(isiPadDock) {
                %init(FloatingDock);
                if (isiPadMultitask) %init(iPadMultitask);
            }

            if (isNewGridSwitcher) %init(NewGridSwitcher);

            // Global options
            if (isBatteryPercent) %init(BatteryPercentage);
            if (isCCGrabber) %init(ccGrabber);
            if (!isCCStatusbar) %init(NoCCStatusBar);
            if (isNoBreadcrumb) %init(NoBreadcrumb);
            if (!isiPXCombination) %init(OriginalButtons);

            if (isPadLock) {
                if (@available(iOS 14.0, *)) {
                    %init(PadLockiOS14);
                } else {
                    %init(PadLockiOS13);
                }
            }

            // Round Corner
            if (screenRound > 0) %init(RoundCorner);

            // More options
            if (isMakeSBClean) {
                %init(MakeSBClean);
                if (@available(iOS 14.0, *))
                    %init(MakeSBClean14);
                else
                    %init(MakeSBClean13);
            }

            if (isMoreIconDock) %init(MoreIconDock);
            if (isFastOpenApp) %init(FastOpenApp);

            if (isNoDockBackgroud) {
                if(!isiPadDock)
                    %init(NoNomalDockBG);
                else
                    %init(NoFloatingDockBG);
            }

            if (isSwipeScreenshot) %init(SwipeToScreenshot);
            if (isReduceRows) %init(ReduceRows);
            if (isLandscapeLock) %init(LandscapeLock);

            // Home Bar
            if (isHomeBarAutoHide) {
                isHomeBarSB = YES;
            }

            if (!isHomeBarLS) {
                %init(NoHomeBarLS);
                if (!isHomeBarSB) %init(NoHomeBar);
            } else {
                %init(HomeBar);
            }

            if (isHomeBarSB || isHomeBarLS) {
                if (isHomeBarCustom) %init(HomeBarCustom);
            }

            if (isNoSwipeKeyboard) {
                [[NSNotificationCenter defaultCenter] addObserverForName:UIKeyboardDidShowNotification object:nil queue:nil usingBlock:^(NSNotification *n) {isNoGesturesKeyboard = true;} ];
                [[NSNotificationCenter defaultCenter] addObserverForName:UIKeyboardWillHideNotification object:nil queue:nil usingBlock:^(NSNotification *n) {isNoGesturesKeyboard = false;} ];
            }
        }
    }
}