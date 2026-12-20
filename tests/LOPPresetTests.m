// Pass a scratch directory and the unmodified MacNoEditor/GameUserSettings.ini fixture.
// The test never writes to the user's real preferences or the input fixture.
#import <Foundation/Foundation.h>
#import <assert.h>

@interface LOPTestDefaults : NSObject
@property (nonatomic, strong) NSMutableDictionary *values;
@property (nonatomic, copy) NSDictionary *arguments;
@end
@implementation LOPTestDefaults
+ (instancetype)standardUserDefaults {
    static LOPTestDefaults *defaults;
    if (!defaults) {
        defaults = [LOPTestDefaults new];
        defaults.values = [NSMutableDictionary dictionary];
    }
    return defaults;
}
- (NSDictionary *)volatileDomainForName:(NSString *)name {
    assert([name isEqual:NSArgumentDomain]);
    return _arguments ?: @{};
}
- (NSString *)stringForKey:(NSString *)key { return _values[key]; }
- (id)objectForKey:(NSString *)key { return _values[key]; }
- (NSInteger)integerForKey:(NSString *)key { return [_values[key] integerValue]; }
- (BOOL)boolForKey:(NSString *)key { return [_values[key] boolValue]; }
- (void)setObject:(id)value forKey:(NSString *)key { _values[key] = value; }
- (void)setInteger:(NSInteger)n forKey:(NSString *)key { _values[key] = @(n); }
- (void)setBool:(BOOL)b forKey:(NSString *)key { _values[key] = @(b); }
@end

#define NSUserDefaults LOPTestDefaults
#define LOP_PRESET_TEST 1
#import "../src/shim/overrides/AppKit_Presets.m"
#undef NSUserDefaults

static NSData *readFile(NSString *path) {
    NSData *data = [NSData dataWithContentsOfFile:path];
    assert(data != nil);
    return data;
}
static NSString *textOf(NSData *data) {
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    assert(text != nil);
    return text;
}
static void expectLine(NSString *text, NSString *key, NSString *value) {
    NSString *expected = [NSString stringWithFormat:@"%@=%@", key, value];
    if (![[text componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet] containsObject:expected]) {
        NSLog(@"Missing line %@", expected);
        abort();
    }
}

static void checkDefaults(void) {
    LOPTestDefaults *defaults = LOPTestDefaults.standardUserDefaults;
    assert([LOPPreset() isEqual:@"Beauty"]);
    [defaults setObject:@"Unknown" forKey:@"LOPPreset"];
    assert([LOPPreset() isEqual:@"Beauty"]);
    NSDictionary *aliases = @{@"Duo":@"Beauty", @"Battery":@"Battery Saver",
                              @"Performance":@"Performance", @"Beauty":@"Beauty", @"Battery Saver":@"Battery Saver"};
    NSDictionary *widths = @{@"Beauty":@1440, @"Performance":@1152, @"Battery Saver":@960};
    for (NSString *old in aliases) {
        NSString *canonical = aliases[old];
        [defaults setObject:old forKey:@"LOPPreset"];
        assert([LOPPreset() isEqual:canonical]);
        assert(presetWidth(old) == [widths[canonical] integerValue]);
        LOPSetPreset(old);
        assert([[defaults stringForKey:@"LOPPreset"] isEqual:canonical]);
        assert([defaults integerForKey:@"LOPRenderWidth"] == [widths[canonical] integerValue]);
        NSDictionary *before = [defaults.values copy];
        LOPSetPreset(@"Unknown");
        assert([defaults.values isEqual:before]);
    }
    // The old Battery preset wrote 1152 to persistent preferences. Only an
    // explicit launch argument may override the new 960-pixel default.
    [defaults setObject:@"Battery" forKey:@"LOPPreset"];
    [defaults setInteger:1152 forKey:@"LOPRenderWidth"];
    assert(LOPPresetDisplayWidth() == 960);
    for (NSNumber *width in @[@960,@1152,@1440,@0,@9000]) {
        defaults.arguments = @{@"LOPRenderWidth":width};
        NSInteger value = width.integerValue;
        assert(LOPPresetDisplayWidth() == ((value==0 || value==9000) ? 960 : value));
    }
    defaults.arguments = nil;
    [defaults.values removeAllObjects];
}

