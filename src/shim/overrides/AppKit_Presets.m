// Graphics changes take effect at the next launch, before UE reads its settings.
#import <Foundation/Foundation.h>
#if TARGET_OS_IOS
#import <UIKit/UIKit.h>
#endif

static NSString *const kPreset = @"LOPPreset";
static NSString *const kWidth = @"LOPRenderWidth";
static NSString *const kFull = @"LOPNativeAspect";

static NSString *canonicalPreset(NSString *name) {
    if ([name isEqual:@"Beauty"] || [name isEqual:@"Duo"]) return @"Beauty";
    if ([name isEqual:@"Battery Saver"] || [name isEqual:@"Battery"]) return @"Battery Saver";
    if ([name isEqual:@"Performance"]) return @"Performance";
    return nil;
}
static BOOL knownPreset(NSString *name) { return canonicalPreset(name) != nil; }
static NSInteger presetWidth(NSString *name) {
    NSString *profile = canonicalPreset(name);
    if ([profile isEqual:@"Performance"]) return 1152;
    if ([profile isEqual:@"Battery Saver"]) return 960;
    return 1440;
}

NSString *LOPPreset(void) {
    return canonicalPreset([NSUserDefaults.standardUserDefaults stringForKey:kPreset]) ?: @"Beauty";
}
NSInteger LOPPresetDisplayWidth(void) {
    NSDictionary *args = [NSUserDefaults.standardUserDefaults volatileDomainForName:NSArgumentDomain];
    NSInteger width = [args[kWidth] integerValue];
    return (width == 960 || width == 1152 || width == 1440) ? width : presetWidth(LOPPreset());
}
void LOPSetPreset(NSString *name) {
    if (!knownPreset(name)) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    [defaults setObject:canonicalPreset(name) forKey:kPreset];
    [defaults setInteger:presetWidth(name) forKey:kWidth];
}
BOOL LOPUseFullScreen(void) { return [NSUserDefaults.standardUserDefaults boolForKey:kFull]; }
void LOPSetFullScreen(BOOL full) { [NSUserDefaults.standardUserDefaults setBool:full forKey:kFull]; }

// Native scenes use windowed fullscreen to follow the active window size.
// Exclusive fullscreen filters the game mode list to landscape 16:10 or wider.
static NSDictionary *presetSections(NSString *name, NSInteger width, NSInteger height, BOOL native, BOOL fresh) {
    NSString *x = @(width).stringValue, *y = @(height).stringValue;
    NSString *mode = native ? @"1" : @"0";
    NSString *profile = canonicalPreset(name) ?: @"Beauty";
    BOOL performance = [profile isEqual:@"Performance"];
    BOOL beauty = [profile isEqual:@"Beauty"];
    BOOL battery = [profile isEqual:@"Battery Saver"];
    // Keep the tested low shadows, low effects and temporal AA path in all modes.
    NSString *detail = beauty ? @"2" : (battery ? @"0" : @"1");
    NSString *scene = battery ? @"0" : @"1";
    NSString *extra = beauty ? @"1" : @"0";
    NSMutableDictionary *game = [@{
        @"FullscreenMode":mode, @"LastConfirmedFullscreenMode":mode, @"PreferredFullscreenMode":mode,
        @"ResolutionSizeX":x, @"ResolutionSizeY":y,
        @"LastUserConfirmedResolutionSizeX":x, @"LastUserConfirmedResolutionSizeY":y,
        @"FrameRateLimit":performance ? @"60.000000" : @"30.000000",
        @"MetalFXMode":@"Balanced", @"CACAOEnabled":@"True",
        @"bUseDynamicResolution":@"False", @"bUseVSync":@"True",
        @"FSR1Mode":@"Off", @"FSR2Mode":@"Off", @"FSR3Mode":@"Off"
    } mutableCopy];
    if (fresh) [game addEntriesFromDictionary:@{@"Version":@"6", @"IsInitedGraphic":@"True"}];
    return @{ @"/Script/ProjectP.LGameUserSettings":game, @"ScalabilityGroups":@{
        @"sg.ResolutionQuality":@"100.000000", @"sg.ViewDistanceQuality":scene,
        @"sg.AntiAliasingQuality":@"1", @"sg.ShadowQuality":@"0",
        @"sg.PostProcessQuality":extra, @"sg.TextureQuality":detail,
        @"sg.EffectsQuality":@"0", @"sg.FoliageQuality":extra, @"sg.ShadingQuality":scene,
        @"sg.AnisotropyQuality":detail, @"sg.AtmosphereQuality":scene,
        @"sg.AmbientOcclusionQuality":scene, @"sg.ReflectionQuality":extra }};
}

