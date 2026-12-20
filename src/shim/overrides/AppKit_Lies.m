#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <unistd.h>
void NSAccessibilityPostNotification(id element, NSString *name) {}
void NSAccessibilityPostNotificationWithUserInfo(id element, NSString *name, NSDictionary *info) {}
NSString *NSAccessibilityRoleDescription(NSString *role,NSString *subrole) {return subrole ?: role;}
__attribute__((constructor)) static void LiesStartup(void) {
    @autoreleasepool {
        NSString *docs=[NSHomeDirectory() stringByAppendingPathComponent:@"Documents"];
        NSFileManager *fm=NSFileManager.defaultManager;
        for(NSString *dir in @[@"Saved",@"Content/Paks",@"Content/Movies"])
            [fm createDirectoryAtPath:[docs stringByAppendingPathComponent:dir] withIntermediateDirectories:YES attributes:nil error:nil];
        // Re-installable game content belongs outside the user's device backup.
        // The separate Library save folder keeps its normal backup behavior.
        NSURL *content=[NSURL fileURLWithPath:[docs stringByAppendingPathComponent:@"Content"] isDirectory:YES];
        if (![content setResourceValue:@YES forKey:NSURLIsExcludedFromBackupKey error:nil])
            NSLog(@"Could not mark game content as excluded from device backups.");
    }
}
