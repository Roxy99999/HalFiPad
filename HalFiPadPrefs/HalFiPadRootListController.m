#import "HalFiPadSpecifier.h"

// 云端 SDK 无 SpringBoardServices / FrontBoardServices 私有框架，
// 这里做最小声明；符号在运行时由「设置」进程解析。
typedef NS_ENUM(NSUInteger, SBSRelaunchActionOptions) {
    SBSRelaunchActionOptionsNone = 0,
    SBSRelaunchActionOptionsFadeToBlackTransition = 1 << 0,
    SBSRelaunchActionOptionsDisableServices = 1 << 1
};
@interface SBSRelaunchAction : NSObject
+ (id)actionWithReason:(NSString *)reason options:(NSUInteger)options targetURL:(NSURL *)url;
@end
@interface FBSSystemService : NSObject
+ (id)sharedService;
- (void)sendActions:(id)actions withResult:(id)result;
@end

// rootless 下 bundle 资源位于 /var/jb，做候选路径探测
static NSString *HFIconPath(NSString *name) {
    NSArray *bases = @[@"/var/jb/Library/PreferenceBundles/HalFiPadPrefs.bundle",
                       @"/Library/PreferenceBundles/HalFiPadPrefs.bundle"];
    for (NSString *base in bases) {
        NSString *p = [base stringByAppendingPathComponent:name];
        if ([[NSFileManager defaultManager] fileExistsAtPath:p]) return p;
    }
    return [bases[0] stringByAppendingPathComponent:name];
}

@implementation HalFiPadRootListController
- (instancetype)init {
    self = [super init];

    if (self) {
        self.enableSwitch = [[UISwitch alloc] init];
        self.enableSwitch.onTintColor = [UIColor colorWithRed: 0.45 green: 0.78 blue: 1.0 alpha: 1.0];
        [self.enableSwitch addTarget:self action:@selector(toggleState) forControlEvents:UIControlEventTouchUpInside];
        UIBarButtonItem* switchy = [[UIBarButtonItem alloc] initWithCustomView: self.enableSwitch];
        self.navigationItem.rightBarButtonItem = switchy;

        self.navigationItem.titleView = [UIView new];
        self.titleLabel = [[UILabel alloc] initWithFrame:CGRectMake(0,0,10,10)];
        self.titleLabel.font = [UIFont boldSystemFontOfSize:17];
        self.titleLabel.translatesAutoresizingMaskIntoConstraints = NO;
        self.titleLabel.text = @"HalFiPad";
        self.titleLabel.textAlignment = NSTextAlignmentCenter;
        [self.navigationItem.titleView addSubview:self.titleLabel];

        self.iconView = [[UIImageView alloc] initWithFrame:CGRectMake(0,0,10,10)];
        self.iconView.contentMode = UIViewContentModeScaleAspectFit;
        self.iconView.image = [UIImage imageWithContentsOfFile:HFIconPath(@"icon@2x.png")];
        self.iconView.translatesAutoresizingMaskIntoConstraints = NO;
        self.iconView.alpha = 0.0;
        [self.navigationItem.titleView addSubview:self.iconView];

        [NSLayoutConstraint activateConstraints:@[
            [self.titleLabel.topAnchor constraintEqualToAnchor:self.navigationItem.titleView.topAnchor],
            [self.titleLabel.leadingAnchor constraintEqualToAnchor:self.navigationItem.titleView.leadingAnchor],
            [self.titleLabel.trailingAnchor constraintEqualToAnchor:self.navigationItem.titleView.trailingAnchor],
            [self.titleLabel.bottomAnchor constraintEqualToAnchor:self.navigationItem.titleView.bottomAnchor],
            [self.iconView.topAnchor constraintEqualToAnchor:self.navigationItem.titleView.topAnchor],
            [self.iconView.leadingAnchor constraintEqualToAnchor:self.navigationItem.titleView.leadingAnchor],
            [self.iconView.trailingAnchor constraintEqualToAnchor:self.navigationItem.titleView.trailingAnchor],
            [self.iconView.bottomAnchor constraintEqualToAnchor:self.navigationItem.titleView.bottomAnchor],
        ]];
    }

    return self;
}

