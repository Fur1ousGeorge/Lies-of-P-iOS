#pragma once
#import <Foundation/Foundation.h>

// Include this implementation in one translation unit. Keep the grant alive
// through the entire operation, including any use of its snapshots URL.
@interface LOPFolderGrant : NSObject
@property(nonatomic, strong, readonly) NSURL *picked;
@property(nonatomic, readonly) BOOL scoped;
@property(nonatomic, strong, readonly) NSURL *snapshots;
+ (instancetype)begin:(NSURL *)url;
- (NSString *)validateWithExpectedID:(NSString *)expected;
@end

@implementation LOPFolderGrant
+ (instancetype)begin:(NSURL *)url {
    if (!url.isFileURL) return nil;
    LOPFolderGrant *grant = [[self alloc] init];
    grant->_picked = url;
    // Files may have already granted access. Test actual readability below.
    grant->_scoped = [url startAccessingSecurityScopedResource];
    return grant;
}
- (void)dealloc {
    if (_scoped) [_picked stopAccessingSecurityScopedResource];
}

static NSString *LOPGrantFailure(NSError *error) {
    if (!error) return @"Files could not read this folder. Open it in Files and retry.";
    return [NSString stringWithFormat:@"Files could not read this folder (%@ %ld). %@",
            error.domain, (long)error.code, error.localizedDescription];
}
static BOOL LOPGrantID(NSString *name) {
    return [name isKindOfClass:NSString.class] && name.length == 36 &&
        [[NSUUID alloc] initWithUUIDString:name] != nil;
}
// attributesOfItemAtPath inspects the final component without following links.
// Only descend through checked directories, using names from the listing.
static NSString *LOPGrantCheck(NSURL *url, NSString *type) {
    NSError *error = nil;
    NSDictionary *info = [NSFileManager.defaultManager attributesOfItemAtPath:url.path error:&error];
    if (!info) return LOPGrantFailure(error);
    if ([info.fileType isEqual:NSFileTypeSymbolicLink])
        return @"A symbolic link was found. Choose the original sync folder in Files.";
    return [info.fileType isEqual:type] ? nil : @"An unexpected file or folder was found in the sync location.";
}
static NSArray<NSString *> *LOPGrantList(NSURL *url, NSString **failure) {
    *failure = LOPGrantCheck(url, NSFileTypeDirectory);
    if (*failure) return nil;
    __block NSArray *items = nil;
    __block NSError *readError = nil;
    __block NSString *invalid = nil;
    NSError *coordError = nil;
    NSFileCoordinator *coordinator = [[NSFileCoordinator alloc] initWithFilePresenter:nil];
    [coordinator coordinateReadingItemAtURL:url options:NSFileCoordinatorReadingWithoutChanges
        error:&coordError byAccessor:^(NSURL *access) {
            invalid = LOPGrantCheck(access, NSFileTypeDirectory);
            if (!invalid)
                items = [NSFileManager.defaultManager contentsOfDirectoryAtPath:access.path error:&readError];
        }];
    if (!items || coordError) {
        *failure = invalid ?: LOPGrantFailure(coordError ?: readError);
        return nil;
    }
    return items;
}

// Run on a worker queue. Validate metadata only. The sync engine verifies
// manifest contents, hashes and history before using a generation.
- (NSString *)validateWithExpectedID:(NSString *)expected {
    _snapshots = nil;
    if (expected && !LOPGrantID(expected)) return @"The saved snapshot ID is invalid. Sync is paused.";
    NSString *failure = nil;
    NSURL *root = _picked;
    NSArray<NSString *> *items = LOPGrantList(root, &failure);
    if (!items) return failure;
    if (![items containsObject:@"Snapshots"] && [items containsObject:@"Lies of P Sync"]) {
        root = [root URLByAppendingPathComponent:@"Lies of P Sync" isDirectory:YES];
        items = LOPGrantList(root, &failure);
        if (!items) return failure;
        if (![items containsObject:@"Snapshots"]) return @"Open Lies of P Sync in Files and wait for Snapshots to appear.";
    }
    if ([items containsObject:@"Snapshots"]) {
        root = [root URLByAppendingPathComponent:@"Snapshots" isDirectory:YES];
        items = LOPGrantList(root, &failure);
        if (!items) return failure;
    }
    if (expected && ![items containsObject:expected])
        return @"The expected backup is missing. Choose the original Lies of P Sync folder or wait for Files to finish syncing.";

    NSSet *required = [NSSet setWithArray:@[@"manifest.json", @"Account_1.sav", @"Account_2.sav",
        @"SaveData-1_Character_1.sav", @"SaveData-1_Character_2.sav"]];
    BOOL found = NO;
    for (NSString *name in items) {
        if ([name isEqual:@".DS_Store"]) {
            failure = LOPGrantCheck([root URLByAppendingPathComponent:name isDirectory:NO], NSFileTypeRegular);
            if (failure) return failure;
            continue;
        }
        if (!LOPGrantID(name)) return @"Choose Lies of P Sync or its Snapshots folder in Files.";
        NSURL *generation = [root URLByAppendingPathComponent:name isDirectory:YES];
        NSArray<NSString *> *files = LOPGrantList(generation, &failure);
        if (!files) return failure;
        NSMutableSet *visible = [NSMutableSet set];
        for (NSString *leaf in files) {
            NSURL *entry = [generation URLByAppendingPathComponent:leaf isDirectory:NO];
            failure = LOPGrantCheck(entry, NSFileTypeRegular);
            if (failure) return failure;
            // A placeholder is sufficient to recognize the folder. It does
            // not establish that the corresponding bytes are ready to use.
            if ([leaf hasPrefix:@"."] && [leaf hasSuffix:@".icloud"] && leaf.length > 8)
                [visible addObject:[[leaf stringByDeletingPathExtension] substringFromIndex:1]];
            else [visible addObject:leaf];
        }
        if (expected ? [name isEqual:expected] : [required isSubsetOfSet:visible]) found = YES;
    }
    if (!found) return @"No complete Lies of P backup is visible. Open the original sync folder in Files and wait for its contents.";
    _snapshots = root;
    return nil;
}
@end
