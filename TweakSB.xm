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
// Dock 背景板宽/高缩小档位：0=关闭(让背景延伸修复生效)，每档在原生基础上缩小 1pt
NSInteger dockWidthReduce, dockHeightReduce;
// 3.9.29：Dock 栏屏幕底部距离 / 翻页点距离底部，单位 pt（0=原生；每档上移 1pt，最多 50 档）
NSInteger dockBottomDistance, pageDotsBottomDistance;
// 3.9.30：桌面图标（除 Dock 外的 6 行图标）整体距离底部，单位 pt（0=原生；每档上移 1pt，最多 50 档）
NSInteger homeIconBottomDistance;
// 3.9.30：底部调节总开关（桌面图标底部距离 / Dock 圆角 / 背景宽高缩小 / Dock 底部距离 / 翻页点底部距离）。
// 关闭后以上各项全部失效并回到未启用状态；后台卡片圆角、屏幕显示圆角不受此开关影响。
BOOL insetMasterEnabled;
// 3.9.35：隐藏 Dock 栏顶部细线（SBDockView 的 _highlightView / SBHighlightView），独立开关，不受总开关影响
BOOL hideDockTopLine;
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
// 3.9.38：控制中心（控制面板）也显示底部横条
BOOL isHomeBarCC;
// 3.9.38：局部强制「有效 Home 键类型=2」计数。
// 锁屏横条挂载(CSTeachableMomentsContainerViewController loadView) 与 控制中心横条视图
// (SBBarSwipeAffordanceView) 都由 SBFEffectiveHomeButtonType()==2 门控（其底层走 BSPlatform -homeButtonType）。
// 精简手势(gesturesMode==4) 下 BSPlatform 走 %orig(1)，于是系统根本不创建这两处横条。
// 仅在下列方法的执行期间临时让 BSPlatform -homeButtonType 返回 2，让系统按全面屏原生流程
// 创建/挂载横条；其余时刻保持精简手势的原生布局（状态栏/安全区/键盘都不受影响）。
static int hfForceHomeButtonTypeCount = 0;
// 当前是否处于 SBControlCenterController -init 内（用于识别控制中心自己的 SBBarSwipeAffordanceView）
static int hfInCCInitCount = 0;
static char kHFCCAffordanceKey;
BOOL isCCStatusbar, isCCGrabber, isCCAnimation, isNoBreadcrumb;
BOOL isiPXCombination, isReachability, isLSShortcuts, isPadLock;
// 3.9.21 控制中心状态栏动画起始高度(pt)：竖屏/横屏各自可调，下拉与收起共用同一数值
double ccStartHeightPortrait, ccStartHeightLandscape;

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
    // 3.9.38：仅锁屏容器/控制中心横条创建期间临时伪装全面屏（见 hfForceHomeButtonTypeCount 注释）
    if (hfForceHomeButtonTypeCount > 0) return 2;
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

