// Immutable, hash-verified generations. The active save always lives on the phone.
#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>
#import <stdio.h>
#import <sys/attr.h>

static NSArray *LOPNames(void) {
    return @[@"Account_1.sav",@"Account_2.sav",@"SaveData-1_Character_1.sav",@"SaveData-1_Character_2.sav"];
}
static NSURL *child(NSURL *folder, NSString *name) { return [folder URLByAppendingPathComponent:name]; }
static BOOL makeDir(NSURL *folder) {
    return [NSFileManager.defaultManager createDirectoryAtURL:folder withIntermediateDirectories:YES attributes:nil error:nil];
}
static NSString *fileHash(NSData *d) {
    unsigned char digest[CC_SHA256_DIGEST_LENGTH]; CC_SHA256(d.bytes,(CC_LONG)d.length,digest);
    char out[65]; for(int i=0;i<32;i++) snprintf(out+2*i,3,"%02x",digest[i]); return @(out);
}
static NSDictionary *scanSaves(NSURL *folder) {
    NSMutableDictionary *files=[NSMutableDictionary dictionary];
    for (NSString *name in LOPNames()) {
        NSURL *u=child(folder,name);
        NSDictionary *attr=[NSFileManager.defaultManager attributesOfItemAtPath:u.path error:nil];
        if (![attr.fileType isEqual:NSFileTypeRegular] || attr.fileSize<64 || attr.fileSize>64*1024*1024) return nil;
        NSData *d=[NSData dataWithContentsOfURL:u];
        if (d.length!=attr.fileSize || memcmp(d.bytes,"GVAS",4)) return nil;
        files[name]=fileHash(d);
    }
    return files;
}
static NSDictionary *readJSON(NSURL *u) {
    NSData *d=[NSData dataWithContentsOfURL:u];
    if (!d.length || d.length>65536) return nil;
    id x=[NSJSONSerialization JSONObjectWithData:d options:0 error:nil];
    return [x isKindOfClass:NSDictionary.class]?x:nil;
}
static BOOL writeJSON(NSURL *u, NSDictionary *dict) {
    return [[NSJSONSerialization dataWithJSONObject:dict options:0 error:nil] writeToURL:u options:NSDataWritingAtomic error:nil];
}
static BOOL validID(id s) {
    return [s isKindOfClass:NSString.class] && [[NSUUID alloc] initWithUUIDString:s]!=nil;
}
static BOOL validManifest(NSDictionary *m) {
    if (![m[@"version"] isEqual:@1] || !validID(m[@"id"]) ||
        !([m[@"parent"] isEqual:@""] || validID(m[@"parent"])) ||
        ![m[@"files"] isKindOfClass:NSDictionary.class] || [m[@"files"] count]!=4 ||
        ![m[@"created"] isKindOfClass:NSNumber.class] || ![@[@"Duo",@"Mac"] containsObject:m[@"origin"]]) return NO;
    for (NSString *name in LOPNames()) {
        id h=m[@"files"][name];
        if (![h isKindOfClass:NSString.class] || [h length]!=64 ||
           [h rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"0123456789abcdef"].invertedSet].location!=NSNotFound) return NO;
    }
    return YES;
}
static BOOL copySet(NSURL *src,NSURL *dst,NSDictionary *hashes) {
    if (!makeDir(dst)) return NO;
    for(NSString *name in LOPNames()) {
        NSData *d=[NSData dataWithContentsOfURL:child(src,name)];
        if (!d || ![fileHash(d) isEqual:hashes[name]] || ![d writeToURL:child(dst,name) options:NSDataWritingAtomic error:nil]) return NO;
    }
    return [scanSaves(dst) isEqual:hashes];
}
// Called before UE reads its first save. Swap complete directories, preserving local controls.
static BOOL LOPApply(NSURL *save,NSURL *local,NSURL *source,NSDictionary *manifest,NSDictionary *prior) {
    NSFileManager *fm=NSFileManager.defaultManager;
    NSURL *stage=child(local,NSUUID.UUID.UUIDString);
    if (![fm copyItemAtURL:save toURL:stage error:nil] ||
        !copySet(source,stage,manifest[@"files"]) || ![scanSaves(save) isEqual:prior] ||
        renamex_np(save.fileSystemRepresentation,stage.fileSystemRepresentation,RENAME_SWAP)!=0) {
        [fm removeItemAtURL:stage error:nil];
        return NO;
    }
    return writeJSON(child(local,@"state.json"),manifest);
}
// A provider may list ".name.icloud" while the actual file is still remote.
// Request the listed item first, falling back to the logical URL on providers
// that don't accept the placeholder path. Never read a placeholder as data.
static void LOPRequestDownload(NSURL *dir,NSString *name,NSURL *placeholder) {
    NSFileManager *fm=NSFileManager.defaultManager;
    if (!placeholder || ![fm startDownloadingUbiquitousItemAtURL:placeholder error:nil])
        [fm startDownloadingUbiquitousItemAtURL:child(dir,name) error:nil];
}
static NSString *LOPCheckSnapshot(NSURL *dir,BOOL fetchSaves) {
    NSFileManager *fm=NSFileManager.defaultManager;
    if (![[fm attributesOfItemAtPath:dir.path error:nil].fileType isEqual:NSFileTypeDirectory])
        return @"Snapshot directory unavailable. Sync paused.";
    NSArray *items=[fm contentsOfDirectoryAtURL:dir includingPropertiesForKeys:nil options:0 error:nil];
    if (!items) return @"Waiting for the snapshot directory.";
    NSMutableSet *missing=[NSMutableSet setWithArray:LOPNames()];
    [missing addObject:@"manifest.json"];
    NSMutableDictionary *remote=[NSMutableDictionary dictionary];
    for (NSURL *item in items) {
        NSString *name=item.lastPathComponent;
        if ([name isEqual:@".DS_Store"]) continue;
        BOOL stub=[name hasPrefix:@"."] && [name hasSuffix:@".icloud"] && name.length>8;
        if (stub) name=[name substringWithRange:NSMakeRange(1,name.length-8)];
        if (![missing containsObject:name] ||
            ![[fm attributesOfItemAtPath:item.path error:nil].fileType isEqual:NSFileTypeRegular])
            return @"Unexpected or conflicting file in a snapshot. Sync paused.";
        [missing removeObject:name];
        if (stub) remote[name]=item;
    }
    for (NSString *name in missing) LOPRequestDownload(dir,name,nil);
    // Until the manifest arrives this may be the head. Request its stubs
    // together, but don't redownload saves from known historical snapshots.
    BOOL waiting=missing.count>0;
    for (NSString *name in remote) {
        if (!fetchSaves && !remote[@"manifest.json"]) continue;
        LOPRequestDownload(dir,name,remote[name]);
        waiting=YES;
    }
    return waiting ? @"Waiting for iCloud to finish a snapshot." : nil;
}
static NSString *LOPSyncSnapshots(NSURL *save,NSURL *local,NSURL *root,BOOL canImport) {
    NSFileManager *fm=NSFileManager.defaultManager;
    NSDictionary *files=scanSaves(save);
    if (!files || !makeDir(local)) return @"Waiting for a complete local save.";
    NSURL *stateURL=child(local,@"state.json");
    NSDictionary *state=readJSON(stateURL);
    if ([fm fileExistsAtPath:stateURL.path] && !validManifest(state)) return @"Sync paused. The local record needs review.";
    NSURL *pending=child(local,@"pending");
    if (![files isEqual:state[@"files"]]) {
        if (![scanSaves(pending) isEqual:files] && !copySet(save,pending,files)) return @"Waiting for a stable autosave.";
    }
    if (!root) return @"Progress is on this device. Select the sync folder to connect.";
    if (![fm fileExistsAtPath:root.path]) {
        if (state) return @"Waiting for the original Lies of P Sync folder.";
        if (!makeDir(root)) return @"Folder unavailable. Your local save is safe.";
    }
    if (![[fm attributesOfItemAtPath:root.path error:nil].fileType isEqual:NSFileTypeDirectory])
        return @"Snapshots must be a directory. Sync paused.";
    NSArray *dirs=[fm contentsOfDirectoryAtURL:root includingPropertiesForKeys:nil options:0 error:nil];
    if (!dirs) return @"Waiting for iCloud Drive.";
    NSMutableDictionary *all=[NSMutableDictionary dictionary];
    NSMutableSet *heads=[NSMutableSet set];
    NSString *pendingIssue=nil;
    for(NSURL *dir in dirs) {
        NSString *key=dir.lastPathComponent;
        if ([key isEqual:@".DS_Store"]) continue;
        if (!validID(key)) return @"Unexpected item in Snapshots. Sync paused.";
        NSString *issue=LOPCheckSnapshot(dir,NO);
        // Ask for every missing manifest during this pass. Waiting for the
        // next periodic sync after each request can delay a long history.
        if (issue) { pendingIssue=pendingIssue ?: issue; continue; }
        NSURL *path=child(dir,@"manifest.json");
        NSDictionary *m=readJSON(path);
        if (!validManifest(m) || ![key isEqual:m[@"id"]]) {
            [fm startDownloadingUbiquitousItemAtURL:path error:nil];
            return @"Waiting for iCloud to finish a snapshot.";
        }
        all[key]=m; [heads addObject:key];
    }
    if (pendingIssue) return pendingIssue;
    for(NSDictionary *m in all.allValues) [heads removeObject:m[@"parent"]];
    if (all.count && heads.count!=1) return @"Conflicting saves. Both versions are kept. Sync paused.";
    NSString *headID=heads.anyObject;
    NSDictionary *head=headID?all[headID]:nil;
    if (head) {
        NSString *cursor=headID;
        NSUInteger count=0;
        while (cursor.length && all[cursor] && count<=all.count) {count++;cursor=all[cursor][@"parent"];}
        if (cursor.length || count!=all.count) return @"Waiting for complete backup history.";
    }
    if (state && ![state isEqual:all[state[@"id"]]]) return @"Previous backup missing or changed. Sync paused.";
    NSURL *source=head?child(root,headID):nil;
    if (head) {
        NSString *issue=LOPCheckSnapshot(source,YES);
        if (issue) return issue;
    }
    if (head && ![scanSaves(source) isEqual:head[@"files"]]) {
        for (NSString *n in LOPNames()) [fm startDownloadingUbiquitousItemAtURL:child(source,n) error:nil];
        return @"Waiting for verified iCloud files.";
    }
    if ([files isEqual:head[@"files"]]) {
        if (![state isEqual:head] && !writeJSON(stateURL,head)) return @"Could not record sync.";
        return @"Local progress matches the selected folder.";
    }
    if (head && ![state[@"id"] isEqual:headID]) {
        if (![files isEqual:state[@"files"]]) return @"Conflicting saves. Local progress preserved. Sync paused.";
        if (!canImport) {
            NSURL *next=child(local,@"incoming");
            if (!copySet(source,next,head[@"files"]) ||
                !writeJSON(child(next,@"manifest.json"),head)) return @"Waiting for the Mac snapshot.";
            return @"Mac progress ready. Quit and reopen to load it.";
        }
        return LOPApply(save,local,source,head,files)?@"Mac progress restored.":@"Import paused. Check local backups.";
    }
    if (![scanSaves(save) isEqual:files]) return @"Autosave changed. Retrying later.";
    NSString *uid=NSUUID.UUID.UUIDString;
    NSDictionary *m=@{@"version":@1,@"id":uid,@"parent":headID?:@"",@"origin":@"Duo",
                      @"created":@((long long)NSDate.date.timeIntervalSince1970),@"files":files};
    NSURL *dir=child(root,uid);
    if (!copySet(pending,dir,files) || !writeJSON(child(dir,@"manifest.json"),m)) {
        if (![fm fileExistsAtPath:child(dir,@"manifest.json").path]) [fm removeItemAtURL:dir error:nil];
        return @"Upload pending. Local save retained.";
    }
    if (![readJSON(child(dir,@"manifest.json")) isEqual:m])
        return @"Could not verify the published manifest. Local save retained.";
    if (!writeJSON(stateURL,m)) return @"Backup written. Local record pending.";
    return @"Backup verified in the selected folder. iCloud uploads when online.";
}
static __attribute__((unused)) NSString *LOPSyncCore(NSURL *save,NSURL *local,NSURL *cloud,BOOL canImport) {
    return LOPSyncSnapshots(save,local,cloud ? child(cloud,@"Snapshots") : nil,canImport);
}