static NSString *matchKey(NSDictionary *dict, NSString *key) {
    for (NSString *candidate in dict)
        if ([candidate caseInsensitiveCompare:key] == NSOrderedSame) return candidate;
    return nil;
}
static void appendKeys(NSMutableString *out, NSDictionary *pending, NSString *newline) {
    if (!pending.count) return;
    if (out.length && ![out hasSuffix:@"\n"] && ![out hasSuffix:@"\r"]) [out appendString:newline];
    for (NSString *key in [pending.allKeys sortedArrayUsingSelector:@selector(compare:)])
        [out appendFormat:@"%@=%@%@", key, pending[key], newline];
}

// Preserve the original encoding marker, line endings, comments, and unrelated
// sections. Replace duplicate keys consistently. Skip malformed or binary input.
static NSData *editedINI(NSData *raw, NSDictionary *sections) {
    BOOL bom = raw.length >= 3 && !memcmp(raw.bytes, "\xef\xbb\xbf", 3);
    NSData *body = bom ? [raw subdataWithRange:NSMakeRange(3, raw.length-3)] : raw;
    NSString *text = [[NSString alloc] initWithData:body encoding:NSUTF8StringEncoding];
    if (!text || (body.length && memchr(body.bytes,0,body.length))) return nil;
    NSString *nl = [text containsString:@"\r\n"] ? @"\r\n" : @"\n";
    NSCharacterSet *space = NSCharacterSet.whitespaceCharacterSet;
    NSMutableString *out = [NSMutableString string];
    NSMutableDictionary *remaining = [sections mutableCopy], *pending = nil;
    NSDictionary *active = nil;
    for (NSUInteger pos=0,end=0,stop=0; pos<text.length; pos=end) {
        [text getLineStart:NULL end:&end contentsEnd:&stop forRange:NSMakeRange(pos,0)];
        NSString *line = [text substringWithRange:NSMakeRange(pos,stop-pos)];
        NSString *trim = [line stringByTrimmingCharactersInSet:space];
        if ([trim hasPrefix:@"["]) {
            NSRange close = [trim rangeOfString:@"]"];
            if (close.location == NSNotFound) return nil;
            appendKeys(out,pending,nl);
            NSString *section = matchKey(sections,[trim substringWithRange:NSMakeRange(1,close.location-1)]);
            active = section ? sections[section] : nil;
            pending = section ? [remaining[section] mutableCopy] : nil;
            if (section) [remaining removeObjectForKey:section];
        } else if (active) {
            NSRange eq = [line rangeOfString:@"="];
            if (eq.location != NSNotFound) {
                NSString *key = matchKey(active,[[line substringToIndex:eq.location] stringByTrimmingCharactersInSet:space]);
                if (key) {
                    [pending removeObjectForKey:key];
                    NSUInteger start = NSMaxRange(eq);
                    while (start<line.length && [space characterIsMember:[line characterAtIndex:start]]) start++;
                    NSUInteger finish = start;
                    while (finish<line.length && ![space characterIsMember:[line characterAtIndex:finish]] &&
                           [line characterAtIndex:finish]!=';' && [line characterAtIndex:finish]!='#') finish++;
                    line = [line stringByReplacingCharactersInRange:NSMakeRange(start,finish-start) withString:active[key]];
                }
            }
        }
        [out appendString:line];
        [out appendString:[text substringWithRange:NSMakeRange(stop,end-stop)]];
    }
    appendKeys(out,pending,nl);
    for (NSString *section in [remaining.allKeys sortedArrayUsingSelector:@selector(compare:)]) {
        if (out.length) [out appendString:nl];
        [out appendFormat:@"[%@]%@",section,nl];
        appendKeys(out,remaining[section],nl);
    }
    NSMutableData *result = [NSMutableData data];
    if (bom) [result appendBytes:"\xef\xbb\xbf" length:3];
    [result appendData:[out dataUsingEncoding:NSUTF8StringEncoding]];
    return result;
}