// ============ CC 状态栏过程动画（只动控制中心的「叠加动画层」，不碰状态栏自身逻辑） ============
// 关键认识（iOS 15.4.1 反编译）：
//  - 桌面/应用表层状态栏：由 overlay 的 setOverlayStatusBarHidden -> wantsHostStatusBarHidden 原生收起，
//    以及 overlayLeadingStatusBar(compactLeadingStatusBar) 由 StatusBar provider 原生 alpha=1-progress 淡出。
//    这一层一律不碰。
//  - 控制中心自己的状态栏（CCUIHeaderPocketView.statusBar，CCUIStatusBar）内部有两套图：
//      compact 态（右上角小电池 compactTrailingAlpha）与 expanded 态（左时间 leadingAlpha / 右信号电池 expandedTrailingAlpha）。
//    原生在状态切换时通过 _addStatusBarStateAnimationToBatch / _addStatusBarAlphaAnimationToBatch 往动画批次里加过程动画，
//    于是下拉时先冒出 compact 小电池、到门槛再「变形」成展开态——这就是要屏蔽的「电池/图标的过程动画」。
//  - 原生按钮(sensorStatusViewAlpha)与头部其它元素，是在 animationBatchForTransitionState 里
//    用 _baseC2AnimationParametersForTransitionState + presentationProgress 门槛 (p-0.88)/0.07 驱动的；
//    CCUIHeaderPocketView._updateAlpha 会把 statusBar.alpha = contentAlphaMultiplier * additional * statusBarAlpha，
//    而按钮 alpha = 同系数 * sensorStatusViewAlpha。因此只要把 statusBarAlpha 设成同一个门槛公式，
//    状态栏整体透明度就与按钮天然完全同步（不需要 hook _updateAlpha / setOverlayStatusBarHidden / 属性 getter）。
//
// 本版做法（3.9.6）：
//  1) 删除全部直接改状态栏的代码：不再 hook setOverlayStatusBarHidden、不再 hook _updateAlpha、
//     不再全局覆写 CCUIStatusBar 的 leadingState/trailingState。状态栏的时间/电池/图标永远由系统自己显示，不会消失。
//     同时让叠加的 leading 副本(overlayLeadingStatusBar)不再显示，避免与常驻状态栏双份重叠。
//  2) 屏蔽原生状态栏「状态切换 + 三段 alpha」过程动画（compact<->expanded 变形过程）。
//  3) 在 StatusBar provider 的 animationBatchForTransitionState 里（每次下拉/上滑/松手状态更新都会调用）
//     追加一条叠加动画，参数与按钮完全相同（_baseC2AnimationParametersForTransitionState）：
//       - 状态栏内部固定为展开态（leadingState/trailingState=1、leadingAlpha=1、expandedTrailingAlpha=1、
//         compactTrailingAlpha=0、translation=0、compactScaleTransform=I）→ 不再有 compact 小电池与变形过程；
//       - 常驻显示：header.statusBarAlpha 恒为 1（不再按按钮门槛压 alpha，避免拉动中途整条状态栏消失）；
//       - 在原生 header.contentTransform（保留原生下拉位置轨迹）基础上，在按钮门槛段 0.88→1.0 内
//         做一次 1 → 0.94 → 1 的细微收缩回弹，松手由 C2 弹簧自然收敛；完全展开即原生稳态。
//  4) 关闭动画修复保留：dismissAnimated 只认用户的「控制中心动画」开关。
//  5) SlideUp provider 原生就是按同一门槛驱动 header.statusBarAlpha，无需改动。
//
// 本版做法（3.9.21，完全回到 3.9.7 结构）：
//  - 3.9.7 那套收缩回弹(1→0.94→1 缩放)整套删掉：不写 bar.transform，不动缩放，位置完全由系统 contentTransform 决定。
//  - 新增两个调节项（设置页）：竖屏 / 横屏「控制中心状态栏动画起始高度」(pt)。
//    实现：hook 系统算 header 位移的 _headerViewTransformForTransitionState:，在它的返回值上叠加
//    ty -= lift*(1-p)：p=0 起点抬高 lift，p=1 严格归零精确衔接展开位置；下拉与收起共用同一数值、天然对称。
//    因为叠加发生在系统自己的位移计算里，全程只有系统一个写入者，不存在抢写闪烁。
// 3.9.24（常驻状态栏，最终结论，仅竖屏）：桌面/App 顶部宿主状态栏左-中-右全程显示，
//    展开后由 CC 背景模糊自然盖住，退出后照常恢复；横屏完全原生（用户要求横屏排除）。
//    系统展开 CC 时调 setOverlayStatusBarHidden:NO → 原生经 delegate 的
//    wantsHostStatusBarHidden:YES 把宿主栏整条藏掉（中间时间/右侧电池消失的根因）。
//    做法：%orig 副作用全保留，仅展开那次(NO)后补 wantsHostStatusBarHidden:NO 把宿主栏显示回来；
//    收起那次(YES)完全原生，避免 3.9.22「拦 YES 导致常驻栏不恢复、注销前一直消失」的坑。
//    overlay leading 副本恢复 3.9.7/3.9.21 的 0（宿主栏已自带左侧信号，避免双份）——
//    纠正 3.9.23「点亮副本只剩左侧信号、右中仍消失」的错向。CC 动画本体仍是 3.9.21 未动。

@interface CCUIStatusBar : UIView
@property(nonatomic) unsigned long long leadingState;
@property(nonatomic) unsigned long long trailingState;
@property(nonatomic) double leadingAlpha;
@property(nonatomic) double compactTrailingAlpha;
@property(nonatomic) double expandedTrailingAlpha;
@property(nonatomic) double expandedStatusBarTranslation;
@property(nonatomic) CGAffineTransform compactScaleTransform;
@end

@interface CCUIHeaderPocketView : UIView
@property(readonly, nonatomic) CCUIStatusBar *statusBar;
@property(nonatomic) double statusBarAlpha;
@property(nonatomic) CGAffineTransform contentTransform;
@end

@interface CCUIOverlayTransitionState : NSObject
@property(readonly, nonatomic) double presentationProgress;
@property(readonly, nonatomic) double clampedPresentationProgress;
@property(readonly, nonatomic, getter=isInteractive) BOOL interactive;
@end

@interface CCUIAnimationBatch : NSObject
- (void)addAnimation:(id)arg1;
@end

