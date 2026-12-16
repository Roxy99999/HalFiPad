#import <UIKit/UIKit.h>

#define CGRectSetY(rect, y) CGRectMake(rect.origin.x, y, rect.size.width, rect.size.height)

NSInteger statusBarMode, screenMode;

//Handle Preferences:
static int intValueForKey(NSString *key, NSDictionary const *prefs) {
    return [[prefs objectForKey:key] integerValue];
}

static bool boolValueForKey(NSString *key, NSDictionary const *prefs) {
    return [[prefs objectForKey:key] boolValue];
}

// 浮点偏好读取，键缺失时返回默认值（老用户升级后新键可能不存在）
static double doubleValueForKeyOrDefault(NSString *key, NSDictionary const *prefs, double def) {
    id v = [prefs objectForKey:key];
    return v ? [v doubleValue] : def;
}

// 布尔偏好读取，键缺失时返回默认值（如总开关默认开启，老用户 prefs 里还没有该键）
static bool boolValueForKeyOrDefault(NSString *key, NSDictionary const *prefs, bool def) {
    id v = [prefs objectForKey:key];
    return v ? [v boolValue] : def;
}

// 用户偏好文件：/User 是 /var/mobile 的软链，rootless / 隐根下均有效
#define HFPREFS_PATH @"/var/mobile/Library/Preferences/com.hius.HalFiPadPrefs.plist"

// 3.9.31（iOS 15.8.x 兼容）：从本 tweak 实际加载位置反推越狱根（如 /var/jb）。
// palera1n rootless（iOS 15.8.8 常见越狱）与 Dopamine/RootHide 的 dylib 都装在
// <jbroot>/Library/MobileSubstrate/DynamicLibraries/ 下，上溯到 Library 的父目录即可。
#import <dlfcn.h>
static NSString *HFJailbreakRoot(void) {
    static NSString *root = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        Dl_info info;
        if (dladdr((void *)&HFJailbreakRoot, &info) == 0 || !info.dli_fname) return;
        NSString *p = [NSString stringWithUTF8String:info.dli_fname];
        if (!p) return;
        NSString *dir = [p stringByDeletingLastPathComponent]; // DynamicLibraries
        for (int i = 0; i < 5 && dir.length > 0; i++) {
            if ([[dir lastPathComponent] isEqualToString:@"Library"]) {
                root = [dir stringByDeletingLastPathComponent];
                break;
            }
            NSString *up = [dir stringByDeletingLastPathComponent];
            if ([up isEqualToString:dir]) break;
            dir = up;
        }
    });
    return root;
}

// bundle 内资源（defaults.plist / icon）在 rootless 下位于 /var/jb，隐根下路径随机。
// 依次探测候选路径，找到第一个存在的文件；全部找不到时返回首个候选。
static NSString *HFBundleResource(NSString *relative) {
    static NSArray *bases = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSMutableArray *list = [NSMutableArray array];
        NSString *root = HFJailbreakRoot();
        if (root.length) {
            [list addObject:[root stringByAppendingPathComponent:@"Library/PreferenceBundles/HalFiPadPrefs.bundle"]];
        }
        [list addObject:@"/var/jb/Library/PreferenceBundles/HalFiPadPrefs.bundle"];
        [list addObject:@"/Library/PreferenceBundles/HalFiPadPrefs.bundle"];
        bases = [list copy];
    });
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *base in bases) {
        NSString *p = [base stringByAppendingPathComponent:relative];
        if ([fm fileExistsAtPath:p]) return p;
    }
    return [bases[0] stringByAppendingPathComponent:relative];
}

