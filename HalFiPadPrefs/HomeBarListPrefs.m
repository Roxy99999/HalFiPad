#import <Preferences/PSSpecifier.h>
#import <Preferences/PSListController.h>

@interface PSListController (hideOption)
-(BOOL)containsSpecifier:(id)arg1;
@end

@interface HomeBarListPrefs : PSListController
@property (nonatomic, retain) NSMutableDictionary *savedSpecifiers;
@end

@implementation HomeBarListPrefs

// 跟随「自定义尺寸」开关显隐的标题与滑块，顺序必须与 CustomHomeBar.plist 一致
- (NSArray *)customIDs {
    return @[@"widthID", @"widthID2", @"widthLandscapeID", @"widthLandscapeID2",
             @"heightID", @"heightID2", @"heightLandscapeID", @"heightLandscapeID2",
             @"radiusID", @"radiusID2", @"edgeSpacingID", @"edgeSpacingID2",
             @"portraitAlphaID", @"portraitAlphaID2", @"landscapeAlphaID", @"landscapeAlphaID2"];
}

- (NSArray *)specifiers {
    if (_specifiers == nil) {
        _specifiers = [self loadSpecifiersFromPlistName:@"CustomHomeBar" target:self];
    }

    self.savedSpecifiers = [[NSMutableDictionary alloc] init];
    for (PSSpecifier *specifier in _specifiers) {
        NSString *sid = [specifier propertyForKey:@"id"];
        if (sid && [[self customIDs] containsObject:sid]) {
            [self.savedSpecifiers setObject:specifier forKey:sid];
        }
    }
    return _specifiers;
}

- (NSDictionary *)prefs {
    return [NSDictionary dictionaryWithContentsOfFile:@"/var/mobile/Library/Preferences/com.hius.HalFiPadPrefs.plist"];
}

- (void)hideCustomCells:(BOOL)animated {
    for (NSString *sid in [self customIDs]) {
        PSSpecifier *sp = self.savedSpecifiers[sid];
        if (sp && [self containsSpecifier:sp]) {
            [self removeContiguousSpecifiers:@[sp] animated:animated];
        }
    }
}

- (void)showCustomCells:(BOOL)animated {
    NSString *after = @"sizeCustomID";
    for (NSString *sid in [self customIDs]) {
        PSSpecifier *sp = self.savedSpecifiers[sid];
        if (sp && ![self containsSpecifier:sp]) {
            [self insertContiguousSpecifiers:@[sp] afterSpecifierID:after animated:animated];
        }
        after = sid;
    }
}

-(void)viewDidLoad {
    [super viewDidLoad];
    if (![[self prefs][@"homeBarCustom"] boolValue]) {
        [self hideCustomCells:YES];
    }
}

-(void)reloadSpecifiers {
    [super reloadSpecifiers];
    if (![[self prefs][@"homeBarCustom"] boolValue]) {
        [self hideCustomCells:NO];
    }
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

    NSString *key = [specifier propertyForKey:@"key"];
    if ([key isEqualToString:@"homeBarCustom"]) {
        if (![value boolValue]) [self hideCustomCells:YES];
        else [self showCustomCells:YES];
    }
}
@end
