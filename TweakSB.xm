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
// 本版做法（3.9.17）—— 沿用用户「从屏幕外沿路径滑入/滑出」思路，按实测反馈修正三点：
//  依据：横屏控制中心里状态栏沿原生轨迹从屏幕外过渡进来/出去；背景模糊盖住常驻状态栏，滑入不突兀。
//        状态栏在屏幕外天然不可见 → 不需要 alpha 淡入淡出，从根上绕开反复播放。
//  1) 位置（竖屏）：修正「起点不够高 + 缓拖上下晃」——不再照抄原生 contentTransform（它带 C2 弹簧
//     回弹，缓拖会抖）。改为按进度 p 自己算平滑垂直路径：p=0 起点抬到屏幕外上方 200pt，p→1 平滑回到
//     正常位置；并清掉 layer 上原生 transform 动画 + disableActions，杜绝 presentation/model 打架。
//     （横屏不用动这边：仍跟随原生 contentTransform，只叠加缩放。）
//  2) 缩放（摒弃回弹，从小到大不夸张）：去掉 3.9.16 的中间 1.07 过冲，改单调 f(p)：
//       进入 p:0→1 => s: 0.91(屏幕外) → 1(正常)；退出 p:1→0 => 1 → 0.91。smoothstep 平滑，天然对称。
//  3) statusBarAlpha 恒为 1（常显）：可见性靠位移，不参与动画。_updateAlpha 让 bar.alpha 跟随它绕过门槛。
//  4) 展开态固定（时间/信号/WiFi/电池齐全、不冒小电池）、屏蔽原生变形过程动画，同前。
//  5) leading 常驻副本全程 alpha=0，全程只留控制中心这一条状态栏，无双份。
//  6) 关闭动画修复保留（dismissAnimated 只认用户开关）。常驻状态栏的事本版不动，之后单独做。
// 诊断：写入偏好域 hfCCDiag，设置页「CC 动画诊断（临时）」一行可见（隐根无日志）。
//  格式 P(1=StatusBar provider) p进度*100 i交互 a缩放值*100 b拿到bar
//       u_updateAlpha调用次数 l leading副本alpha*100 s statusBarMode g gesturesMode e 错误计数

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
- (void)_updateAlpha;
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
@end

@interface CCUIModularControlCenterOverlayViewController : UIViewController
- (void)dismissAnimated:(bool)arg1 withCompletionHandler:(id)arg2;
@end

