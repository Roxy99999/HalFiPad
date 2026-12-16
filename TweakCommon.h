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

// bundle 内资源（defaults.plist / icon）在 rootless 下位于 /var/jb，隐根下路径随机。
// 依次探测候选路径，找到第一个存在的文件；全部找不到时返回首个候选。
static NSString *HFBundleResource(NSString *relative) {
    static NSArray *bases = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        bases = @[
            @"/var/jb/Library/PreferenceBundles/HalFiPadPrefs.bundle",
            @"/Library/PreferenceBundles/HalFiPadPrefs.bundle"
        ];
    });
    NSFileManager *fm = [NSFileManager defaultManager];
    for (NSString *base in bases) {
        NSString *p = [base stringByAppendingPathComponent:relative];
        if ([fm fileExistsAtPath:p]) return p;
    }
    return [bases[0] stringByAppendingPathComponent:relative];
}

//Enable Tweak
BOOL enabled;