@interface CCUIOverlayStatusBarPresentationProvider : NSObject
@property(nonatomic, weak) id viewProvider;
+ (id)_baseC2AnimationParametersForTransitionState:(id)arg1;
- (void)_addStatusBarStateAnimationToBatch:(id)arg1 transitionState:(id)arg2;
- (void)_addStatusBarAlphaAnimationToBatch:(id)arg1 transitionState:(id)arg2;
- (void)_addReducedMotionStatusBarStateAnimationToBatch:(id)arg1 transitionState:(id)arg2;
- (double)_leadingStatusBarAlphaForTransitionState:(id)arg1;
- (id)animationBatchForTransitionState:(id)arg1 previousTransitionState:(id)arg2;
- (CGAffineTransform)_headerViewTransformForTransitionState:(id)arg1;
@end

@interface CCUIModularControlCenterOverlayViewController : UIViewController
- (void)dismissAnimated:(bool)arg1 withCompletionHandler:(id)arg2;
@end

// Dock 三项门控：圆角/宽/高 全 0 → 前作者的「修复 dock 背景延伸」代码生效（dock 方形/常规）；
// 任一项非 0 → 该修复代码失效，改由自定义圆角 + 宽高缩小接管；三项全回 0 → 修复自动恢复。
// 3.9.30：总开关关闭时一律按「未启用」处理，即固定走修复生效的方形分支，不应用任何自定义值。
static BOOL HFDockCustomActive(void) {
    if (!insetMasterEnabled) return NO;
    return !(appDockRound == 0 && dockWidthReduce == 0 && dockHeightReduce == 0);
}

static BOOL HFCCAnimEnabled(void) {
    return enabled && isCCStatusbar;
}

// 3.9.23：常驻状态栏常显只做竖屏（用户要求横屏排除）
static BOOL HFCCPortrait(void) {
    UIInterfaceOrientation o = [[UIApplication sharedApplication] statusBarOrientation];
    return !UIInterfaceOrientationIsLandscape(o);
}

// 3.9.21：当前方向下的「状态栏动画起始高度」(pt)。竖屏、横屏各用各的调节值。
// 起始高度直接加进系统自己算 header 位移的函数 _headerViewTransformForTransitionState: 的返回值里，
// 全链路只有系统一个写入者，不再自己写 statusBar.transform —— 从根上避免抢写导致的闪烁。
static double HFCCStartLift(void) {
    UIInterfaceOrientation o = [[UIApplication sharedApplication] statusBarOrientation];
    if (UIInterfaceOrientationIsLandscape(o)) return ccStartHeightLandscape;
    return ccStartHeightPortrait;
}

// 从 provider 的 viewProvider 拿到 CC 头部口袋视图（内含控制中心自己的状态栏）
static CCUIHeaderPocketView *HFCCHeaderFromProvider(id provider) {
    id vp = nil;
    if ([provider respondsToSelector:@selector(viewProvider)]) {
        vp = ((id (*)(id, SEL))objc_msgSend)(provider, @selector(viewProvider));
    }
    if (!vp || ![vp respondsToSelector:@selector(overlayHeaderView)]) return nil;
    id h = ((id (*)(id, SEL))objc_msgSend)(vp, @selector(overlayHeaderView));
    if (![h isKindOfClass:[UIView class]]) return nil;
    return (CCUIHeaderPocketView *)h;
}

static void HFCCSetDoubleIfChanged(id obj, SEL getSel, SEL setSel, double val) {
    if (![obj respondsToSelector:setSel]) return;
    if ([obj respondsToSelector:getSel]) {
        double cur = ((double (*)(id, SEL))objc_msgSend)(obj, getSel);
        double d = cur - val;
        if (d < 0) d = -d;
        if (d < 0.0001) return;
    }
    ((void (*)(id, SEL, double))objc_msgSend)(obj, setSel, val);
}

