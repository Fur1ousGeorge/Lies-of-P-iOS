// Simulator only. With iOS booted, run from the project root.
// xcrun --sdk iphonesimulator clang -target arm64-apple-ios17.0-simulator -Wall -fobjc-arc -fblocks -framework UIKit -framework QuartzCore -framework Foundation -framework CoreGraphics -framework GameController -framework UniformTypeIdentifiers tests/SplitDashboard.m -o logs/SplitDashboard
// xcrun simctl spawn booted "$PWD/logs/SplitDashboard" "$PWD/logs/"
#import "../src/shim/overrides/AppKit_LiesTouch.m"
#import "../src/shim/overrides/AppKit_CloudUI.m"

// Inject metrics only. The real cloud engine, Metal renderer and game never run.
static double fps = 59.8;
static NSString *profile = @"Performance";
static NSString *cloud = @"Connected. Progress matches the folder. iCloud upload is not yet confirmed.";
double LOPLatestFPS(void) { return fps; }
NSString *LOPActivePreset(void) { return profile; }
NSString *LOPCloudStatus(void) { return cloud; }
NSString *LOPPreset(void) { return profile; }
void LOPSetPreset(NSString *name) { abort(); }
NSString *LOPExpectedSnapshotID(void) { abort(); }
void LOPCloudCheckNow(void) { abort(); }
void LOPCloudEnqueue(dispatch_block_t work) { abort(); }

@interface TestPresenter : UIViewController
@property UIAlertController *sheet;
@end
@implementation TestPresenter
- (void)presentViewController:(UIViewController *)vc animated:(BOOL)animated completion:(void (^)(void))completion {
    self.sheet=(UIAlertController *)vc;
    if (completion) completion();
}
@end
@interface TestWindow : UIWindow
@property TestPresenter *host;
@end
@implementation TestWindow
- (BOOL)isKeyWindow { return YES; }
- (UIViewController *)rootViewController {return self.host;}
@end
static unsigned checks, failures;
#define CHECK(x) do { ++checks; if (!(x)) { ++failures; fprintf(stderr,"FAIL line %d: %s\n",__LINE__,#x); } } while (0)