- (void)toggleState {
    NSString *path = @"/var/mobile/Library/Preferences/com.hius.HalFiPadPrefs.plist";
    NSDictionary *cur = [NSDictionary dictionaryWithContentsOfFile:path];
    NSMutableDictionary *settings = cur ? [cur mutableCopy] : [NSMutableDictionary dictionary];

    // 3.9.32：首次安装偏好文件尚不存在（或为空）时，先用 bundle 内 defaults.plist 铺满默认项，
    // 避免只写入 Enabled 一个键，导致 gesturesMode/statusBarMode 等默认项缺失、其余设置全部失效
    if (settings.count == 0) {
        NSString *defPath = [[NSBundle bundleForClass:[HalFiPadRootListController class]] pathForResource:@"defaults" ofType:@"plist"];
        NSDictionary *defs = defPath ? [NSDictionary dictionaryWithContentsOfFile:defPath] : nil;
        if (defs) [settings addEntriesFromDictionary:defs];
    }

    BOOL newValue = ![settings[@"Enabled"] boolValue];
    settings[@"Enabled"] = @(newValue);

    if ([settings writeToFile:path atomically:YES]) {
        [self respring];
    }
}

- (NSArray *)specifiers {
	if (_specifiers == nil) {
		NSMutableArray *testingSpecs = _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
        [testingSpecs addObjectsFromArray:[self groupSpec]];
        _specifiers = testingSpecs;
    }

	return _specifiers;
}

- (NSMutableArray*)groupSpec {
    NSMutableArray *specifiers = [NSMutableArray array];
    PSSpecifier* groupSpecifier = [
        PSSpecifier 
        preferenceSpecifierNamed:@"▷ 单应用单独设置"
        target:self
        set:nil
        get:@selector(getIsWidgetSetForSpecifier:)
        detail:[HalFiPadSpecifier class]
        cell:PSLinkListCell
        edit:nil
    ];
    [specifiers addObject:groupSpecifier];
    return specifiers;
}

-(void)setupWelcomeController {
    welcomeController = [[OBWelcomeController alloc] initWithTitle:@"欢迎使用 HalFiPad" detailText:@"为你的设备带来现代手势与众多实用功能。" icon:[UIImage imageWithContentsOfFile:HFIconPath(@"icon@2x.png")]];

    [welcomeController addBulletedListItemWithTitle:@"兼容支持" description:@"完整支持各类应用与插件。" image:[UIImage systemImageNamed:@"rectangle.3.offgrid"]];
    [welcomeController addBulletedListItemWithTitle:@"便捷易用" description:@"功能直观，轻松达成目的。" image:[UIImage systemImageNamed:@"tray.full.fill"]];
    [welcomeController addBulletedListItemWithTitle:@"高效优化" description:@"轻量省电，低耗流畅。" image:[UIImage systemImageNamed:@"battery.100"]];
    [welcomeController addBulletedListItemWithTitle:@"开源项目" description:@"HalFiPad 开源，尽情享用！" image:[UIImage systemImageNamed:@"chevron.left.slash.chevron.right"]];
    [welcomeController.buttonTray addCaptionText:@"适配维护：Roxy99999  ·  原作者：Hius"];

    OBBoldTrayButton* continueButton = [OBBoldTrayButton buttonWithType:1];
    [continueButton addTarget:self action:@selector(dismissWelcomeController) forControlEvents:UIControlEventTouchUpInside];
    [continueButton setTitle:@"开始使用" forState:UIControlStateNormal];
    [continueButton setClipsToBounds:YES];
    [continueButton setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [continueButton.layer setCornerRadius:15];
    [welcomeController.buttonTray addButton:continueButton];

    welcomeController.modalPresentationStyle = UIModalPresentationPageSheet;
    welcomeController.modalInPresentation = YES;
    welcomeController.view.tintColor = [UIColor colorWithRed: 0.45 green: 0.78 blue: 1.0 alpha: 1.0];
    [self presentViewController:welcomeController animated:YES completion:nil];
}

- (void)respring {
    UIBlurEffect* blur = [UIBlurEffect effectWithStyle:UIBlurEffectStyleRegular];
    UIVisualEffectView* blurView = [[UIVisualEffectView alloc] initWithEffect:blur];
    [blurView setFrame:self.view.bounds];
    [blurView setAlpha:0.0];
    [[self view] addSubview:blurView];

    [UIView animateWithDuration:1.0 delay:0.0 options:UIViewAnimationOptionCurveEaseOut animations:^{
        [blurView setAlpha:1.0];
    } completion:^(BOOL finished) {
        NSURL *returnURL = [NSURL URLWithString:@"prefs:root=HalFiPad"];
        SBSRelaunchAction *restartAction;
        restartAction = [NSClassFromString(@"SBSRelaunchAction") actionWithReason:@"RestartRenderServer" options:SBSRelaunchActionOptionsFadeToBlackTransition targetURL:returnURL];
        [[NSClassFromString(@"FBSSystemService") sharedService] sendActions:[NSSet setWithObject:restartAction] withResult:nil];
    }];
}

-(void)resetSetting {
    if([[NSFileManager defaultManager] removeItemAtPath:@"/var/mobile/Library/Preferences/com.hius.HalFiPadPrefs.plist" error: nil]) {
        [self respring];
    }
}

- (void)resetPrompt {
	UIAlertController *respringAlert = [UIAlertController alertControllerWithTitle:@"HalFiPad"
	message:@"确定要重置所有设置吗？"
	preferredStyle:UIAlertControllerStyleActionSheet];

	UIAlertAction *confirmAction = [UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * action) {
		[self resetSetting];
	}];

	UIAlertAction *cancelAction = [UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil];

	[respringAlert addAction:confirmAction];
	[respringAlert addAction:cancelAction];

	[self presentViewController:respringAlert animated:YES completion:nil];
}