// 往当前动画批次追加状态栏叠加动画：与按钮同参数、同门槛，不改状态栏自身显隐逻辑
static void HFCCAddStatusBarAnim(id provider, id batch, id st) {
    if (!provider || !batch || !st) return;
    if (![st respondsToSelector:@selector(presentationProgress)]) return;
    Class cls = object_getClass(provider);
    id params = nil;
    SEL psel = @selector(_baseC2AnimationParametersForTransitionState:);
    if ([cls respondsToSelector:psel]) {
        params = ((id (*)(id, SEL, id))objc_msgSend)((id)cls, psel, st);
    }
    if (!params) return;

    void (^animBlock)(void) = ^{
        CCUIHeaderPocketView *header = HFCCHeaderFromProvider(provider);
        CCUIStatusBar *bar = header ? [header statusBar] : nil;
        if (![bar isKindOfClass:[UIView class]]) return;

        // 1) 内部固定展开态：屏蔽 compact 小电池与 compact<->expanded 变形过程动画
        if ([bar respondsToSelector:@selector(setLeadingState:)])
            ((void (*)(id, SEL, unsigned long long))objc_msgSend)(bar, @selector(setLeadingState:), 1ULL);
        if ([bar respondsToSelector:@selector(setTrailingState:)])
            ((void (*)(id, SEL, unsigned long long))objc_msgSend)(bar, @selector(setTrailingState:), 1ULL);
        HFCCSetDoubleIfChanged(bar, @selector(leadingAlpha), @selector(setLeadingAlpha:), 1.0);
        HFCCSetDoubleIfChanged(bar, @selector(compactTrailingAlpha), @selector(setCompactTrailingAlpha:), 0.0);
        HFCCSetDoubleIfChanged(bar, @selector(expandedTrailingAlpha), @selector(setExpandedTrailingAlpha:), 1.0);
        HFCCSetDoubleIfChanged(bar, @selector(expandedStatusBarTranslation), @selector(setExpandedStatusBarTranslation:), 0.0);
        if ([bar respondsToSelector:@selector(setCompactScaleTransform:)]) {
            CGAffineTransform tf = ((CGAffineTransform (*)(id, SEL))objc_msgSend)(bar, @selector(compactScaleTransform));
            if (!CGAffineTransformEqualToTransform(tf, CGAffineTransformIdentity))
                ((void (*)(id, SEL, CGAffineTransform))objc_msgSend)(bar, @selector(setCompactScaleTransform:), CGAffineTransformIdentity);
        }

        // 2) 常驻显示：整体 alpha 恒为 1（不再用按钮门槛把 alpha 压到 0，避免拉动中途时间/电池/图标消失）
        ((void (*)(id, SEL, double))objc_msgSend)(header, @selector(setStatusBarAlpha:), 1.0);

        // 3) 3.9.21：缩放代码已去掉；位置完全交还系统（contentTransform 由 _headerViewTransformForTransitionState:
        //    算出，起始高度也在那个函数里叠加，见下方 hook），这里不再写 bar.transform。
    };
    // CCUIAnimation 是私有类：用 objc_getClass + objc_msgSend，避免链接器强引用类符号
    id anim = nil;
    Class animCls = objc_getClass("CCUIAnimation");
    SEL asel = @selector(animationWithParameters:animations:);
    if (animCls && [animCls respondsToSelector:asel]) {
        id heapBlock = [animBlock copy];
        anim = ((id (*)(id, SEL, id, id))objc_msgSend)((id)animCls, asel, params, heapBlock);
    }
    if (anim && [batch respondsToSelector:@selector(addAnimation:)]) {
        ((void (*)(id, SEL, id))objc_msgSend)(batch, @selector(addAnimation:), anim);
    }
}

// CC StatusBar —— 保留关闭动画修复：仅当用户关闭「控制中心动画」时才去动画
%hook CCUIModularControlCenterOverlayViewController
// 3.9.24：常驻状态栏（桌面/App 顶部那条）左-中-右全程不消失（仅竖屏、开启 CC 动画时）
// 系统展开控制中心时调 setOverlayStatusBarHidden:NO，原生内部经 delegate 的
// controlCenterViewController:wantsHostStatusBarHidden:YES 把宿主常驻栏整条藏掉——
// 这正是「下拉后中间时间、右侧电池消失」的根因。3.9.22 拦错了分支（拦 YES，那其实是
// 收起时恢复宿主栏的调用），反而造成「上滑返回后常驻栏不恢复、注销前一直消失」。
// 本版：%orig 全部保留（原生动画/alpha 副作用不动），只在展开那次(NO)之后补一刀
// wantsHostStatusBarHidden:NO 把宿主栏显示回来；收起那次(YES)完全原生，保证能恢复。
// 左侧信号由全程显示的宿主栏自带，3.9.23 点亮的 overlay leading 副本还原为 0 避免双份。
// 横屏透传原生（用户要求横屏排除）。
- (void)setOverlayStatusBarHidden:(BOOL)arg1 {
    %orig(arg1);
    if (HFCCAnimEnabled() && HFCCPortrait() && !arg1) {
        SEL sel = @selector(controlCenterViewController:wantsHostStatusBarHidden:);
        id del = ((id (*)(id, SEL))objc_msgSend)(self, @selector(delegate));
        if (del && [del respondsToSelector:sel]) {
            ((void (*)(id, SEL, id, BOOL))objc_msgSend)(del, sel, self, NO);
        }
    }
}
- (void)dismissAnimated:(bool)arg1 withCompletionHandler:(id)arg2 {
    if (!isCCAnimation) arg1 = 0;
    %orig(arg1, arg2);
}
%end

