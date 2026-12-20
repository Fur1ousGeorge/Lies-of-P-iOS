// ARC, iOS 17+. Link UIKit, Foundation and UniformTypeIdentifiers.
// Install once on the scene window. The picker opens only on user request.
#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>

#import "LOPFolderGrant.h"
extern NSString *LOPCloudStatus(void);
extern void LOPCloudEnqueue(dispatch_block_t work);
extern NSString *LOPExpectedSnapshotID(void);
extern void LOPCloudCheckNow(void);
static NSString *const LOPCloudBookmarkKey = @"LOPCloudFolderBookmark.v1";
static NSData *savedBookmark(void) {
    return [NSUserDefaults.standardUserDefaults dataForKey:LOPCloudBookmarkKey];
}

// All access to this grant (including changes from the picker) runs on the
// snapshot queue. Keep the exact security-scoped URL, even for child folders.
static LOPFolderGrant *currentGrant;
static NSString *bookmarkFailure(NSString *stage, NSError *err) {
    NSString *why=err ? [NSString stringWithFormat:@" (%@ %ld)",err.domain,(long)err.code] : @"";
    return [NSString stringWithFormat:@"%@%@. Select iCloud Drive → Lies of P Sync again.",stage,why];
}
static NSString *storeGrant(LOPFolderGrant *grant) {
    NSError *err=nil;
    NSData *bookmark=[grant.picked bookmarkDataWithOptions:NSURLBookmarkCreationMinimalBookmark
        includingResourceValuesForKeys:nil relativeToURL:nil error:&err];
    if (!bookmark.length) return bookmarkFailure(@"Files couldn’t save permission",err);
    [NSUserDefaults.standardUserDefaults setObject:bookmark forKey:LOPCloudBookmarkKey];
    currentGrant=grant;
    NSLog(@"LOP folder selected and verified, explicit scope=%d",grant.scoped);
    return nil;
}
NSURL *LOPCloudSnapshots(NSString **failure) {
    if (currentGrant) return currentGrant.snapshots;
    NSData *data=savedBookmark();
    if (!data.length) return nil;
    NSError *err=nil;
    BOOL stale=NO;
    NSURL *picked=[NSURL URLByResolvingBookmarkData:data options:NSURLBookmarkResolutionWithoutUI
        relativeToURL:nil bookmarkDataIsStale:&stale error:&err];
    LOPFolderGrant *grant=[LOPFolderGrant begin:picked];
    NSString *reason=grant ? [grant validateWithExpectedID:LOPExpectedSnapshotID()]
                           : bookmarkFailure(@"Files couldn’t reopen this folder",err);
    if (!reason && stale) reason=storeGrant(grant);
    if (reason) { if (failure) *failure=reason; return nil; }
    currentGrant=grant;
    NSLog(@"LOP folder reopened and verified, explicit scope=%d renewed=%d",grant.scoped,stale);
    return grant.snapshots;
}