// Expected settings are independent of the implementation's preset table.
static void checkProfiles(NSString *home, NSString *file, NSString *backup, NSData *base) {
    NSError *err = nil;
    assert(applyPreset(home, @"Beauty", 1440, 900, NO, &err));
    NSString *fresh = textOf(readFile(file));
    expectLine(fresh,@"Version",@"6");
    expectLine(fresh,@"IsInitedGraphic",@"True");
    assert([base writeToFile:file atomically:YES]);
    NSArray *keys = @[@"ViewDistance",@"AntiAliasing",@"Shadow",@"PostProcess",@"Texture",
                      @"Effects",@"Foliage",@"Shading",@"Anisotropy",@"Atmosphere",@"AmbientOcclusion",@"Reflection"];
    NSArray *profiles = @[
        @[@"Beauty",        @1440, @900, @"30.000000", @[@1,@1,@0,@1,@2,@0,@1,@1,@2,@1,@1,@1]],
        @[@"Performance",   @1152, @720, @"60.000000", @[@1,@1,@0,@0,@1,@0,@0,@1,@1,@1,@1,@0]],
        @[@"Battery Saver",  @960, @600, @"30.000000", @[@0,@1,@0,@0,@0,@0,@0,@0,@0,@0,@0,@0]]
    ];
    NSData *beauty = nil;
    for (NSArray *p in profiles) {
        NSString *name = p[0];
        NSInteger w = [p[1] integerValue], h = [p[2] integerValue];
        assert(presetWidth(name) == w);
        assert(applyPreset(home,name,w,h,NO,&err));
        NSData *first = readFile(file);
        if (!beauty) beauty = first;
        NSString *ini = textOf(first);
        for (NSString *prefix in @[@"ResolutionSize",@"LastUserConfirmedResolutionSize"]) {
            expectLine(ini,[prefix stringByAppendingString:@"X"],[p[1] stringValue]);
            expectLine(ini,[prefix stringByAppendingString:@"Y"],[p[2] stringValue]);
        }
        expectLine(ini,@"FrameRateLimit",p[3]);
        expectLine(ini,@"MetalFXMode",@"Balanced");
        expectLine(ini,@"CACAOEnabled",@"True");
        expectLine(ini,@"bUseDynamicResolution",@"False");
        expectLine(ini,@"bUseVSync",@"True");
        expectLine(ini,@"FullscreenMode",@"0");
        for (NSString *field in @[@"FSR1Mode",@"FSR2Mode",@"FSR3Mode"]) expectLine(ini,field,@"Off");
        expectLine(ini,@"sg.ResolutionQuality",@"100.000000");
        for (NSUInteger i=0;i<keys.count;i++)
            expectLine(ini,[NSString stringWithFormat:@"sg.%@Quality",keys[i]],[p[4][i] stringValue]);
        expectLine(ini,@"FirstBrightnessSetting",@"True");
        expectLine(ini,@"LastOpened",@"LiesofP");
        assert([readFile(backup) isEqualToData:base]);
        assert(applyPreset(home,name,w,h,NO,&err));
        assert([first isEqualToData:readFile(file)]);
    }
    assert(applyPreset(home,@"Beauty",1440,900,NO,&err));
    assert([beauty isEqualToData:readFile(file)]);
}

static void display(NSInteger w, NSInteger h, BOOL native) {
    [NSNotificationCenter.defaultCenter postNotificationName:@"LOPVirtualDisplayChanged"
        object:[NSValue valueWithSize:NSMakeSize(w,h)] userInfo:@{@"native":@(native)}];
}