#ifndef LOP_CLOUD_TEST
#import <UIKit/UIKit.h>
extern NSURL *LOPCloudSnapshots(NSString **failure);
static dispatch_queue_t syncQueue;
static dispatch_source_t pulse;
static NSURL *saves,*privateRoot;
static NSString *const statusKey=@"LOPCloudLastStatus";
static BOOL enabled(void) {
    return [NSUserDefaults.standardUserDefaults dataForKey:@"LOPCloudFolderBookmark.v1"].length>0;
}
NSString *LOPCloudStatus(void) {
    return [NSUserDefaults.standardUserDefaults stringForKey:statusKey] ?: @"Ready to check progress.";
}
static void status(NSString *msg) {
    if (!msg.length) return;
    NSLog(@"LOP sync %@",msg);
    [NSUserDefaults.standardUserDefaults setObject:msg forKey:statusKey];
}
// Serializing folder changes with sync keeps a previous folder's late result
// from becoming the state for a newly selected folder.
void LOPCloudEnqueue(dispatch_block_t work) {
    if (syncQueue) dispatch_async(syncQueue,work);
}
NSString *LOPExpectedSnapshotID(void) {
    NSDictionary *state=readJSON(child(privateRoot,@"state.json"));
    return validManifest(state) ? state[@"id"] : nil;
}
static NSString *uploadStatus(NSURL *root, NSString *result) {
    if (![result hasPrefix:@"Local progress matches"] && ![result hasPrefix:@"Backup verified"]) return result;
    NSString *key=LOPExpectedSnapshotID();
    if (!key.length) return result;
    NSURL *dir=child(root,key);
    BOOL confirmed=YES;
    for (NSString *name in [LOPNames() arrayByAddingObject:@"manifest.json"]) {
        NSURL *file=child(dir,name);
        NSNumber *up=nil;
        NSError *problem=nil;
        [file getResourceValue:&problem forKey:NSURLUbiquitousItemUploadingErrorKey error:nil];
        if (problem) return [NSString stringWithFormat:@"Local save matches the folder. iCloud reported an upload error (%@ %ld).", problem.domain,(long)problem.code];
        if (![file getResourceValue:&up forKey:NSURLUbiquitousItemIsUploadedKey error:nil] || !up.boolValue) confirmed=NO;
    }
    return confirmed ? @"Connected. Progress matches the folder and iCloud confirms the upload."
                     : @"Connected. Progress matches the folder. iCloud upload is not yet confirmed.";
}
static void runCloud(BOOL cold) {
    @autoreleasepool {
        if (!enabled()) return;
        NSString *failure=nil;
        NSURL *root=LOPCloudSnapshots(&failure);
        if (!root) { status(failure ?: @"Folder unavailable. Your progress is saved locally."); return; }
        NSDictionary *before=scanSaves(saves);
        if (!cold) [NSThread sleepForTimeInterval:.45];
        if (!before || ![before isEqual:scanSaves(saves)]) {status(@"Waiting for the autosave to finish.");return;}
        // A selected root must already exist. Never initialize an empty
        // replacement history when the provider temporarily loses access.
        if (![NSFileManager.defaultManager fileExistsAtPath:root.path]) {
            status(@"Snapshots unavailable. Check Files or select Lies of P Sync again.");
            return;
        }
        NSString *result=LOPSyncSnapshots(saves,privateRoot,root,NO);
        status(uploadStatus(root,result));
    }
}
void LOPCloudCheckNow(void) {
    if (!enabled()) return;
    status(@"Checking the selected folder…");
    runCloud(NO);
}
// Never wait on an iCloud download from the main thread. The sync queue stages
// a verified incoming generation. Only this launch handler may swap live files.
static void startSync(void) {
    if (syncQueue) return;
    NSURL *home=[NSURL fileURLWithPath:NSHomeDirectory() isDirectory:YES];
    saves=child(home,@"Library/Application Support/Neowiz/LiesofP/Saved/SaveGames");
    privateRoot=child(home,@"Library/Application Support/LOPSync");
    syncQueue=dispatch_queue_create("local.lop.snapshots",DISPATCH_QUEUE_SERIAL);
    NSLog(@"LOP sync startup enabled=%d",enabled());
    atexit_b(^{
        @autoreleasepool {
            if (!enabled()) return;
            dispatch_semaphore_t flushed=dispatch_semaphore_create(0);
            dispatch_async(syncQueue,^{runCloud(NO);dispatch_semaphore_signal(flushed);});
            dispatch_semaphore_wait(flushed,dispatch_time(DISPATCH_TIME_NOW,2000*NSEC_PER_MSEC));
        }
    });
    if (enabled()) {
        status(@"Checking the latest snapshot…");
        dispatch_semaphore_t ready=dispatch_semaphore_create(0);
        dispatch_async(syncQueue,^{runCloud(YES); dispatch_semaphore_signal(ready);});
        BOOL finished=dispatch_semaphore_wait(ready,dispatch_time(DISPATCH_TIME_NOW,1650*NSEC_PER_MSEC))==0;
        if (!finished) status(@"iCloud is still checking. Local saves remain active.");
        if (finished && [LOPCloudStatus() hasPrefix:@"Mac progress ready."]) {
            NSURL *next=child(privateRoot,@"incoming");
            NSDictionary *manifest=readJSON(child(next,@"manifest.json"));
            NSDictionary *state=readJSON(child(privateRoot,@"state.json"));
            if (validManifest(manifest) && validManifest(state) &&
                [scanSaves(saves) isEqual:state[@"files"]] &&
                [scanSaves(next) isEqual:manifest[@"files"]] &&
                LOPApply(saves,privateRoot,next,manifest,state[@"files"])) status(@"Mac progress restored before startup.");
            else status(@"Import paused. Verify the phone and Mac progress before continuing.");
        }
    }
    pulse=dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER,0,0,syncQueue);
    dispatch_source_set_timer(pulse,dispatch_time(DISPATCH_TIME_NOW,20*NSEC_PER_SEC),90*NSEC_PER_SEC,5*NSEC_PER_SEC);
    dispatch_source_set_event_handler(pulse,^{runCloud(NO);});
    dispatch_resume(pulse);
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidEnterBackgroundNotification object:nil queue:nil usingBlock:^(NSNotification *n){
        if (!enabled()) return;
        UIApplication *app=UIApplication.sharedApplication;
        __block UIBackgroundTaskIdentifier token=UIBackgroundTaskInvalid;
        void (^done)(void)=^{
            if(token!=UIBackgroundTaskInvalid){[app endBackgroundTask:token];token=UIBackgroundTaskInvalid;}
        };
        token=[app beginBackgroundTaskWithName:@"Save progress" expirationHandler:done];
        dispatch_async(syncQueue,^{runCloud(NO);dispatch_async(dispatch_get_main_queue(),done);});
    }];
}
__attribute__((constructor)) static void LOPPrepareSync(void) {
    @autoreleasepool {
        [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidFinishLaunchingNotification object:nil queue:nil usingBlock:^(NSNotification *n){startSync();}];
    }
}
#endif
