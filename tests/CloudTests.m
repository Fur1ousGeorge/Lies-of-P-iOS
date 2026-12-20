// Run from the project root on macOS. No live saves, cloud SDK or device required.
// xcrun --sdk macosx clang -fobjc-arc -fblocks -Wall -framework Foundation tests/CloudTests.m -o "$TMPDIR/CloudTests" && "$TMPDIR/CloudTests"
#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonDigest.h>
#include <stdlib.h>
#include <unistd.h>

static NSString *testHome;
static NSURL *testRoot;
static unsigned checks, passed, failed;
#define CHECK(c) do { ++checks; if (!(c)) [NSException raise:@"CheckFailed" format:@"%s:%d  %s",__FILE__,__LINE__,#c]; } while(0)

// Suppress provider requests even for local-only paths.
static NSMutableArray<NSString *> *downloadRequests;
static BOOL rejectPlaceholder;
@interface NSFileManager (CloudTests)
- (BOOL)testRequestDownload:(NSURL *)url error:(NSError **)error;
@end
@implementation NSFileManager (CloudTests)
- (BOOL)testRequestDownload:(NSURL *)url error:(NSError **)error {
    [downloadRequests addObject:url.path.stringByStandardizingPath];
    return !rejectPlaceholder || ![url.lastPathComponent hasSuffix:@".icloud"];
}
@end
// Simulate a provider accepting a write but failing the first manifest read.
static BOOL failManifestRead;
@interface NSData (CloudTests)
+ (instancetype)testDataWithContentsOfURL:(NSURL *)url;
@end
@implementation NSData (CloudTests)
+ (instancetype)testDataWithContentsOfURL:(NSURL *)url {
    if (failManifestRead && [url.lastPathComponent isEqual:@"manifest.json"]) {
        failManifestRead=NO;
        return nil;
    }
    return [self dataWithContentsOfURL:url];
}
@end
#define dataWithContentsOfURL testDataWithContentsOfURL
#define startDownloadingUbiquitousItemAtURL testRequestDownload
static BOOL failNextSwap;
static int mockSwap(const char *a, const char *b, unsigned flags) {
    if (failNextSwap) { failNextSwap=NO; errno=EIO; return -1; }
    return renamex_np(a,b,flags);
}
#define renamex_np mockSwap
#define LOP_CLOUD_TEST 1
#define NSHomeDirectory() (testHome)
#import "../src/shim/overrides/AppKit_Cloud.m"
#undef renamex_np
#undef NSHomeDirectory
#undef startDownloadingUbiquitousItemAtURL
#undef dataWithContentsOfURL