// 状态栏呈现提供器（顶部下拉，StatusBar 样式）：
// 压掉原生状态切换/分段 alpha 的过程动画，改为往批次追加我们自己的叠加动画
%hook CCUIOverlayStatusBarPresentationProvider
- (void)_addStatusBarStateAnimationToBatch:(id)arg1 transitionState:(id)arg2 {
    if (HFCCAnimEnabled()) return;
    %orig;
}
- (void)_addStatusBarAlphaAnimationToBatch:(id)arg1 transitionState:(id)arg2 {
    if (HFCCAnimEnabled()) return;
    %orig;
}
- (void)_addReducedMotionStatusBarStateAnimationToBatch:(id)arg1 transitionState:(id)arg2 {
    if (HFCCAnimEnabled()) return;
    %orig;
}
// 3.9.24：overlay leading 副本恢复 3.9.7/3.9.21 的 0（CC 动画启用时关掉）。
// 3.9.23 把它点亮成 1，结果下拉后屏幕上只剩这条「左侧信号」副本，中间时间/右侧电池所在的
// 宿主常驻栏仍被 setOverlayStatusBarHidden:NO 藏掉 → 用户看到「只有左侧信号栏」。
// 真正的宿主常驻栏现在由 setOverlayStatusBarHidden hook 全程显示（左中右齐全），它自带左侧
// 信号；这里若还为 1 会出现双份左侧信号，故还原为 0。横屏走 %orig 原生，不受影响。
- (double)_leadingStatusBarAlphaForTransitionState:(id)arg1 {
    if (HFCCAnimEnabled()) return 0.0;
    return %orig;
}
- (id)animationBatchForTransitionState:(id)arg1 previousTransitionState:(id)arg2 {
    id batch = %orig;
    if (HFCCAnimEnabled()) {
        HFCCAddStatusBarAnim(self, batch, arg1);
    }
    return batch;
}
// 3.9.21：控制中心状态栏「动画起始高度」唯一入口。
// 系统算 header 位移（contentTransform）就是走这个函数，我们直接在它的返回值上叠加线性偏移：
//   ty -= lift*(1-p)    p=0 时起点抬高 lift；p=1 时严格归零，精确衔接展开位置。
// 下拉(p:0→1)与收起(p:1→0)天然共用同一个数值、同一条路径，全程只有系统一个写入者，不会抢写闪烁。
- (CGAffineTransform)_headerViewTransformForTransitionState:(id)arg1 {
    CGAffineTransform t = %orig;
    if (HFCCAnimEnabled()) {
        double lift = HFCCStartLift();
        if (lift > 0.0) {
            double p = 1.0;
            if ([arg1 respondsToSelector:@selector(clampedPresentationProgress)]) {
                p = ((double (*)(id, SEL))objc_msgSend)(arg1, @selector(clampedPresentationProgress));
            } else if ([arg1 respondsToSelector:@selector(presentationProgress)]) {
                p = ((double (*)(id, SEL))objc_msgSend)(arg1, @selector(presentationProgress));
            }
            if (p < 0) p = 0;
            if (p > 1) p = 1;
            CGFloat extra = (CGFloat)(lift * (1.0 - p));
            t.ty -= extra;
        }
    }
    return t;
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

// ============ 3.9.38 锁屏 / 控制中心底部横条（精简手势下也生效） ============
// 原理：锁屏横条挂载与 CC 横条视图都按 SBFEffectiveHomeButtonType()==2 创建；
// 精简手势(gesturesMode==4) 下 BSPlatform -homeButtonType 返回真实 Home 键(1)，
// 系统便完全不创建横条 —— 开关开了也没用。这里只在构建这两个界面期间临时伪装 type=2。

@interface SBHomeGrabberView : UIView
- (void)setHidden:(BOOL)hidden forReason:(id)reason withAnimationSettings:(id)settings;
@end

@interface SBBarSwipeAffordanceView : UIView
- (id)grabberView;
@end

// 锁屏（3.9.39 修复）：
// CSCoverSheetViewController -viewDidLoad 里只有在 SBFEffectiveHomeButtonType()==2 时才创建
// CSTeachableMomentsContainerViewController —— 精简手势下该容器整个都不会被创建，
// 所以只 hook 容器自己的 init/loadView 永远等不到它。这里把锁屏 VC 的 viewDidLoad/loadView
// 也包进伪装窗口，让容器和里面的 CSHomeAffordanceViewController 按原生全面屏流程完整创建。
%hook CSCoverSheetViewController
- (void)loadView {
    BOOL force = isHomeBarLS;
    if (force) hfForceHomeButtonTypeCount++;
    %orig;
    if (force) hfForceHomeButtonTypeCount--;
}

- (void)viewDidLoad {
    BOOL force = isHomeBarLS;
    if (force) hfForceHomeButtonTypeCount++;
    %orig;
    if (force) hfForceHomeButtonTypeCount--;
}
%end

// 锁屏：CSTeachableMomentsContainerViewController 负责创建并挂载 CSHomeAffordanceViewController。
// 包住 init / loadView / viewDidLoad / aggregateAppearance，让其内部的
// SBFEffectiveHomeButtonType() 看到 2（派发横条样式也在窗口内完成）。
%hook CSTeachableMomentsContainerViewController
- (id)init {
    BOOL force = isHomeBarLS;
    if (force) hfForceHomeButtonTypeCount++;
    id r = %orig;
    if (force) hfForceHomeButtonTypeCount--;
    return r;
}

- (void)loadView {
    BOOL force = isHomeBarLS;
    if (force) hfForceHomeButtonTypeCount++;
    %orig;
    if (force) hfForceHomeButtonTypeCount--;
}

- (void)viewDidLoad {
    BOOL force = isHomeBarLS;
    if (force) hfForceHomeButtonTypeCount++;
    %orig;
    if (force) hfForceHomeButtonTypeCount--;
}

- (void)aggregateAppearance:(id)appearance {
    BOOL force = isHomeBarLS;
    if (force) hfForceHomeButtonTypeCount++;
    %orig;
    if (force) hfForceHomeButtonTypeCount--;
}
%end

// 控制中心「控制面板」开关：
//  1) SBControlCenterController -init 期间按需伪装 type=2（让 CC 自己也按全面屏流程准备横条容器）；
//  2) 其内部创建的 SBBarSwipeAffordanceView（CC 专属横条容器）打关联标记；
//  3) 创建横条视图时伪装 type=2，让系统原生创建 SBHomeGrabberView（否则精简手势下 grabberView 为 nil）；
//  4) 开关关闭时，仅对 CC 专属实例追加一个隐藏原因（隐藏原因集合非空即隐藏，不影响手势/其它界面）。
%hook SBControlCenterController
- (id)init {
    if (isHomeBarCC) hfForceHomeButtonTypeCount++;
    hfInCCInitCount++;
    id r = %orig;
    hfInCCInitCount--;
    if (isHomeBarCC) hfForceHomeButtonTypeCount--;
    return r;
}
%end

%hook SBBarSwipeAffordanceView
- (id)initWithFrame:(CGRect)frame systemGestureManager:(id)mgr enableGestures:(BOOL)en {
    BOOL inCC = (hfInCCInitCount > 0);
    BOOL force = (inCC && isHomeBarCC);
    if (force) hfForceHomeButtonTypeCount++;
    id r = %orig;
    if (force) hfForceHomeButtonTypeCount--;
    if (r && inCC) objc_setAssociatedObject(r, &kHFCCAffordanceKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return r;
}

- (void)setDelegate:(id)delegate {
    %orig;
    if (delegate && [delegate isKindOfClass:NSClassFromString(@"SBControlCenterController")]) {
        objc_setAssociatedObject(self, &kHFCCAffordanceKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

- (void)_activate {
    %orig;
    if (objc_getAssociatedObject(self, &kHFCCAffordanceKey)) {
        SBHomeGrabberView *g = (SBHomeGrabberView *)[self grabberView];
        if (g) {
            if (!isHomeBarCC)
                [g setHidden:YES forReason:@"HalFiPadControlCenter" withAnimationSettings:nil];
            else
                [g setHidden:NO forReason:@"HalFiPadControlCenter" withAnimationSettings:nil];
        }
    }
}

- (void)_updateHomeAffordanceVisibility {
    %orig;
    if (objc_getAssociatedObject(self, &kHFCCAffordanceKey) && !isHomeBarCC) {
        SBHomeGrabberView *g = (SBHomeGrabberView *)[self grabberView];
        if (g) [g setHidden:YES forReason:@"HalFiPadControlCenter" withAnimationSettings:nil];
    }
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
    // 3.9.31（iOS 15.8.x 兼容）：私有抓取条子视图若被系统改名/缺失就跳过，避免 unrecognized selector 把 SpringBoard 带崩
    if (![self respondsToSelector:@selector(controlCenterGrabberEffectContainerView)] ||
        ![self respondsToSelector:@selector(controlCenterGrabberView)] ||
        ![self respondsToSelector:@selector(controlCenterGlyphView)]) return;
    UIView *effectView = self.controlCenterGrabberEffectContainerView;
    UIView *grabberView = self.controlCenterGrabberView;
    UIView *glyphView = self.controlCenterGlyphView;
    if (statusBarMode == 3) {
        effectView.frame = CGRectMake(self.frame.size.width - 73,36,46,2.5);
        grabberView.frame = CGRectMake(0,0,46,2.5);
        glyphView.frame = CGRectMake(315,45,16.6,19.3);
    } else {
        effectView.frame = CGRectMake(self.frame.size.width - 75.5,24,60.5,2.5);
        grabberView.frame = CGRectMake(0,0,60.5,2.5);
        glyphView.frame = CGRectMake(320,35,16.6,19.3);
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
// 3.9.38：改为运行时按 isHomeBarLS 放行（默认关→拦截；开启锁屏→透传原生挂载）。
// 这样无需等下次重启用户空间，只要锁屏容器重建即可生效，也避免锁屏开关与 HomeBar 组互相依赖。
%group NoHomeBarLS
%hook CSTeachableMomentsContainerView
-(void)setHomeAffordanceContainerView:(UIView *)arg1 {
    if (!isHomeBarLS) return;
    %orig;
}

-(void)setHomeAffordanceView:(UIView *)arg1 {
    if (!isHomeBarLS) return;
    %orig;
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
// 3.9.28：屏幕显示圆角(screenRound) 与 后台卡片/尾帧圆角(appSwitcherRound) 分开独立调节，
//  两者互不联动。UITraitCollection.displayCornerRadius 同时决定「后台卡片圆角」和
//  「打开应用动画尾帧圆角」，只跟 appSwitcherRound；屏幕四角仍由 _UIRootWindow 的
//  screenRound 控制，各调各的。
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


// Dock 顶部细线：由 SBDockView 的 _highlightView(SBHighlightView) 在 Dock 顶部绘制，
// 15.x 的 getDockViewMetrics: 为它单独算出一条位于最上方的窄矩形。用关联对象标记「是我们隐藏的」，
// 关闭开关时只恢复被我们隐藏的那一个，不干扰系统自身的显隐。
static char kHFDockHLKey;

// 3.9.26 —— 前作者的「修复 dock 背景延伸」= 把背景板裁成方形(clipsToBounds + 直角)。
// 现在由圆角/宽/高三项统一门控：全 0 → 修复生效(dock 方形/现状)；任一项非 0 → 修复失效，
// 改按设置应用圆角与宽高缩小；三项全回 0 → 修复自动恢复。
%hook SBDockView
-(void)layoutSubviews {
    %orig;
    UIView *hl = MSHookIvar<UIView *>(self, "_highlightView");
    if (hl) {
        if (enabled && hideDockTopLine) {
            hl.hidden = YES;
            objc_setAssociatedObject(hl, &kHFDockHLKey, @1, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        } else if (objc_getAssociatedObject(hl, &kHFDockHLKey)) {
            hl.hidden = NO;
            objc_setAssociatedObject(hl, &kHFDockHLKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    if (!enabled) return;
    UIView *bgView = MSHookIvar<UIView *>(self, "_backgroundView");
    if (!bgView) return;

    if (!HFDockCustomActive()) {
        // 三项全 0：原修复代码生效，背景板裁成方形直角
        bgView._continuousCornerRadius = 0;
        bgView.layer.cornerRadius = 0;
        bgView.clipsToBounds = YES;
        return;
    }

    // 任一项非 0：修复失效，按自定义值应用圆角 + 宽/高缩小(每档 1pt，居中收缩)
    bgView.clipsToBounds = YES;
    bgView._continuousCornerRadius = (double)appDockRound;
    bgView.layer.cornerRadius = (CGFloat)appDockRound;
    if (dockWidthReduce > 0 || dockHeightReduce > 0) {
        CGRect f = bgView.frame;
        f.origin.x += (CGFloat)dockWidthReduce / 2.0;
        f.origin.y += (CGFloat)dockHeightReduce / 2.0;
        f.size.width  -= (CGFloat)dockWidthReduce;
        f.size.height -= (CGFloat)dockHeightReduce;
        bgView.frame = f;
    }
}
%end

// 3.9.29：Dock 栏屏幕底部距离 / 翻页点距离底部（各 0~50 档，每档上移 1pt）
// 在系统原生布局 %orig 之后改 frame：系统每次都按原生 metrics 重新布局，我们只在其结果上
// 统一上移，幂等不累积。移动整块 _dockView → 背景板与图标一起上下（联动）；_pageControl 独立。
%hook SBRootFolderView
- (void)layoutDockViewWithMetrics:(void *)arg1 {
    %orig;
    if (!enabled || !insetMasterEnabled || dockBottomDistance <= 0) return;
    UIView *dock = MSHookIvar<UIView *>(self, "_dockView");
    if (!dock) return;
    CGRect f = dock.frame;
    f.origin.y -= (CGFloat)dockBottomDistance;
    dock.frame = f;
}
- (void)layoutPageControlWithMetrics:(void *)arg1 {
    %orig;
    if (!enabled || !insetMasterEnabled || pageDotsBottomDistance <= 0) return;
    UIView *pc = MSHookIvar<UIView *>(self, "_pageControl");
    if (!pc) return;
    CGRect f = pc.frame;
    f.origin.y -= (CGFloat)pageDotsBottomDistance;
    pc.frame = f;
}
%end

// 3.9.30：桌面图标底部距离（除 Dock 外的 6 行图标整体上移，0~50 档，每档 1pt）
// SBFolderView 的 _updateIconListFrames 负责按原生布局结果重设每个分页列表 _iconListViews 的 frame；
// 在其 %orig 之后逐个上移，系统每次重算都从原生 frame 出发再叠加，幂等不累积。
// 仅对主屏 SBRootFolderView 生效，打开的文件夹（普通 SBFolderView）不受影响。
%hook SBFolderView
- (void)_updateIconListFrames {
    %orig;
    if (!enabled || !insetMasterEnabled || homeIconBottomDistance <= 0) return;
    id obj = (id)self;
    if (![obj isKindOfClass:NSClassFromString(@"SBRootFolderView")]) return;
    NSArray *lists = MSHookIvar<NSArray *>(obj, "_iconListViews");
    if (![lists isKindOfClass:[NSArray class]]) return;
    for (UIView *lv in lists) {
        if (![lv isKindOfClass:[UIView class]]) continue;
        CGRect f = lv.frame;
        f.origin.y -= (CGFloat)homeIconBottomDistance;
        lv.frame = f;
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
        NSDictionary const *prefs = HFLoadMergedPrefs();
        if (prefs) {
            enabled = boolValueForKeyOrDefault(@"Enabled", prefs, true);
            batteryColorMode = intValueForKey(@"batteryColorMode", prefs);
            gesturesMode = intValueForKey(@"gesturesMode", prefs);
            statusBarMode = intValueForKey(@"statusBarMode", prefs);
            screenMode = intValueForKey(@"screenMode", prefs);
            screenRound = intValueForKey(@"screenRound", prefs);
            appDockRound = intValueForKey(@"roundAppDock", prefs);
            // 底部调节总开关：键缺失（老用户升级）时默认开启，避免已有调节值突然全部失效
            insetMasterEnabled = boolValueForKeyOrDefault(@"insetMasterEnabled", prefs, true);
            // 隐藏 Dock 栏顶部细线（独立开关）
            hideDockTopLine = boolValueForKey(@"hideDockTopLine", prefs);
            // Dock 背景板宽/高缩小档位：0=关闭(让修复生效)，每档 1pt，最多 50 档
            dockWidthReduce = intValueForKey(@"dockWidthReduce", prefs);
            dockHeightReduce = intValueForKey(@"dockHeightReduce", prefs);
            // Dock 栏屏幕底部距离 / 翻页点距离底部（pt，0=原生）
            dockBottomDistance = intValueForKey(@"dockBottomDistance", prefs);
            pageDotsBottomDistance = intValueForKey(@"pageDotsBottomDistance", prefs);
            // 桌面图标底部距离（pt，0=原生）
            homeIconBottomDistance = intValueForKey(@"homeIconBottomDistance", prefs);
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
            // 控制中心状态栏动画起始高度(pt)：竖屏默认 120、横屏默认 0（即沿用系统原轨迹）
            ccStartHeightPortrait = doubleValueForKeyOrDefault(@"ccStartHeightPortrait", prefs, 120.0);
            ccStartHeightLandscape = doubleValueForKeyOrDefault(@"ccStartHeightLandscape", prefs, 0.0);
            isCCGrabber = boolValueForKey(@"ccGrabber", prefs);
            //HomeBar
            isEdgeProtect = boolValueForKey(@"edgeProtect", prefs);
            isHomeBarAutoHide = boolValueForKey(@"homeBarAutoHide", prefs);
            isHomeBarSB = boolValueForKey(@"homeBarSB", prefs);
            isHomeBarLS = boolValueForKey(@"homeBarLS", prefs);
            isHomeBarCC = boolValueForKey(@"homeBarCC", prefs);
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

            // HomeBar
            if (isHomeBarAutoHide) {
                isHomeBarSB = YES;
            }

            // 3.9.38：三处横条（应用内 / 锁屏 / 控制面板）各自独立：
            //  - NoHomeBarLS 始终装入，内部按 isHomeBarLS 决定拦截还是放行锁屏挂载；
            //  - HomeBar 始终装入，isEnabled 实时返回 isHomeBarSB（原版只在锁屏开启时才装，
            //    精简手势下应用内开关会因原生 enabled=NO 而无效）；
            //  - 任一横条开启时不能装 NoHomeBar（setHeight:0 会把横条整体抹掉）。
            BOOL const anyHomeBar = (isHomeBarSB || isHomeBarLS || isHomeBarCC);
            %init(NoHomeBarLS);
            %init(HomeBar);
            if (!anyHomeBar) {
                %init(NoHomeBar);
            }
            if (anyHomeBar && isHomeBarCustom) {
                %init(HomeBarCustom);
            }

            if (isNoSwipeKeyboard) {
                [[NSNotificationCenter defaultCenter] addObserverForName:UIKeyboardDidShowNotification object:nil queue:nil usingBlock:^(NSNotification *n) {isNoGesturesKeyboard = true;} ];
                [[NSNotificationCenter defaultCenter] addObserverForName:UIKeyboardWillHideNotification object:nil queue:nil usingBlock:^(NSNotification *n) {isNoGesturesKeyboard = false;} ];
            }
        }
    }
}