// ---- 临时诊断（写入偏好域，设置页直读；不动日志） ----
static double gHFDiagLast = 0;
static int gHFDiagProv = 0, gHFDiagUpd = 0, gHFDiagBar = -1, gHFDiagA = -1;
static int gHFDiagInter = -1, gHFDiagP = -1, gHFDiagErr = 0, gHFDiagLeadP = -1;
static void HFCCDiagFlush(BOOL force) {
    double now = CACurrentMediaTime();
    if (!force && now - gHFDiagLast < 0.25) return;
    gHFDiagLast = now;
    NSString *s = [NSString stringWithFormat:@"P%d p%d i%d a%d b%d u%d l%d s%ld g%ld e%d",
        gHFDiagProv, gHFDiagP, gHFDiagInter, gHFDiagA, gHFDiagBar, gHFDiagUpd, gHFDiagLeadP,
        (long)statusBarMode, (long)gesturesMode, gHFDiagErr];
    CFPreferencesSetValue(CFSTR("hfCCDiag"), (__bridge CFStringRef)s, CFSTR("com.hius.HalFiPadPrefs"),
                          kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    CFPreferencesSynchronize(CFSTR("com.hius.HalFiPadPrefs"), kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
}

static BOOL HFCCAnimEnabled(void) {
    return enabled && isCCStatusbar;
}

// 保存系统「最新」的过渡状态对象，供动画块与 _updateContentTransform 读取实时进度。
static id gHFCCTransState = nil;

// 3.9.17 缩放曲线：单调「从小到大」，去掉中段过冲，平滑不夸张。
// f(0)=0.91（屏幕外起点）→ f(1)=1.0（原生正常大小），smoothstep 平滑；退出 p:1→0 自动反向。
static double HFCCTransformScale(double p) {
    if (p < 0) p = 0;
    if (p > 1) p = 1;
    double e = p * p * (3.0 - 2.0 * p);     // smoothstep 0→1
    return 0.91 + (1.0 - 0.91) * e;         // 0.91 → 1.0 单调
}

// 3.9.17：竖屏起点抬升距离（pt）。p=0 时状态栏位于正常位置上方这么多（完全在屏幕外），p→1 归零。
// 横屏返回 0 —— 横屏沿用原生下拉轨迹，不动。
static double HFCCStartLift(void) {
    UIInterfaceOrientation o = [[UIApplication sharedApplication] statusBarOrientation];
    if (UIInterfaceOrientationIsLandscape(o)) return 0.0;
    return 200.0;
}

// 从实时过渡状态读进度（clamped），失败时兜底 0
static double HFCCLiveProgress(void) {
    id live = gHFCCTransState;
    if (!live || ![live respondsToSelector:@selector(presentationProgress)]) return 0.0;
    double p = ((double (*)(id, SEL))objc_msgSend)(live, @selector(presentationProgress));
    if ([live respondsToSelector:@selector(clampedPresentationProgress)]) {
        p = ((double (*)(id, SEL))objc_msgSend)(live, @selector(clampedPresentationProgress));
    }
    if (p < 0) p = 0;
    if (p > 1) p = 1;
    return p;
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

// 取 compactLeadingStatusBar（overlayLeadingStatusBar）：系统在 CC 下拉时叠加的常驻状态栏副本，
// 原生只启用了单个部件（只有左侧信号/运营商那部分），所以时间、WiFi、电池会缺失。
static id HFCCLeadingBarFromProvider(id provider) {
    id vp = nil;
    if ([provider respondsToSelector:@selector(viewProvider)]) {
        vp = ((id (*)(id, SEL))objc_msgSend)(provider, @selector(viewProvider));
    }
    if (!vp || ![vp respondsToSelector:@selector(overlayLeadingStatusBar)]) return nil;
    id b = ((id (*)(id, SEL))objc_msgSend)(vp, @selector(overlayLeadingStatusBar));
    return [b isKindOfClass:[UIView class]] ? b : nil;
}

// 从 CCUIStatusBar 的 _compactTrailingStatusBar 拿 trailing 部件标识（原生那里只启用 trailing 部件）
static id HFCCGetTrailingPartIdentifier(CCUIHeaderPocketView *header) {
    CCUIStatusBar *hb = header ? [header statusBar] : nil;
    if (![hb isKindOfClass:[NSObject class]]) return nil;
    id cts = nil;
    @try { cts = [(NSObject *)hb valueForKey:@"compactTrailingStatusBar"]; } @catch (NSException *e) { cts = nil; }
    if (!cts) {
        unsigned int n = 0;
        Ivar *ivs = class_copyIvarList([hb class], &n);
        for (unsigned int i = 0; i < n; i++) {
            const char *nm = ivar_getName(ivs[i]);
            if (nm && strstr(nm, "compactTrailing")) { cts = object_getIvar(hb, ivs[i]); break; }
        }
        if (ivs) free(ivs);
    }
    if (!cts) return nil;
    if (![cts respondsToSelector:@selector(enabledPartIdentifiers)]) return nil;
    id arr = ((id (*)(id, SEL))objc_msgSend)(cts, @selector(enabledPartIdentifiers));
    if ([arr isKindOfClass:[NSArray class]] && [(NSArray *)arr count] > 0) return [(NSArray *)arr firstObject];
    return nil;
}

static __weak id gHFCCLeadConfigured = nil;
// 给 leading 状态栏副本补上其它部件（合并 leading + trailing 标识），让它自己就能显示完整状态栏：
// 下拉途中它就等同于常驻状态栏（时间/信号/运营商/WiFi/电池全在），不再依赖 CCUIStatusBar 提前显示。
static void HFCCEnsureLeadingShowsAll(id provider) {
    id lead = HFCCLeadingBarFromProvider(provider);
    if (!lead) return;
    if (gHFCCLeadConfigured == lead) return;
    if (![lead respondsToSelector:@selector(setEnabledPartIdentifiers)]) return;
    if (![lead respondsToSelector:@selector(enabledPartIdentifiers)]) return;
    id curObj = ((id (*)(id, SEL))objc_msgSend)(lead, @selector(enabledPartIdentifiers));
    if (![curObj isKindOfClass:[NSArray class]] || [(NSArray *)curObj count] == 0) return;
    NSArray *cur = (NSArray *)curObj;
    NSMutableArray *ids = [NSMutableArray arrayWithArray:cur];
    CCUIHeaderPocketView *header = HFCCHeaderFromProvider(provider);
    id trail = HFCCGetTrailingPartIdentifier(header);
    if (trail && ![ids containsObject:trail]) [ids addObject:trail];
    if (ids.count > cur.count) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        ((void (*)(id, SEL, id))objc_msgSend)(lead, @selector(setEnabledPartIdentifiers:), (id)ids);
        [lead setNeedsLayout];
        [lead layoutIfNeeded];
        [CATransaction commit];
        gHFCCLeadConfigured = lead;
    } else if (cur.count >= 2) {
        gHFCCLeadConfigured = lead;
    }
}

// 往当前动画批次追加状态栏叠加动画：与按钮同参数、同门槛，不改状态栏自身显隐逻辑
// prevP：上一次过渡状态的进度，用来判断当前是「进入（展开）」还是「退出（收起）」
static void HFCCAddStatusBarAnim(id provider, id batch, id st, double prevP) {
    if (!provider || !batch || !st) return;
    if (![st respondsToSelector:@selector(presentationProgress)]) { gHFDiagErr++; HFCCDiagFlush(NO); return; }
    Class cls = object_getClass(provider);
    id params = nil;
    SEL psel = @selector(_baseC2AnimationParametersForTransitionState:);
    if ([cls respondsToSelector:psel]) {
        params = ((id (*)(id, SEL, id))objc_msgSend)((id)cls, psel, st);
    }
    if (!params) { gHFDiagErr++; HFCCDiagFlush(NO); return; }

    void (^animBlock)(void) = ^{
        CCUIHeaderPocketView *header = HFCCHeaderFromProvider(provider);
        CCUIStatusBar *bar = header ? [header statusBar] : nil;
        if (![bar isKindOfClass:[UIView class]]) { gHFDiagErr++; HFCCDiagFlush(NO); return; }
        id live = gHFCCTransState ?: st;
        double p = ((double (*)(id, SEL))objc_msgSend)(live, @selector(presentationProgress));
        BOOL inter = NO;
        if ([live respondsToSelector:@selector(isInteractive)]) {
            inter = ((BOOL (*)(id, SEL))objc_msgSend)(live, @selector(isInteractive));
        }
        (void)prevP;
        double pc = p;
        if ([live respondsToSelector:@selector(clampedPresentationProgress)]) {
            pc = ((double (*)(id, SEL))objc_msgSend)(live, @selector(clampedPresentationProgress));
        }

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

        // 2) 3.9.16：statusBarAlpha 恒 1（常显）。可见性完全由位移决定——状态栏在屏幕外时天然看不见。
        //    不再做 alpha 淡入淡出，从根上避开反复播放。_updateAlpha hook 让 bar.alpha 跟随它。
        HFCCSetDoubleIfChanged(header, @selector(statusBarAlpha), @selector(setStatusBarAlpha:), 1.0);

        // 3) transform 不在这里写：位置轨迹由原生 contentTransform 提供，缩放在 _updateContentTransform 里叠加。
        double sc = HFCCTransformScale(pc);
        gHFDiagProv = 1;
        gHFDiagP = (int)(p * 100.0);
        gHFDiagInter = inter ? 1 : 0;
        gHFDiagBar = 1;
        gHFDiagA = (int)(sc * 100.0);
        HFCCDiagFlush(NO);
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
    } else {
        gHFDiagErr++;
        HFCCDiagFlush(NO);
    }
}

// 原生 _updateAlpha 会把 bar.alpha = contentAlphaMultiplier × additional × statusBarAlpha。
// 下拉中段 contentAlphaMultiplier 门槛接近 0，会把 CC 状态栏压成透明（时间/图标消失）。
// 3.9.16：statusBarAlpha 恒 1（可见性交给位移），这里 %orig 后让 bar.alpha 恒跟随它、绕过门槛。
// 写入前 disableActions 并清掉 layer 上的 opacity 动画 → 不叠加隐式动画、不闪。
%hook CCUIHeaderPocketView
- (void)_updateAlpha {
    %orig;
    gHFDiagUpd++;
    if (!HFCCAnimEnabled()) return;
    CCUIStatusBar *b = self.statusBar;
    if (![b isKindOfClass:[UIView class]]) return;
    double sa = ((double (*)(id, SEL))objc_msgSend)(self, @selector(statusBarAlpha));
    double d = b.alpha - sa;
    if (d < 0) d = -d;
    if (d > 0.001) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [b.layer removeAnimationForKey:@"opacity"];
        b.alpha = sa;
        [CATransaction commit];
    }
    HFCCDiagFlush(NO);
}
// 3.9.17：
//  竖屏——不再照抄原生 contentTransform（它带 C2 弹簧回弹，缓拖时会上下晃）。改为按进度 p 自己算
//         一条平滑垂直路径：起点在屏幕外上方 lift，随 p 平滑回到 0（正常位置）；缩放 s 单调 0.91→1。
//         并清掉 layer 上原生挂的 transform 动画 + disableActions，杜绝 presentation/model 打架。
//  横屏——保持原生下拉轨迹不动，只叠加缩放（用户要求横屏不用动这边）。
- (void)_updateContentTransform {
    %orig;
    if (!HFCCAnimEnabled()) return;
    CCUIStatusBar *b = self.statusBar;
    if (![b isKindOfClass:[UIView class]]) return;
    double p = HFCCLiveProgress();
    double s = HFCCTransformScale(p);
    double lift = HFCCStartLift();

    CGAffineTransform target;
    if (lift > 0.0) {
        // 竖屏：自定义平滑垂直位移（只依赖进度 p，不用抖动的原生 ty）
        double e = p * p * (3.0 - 2.0 * p);        // smoothstep
        CGFloat ty = -lift * (1.0 - e);             // p=0 → -lift（屏幕外上方），p=1 → 0
        target = CGAffineTransformMake(s, 0, 0, s, 0, ty);
    } else {
        // 横屏：原生位移轨迹 + 缩放，不动
        target = CGAffineTransformScale(b.transform, s, s);
    }

    if (!CGAffineTransformEqualToTransform(b.transform, target)) {
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [b.layer removeAnimationForKey:@"transform"];   // 清掉原生挂的位移动画，避免缓拖打架
        b.transform = target;
        [CATransaction commit];
    }
}
%end

// CC StatusBar —— 保留关闭动画修复：仅当用户关闭「控制中心动画」时才去动画
%hook CCUIModularControlCenterOverlayViewController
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
- (id)prepareForPresentation {
    return %orig;
}
- (void)layoutViews {
    %orig;
}
// leading 常驻副本（compactLeadingStatusBar，顶部原位那条）全程关闭：
// 3.9.13 让它与 CC 展开态状态栏交叉淡入淡出，过渡期两条位置不同同时显示 → 双份错位（用户反馈「非常奇怪」）。
// 本版全程只保留 CC 自己这一条状态栏，leading 副本直接不显示，彻底消除双份。
- (double)_leadingStatusBarAlphaForTransitionState:(id)arg1 {
    if (HFCCAnimEnabled()) {
        gHFDiagLeadP = 0;
        return 0.0;
    }
    return %orig;
}
- (id)animationBatchForTransitionState:(id)arg1 previousTransitionState:(id)arg2 {
    id batch = %orig;
    if (HFCCAnimEnabled()) {
        // 记录最新过渡状态，供所有动画块读取实时进度（消除冻结快照叠加打架）
        gHFCCTransState = arg1;
        double prevP = -1.0;
        if (arg2 && [arg2 respondsToSelector:@selector(presentationProgress)]) {
            prevP = ((double (*)(id, SEL))objc_msgSend)(arg2, @selector(presentationProgress));
        }
        HFCCAddStatusBarAnim(self, batch, arg1, prevP);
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
            gHFDiagProv = 0; gHFDiagP = -1; gHFDiagInter = -1;
            gHFDiagA = -1; gHFDiagBar = -1; gHFDiagUpd = 0; gHFDiagErr = 0; gHFDiagLeadP = -1;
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