static NSData *portraitINI(NSData *raw, BOOL enlarge) {
    // A managed block and reversible comment prefix let us undo only our own
    // lines, including when the game or user has added unrelated settings.
    NSString *begin = @"; LOP-PortraitHUD-v1 begin";
    NSString *end = @"; LOP-PortraitHUD-v1 end";
    NSString *saved = @"; LOP-PortraitHUD-v1 original ";
    NSString *section = @"[/Script/Engine.UserInterfaceSettings]";
    BOOL bom = raw.length >= 3 && !memcmp(raw.bytes, "\xef\xbb\xbf", 3);
    NSData *data = bom ? [raw subdataWithRange:NSMakeRange(3,raw.length-3)] : raw;
    if (data.length && memchr(data.bytes,0,data.length)) return nil;
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!text) return nil;
    NSString *nl = [text containsString:@"\r\n"] ? @"\r\n" : @"\n";
    NSString *block = [@[ @"", begin, section, @"ApplicationScale=1.380000", end, @"" ] componentsJoinedByString:nl];
    BOOL managed = [text containsString:block];
    if (managed) text = [text stringByReplacingOccurrencesOfString:block withString:@""];
    if ([text containsString:begin] || [text containsString:end] ||
        (!managed && [text containsString:saved])) return nil; // Incomplete or externally changed.
    if (!managed && !enlarge) return raw;
    NSCharacterSet *ws = NSCharacterSet.whitespaceCharacterSet;
    NSMutableString *output = [NSMutableString string];
    BOOL ui = NO;
    for (NSUInteger pos=0,limit=0,stop=0; pos<text.length; pos=limit) {
        [text getLineStart:NULL end:&limit contentsEnd:&stop forRange:NSMakeRange(pos,0)];
        NSString *line = [text substringWithRange:NSMakeRange(pos,stop-pos)];
        if (managed && [line hasPrefix:saved]) line = [line substringFromIndex:saved.length];
        NSString *trim = [line stringByTrimmingCharactersInSet:ws];
        if ([trim hasPrefix:@"["]) ui = [trim.lowercaseString hasPrefix:section.lowercaseString];
        NSRange eq = [line rangeOfString:@"="];
        if (enlarge && ui && eq.location != NSNotFound &&
            [[[line substringToIndex:eq.location] stringByTrimmingCharactersInSet:ws]
              caseInsensitiveCompare:@"ApplicationScale"] == NSOrderedSame) [output appendString:saved];
        [output appendString:line];
        [output appendString:[text substringWithRange:NSMakeRange(stop,limit-stop)]];
    }
    if (enlarge) [output appendString:block];
    NSMutableData *result = [NSMutableData data];
    if (bom) [result appendBytes:"\xef\xbb\xbf" length:3];
    [result appendData:[output dataUsingEncoding:NSUTF8StringEncoding]];
    return result;
}