static UIView *metric(LOPSplitPanel *panel, NSString *label) {
    for(UIView *v in panel.subviews) if ([v.accessibilityLabel isEqual:label]) return v;
    return nil;
}
static void exerciseButton(TestWindow *w,UIButton *b,NSString *expected) {
    CGPoint pt=[b.superview convertPoint:b.center toView:w];
    UIView *hit=[w hitTest:pt withEvent:nil];
    CHECK(hit==b);
    w.host.sheet=nil;
    // simctl spawn has no UIApplicationMain to dispatch target-action.
    // Deliver only the real target/action pairs bound to the hit button.
    if (UIApplication.sharedApplication) [b sendActionsForControlEvents:UIControlEventTouchUpInside];
    else for (id target in b.allTargets) {
        for (NSString *action in [b actionsForTarget:target forControlEvent:UIControlEventTouchUpInside]) {
            SEL sel = NSSelectorFromString(action);
            if ([action hasSuffix:@":"]) ((void (*)(id, SEL, id))[target methodForSelector:sel])(target,sel,b);
            else ((void (*)(id, SEL))[target methodForSelector:sel])(target,sel);
        }
    }
    CHECK([w.host.sheet.title isEqual:expected]);
    printf("Shortcut %s -> %s\n",b.accessibilityLabel.UTF8String, w.host.sheet.title.UTF8String ?: "(no sheet)");
    if ([expected isEqual:@"Display & saves"])
        CHECK([[w.host.sheet.actions valueForKey:@"title"] containsObject:@"Disable Split Portrait"]);
    else CHECK([[w.host.sheet.actions valueForKey:@"title"] containsObject:@"Select Folder…"]);
    w.host.sheet=nil;
}
static void capture(TestWindow *w, NSString *path) {
    UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat defaultFormat];
    format.scale=1;
    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(669,476) format:format];
    NSData *png=[renderer PNGDataWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextTranslateCTM(ctx.CGContext,0,-475.5);
        [w.layer renderInContext:ctx.CGContext];
    }];
    CHECK([png writeToFile:path atomically:YES]);
}
static void exerciseLayout(TestWindow *w, LOPPadHUD *hud, BOOL classic, NSString *folder) {
    [NSUserDefaults.standardUserDefaults registerDefaults:@{@"LOPClassicControls":@(classic)}];
    [hud buildControls];
    for (LOPPadElement *el in hud.controls.allValues) el.hidden=!classic && [el.input isEqual:GCInputLeftThumbstickButton];
    hud.toggle.hidden=!classic;
    [hud.toggle setImage:[UIImage systemImageNamed:@"gamecontroller.fill"] forState:UIControlStateNormal];
    [w layoutIfNeeded];
    [hud setNeedsLayout];
    [hud layoutIfNeeded];
    [hud.panel layoutIfNeeded];
    CHECK(classic==hud.classic);
    CHECK(CGRectIsNull(hud.panel.cameraHintRect)==classic);
    CHECK(!hud.panel.hidden && hud.panel.subviews.count==4);
    CHECK(CGRectGetMinY(hud.panel.frame)==CGRectGetMaxY(LOPViewport(w.bounds)));
    CGFloat top=CGRectGetMinY(hud.panel.frame)+57;
    for (LOPPadElement *el in hud.controls.allValues) {
        if(el.hidden) continue;
        CHECK(CGRectGetMinY(el.frame)>=top-.5);
        CHECK(CGRectContainsRect(w.bounds,el.frame));
        CGPoint p=el.center;
        if (el.camera) p=[hud.panel convertPoint:CGPointMake(CGRectGetMidX(hud.panel.cameraHintRect),CGRectGetMidY(hud.panel.cameraHintRect)) toView:w];
        if (el.digital) p.y-=el.bounds.size.height*.32;
        UIView *hit=[w hitTest:p withEvent:nil];
        if (hit!=el) fprintf(stderr,"hit %s at %.0f %.0f => %s\n",el.input.UTF8String,p.x,p.y,hit.accessibilityLabel.UTF8String);
        CHECK(hit==el);
    }
    if (classic) CHECK([w hitTest:hud.toggle.center withEvent:nil]==hud.toggle);
    CHECK([w hitTest:CGPointMake(334,63) withEvent:nil]==w.host.view);
    UIButton *display=(UIButton *)metric(hud.panel,@"Graphics preset");
    UIButton *sync=(UIButton *)metric(hud.panel,@"iCloud saves");
    LOPCloudButton *settings=(LOPCloudButton *)w.subviews.lastObject;
    CHECK([settings isKindOfClass:LOPCloudButton.class]);
    CHECK(fabs(settings.center.y-CGRectGetMidY(w.bounds)-28)<.6);
    CHECK(CGRectGetMinX(settings.frame)>CGRectGetMaxX(sync.frame));
    [w layoutIfNeeded];
    capture(w,[folder stringByAppendingPathComponent:classic?@"SplitDefault.png":@"SplitKrat.png"]);
    exerciseButton(w,display,@"Display & saves");
    exerciseButton(w,sync,@"iCloud Drive saves");
    exerciseButton(w,settings,@"Display & saves");
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        if (argc != 2) return 2;
        setbuf(stdout,NULL);
        CGRect bounds=CGRectMake(0,0,669,951);
        [NSUserDefaults.standardUserDefaults registerDefaults:@{@"LOPSplitPortrait":@YES, @"LOPClassicControls":@NO}];
        TestWindow *w=[[TestWindow alloc] initWithFrame:bounds];
        w.host=[TestPresenter new];
        w.host.view=[[UIView alloc] initWithFrame:bounds];
        [w addSubview:w.host.view];
        w.hidden=NO;
        NSLog(@"UIApplication %@",UIApplication.sharedApplication);
        LOPPadHUD *hud=[[LOPPadHUD alloc] initWithFrame:bounds];
        // Keep simulated input visible regardless of the host computer's
        // paired controllers. Exercise real layout and toolbar notifications.
        for (NSString *n in @[GCControllerDidConnectNotification, GCControllerDidDisconnectNotification,
             UISceneDidActivateNotification, UISceneWillDeactivateNotification, UISceneDidDisconnectNotification])
            [NSNotificationCenter.defaultCenter removeObserver:hud name:n object:nil];
        hud.panel=[[LOPSplitPanel alloc] initWithFrame:CGRectZero];
        hud.panel.hidden=YES;
        [w addSubview:hud.panel];
        [w addSubview:hud];
        LOPInstallCloud(w);
        hud.hidden=NO;
        for (LOPPadElement *el in hud.controls.allValues) el.hidden=[el.input isEqual:GCInputLeftThumbstickButton];
        hud.toggle.hidden=YES;
        [w layoutIfNeeded];
        [hud setNeedsLayout]; [hud layoutIfNeeded]; [hud.panel layoutIfNeeded];
        NSString *folder=@(argv[1]);
        exerciseLayout(w,hud,NO,folder);
        exerciseLayout(w,hud,YES,folder);
        UILabel *frames=(UILabel *)metric(hud.panel,@"Frames per second");
        UILabel *power=(UILabel *)metric(hud.panel,@"Battery");
        UIButton *display=(UIButton *)metric(hud.panel,@"Graphics preset");
        UIButton *sync=(UIButton *)metric(hud.panel,@"iCloud saves");
        CHECK([frames.text isEqual:@"60 FPS"]);
        float level=UIDevice.currentDevice.batteryLevel;
        CHECK(level < 0 ? [power.accessibilityValue isEqual:@"Unavailable"] : ([power.accessibilityValue isEqual:[NSString stringWithFormat:@"%.0f%%",100*level]]));
        CHECK([display.configuration.attributedTitle.string isEqual:@"Performance"]);
        CHECK([sync.configuration.attributedTitle.string isEqual:@"Off"]);
        [NSUserDefaults.standardUserDefaults registerDefaults:@{@"LOPCloudFolderBookmark.v1":[@"fixture" dataUsingEncoding:NSUTF8StringEncoding]}];
        profile=@"Battery Saver";
        fps=29.7;
        [NSRunLoop.mainRunLoop runUntilDate:[NSDate dateWithTimeIntervalSinceNow:1.4]];
        CHECK([frames.text isEqual:@"30 FPS"]);
        CHECK([sync.configuration.attributedTitle.string isEqual:@"Pending"]);
        CHECK([display.configuration.attributedTitle.string isEqual:@"Battery Saver"]);
        printf("Timer refresh: %s, battery %s, %s, iCloud %s\n",frames.text.UTF8String,power.accessibilityValue.UTF8String,display.accessibilityValue.UTF8String,sync.configuration.attributedTitle.string.UTF8String);
        fps=0;
        cloud=@"Connected. Progress matches the folder and iCloud confirms the upload.";
        [hud.panel readMetrics];
        CHECK([frames.text isEqual:@"— FPS"]);
        CHECK([sync.configuration.attributedTitle.string isEqual:@"Uploaded"]);
        cloud=@"Conflicting saves. Both versions are kept. Sync paused.";
        [hud.panel readMetrics];
        CHECK([sync.configuration.attributedTitle.string isEqual:@"Conflict"]);
        CHECK(LOPPanelBatteryUsers==1);
        [NSUserDefaults.standardUserDefaults registerDefaults:@{@"LOPSplitPortrait":@NO}];
        [NSNotificationCenter.defaultCenter postNotificationName:@"LOPLayoutChanged" object:nil];
        [w layoutIfNeeded]; [hud layoutIfNeeded];
        CHECK(hud.panel.hidden && !LOPPanelBatteryUsers);

        CHECK(fabs(w.subviews.lastObject.center.y-CGRectGetMidY(w.bounds)-(w.safeAreaInsets.top-w.safeAreaInsets.bottom)*.5)<.6);
        CHECK(!LOPSplitActive(w.bounds));
        [NSUserDefaults.standardUserDefaults registerDefaults:@{@"LOPSplitPortrait":@YES}];
        for(NSValue *value in @[[NSValue valueWithCGSize:CGSizeMake(951,669)],
                                [NSValue valueWithCGSize:CGSizeMake(393,852)],
                                [NSValue valueWithCGSize:CGSizeMake(669,951)]]) {
            CGSize size=value.CGSizeValue;
            w.frame=(CGRect){CGPointZero,size};
            hud.frame=w.bounds;
            [NSNotificationCenter.defaultCenter postNotificationName:@"LOPVirtualDisplayChanged" object:value];
            [w layoutIfNeeded]; [hud layoutIfNeeded]; [hud.panel layoutIfNeeded];
            BOOL split=size.height>size.width;
            CHECK(hud.panel.hidden!=split);
            CHECK(LOPPanelBatteryUsers==(split?1:0));
            CGFloat y=size.height*.5+(split ? 28 : .5*(w.safeAreaInsets.top-w.safeAreaInsets.bottom));
            CHECK(fabs(w.subviews.lastObject.center.y-y)<.6);
            printf("Rotated %.0fx%.0f split=%d metrics=%lu\n",size.width,size.height,split,(unsigned long)LOPPanelBatteryUsers);
            if (split) {
                for (UIButton *btn in @[display,sync]) {
                    CGPoint pt=[btn.superview convertPoint:btn.center toView:w];
                    CHECK([w hitTest:pt withEvent:nil]==btn);
                    CHECK(btn.frame.size.width>=44);
                    CHECK(btn.frame.size.height>=44);
                }
                if (size.width<400) {
                    CHECK(!hud.hidden && !hud.controls[GCInputButtonA].hidden);
                    UIGraphicsImageRendererFormat *format=[UIGraphicsImageRendererFormat defaultFormat];
                    format.scale=1;
                    UIGraphicsImageRenderer *renderer=[[UIGraphicsImageRenderer alloc] initWithSize:hud.panel.frame.size format:format];
                    NSData *thumbnail=[renderer PNGDataWithActions:^(UIGraphicsImageRendererContext *ctx) {
                        CGContextTranslateCTM(ctx.CGContext,0,-size.height/2);
                        [w.layer renderInContext:ctx.CGContext];
                    }];
                    CHECK([thumbnail writeToFile:[folder stringByAppendingPathComponent:@"SplitCompact.png"] atomically:YES]);
                }
            }
        }
        [NSNotificationCenter.defaultCenter postNotificationName:UISceneWillDeactivateNotification object:w.windowScene];
        CHECK(!LOPPanelBatteryUsers);
        [NSNotificationCenter.defaultCenter postNotificationName:UIWindowDidBecomeVisibleNotification object:w];
        CHECK(LOPPanelBatteryUsers==1);
        [hud.panel removeFromSuperview];
        CHECK(!LOPPanelBatteryUsers);
        printf("SplitDashboard %u checks, %u failures\n",checks,failures);
        return failures!=0;
    }
}