@interface LOPCloudButton : UIButton <UIDocumentPickerDelegate>
@property(nonatomic, strong) NSLayoutConstraint *verticalPosition;
- (void)updatePosition;
- (void)showOptions;
- (void)showStatus;
- (void)presentWhenReady:(UIViewController *)vc;
@end
@implementation LOPCloudButton
- (void)updatePosition {
    UIWindow *window=self.window;
    if (!window || !self.verticalPosition) return;
    CGSize size=window.bounds.size;
    BOOL split=size.height>size.width && [NSUserDefaults.standardUserDefaults boolForKey:@"LOPSplitPortrait"];
    // The split toolbar starts exactly halfway down the window. Otherwise
    // keep the original safe-area center, including asymmetric insets.
    UIEdgeInsets safe=window.safeAreaInsets;
    CGFloat offset=split ? 28 : (safe.top-safe.bottom)/2;
    if (self.verticalPosition.constant!=offset) self.verticalPosition.constant=offset;
    self.alpha=split ? .92 : .55;
}
- (void)safeAreaInsetsDidChange {
    [super safeAreaInsetsDidChange];
    [self updatePosition];
}
- (void)panelEvent:(NSNotification *)note {
    if (!NSThread.isMainThread) {
        dispatch_async(dispatch_get_main_queue(),^{ [self panelEvent:note]; });
        return;
    }
    if ([note.name isEqual:@"LOPOpenSync"] || [note.name isEqual:@"LOPOpenDisplay"]) {
        if (!self.enabled || !self.window.isKeyWindow || self.window.rootViewController.presentedViewController) return;
        if ([note.name isEqual:@"LOPOpenSync"]) [self showStatus];
        else [self showOptions];
        return;
    }
    [self updatePosition];
    // The virtual display can change before UIKit has committed the new bounds.
    dispatch_async(dispatch_get_main_queue(),^{ [self updatePosition]; });
}
- (void)portraitOptions {
    NSUserDefaults *d=NSUserDefaults.standardUserDefaults;
    BOOL normal=[d boolForKey:@"LOPWidePortrait"];
    BOOL small=[d boolForKey:@"LOPOriginalHUD"];
    UIAlertController *sheet=[UIAlertController alertControllerWithTitle:@"Portrait layout"
        message:@"Scene framing changes immediately. Interface size changes when you next open the game in portrait."
        preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:normal?@"Zoom scene by 12%":@"Restore original framing" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
        [d setBool:!normal forKey:@"LOPWidePortrait"];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:small?@"Enlarge interface":@"Restore original interface size" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a){
        [d setBool:!small forKey:@"LOPOriginalHUD"];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentWhenReady:sheet];
}
- (void)touchOptions {
    NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
    [defaults registerDefaults:@{@"LOPShowTouchController":@YES}];
    BOOL shown=[defaults boolForKey:@"LOPShowTouchController"];
    BOOL classic=[defaults boolForKey:@"LOPClassicControls"];
    NSString *guide=classic ? @"Original twin sticks, D-pad, shoulder buttons and A/B/X/Y. Switch to Krat Combat for action icons, a drag camera and a sprint-to-jump gesture." : @"Move with the left stick. Tap its center for L3. Drag an empty spot on the right to look around. Tap the reticle to lock on.\n\n"
        @"Hold Dodge (B) to sprint. Slide up without lifting your finger to jump.\n\n"
        @"Tap the sword (RB) to attack. Hold the shield (LB) to guard or Heavy (RT) to charge.\n\n"
        @"Y uses a Fable Art. Hold LB and tap Y for the second art. LT uses your Legion Arm.\n\n"
        @"A interacts. X uses a belt item. On the D-pad, up and down cycle belt items, left switches arms and right switches weapons.";
    UIAlertController *alert=[UIAlertController alertControllerWithTitle:classic?@"Default":@"Krat Combat"
        message:guide preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:classic?@"Use Krat Combat":@"Use Default"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
            [defaults setBool:!classic forKey:@"LOPClassicControls"];
            [NSNotificationCenter.defaultCenter postNotificationName:@"LOPTouchPreferenceChanged" object:nil];
        }]];
    [alert addAction:[UIAlertAction actionWithTitle:shown?@"Hide touch controls":@"Show touch controls"
        style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
            [defaults setBool:!shown forKey:@"LOPShowTouchController"];
            [NSNotificationCenter.defaultCenter postNotificationName:@"LOPTouchPreferenceChanged" object:nil];
        }]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Close" style:UIAlertActionStyleCancel handler:nil]];
    [self presentWhenReady:alert];
}
- (void)showOptions {
    extern NSString *LOPPreset(void);
    extern void LOPSetPreset(NSString *);
    NSUserDefaults *defaults=NSUserDefaults.standardUserDefaults;
    BOOL full=[defaults boolForKey:@"LOPNativeAspect"];
    BOOL split=[defaults boolForKey:@"LOPSplitPortrait"];
    NSString *picked=LOPPreset();
    NSString *info=[NSString stringWithFormat:@"%@   •   %@\nGraphics presets apply at next launch. Split Portrait puts the game above the controls.",picked,full?@"Fit Duo screen":@"Widescreen"];
    UIAlertController *a=[UIAlertController alertControllerWithTitle:@"Display & saves" message:info preferredStyle:UIAlertControllerStyleActionSheet];
    NSArray *names=@[@"Beauty",@"Performance",@"Battery Saver"];
    NSArray *labels=@[@"Beauty  ·  High detail, 30 FPS",@"Performance  ·  Up to 60 FPS",@"Battery Saver  ·  Low detail, 30 FPS"];
    for (NSUInteger i=0;i<names.count;i++) {
        NSString *name=names[i];
        NSString *title=[picked isEqual:name] ? [@"✓   " stringByAppendingString:labels[i]] : labels[i];
        [a addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
            LOPSetPreset(name);
        }]];
    }
    [a addAction:[UIAlertAction actionWithTitle:full?@"Use widescreen":@"Fit Duo screen" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        [defaults setBool:!full forKey:@"LOPNativeAspect"];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:split?@"Disable Split Portrait":@"Enable Split Portrait" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
        [defaults setBool:!split forKey:@"LOPSplitPortrait"];
        [NSNotificationCenter.defaultCenter postNotificationName:@"LOPLayoutChanged" object:nil];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Portrait layout…" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
        dispatch_async(dispatch_get_main_queue(),^{[self portraitOptions];});
    }]];
    NSString *layout=[defaults boolForKey:@"LOPClassicControls"]?@"Touch controls · Default":@"Touch controls · Krat Combat";
    [a addAction:[UIAlertAction actionWithTitle:layout style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
        dispatch_async(dispatch_get_main_queue(),^{[self touchOptions];});
    }]];
    NSString *cloudTitle=savedBookmark().length?@"iCloud Drive saves…":@"iCloud saves · Off";
    [a addAction:[UIAlertAction actionWithTitle:cloudTitle style:UIAlertActionStyleDefault handler:^(UIAlertAction *action){
        [self showStatus];
    }]];
    [a addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentWhenReady:a];
}
- (void)presentWhenReady:(UIViewController *)vc {
    [self presentWhenReady:vc retries:30];
}
- (void)presentWhenReady:(UIViewController *)vc retries:(NSUInteger)left {
    UIViewController *host=self.window.rootViewController;
    if (!host.view.window || host.presentedViewController || host.isBeingPresented ||
        self.window.windowScene.activationState != UISceneActivationStateForegroundActive) {
        if (!left) { NSLog(@"LOP folder presentation cancelled, another screen is active"); return; }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,100*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
            [self presentWhenReady:vc retries:left-1];
        });
        return;
    }
    vc.popoverPresentationController.sourceView=self;
    vc.popoverPresentationController.sourceRect=self.bounds;
    [host presentViewController:vc animated:YES completion:nil];
}
- (void)pickFolder {
    UIDocumentPickerViewController *picker =
        [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[UTTypeFolder] asCopy:NO];
    picker.allowsMultipleSelection = NO;
    picker.delegate = self;
    NSLog(@"LOP folder opening picker");
    [self presentWhenReady:picker];
}
- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    NSLog(@"LOP folder picker cancelled");
}
- (void)documentPicker:(UIDocumentPickerViewController *)controller didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    // Acquire immediately, while Files still presents the selection.
    LOPFolderGrant *grant=[LOPFolderGrant begin:urls.firstObject];
    self.enabled=NO;
    LOPCloudEnqueue(^{
        NSString *reason=grant ? [grant validateWithExpectedID:LOPExpectedSnapshotID()]
                               : @"Files didn’t return a folder. Select iCloud Drive → Lies of P Sync.";
        if (!reason) reason=storeGrant(grant);
        if (reason) NSLog(@"LOP folder selection rejected %@",reason);
        else LOPCloudCheckNow();
        dispatch_async(dispatch_get_main_queue(),^{
            self.enabled=YES;
            if (!reason) { [self showStatus]; return; }
            UIAlertController *alert=[UIAlertController alertControllerWithTitle:@"Folder not connected"
                message:[reason stringByAppendingString:@"\n\nYour local save and previous settings are unchanged."]
                preferredStyle:UIAlertControllerStyleAlert];
            [alert addAction:[UIAlertAction actionWithTitle:@"Select Folder…" style:UIAlertActionStyleDefault
                handler:^(UIAlertAction *a){ [self pickFolder]; }]];
            [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
            [self presentWhenReady:alert];
        });
    });
}
- (void)checkNow {
    self.enabled=NO;
    LOPCloudEnqueue(^{
        LOPCloudCheckNow();
        dispatch_async(dispatch_get_main_queue(),^{ self.enabled=YES; [self showStatus]; });
    });
}
- (void)showStatus {
    BOOL saved=savedBookmark().length>0;
    NSString *message=saved ? LOPCloudStatus() :
        @"Automatic sync is off. Choose the existing Lies of P Sync folder in iCloud Drive. It contains your Snapshots folder.";
    UIAlertController *sheet=[UIAlertController alertControllerWithTitle:@"iCloud Drive saves"
        message:message preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Select Folder…" style:UIAlertActionStyleDefault
        handler:^(UIAlertAction *a){ [self pickFolder]; }]];
    if (saved) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"Sync Now" style:UIAlertActionStyleDefault
            handler:^(UIAlertAction *a){ [self checkNow]; }]];
        [sheet addAction:[UIAlertAction actionWithTitle:@"Disable" style:UIAlertActionStyleDestructive
            handler:^(UIAlertAction *a){
                LOPCloudEnqueue(^{
                    currentGrant=nil;
                    [NSUserDefaults.standardUserDefaults removeObjectForKey:LOPCloudBookmarkKey];
                    dispatch_async(dispatch_get_main_queue(),^{ [self showStatus]; });
                });
            }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [self presentWhenReady:sheet];
}
@end

void LOPInstallCloud(UIWindow *window) {
    if (!window) return;
    for (UIView *v in window.subviews) if ([v isKindOfClass:LOPCloudButton.class]) return;
    LOPCloudButton *button = [[LOPCloudButton alloc] initWithFrame:CGRectZero];
    button.accessibilityLabel = @"Display and iCloud save settings";
    [button setImage:[UIImage systemImageNamed:@"slider.horizontal.3"] forState:UIControlStateNormal];
    button.tintColor = UIColor.whiteColor;
    button.autoresizingMask = UIViewAutoresizingNone;
    button.backgroundColor = [UIColor colorWithWhite:.04 alpha:.56];
    button.layer.cornerRadius = 12;
    [button addTarget:button action:@selector(showOptions) forControlEvents:UIControlEventTouchUpInside];
    [window addSubview:button];
    button.translatesAutoresizingMaskIntoConstraints = NO;
    button.verticalPosition=[button.centerYAnchor constraintEqualToAnchor:window.centerYAnchor];
    [button updatePosition];
    [NSLayoutConstraint activateConstraints:@[
        [button.widthAnchor constraintEqualToConstant:44],
        [button.heightAnchor constraintEqualToConstant:44],
        button.verticalPosition,
        [button.trailingAnchor constraintEqualToAnchor:window.safeAreaLayoutGuide.trailingAnchor constant:-4]
    ]];
    for (NSString *name in @[@"LOPOpenSync",@"LOPOpenDisplay",@"LOPLayoutChanged",@"LOPVirtualDisplayChanged",
                             UISceneDidActivateNotification,UIDeviceOrientationDidChangeNotification]) {
        [NSNotificationCenter.defaultCenter addObserver:button selector:@selector(panelEvent:) name:name object:nil];
    }
    // One-off opt-in for the interactive setup run. The picker itself
    // still opens only when the player chooses Select Folder.
    if (getenv("LOP_SHOW_SYNC") && !savedBookmark().length) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,2*NSEC_PER_SEC),dispatch_get_main_queue(),^{
            if (button.window.isKeyWindow && !button.window.rootViewController.presentedViewController) {
                NSLog(@"LOP folder presenting setup");
                [button showStatus];
            }
        });
    }
}
