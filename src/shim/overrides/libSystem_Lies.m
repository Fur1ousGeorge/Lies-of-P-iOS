// iOS has no shell. Its system() aborts instead of returning a POSIX error.
// Report the unsupported operation honestly. Never claim a command ran.
#import <errno.h>
#import <stdio.h>
int LOPNoCommandProcessor(const char *command) __asm__("_system");
int LOPNoCommandProcessor(const char *command) {
    if (!command) return 0;
    fprintf(stderr,"LOP cannot launch shell command on iOS (ENOTSUP)\n");
    errno=ENOTSUP;
    return -1;
}

#import <Foundation/Foundation.h>
#import <objc/runtime.h>
// Match the app's file lookup semantics (Redirect and FixCase in libSystem.m).
static IMP oldResource,oldResources;
static BOOL getResource(NSURL *url,SEL cmd,id __autoreleasing *value,NSString *key,NSError **err) {
    if(url.isFileURL && [key isEqualToString:NSURLVolumeSupportsCaseSensitiveNamesKey]){
        if(value)*value=@NO;
        NSLog(@"LOP using case-insensitive virtual paths");
        return YES;
    }
    return ((BOOL(*)(id,SEL,id __autoreleasing *,id,NSError **))oldResource)(url,cmd,value,key,err);
}
static NSDictionary *getResources(NSURL *url,SEL cmd,NSArray *keys,NSError **err) {
    NSDictionary *orig=((id(*)(id,SEL,id,NSError **))oldResources)(url,cmd,keys,err);
    if(orig && url.isFileURL && [keys containsObject:NSURLVolumeSupportsCaseSensitiveNamesKey]) {
        NSMutableDictionary *d=[orig mutableCopy]; d[NSURLVolumeSupportsCaseSensitiveNamesKey]=@NO;
        return d;
    }
    return orig;
}
__attribute__((constructor)) static void VirtualPaths(void) {
    oldResource=method_setImplementation(class_getInstanceMethod(NSURL.class,@selector(getResourceValue:forKey:error:)),(IMP)getResource);
    oldResources=method_setImplementation(class_getInstanceMethod(NSURL.class,@selector(resourceValuesForKeys:error:)),(IMP)getResources);
}