// 3.9.37：读取用户偏好（iOS 15.8.x / palera1n rootless 等环境下，app 进程直接按路径读
// /var/mobile/Library/Preferences 可能被沙盒拒绝 → 退回 cfprefsd 的 CFPreferences / NSUserDefaults）。
// 若只拿到 defaults.plist，app 侧会误以为 gesturesMode=1、highKeyboard=true，从而错误安装
// 「底部抬高」键盘 hook（键盘底部多出 48pt 留白、原生/第三方键盘都被抬高）。
static NSDictionary *HFReadUserPrefs(void) {
    NSDictionary *file = [NSDictionary dictionaryWithContentsOfFile:HFPREFS_PATH];
    if (file.count > 0 && file[@"gesturesMode"]) return file;
    NSDictionary *best = file;
    CFStringRef domain = CFSTR("com.hius.HalFiPadPrefs");
    CFDictionaryRef cf = CFPreferencesCopyMultiple(NULL, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost);
    if (cf) {
        NSDictionary *d = (__bridge_transfer NSDictionary *)cf;
        if (d.count > 0 && (!best || d.count >= best.count)) best = d;
    }
    if (!best || !best[@"gesturesMode"]) {
        CFDictionaryRef cf2 = CFPreferencesCopyMultiple(NULL, domain, kCFPreferencesAnyUser, kCFPreferencesAnyHost);
        if (cf2) {
            NSDictionary *d = (__bridge_transfer NSDictionary *)cf2;
            if (d.count > 0 && (!best || d.count >= best.count)) best = d;
        }
    }
    if (!best || !best[@"gesturesMode"]) {
        NSUserDefaults *ud = [[NSUserDefaults alloc] initWithSuiteName:@"com.hius.HalFiPadPrefs"];
        NSDictionary *d = [ud persistentDomainForName:@"com.hius.HalFiPadPrefs"];
        if (d.count > 0 && (!best || d.count >= best.count)) best = d;
    }
    return best;
}

// 3.9.32：读取偏好 = defaults.plist 打底 + 用户偏好覆盖（用户值优先，缺失键回落到默认值）。
// 修复：全新安装时若偏好文件已存在但只含被改过的少数键（例如设置页控件先写入了单个键），
// 旧逻辑不会再拷 defaults，Enabled / gesturesMode / statusBarMode 等默认项全部丢失 → 所有设置都不生效。
static NSDictionary *HFLoadMergedPrefs(void) {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *path = HFPREFS_PATH;
    NSString *pathDefault = HFBundleResource(@"defaults.plist");
    if (![fm fileExistsAtPath:path]) {
        [fm copyItemAtPath:pathDefault toPath:path error:nil];
    }
    NSDictionary *defs = [NSDictionary dictionaryWithContentsOfFile:pathDefault];
    NSDictionary *user = HFReadUserPrefs();
    NSMutableDictionary *merged = nil;
    if (defs && user) {
        merged = [defs mutableCopy];
        [merged addEntriesFromDictionary:user];
    } else if (user || defs) {
        merged = [(user ?: defs) mutableCopy];
    }
    if (!merged) return nil;

    // 3.9.34：旧 defaults.plist 把「无背景」(noDockBackground) 误设为 true（设置界面默认是 false）。
    // 3.9.32 起偏好合并生效后，新装/新设备会继承 true → Dock 背景板被隐藏，表现为「Dock 透明」。
    // 这里做一次性迁移：把 noDockBackground 关掉并写回用户偏好；之后用户仍可在设置里自行重新打开。
    if (![merged[@"hfDockBGFixed"] boolValue]) {
        merged[@"hfDockBGFixed"] = @YES;
        merged[@"noDockBackground"] = @NO;
        // 迁移结果写回文件：已有关掉/开启选择同样落盘标记，保证用户之后在设置里重新打开「无背景」不会被再次覆盖
        NSMutableDictionary *w = user ? [user mutableCopy] : [NSMutableDictionary dictionary];
        w[@"noDockBackground"] = @NO;
        w[@"hfDockBGFixed"] = @YES;
        [w writeToFile:path atomically:YES];
    }
    return merged;
}

//Enable Tweak
BOOL enabled;