- (void)scrollViewDidScroll:(UIScrollView *)scrollView {

    CGFloat offsetY = scrollView.contentOffset.y;

    if (offsetY > 200) {
        [UIView animateWithDuration:0.2 animations:^{
            self.iconView.alpha = 1.0;
            self.titleLabel.alpha = 0.0;
        }];
    } else {
        [UIView animateWithDuration:0.2 animations:^{
            self.iconView.alpha = 0.0;
            self.titleLabel.alpha = 1.0;
        }];
    }

}

-(void)viewDidLoad {
	[super viewDidLoad];

    // 按用户要求移除欢迎页面，直接进入设置项
    // 3.9.32：键缺失（首次安装 / 旧文件未含 Enabled）时与 tweak 一致按「开启」显示
    NSDictionary *prefs = [NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Preferences/com.hius.HalFiPadPrefs.plist"];
    id enabledValue = prefs[@"Enabled"];
    if (enabledValue ? [enabledValue boolValue] : YES)
        [[self enableSwitch] setOn:YES animated:YES];
    else
        [[self enableSwitch] setOn:NO animated:YES];
}

-(void)dismissWelcomeController {
	NSMutableDictionary *settings = [NSMutableDictionary dictionary];
	[settings addEntriesFromDictionary:[NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Preferences/com.hius.HalFiPadPrefs.plist"]];
	[settings setObject:@1 forKey:@"didShowOBWelcomeController"];
	[settings writeToFile:@"/var/mobile/Library/Preferences/com.hius.HalFiPadPrefs.plist" atomically:YES];
	[welcomeController dismissViewControllerAnimated:YES completion:nil];
}

- (id)readPreferenceValue:(PSSpecifier*)specifier {
    NSString *path = [NSString stringWithFormat:@"/var/mobile/Library/Preferences/%@.plist", specifier.properties[@"defaults"]];
    NSMutableDictionary *settings = [NSMutableDictionary dictionary];
    [settings addEntriesFromDictionary:[NSDictionary dictionaryWithContentsOfFile:path]];
    return (settings[specifier.properties[@"key"]]) ?: specifier.properties[@"default"];
}

- (void)setPreferenceValue:(id)value specifier:(PSSpecifier*)specifier {
    NSString *path = [NSString stringWithFormat:@"/var/mobile/Library/Preferences/%@.plist", specifier.properties[@"defaults"]];
    NSMutableDictionary *settings = [NSMutableDictionary dictionary];
    [settings addEntriesFromDictionary:[NSDictionary dictionaryWithContentsOfFile:path]];
    [settings setObject:value forKey:specifier.properties[@"key"]];
    [settings writeToFile:path atomically:YES];
    CFStringRef notificationName = (__bridge CFStringRef)specifier.properties[@"PostNotification"];

    if (notificationName) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), notificationName, NULL, NULL, YES);
    }
}
@end