static void checkDisplay(NSString *home, NSString *file) {
    NSString *path = [home stringByAppendingPathComponent:@"Documents/Unreal Engine/Engine/Config/UserEngine.ini"];
    NSFileManager *fm = NSFileManager.defaultManager;
    assert([fm createDirectoryAtPath:path.stringByDeletingLastPathComponent withIntermediateDirectories:YES
                           attributes:nil error:nil]);
    NSData *original = [@"\uFEFF[Other]\r\nApplicationScale=0.77\r\n[/Script/Engine.UserInterfaceSettings]\r\n ApplicationScale = 1.125 ; original\r\n"
                         dataUsingEncoding:NSUTF8StringEncoding];
    assert([original writeToFile:path atomically:YES]);
    NSString *legacy = [file.stringByDeletingLastPathComponent stringByAppendingPathComponent:@"Engine.ini"];
    NSData *managed = portraitINI(original,YES);
    assert([managed writeToFile:legacy atomically:YES]);
    NSData *broken = [managed subdataWithRange:NSMakeRange(0,managed.length-6)];
    assert(!portraitINI(broken,YES) && !portraitINI(broken,NO));
    NSString *hudBackup = [home stringByAppendingPathComponent:@"Library/Application Support/LOPGraphics/UserEngine.original.ini"];
    for (NSArray *spec in @[@[@"Beauty",@1014,@1440], @[@"Performance",@1152,@810],
                             @[@"Battery Saver",@678,@960], @[@"Battery Saver",@960,@678]]) {
        NSInteger w = [spec[1] integerValue], h = [spec[2] integerValue];
        watchFirstDisplay(home,spec[0]);
        display(w,h,YES);
        NSData *first = readFile(file), *hud = readFile(path);
        assert([readFile(legacy) isEqualToData:original]);
        assert([readFile(hudBackup) isEqualToData:original]);
        NSString *ini = textOf(first);
        expectLine(ini,@"ResolutionSizeX",[spec[1] stringValue]);
        expectLine(ini,@"ResolutionSizeY",[spec[2] stringValue]);
        expectLine(ini,@"FullscreenMode",@"1");
        expectLine(ini,@"FirstBrightnessSetting",@"True");
        if (h > w) {
            assert([hud isEqualToData:managed]);
            expectLine(textOf(hud),@"ApplicationScale",@"1.380000");
            expectLine(textOf(hud),@"ApplicationScale",@"0.77");
            assert([hud isEqualToData:portraitINI(hud,YES)]);
        } else {
            assert([hud isEqualToData:original]);
        }
        display(h,w,YES);
        assert([readFile(file) isEqualToData:first]);
        assert([readFile(path) isEqualToData:hud]);
    }
    watchFirstDisplay(home,@"Beauty");
    display(1014,1440,YES);
    [LOPTestDefaults.standardUserDefaults setBool:YES forKey:@"LOPOriginalHUD"];
    watchFirstDisplay(home,@"Beauty");
    display(1014,1440,YES);
    assert([readFile(path) isEqualToData:original]);
    NSData *before = readFile(file);
    watchFirstDisplay(home,@"Performance");
    display(0,99999,YES);
    assert([before isEqualToData:readFile(file)]);
}

static void checkSafety(NSString *home, NSString *file) {
    NSString *custom = @"\uFEFF[Other]\r\nResolutionSizeX=7\r\n[/script/projectp.lgameusersettings]\r\n resolutionsizex = 540 ; preserve\r\nBrightness=77\r\nResolutionSizeX=640\r\n";
    NSData *raw = [custom dataUsingEncoding:NSUTF8StringEncoding];
    NSDictionary *profile = presetSections(@"Beauty",1440,900,NO,NO);
    NSData *result = editedINI(raw,profile);
    assert(result.length && !memcmp(result.bytes,raw.bytes,3));
    NSString *out = textOf(result);
    assert([out containsString:@"ResolutionSizeX=7\r\n"]);
    assert([out containsString:@" resolutionsizex = 1440 ; preserve\r\nBrightness=77\r\nResolutionSizeX=1440\r\n"]);
    assert([result isEqualToData:editedINI(result,profile)]);
    for (NSData *bad in @[[NSData dataWithBytes:"\xff\x00" length:2],
                          [NSData dataWithBytes:"A\0B" length:3],
                          [@"[Unclosed\n" dataUsingEncoding:NSUTF8StringEncoding],
                          [NSMutableData dataWithLength:1024*1024+1]]) {
        assert([bad writeToFile:file atomically:YES]);
        assert(!applyPreset(home,@"Battery Saver",960,600,NO,NULL));
        assert([bad isEqualToData:readFile(file)]);
    }
}

int main(int argc, char **argv) {
    @autoreleasepool {
        assert(argc==3);
        NSString *home = [@(argv[1]) stringByAppendingPathComponent:NSUUID.UUID.UUIDString];
        NSData *base = readFile(@(argv[2]));
        NSString *file = [home stringByAppendingPathComponent:@"Library/Preferences/LiesofP/MacNoEditor/GameUserSettings.ini"];
        NSString *backup = [home stringByAppendingPathComponent:@"Library/Application Support/LOPGraphics/GameUserSettings.original.ini"];
        checkDefaults();
        checkProfiles(home,file,backup,base);
        checkDisplay(home,file);
        checkSafety(home,file);
        assert([readFile(backup) isEqualToData:base]);
        assert([base isEqualToData:readFile(@(argv[2]))]);
        puts("PASS three graphics profiles, legacy aliases, material quality differences, FPS, idempotence, backups, portrait HUD, rotation, malformed INI");
    }
}