static NSURL *under(NSURL *dir, NSString *leaf) {
    if (!dir || !leaf.length) [NSException raise:@"PathError" format:@"empty test path"];
    NSURL *p = [dir URLByAppendingPathComponent:leaf];
    if (![p.path.stringByStandardizingPath hasPrefix:[testRoot.path.stringByStandardizingPath stringByAppendingString:@"/"]])
        [NSException raise:@"PathError" format:@"outside test root %@",p];
    return p;
}
static NSURL *fixtureDir(NSURL *dir, NSString *leaf) {
    NSURL *p = under(dir,leaf);
    NSError *e = nil;
    if (![NSFileManager.defaultManager createDirectoryAtURL:p withIntermediateDirectories:YES attributes:nil error:&e])
        [NSException raise:@"FixtureError" format:@"mkdir %@ (%@)",p,e];
    return p;
}
static NSData *fixture(NSString *name, NSUInteger version) {
    // Binary GVAS fixture. Only the tail changes between consecutive revisions.
    NSMutableData *data = [NSMutableData dataWithLength:4096];
    unsigned char *bytes = data.mutableBytes;
    for (NSUInteger i=0; i<data.length; i++) bytes[i] = (unsigned char)(i*131u);
    memcpy(bytes,"GVAS",4);
    memcpy(bytes+32, name.UTF8String, MIN(strlen(name.UTF8String),128));
    memcpy(bytes + data.length - sizeof version, &version, sizeof version);
    return data;
}
static NSString *digestFixture(NSData *d) {
    unsigned char out[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(d.bytes,(CC_LONG)d.length,out);
    NSMutableString *result = [NSMutableString string];
    for (unsigned i=0;i<sizeof out;i++) [result appendFormat:@"%02x",out[i]];
    return result;
}
static void putBytes(NSURL *dir, NSString *leaf, NSData *data) {
    NSURL *p=under(dir,leaf);
    NSError *e=nil;
    if (![data writeToURL:p options:NSDataWritingAtomic error:&e])
        [NSException raise:@"FixtureError" format:@"write %@ (%@)",p,e];
}
static NSData *readBytes(NSURL *dir, NSString *leaf) {
    return [NSData dataWithContentsOfURL:under(dir,leaf)];
}
static void removeFixture(NSURL *dir, NSString *leaf) {
    CHECK([NSFileManager.defaultManager removeItemAtURL:under(dir,leaf) error:NULL]);
}
static NSArray<NSString *> *progressNames(void) {
    return @[@"Account_1.sav",@"Account_2.sav",@"SaveData-1_Character_1.sav",@"SaveData-1_Character_2.sav"];
}
static void seed(NSURL *dir, NSUInteger version) {
    for (NSString *leaf in progressNames()) putBytes(dir,leaf,fixture(leaf,version));
}
static void expectVersion(NSURL *dir, NSUInteger version) {
    for (NSString *leaf in progressNames()) CHECK([readBytes(dir,leaf) isEqual:fixture(leaf,version)]);
}
static NSDictionary *hashes(NSURL *dir) {
    NSMutableDictionary *d=[NSMutableDictionary dictionary];
    for (NSString *leaf in progressNames()) {
        NSData *data=readBytes(dir,leaf);
        CHECK(data!=nil);
        d[leaf]=digestFixture(data);
    }
    return d;
}
static NSArray<NSString *> *snapshots(NSURL *cloud) {
    return [NSFileManager.defaultManager contentsOfDirectoryAtPath:under(cloud,@"Snapshots").path error:NULL] ?: @[];
}
static NSURL *snapshot(NSURL *cloud, NSString *sid) {
    return under(under(cloud,@"Snapshots"),sid);
}
static NSDictionary *manifestForTest(NSURL *dir) {
    NSData *data=readBytes(dir,@"manifest.json");
    CHECK(data!=nil);
    NSDictionary *m=[NSJSONSerialization JSONObjectWithData:data options:0 error:NULL];
    CHECK([m isKindOfClass:NSDictionary.class]);
    return m;
}
static void publishManifest(NSURL *dir, NSDictionary *m) {
    putBytes(dir,@"manifest.json",[NSJSONSerialization dataWithJSONObject:m options:0 error:NULL]);
}
static NSURL *remote(NSURL *cloud, NSString *parent, NSUInteger v) {
    NSString *sid=NSUUID.UUID.UUIDString.lowercaseString;
    NSURL *dir=fixtureDir(fixtureDir(cloud,@"Snapshots"),sid);
    seed(dir,v);
    publishManifest(dir,@{@"version":@1,@"id":sid,@"origin":@"Mac",@"parent":parent ?: @"",
                          @"created":@(NSDate.date.timeIntervalSince1970),@"files":hashes(dir)});
    return dir;
}
static NSString *bootstrap(NSURL *save,NSURL *state,NSURL *cloud) {
    seed(save,1);
    LOPSyncCore(save,state,cloud,YES);
    CHECK(snapshots(cloud).count==1);
    NSString *sid=snapshots(cloud).firstObject;
    NSURL *dir=snapshot(cloud,sid);
    NSDictionary *m=manifestForTest(dir);
    CHECK([[NSUUID alloc] initWithUUIDString:sid]!=nil);
    CHECK([m[@"id"] isEqual:sid] && [m[@"parent"] isEqual:@""]);
    CHECK([m[@"version"] isEqual:@1] && [m[@"origin"] isEqual:@"Duo"]);
    CHECK([m[@"created"] isKindOfClass:NSNumber.class]);
    CHECK([m[@"files"] isEqual:hashes(save)]);
    expectVersion(dir,1);
    return sid;
}
typedef void (^CaseBlock)(NSURL *save,NSURL *state,NSURL *cloud);
static void runCase(NSString *name, CaseBlock body) {
    @autoreleasepool {
        @try {
            failNextSwap=NO;
            downloadRequests=[NSMutableArray array];
            rejectPlaceholder=failManifestRead=NO;
            NSURL *home=fixtureDir(testRoot,NSUUID.UUID.UUIDString);
            testHome=home.path;
            body(fixtureDir(home,@"SaveGames"),fixtureDir(home,@"Sync state"),fixtureDir(home,@"Mock cloud"));
            printf("PASS  %s\n", name.UTF8String);
            ++passed;
        } @catch (NSException *e) {
            ++failed;
            fprintf(stderr,"FAIL  %s  %s\n",name.UTF8String,e.description.UTF8String);
        }
    }
}

static void exercise(void) {
    runCase(@"initial upload, scope and idempotence",^(NSURL *save,NSURL *state,NSURL *cloud){
        putBytes(save,@"OptionSlot.sav",fixture(@"settings",0));
        putBytes(save,@"steam_autocloud.vdf",fixture(@"metadata",7));
        NSString *sid=bootstrap(save,state,cloud);
        NSURL *dir=snapshot(cloud,sid);
        CHECK(!readBytes(dir,@"OptionSlot.sav") && !readBytes(dir,@"steam_autocloud.vdf"));
        putBytes(save,@"OptionSlot.sav",fixture(@"settings",1));
        LOPSyncCore(save,state,cloud,YES);
        LOPSyncCore(save,state,cloud,NO);
        CHECK(snapshots(cloud).count==1 && [snapshots(cloud).firstObject isEqual:sid]);
        expectVersion(save,1);
    });
    runCase(@"local single-file change creates one immutable child",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSString *sid=bootstrap(save,state,cloud);
        NSString *leaf=progressNames().lastObject;
        putBytes(save,leaf,fixture(leaf,2));
        LOPSyncCore(save,state,cloud,NO);
        CHECK(snapshots(cloud).count==2);
        expectVersion(snapshot(cloud,sid),1);
        for (NSString *other in snapshots(cloud)) if (![other isEqual:sid]) {
            NSURL *dir=snapshot(cloud,other);
            CHECK([manifestForTest(dir)[@"parent"] isEqual:sid]);
            CHECK([hashes(save) isEqual:hashes(dir)]);
        }
        LOPSyncCore(save,state,cloud,YES);
        CHECK(snapshots(cloud).count==2);
    });
    runCase(@"remote edit waits for cold launch and preserves local options",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSString *sid=bootstrap(save,state,cloud);
        putBytes(save,@"OptionSlot.sav",fixture(@"settings",1));
        NSURL *r=remote(cloud,sid,2);
        LOPSyncCore(save,state,cloud,NO);
        expectVersion(save,1);
        CHECK(snapshots(cloud).count==2);
        LOPSyncCore(save,state,cloud,YES);
        expectVersion(save,2);
        CHECK([readBytes(save,@"OptionSlot.sav") isEqual:fixture(@"settings",1)]);
        seed(save,3);
        LOPSyncCore(save,state,cloud,NO);
        CHECK(snapshots(cloud).count==3);
        for (NSString *other in snapshots(cloud)) if (![other isEqual:sid] && ![other isEqual:r.lastPathComponent])
            CHECK([manifestForTest(snapshot(cloud,other))[@"parent"] isEqual:r.lastPathComponent]);
    });
    runCase(@"two remote generations follow lineage",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSString *sid=bootstrap(save,state,cloud);
        NSURL *middle=remote(cloud,sid,2);
        remote(cloud,middle.lastPathComponent,3);
        LOPSyncCore(save,state,cloud,YES);
        expectVersion(save,3);
        CHECK(snapshots(cloud).count==3);
    });
    runCase(@"offline local changes survive reconnect",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSString *sid=bootstrap(save,state,cloud);
        seed(save,2);
        LOPSyncCore(save,state,nil,YES);
        expectVersion(save,2);
        expectVersion(snapshot(cloud,sid),1);
        LOPSyncCore(save,state,cloud,YES);
        CHECK(snapshots(cloud).count==2);
        expectVersion(save,2);
    });
    runCase(@"both edited, neither overwritten",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSString *sid=bootstrap(save,state,cloud);
        NSURL *peer=remote(cloud,sid,2);
        seed(save,3);
        LOPSyncCore(save,state,cloud,NO);
        LOPSyncCore(save,state,cloud,YES);
        expectVersion(save,3);
        expectVersion(peer,2);
        CHECK(snapshots(cloud).count==2);
    });
    runCase(@"two cloud branches cannot be selected by timestamp",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSString *sid=bootstrap(save,state,cloud);
        remote(cloud,sid,2);
        remote(cloud,sid,3);
        LOPSyncCore(save,state,cloud,YES);
        expectVersion(save,1);
        CHECK(snapshots(cloud).count==3);
    });
    runCase(@"wrong cloud folder cannot replace known state",^(NSURL *save,NSURL *state,NSURL *cloud){
        bootstrap(save,state,cloud);
        NSURL *other=fixtureDir(state.URLByDeletingLastPathComponent,@"Second folder");
        remote(other,@"",9);
        LOPSyncCore(save,state,other,YES);
        expectVersion(save,1);
        CHECK(snapshots(other).count==1);
    });
    runCase(@"missing cloud head is not a first upload",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSString *sid=bootstrap(save,state,cloud);
        removeFixture(under(cloud,@"Snapshots"),sid);
        seed(save,2);
        LOPSyncCore(save,state,cloud,YES);
        expectVersion(save,2);
        CHECK(snapshots(cloud).count==0);
    });
    runCase(@"truncated local save is not published",^(NSURL *save,NSURL *state,NSURL *cloud){
        seed(save,1);
        putBytes(save,progressNames()[0],[fixture(@"short",1) subdataWithRange:NSMakeRange(0,63)]);
        LOPSyncCore(save,state,cloud,YES);
        CHECK(snapshots(cloud).count==0);
        CHECK(readBytes(save,progressNames()[0]).length==63);
    });
    runCase(@"bad local magic is not published",^(NSURL *save,NSURL *state,NSURL *cloud){
        seed(save,1);
        putBytes(save,progressNames()[2],[NSMutableData dataWithLength:512]);
        LOPSyncCore(save,state,cloud,YES);
        CHECK(snapshots(cloud).count==0);
    });
    runCase(@"one missing local file cannot replace a complete generation",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSString *sid=bootstrap(save,state,cloud);
        removeFixture(save,progressNames()[1]);
        LOPSyncCore(save,state,cloud,NO);
        expectVersion(snapshot(cloud,sid),1);
        CHECK(snapshots(cloud).count==1);
    });
    runCase(@"hash mismatch blocks import and recovers after upload completes",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSString *sid=bootstrap(save,state,cloud);
        NSURL *peer=remote(cloud,sid,2);
        NSString *leaf=progressNames()[2];
        putBytes(peer,leaf,fixture(leaf,3));
        LOPSyncCore(save,state,cloud,YES);
        expectVersion(save,1);
        CHECK([readBytes(peer,leaf) isEqual:fixture(leaf,3)]);
        putBytes(peer,leaf,fixture(leaf,2));
        LOPSyncCore(save,state,cloud,YES);
        expectVersion(save,2);
    });
    runCase(@"missing remote file cannot trigger partial import",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSURL *peer=remote(cloud,bootstrap(save,state,cloud),2);
        removeFixture(peer,progressNames().lastObject);
        LOPSyncCore(save,state,cloud,YES);
        expectVersion(save,1);
        CHECK(snapshots(cloud).count==2);
    });
    runCase(@"incomplete cloud generation blocks upload",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSURL *peer=remote(cloud,bootstrap(save,state,cloud),2);
        removeFixture(peer,@"manifest.json");
        seed(save,3);
        LOPSyncCore(save,state,cloud,YES);
        expectVersion(save,3);
        CHECK(snapshots(cloud).count==2);
    });
    runCase(@"malformed manifest cannot advance local state",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSURL *peer=remote(cloud,bootstrap(save,state,cloud),2);
        putBytes(peer,@"manifest.json",[@"{" dataUsingEncoding:NSUTF8StringEncoding]);
        LOPSyncCore(save,state,cloud,YES);
        expectVersion(save,1);
        CHECK(snapshots(cloud).count==2);
    });
    runCase(@"manifest id must match its directory",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSURL *peer=remote(cloud,bootstrap(save,state,cloud),2);
        NSMutableDictionary *m=[manifestForTest(peer) mutableCopy];
        m[@"id"]=NSUUID.UUID.UUIDString;
        publishManifest(peer,m);
        LOPSyncCore(save,state,cloud,YES);
        expectVersion(save,1);
    });
    runCase(@"matching hashes do not excuse an invalid remote GVAS header",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSURL *peer=remote(cloud,bootstrap(save,state,cloud),2);
        putBytes(peer,progressNames()[0],[NSMutableData dataWithLength:512]);
        NSMutableDictionary *m=[manifestForTest(peer) mutableCopy];
        m[@"files"]=hashes(peer);
        publishManifest(peer,m);
        LOPSyncCore(save,state,cloud,YES);
        expectVersion(save,1);
    });
    runCase(@"equal first pairing records state without duplicating cloud content",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSURL *peer=remote(cloud,@"",1);
        seed(save,1);
        LOPSyncCore(save,state,cloud,YES);
        CHECK(snapshots(cloud).count==1);
        CHECK([readBytes(state,@"state.json") length]>0);
        remote(cloud,peer.lastPathComponent,2);
        LOPSyncCore(save,state,cloud,YES);
        expectVersion(save,2);
    });
    runCase(@"unrelated first pairing never overwrites either version",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSURL *peer=remote(cloud,@"",2);
        seed(save,1);
        LOPSyncCore(save,state,cloud,YES);
        expectVersion(save,1);
        expectVersion(peer,2);
        CHECK(!readBytes(state,@"state.json") && snapshots(cloud).count==1);
    });
    runCase(@"partial or corrupted local state blocks import",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSString *sid=bootstrap(save,state,cloud);
        remote(cloud,sid,2);
        NSData *bad=[@"[" dataUsingEncoding:NSUTF8StringEncoding];
        putBytes(state,@"state.json",bad);
        LOPSyncCore(save,state,cloud,YES);
        expectVersion(save,1);
        CHECK([readBytes(state,@"state.json") isEqual:bad]);
        CHECK(snapshots(cloud).count==2);
    });
    runCase(@"incomplete ancestry cannot be accepted",^(NSURL *save,NSURL *state,NSURL *cloud){
        seed(save,1);
        remote(cloud,NSUUID.UUID.UUIDString,1);
        LOPSyncCore(save,state,cloud,YES);
        CHECK(!readBytes(state,@"state.json"));
        expectVersion(save,1);
    });
    runCase(@"cyclic ancestry is refused even if files match",^(NSURL *save,NSURL *state,NSURL *cloud){
        seed(save,1);
        NSURL *r=remote(cloud,@"",1);
        NSMutableDictionary *m=[manifestForTest(r) mutableCopy];
        m[@"parent"]=r.lastPathComponent;
        publishManifest(r,m);
        LOPSyncCore(save,state,cloud,YES);
        CHECK(!readBytes(state,@"state.json"));
        expectVersion(save,1);
    });
    runCase(@"a rewritten base manifest cannot authorize a later import",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSString *sid=bootstrap(save,state,cloud);
        NSURL *r=snapshot(cloud,sid);
        NSMutableDictionary *m=[manifestForTest(r) mutableCopy];
        m[@"origin"]=@"Mac";
        publishManifest(r,m);
        remote(cloud,sid,2);
        LOPSyncCore(save,state,cloud,YES);
        expectVersion(save,1);
        CHECK(snapshots(cloud).count==2);
    });
    runCase(@"deferred import followed by local progress becomes a conflict",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSString *sid=bootstrap(save,state,cloud);
        NSURL *r=remote(cloud,sid,2);
        NSData *old=readBytes(state,@"state.json");
        LOPSyncCore(save,state,cloud,NO);
        expectVersion(under(state,@"incoming"),2);
        expectVersion(save,1);
        seed(save,3);
        LOPSyncCore(save,state,cloud,YES);
        expectVersion(save,3);
        expectVersion(r,2);
        CHECK([readBytes(state,@"state.json") isEqual:old]);
        CHECK(snapshots(cloud).count==2);
    });
    runCase(@"successful import keeps prior local directory and private options",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSString *sid=bootstrap(save,state,cloud);
        NSData *opts=fixture(@"settings",9);
        putBytes(save,@"OptionSlot.sav",opts);
        NSURL *peer=remote(cloud,sid,2);
        putBytes(peer,@"OptionSlot.sav",fixture(@"settings",2));
        CHECK([LOPSyncCore(save,state,cloud,YES) containsString:@"paused"]);
        expectVersion(save,1);
        CHECK([readBytes(save,@"OptionSlot.sav") isEqual:opts]);
        removeFixture(peer,@"OptionSlot.sav");
        LOPSyncCore(save,state,cloud,YES);
        expectVersion(save,2);
        CHECK([readBytes(save,@"OptionSlot.sav") isEqual:opts]);
        NSUInteger backups=0;
        for (NSURL *dir in [NSFileManager.defaultManager contentsOfDirectoryAtURL:state includingPropertiesForKeys:nil options:0 error:NULL]) {
            if (![[NSUUID alloc] initWithUUIDString:dir.lastPathComponent]) continue;
            expectVersion(dir,1);
            CHECK([readBytes(dir,@"OptionSlot.sav") isEqual:opts]);
            ++backups;
        }
        CHECK(backups==1);
    });
    runCase(@"direct Snapshots selection uses that directory as the root",^(NSURL *save,NSURL *state,NSURL *cloud){
        seed(save,1);
        NSURL *root=fixtureDir(cloud,@"Snapshots");
        LOPSyncSnapshots(save,state,root,NO);
        CHECK(snapshots(cloud).count==1);
        NSString *sid=snapshots(cloud).firstObject;
        CHECK([manifestForTest(snapshot(cloud,sid))[@"id"] isEqual:sid]);
        remote(cloud,sid,2);
        CHECK([LOPSyncSnapshots(save,state,root,NO) hasPrefix:@"Mac progress ready."]);
        expectVersion(save,1);
        expectVersion(under(state,@"incoming"),2);
        LOPSyncSnapshots(save,state,root,YES);
        expectVersion(save,2);
    });
    runCase(@"manifest and save placeholders defer import until download",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSURL *peer=remote(cloud,bootstrap(save,state,cloud),2);
        NSData *old=readBytes(state,@"state.json");
        NSArray *names=[progressNames() arrayByAddingObject:@"manifest.json"];
        for (NSString *name in names) {
            NSString *stub=[NSString stringWithFormat:@".%@.icloud",name];
            CHECK([NSFileManager.defaultManager moveItemAtURL:under(peer,name) toURL:under(peer,stub) error:NULL]);
        }
        CHECK([LOPSyncCore(save,state,cloud,YES) hasPrefix:@"Waiting"]);
        expectVersion(save,1);
        CHECK([readBytes(state,@"state.json") isEqual:old]);
        CHECK(downloadRequests.count==5);
        for (NSString *name in names) {
            NSString *stub=[NSString stringWithFormat:@".%@.icloud",name];
            CHECK([downloadRequests containsObject:under(peer,stub).path.stringByStandardizingPath]);
            CHECK([NSFileManager.defaultManager moveItemAtURL:under(peer,stub) toURL:under(peer,name) error:NULL]);
        }
        LOPSyncCore(save,state,cloud,YES);
        expectVersion(save,2);
    });
    runCase(@"logical save URL requested if placeholder URL fails",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSURL *peer=remote(cloud,bootstrap(save,state,cloud),2);
        NSURL *file=under(peer,@"Account_1.sav"), *stub=under(peer,@".Account_1.sav.icloud");
        CHECK([NSFileManager.defaultManager moveItemAtURL:file toURL:stub error:NULL]);
        rejectPlaceholder=YES;
        CHECK([LOPSyncCore(save,state,cloud,YES) hasPrefix:@"Waiting"]);
        CHECK(downloadRequests.count==2);
        CHECK([downloadRequests[0] isEqual:stub.path.stringByStandardizingPath]);
        CHECK([downloadRequests[1] isEqual:file.path.stringByStandardizingPath]);
        expectVersion(save,1);
    });
    runCase(@"all missing manifests are requested in one pass",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSURL *base=snapshot(cloud,bootstrap(save,state,cloud));
        NSURL *peer=remote(cloud,base.lastPathComponent,2);
        for (NSURL *dir in @[base,peer]) {
            CHECK([NSFileManager.defaultManager moveItemAtURL:under(dir,@"manifest.json")
                toURL:under(dir,@".manifest.json.icloud") error:NULL]);
        }
        CHECK([LOPSyncCore(save,state,cloud,YES) hasPrefix:@"Waiting"]);
        CHECK(downloadRequests.count==2);
        for (NSURL *dir in @[base,peer]) {
            CHECK([downloadRequests containsObject:under(dir,@".manifest.json.icloud").path.stringByStandardizingPath]);
        }
        expectVersion(save,1);
    });
    runCase(@"conflicting sibling, duplicate placeholder or directory pauses sync",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSURL *base=snapshot(cloud,bootstrap(save,state,cloud));
        NSURL *peer=remote(cloud,base.lastPathComponent,2);
        putBytes(base,@"Account_1 (conflicted copy).sav",fixture(@"conflict",3));
        CHECK([LOPSyncCore(save,state,cloud,YES) containsString:@"paused"]);
        expectVersion(save,1);
        removeFixture(base,@"Account_1 (conflicted copy).sav");
        putBytes(peer,@".manifest.json.icloud",[NSData data]);
        CHECK([LOPSyncCore(save,state,cloud,YES) containsString:@"paused"]);
        removeFixture(peer,@".manifest.json.icloud");
        removeFixture(peer,@"Account_1.sav");
        fixtureDir(peer,@"Account_1.sav");
        CHECK([LOPSyncCore(save,state,cloud,YES) containsString:@"paused"]);
        expectVersion(save,1);
        CHECK(downloadRequests.count==0);
    });
    runCase(@"failed publication readback never advances state and retries safely",^(NSURL *save,NSURL *state,NSURL *cloud){
        seed(save,1);
        failManifestRead=YES;
        CHECK([LOPSyncCore(save,state,cloud,NO) containsString:@"verify"]);
        CHECK(!failManifestRead && !readBytes(state,@"state.json"));
        CHECK(snapshots(cloud).count==1);
        LOPSyncCore(save,state,cloud,NO);
        CHECK(readBytes(state,@"state.json").length>0 && snapshots(cloud).count==1);
        expectVersion(save,1);
    });
    runCase(@"offline queue publishes the most recent complete revision",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSString *sid=bootstrap(save,state,cloud);
        seed(save,2);
        LOPSyncCore(save,state,nil,NO);
        expectVersion(under(state,@"pending"),2);
        seed(save,3);
        LOPSyncCore(save,state,nil,NO);
        expectVersion(under(state,@"pending"),3);
        LOPSyncCore(save,state,cloud,NO);
        CHECK(snapshots(cloud).count==2);
        for (NSString *s in snapshots(cloud)) if (![s isEqual:sid]) expectVersion(snapshot(cloud,s),3);
    });
    runCase(@"failed directory swap preserves original progress and retries",^(NSURL *save,NSURL *state,NSURL *cloud){
        NSString *sid=bootstrap(save,state,cloud);
        NSData *old=readBytes(state,@"state.json");
        NSURL *peer=remote(cloud,sid,2);
        failNextSwap=YES;
        LOPSyncCore(save,state,cloud,YES);
        CHECK(!failNextSwap);
        expectVersion(save,1);
        expectVersion(peer,2);
        CHECK([readBytes(state,@"state.json") isEqual:old]);
        LOPSyncCore(save,state,cloud,YES);
        expectVersion(save,2);
        CHECK(snapshots(cloud).count==2);
    });
}
int main(void) {
    @autoreleasepool {
        char *pattern=strdup([NSTemporaryDirectory() stringByAppendingPathComponent:@"LiesCloudTests.XXXXXX"].fileSystemRepresentation);
        if (!pattern || !mkdtemp(pattern)) { perror("mkdtemp"); free(pattern); return 2; }
        testRoot=[NSURL fileURLWithPath:@(pattern) isDirectory:YES];
        free(pattern);
        @try {
            exercise();
        } @finally {
            NSError *error=nil;
            if (![NSFileManager.defaultManager removeItemAtURL:testRoot error:&error]) {
                fprintf(stderr,"Fixture cleanup failed (%s)\n",error.description.UTF8String);
                ++failed;
            }
        }
        printf("%u passed, %u failed, %u checks\n",passed,failed,checks);
        return failed ? 1 : 0;
    }
}
