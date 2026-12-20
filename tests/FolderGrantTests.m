// xcrun --sdk macosx clang -fobjc-arc -fblocks -Wall -framework Foundation tests/FolderGrantTests.m -o "$TMPDIR/FolderGrantTests" && "$TMPDIR/FolderGrantTests"
#import "../src/shim/overrides/LOPFolderGrant.h"

static unsigned checks;
#define CHECK(expr) do { ++checks; if (!(expr)) [NSException raise:@"FolderGrantTest" format:@"line %d: %s", __LINE__, #expr]; } while (0)
static NSURL *directory(NSURL *parent, NSString *name) {
    NSURL *url = [parent URLByAppendingPathComponent:name isDirectory:YES];
    CHECK([NSFileManager.defaultManager createDirectoryAtURL:url withIntermediateDirectories:YES attributes:nil error:nil]);
    return url;
}
static void seed(NSURL *generation, BOOL placeholders) {
    for (NSString *name in @[@"manifest.json",@"Account_1.sav",@"Account_2.sav",
                             @"SaveData-1_Character_1.sav",@"SaveData-1_Character_2.sav"]) {
        NSString *leaf = placeholders ? [NSString stringWithFormat:@".%@.icloud",name] : name;
        CHECK([[NSData data] writeToURL:[generation URLByAppendingPathComponent:leaf] atomically:YES]);
    }
}
static void accept(NSURL *picked, NSURL *snapshots, NSString *expected) {
    LOPFolderGrant *grant = [LOPFolderGrant begin:picked];
    CHECK(grant.picked == picked && !grant.snapshots);
    NSString *why = [grant validateWithExpectedID:expected];
    if (why) NSLog(@"Unexpected rejection %@",why);
    CHECK(!why && [grant.snapshots.path isEqual:snapshots.path]);
    CHECK([grant validateWithExpectedID:NSUUID.UUID.UUIDString].length && !grant.snapshots);
}
static NSString *reject(NSURL *picked, NSString *expected) {
    LOPFolderGrant *grant = [LOPFolderGrant begin:picked];
    NSString *why = [grant validateWithExpectedID:expected];
    CHECK(why.length && !grant.snapshots);
    return why;
}
static void linkFixture(NSURL *parent, NSString *leaf, NSURL *target) {
    NSURL *link = [parent URLByAppendingPathComponent:leaf isDirectory:NO];
    CHECK([NSFileManager.defaultManager createSymbolicLinkAtURL:link withDestinationURL:target error:nil]);
}
static void exercise(NSURL *root) {
    CHECK(![LOPFolderGrant begin:nil]);
    CHECK(![LOPFolderGrant begin:[NSURL URLWithString:@"https://example.invalid/"]]);
    NSString *sid = @"12345678-1234-4000-8abc-123456789012";
    NSURL *parent = directory(root,@"parent");
    NSURL *game = directory(parent,@"Lies of P Sync");
    NSURL *snap = directory(game,@"Snapshots");
    reject(game,sid);
    reject(game,nil);
    CHECK(![NSFileManager.defaultManager contentsOfDirectoryAtPath:snap.path error:nil].count);
    NSURL *gen = directory(snap,sid);
    reject(game,nil);
    seed(gen,NO);
    for (NSURL *url in @[parent,game,snap]) {
        accept(url,snap,sid);
        accept(url,snap,nil);
    }
    reject(gen,sid); // never walk up to the correct folder
    reject(snap,sid.uppercaseString);
    reject(snap,@"../Snapshots");
    reject(root,sid); // no recursive discovery
    NSURL *renamed = directory(root,@"provider-alias");
    NSURL *aliasSnap = directory(renamed,@"Snapshots");
    seed(directory(aliasSnap,sid),YES);
    accept(renamed,aliasSnap,nil);
    NSURL *duplicate = directory(root,@"duplicate");
    seed(directory(directory(duplicate,@"Snapshots"),NSUUID.UUID.UUIDString),NO);
    reject(duplicate,sid);
    NSURL *missing = [root URLByAppendingPathComponent:@"missing" isDirectory:YES];
    CHECK([reject(missing,nil) containsString:@"NSCocoaErrorDomain"]);
    NSURL *linkedParent = directory(root,@"linked-parent");
    linkFixture(linkedParent,@"Lies of P Sync",game);
    reject(linkedParent,sid);
    NSURL *linkedGame = directory(root,@"linked-game");
    linkFixture(linkedGame,@"Snapshots",snap);
    reject(linkedGame,sid);
    NSURL *linkedSnap = directory(root,@"linked-snapshot");
    linkFixture(linkedSnap,sid,gen);
    reject(linkedSnap,sid);
    linkFixture(aliasSnap,@".DS_Store",gen);
    reject(renamed,sid);
    linkFixture(gen,@"alias",[aliasSnap URLByAppendingPathComponent:sid]);
    reject(game,sid);
}
int main(void) {
    @autoreleasepool {
        NSURL *root = directory([NSURL fileURLWithPath:NSTemporaryDirectory() isDirectory:YES], NSUUID.UUID.UUIDString);
        @try { exercise(root); }
        @finally { CHECK([NSFileManager.defaultManager removeItemAtURL:root error:nil]); }
        printf("FolderGrantTests passed (%u checks)\n",checks);
    }
    return 0;
}