static BOOL editConfig(NSString *home, NSString *filename, NSData *(^edit)(NSData *), NSError **error) {
    NSString *dir = [home stringByAppendingPathComponent:[filename isEqual:@"UserEngine.ini"]
        ? @"Documents/Unreal Engine/Engine/Config" : @"Library/Preferences/LiesofP/MacNoEditor"];
    NSString *file = [dir stringByAppendingPathComponent:filename];
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:error]) return NO;
    BOOL exists = [fm fileExistsAtPath:file];
    if (exists) {
        NSDictionary *attr = [fm attributesOfItemAtPath:file error:error];
        if (![attr.fileType isEqual:NSFileTypeRegular] || attr.fileSize > 1024*1024) return NO;
    }
    NSData *raw = exists ? [NSData dataWithContentsOfFile:file options:0 error:error] : [NSData data];
    if (!raw) return NO;
    NSData *next = edit(raw);
    if (!next) return NO;
    if ([next isEqualToData:raw]) return YES;
    if (exists) {
        NSString *backup = [home stringByAppendingPathComponent:@"Library/Application Support/LOPGraphics"];
        if (![fm createDirectoryAtPath:backup withIntermediateDirectories:YES attributes:nil error:error]) return NO;
        NSString *original = [backup stringByAppendingPathComponent:[filename.stringByDeletingPathExtension stringByAppendingString:@".original.ini"]];
        if (![fm fileExistsAtPath:original] &&
            ![raw writeToFile:original options:NSDataWritingWithoutOverwriting error:error]) return NO;
        if (![raw isEqualToData:[NSData dataWithContentsOfFile:file options:0 error:error]]) return NO;
    }
    return [next writeToFile:file options:exists ? NSDataWritingAtomic : NSDataWritingWithoutOverwriting error:error];
}

static BOOL applyPreset(NSString *home, NSString *name, NSInteger width, NSInteger height, BOOL native, NSError **error) {
    return editConfig(home,@"GameUserSettings.ini",^NSData *(NSData *raw) {
        return editedINI(raw,presetSections(name,width,height,native,!raw.length));
    },error);
}

static void watchFirstDisplay(NSString *home, NSString *name) {
    // Notification delivery is synchronous on scene connection, before UE starts.
    // A later rotation must never write an INI being managed by a running game.
    __block id token = nil;
    token = [NSNotificationCenter.defaultCenter addObserverForName:@"LOPVirtualDisplayChanged"
        object:nil queue:nil usingBlock:^(NSNotification *note) {
            [NSNotificationCenter.defaultCenter removeObserver:token];
            token = nil;
#if TARGET_OS_IOS
            CGSize size = [note.object CGSizeValue];
#else
            NSSize size = [note.object sizeValue];
#endif
            if (!(size.width >= 320 && size.height >= 320 && size.width <= 4096 && size.height <= 4096)) return;
            BOOL native = [note.userInfo[@"native"] boolValue];
            NSError *error = nil;
            BOOL ok = applyPreset(home,name,(NSInteger)size.width,(NSInteger)size.height,native,&error);
            NSLog(@"LOP graphics %@ %.0fx%.0f MetalFX Balanced native=%d %@", name,
                  size.width,size.height,native,ok ? @"ready" : (error.localizedDescription ?: @"skipped unsafe INI"));
            BOOL original = [NSUserDefaults.standardUserDefaults boolForKey:@"LOPOriginalHUD"];
            BOOL enlarged = size.height > size.width && !original;
            error = nil;
            BOOL configured = editConfig(home,@"Engine.ini",^NSData *(NSData *raw) {
                return portraitINI(raw,NO); // Retire the earlier managed block.
            },&error);
            if (configured) configured=editConfig(home,@"UserEngine.ini",^NSData *(NSData *raw) {
                return portraitINI(raw,enlarged);
            },&error);
            NSLog(@"LOP HUD UserEngine.ini ApplicationScale=%@ originalOverride=%d %@",
                  enlarged ? @"1.38" : @"original", original,
                  configured ? @"configured" : (error.localizedDescription ?: @"skipped unsafe INI"));
        }];
}

#ifndef LOP_PRESET_TEST
__attribute__((constructor)) static void LOPApplyGraphics(void) {
    @autoreleasepool {
        NSString *name = LOPPreset();
        NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
        NSDictionary *args = [defaults volatileDomainForName:NSArgumentDomain];
        // Migrate legacy names at normal launch, keeping test overrides transient.
        if (!args[kPreset] && !args[kWidth]) {
            NSString *stored = [defaults stringForKey:kPreset];
            if (stored && ![stored isEqual:name] && knownPreset(stored)) LOPSetPreset(name);
        }
        watchFirstDisplay(NSHomeDirectory(),name);
    }
}
#endif
