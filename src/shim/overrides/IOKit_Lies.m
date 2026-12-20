// UE4's Mac renderer discovers its GPU by enumerating AppleARMIODevice,
// then matching the IOAccelerator child to the Metal device's registry ID.
// iOS supplies the GPU through Metal without exposing this device tree.
// Only the desktop GPU path is virtual. Forward all other registry calls.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <dlfcn.h>
#import <mach/mach.h>
#import <stdatomic.h>
#include <string.h>

typedef mach_port_t LOPPort;
enum { LOPGPUParent=0xfff00100u, LOPGPUChild=0xfff00200u,
       LOPGPUParents=0xfff00300u, LOPGPUChildren=0xfff00400u };
static _Thread_local BOOL parentPending,childPending;
static id<MTLDevice> LOPGPU(void) {
    static id<MTLDevice> device;
    static dispatch_once_t once;
    dispatch_once(&once, ^{device=MTLCreateSystemDefaultDevice();});
    return device;
}
static void *LOPIO(const char *name) {
    static void *io;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        io=dlopen("/System/Library/Frameworks/IOKit.framework/Versions/A/IOKit",RTLD_NOW|RTLD_LOCAL);
        if (!io) io=dlopen("/System/Library/Frameworks/IOKit.framework/IOKit",RTLD_NOW|RTLD_LOCAL);
    });
    return io?dlsym(io,name):NULL;
}
#define FORWARD(function, failure, ...) do { \
    __typeof__(&function) f = (__typeof__(&function))LOPIO(#function); \
    return f && f!=&function ? f(__VA_ARGS__) : (failure); \
} while(0)
CFMutableDictionaryRef IOServiceMatching(const char *name) {
    if (name && !strcmp(name,"AppleARMIODevice") && LOPGPU()) {
        return (__bridge_retained CFMutableDictionaryRef)[@{@"IOProviderClass":@"AppleARMIODevice", @"LOPGPU":@YES} mutableCopy];
    }
    FORWARD(IOServiceMatching,NULL,name);
}
kern_return_t IOServiceGetMatchingServices(LOPPort master, CFDictionaryRef match, LOPPort *out) {
    if (match && CFDictionaryContainsKey(match,CFSTR("LOPGPU"))) {
        CFRelease(match);
        if (!out) return KERN_INVALID_ARGUMENT;
        parentPending=YES;
        *out=LOPGPUParents;
        NSLog(@"LOP GPU enumerating %@, registry ID %llu",LOPGPU().name,(unsigned long long)LOPGPU().registryID);
        return KERN_SUCCESS;
    }
    FORWARD(IOServiceGetMatchingServices,KERN_FAILURE,master,match,out);
}
LOPPort IOIteratorNext(LOPPort iterator) {
    if (iterator==LOPGPUParents) {
        BOOL next=parentPending; parentPending=NO; return next?LOPGPUParent:0;
    }
    if (iterator==LOPGPUChildren) {
        BOOL next=childPending; childPending=NO; return next?LOPGPUChild:0;
    }
    FORWARD(IOIteratorNext,0,iterator);
}
kern_return_t IOObjectRelease(LOPPort object) {
    if (object==LOPGPUParent || object==LOPGPUChild || object==LOPGPUParents || object==LOPGPUChildren)
        return KERN_SUCCESS;
    FORWARD(IOObjectRelease,KERN_FAILURE,object);
}
kern_return_t IORegistryEntryGetChildIterator(LOPPort entry,const char *plane,LOPPort *out) {
    if (entry==LOPGPUParent || entry==LOPGPUChild) {
        if (!out) return KERN_INVALID_ARGUMENT;
        childPending=(entry==LOPGPUParent);
        *out=LOPGPUChildren;
        return KERN_SUCCESS;
    }
    FORWARD(IORegistryEntryGetChildIterator,KERN_FAILURE,entry,plane,out);
}
static NSDictionary *LOPProps(LOPPort p) {
    if (p==LOPGPUParent) return @{@"device_type":[NSData dataWithBytes:"sgx" length:4]};
    uint32_t apple=0x106b;
    NSString *plugin=NSStringFromClass([LOPGPU() class]);
    return @{@"IOMatchCategory":@"IOAccelerator",
             @"CFBundleIdentifier":[NSBundle bundleForClass:[LOPGPU() class]].bundleIdentifier ?: @"com.apple.Metal",
             @"MetalPluginName":plugin, @"model":LOPGPU().name,
             @"vendor-id":[NSData dataWithBytes:&apple length:sizeof(apple)]};
}
kern_return_t IORegistryEntryCreateCFProperties(LOPPort entry,CFMutableDictionaryRef *out,CFAllocatorRef alloc,uint32_t options) {
    if (entry==LOPGPUParent || entry==LOPGPUChild) {
        if (!out) return KERN_INVALID_ARGUMENT;
        *out=(__bridge_retained CFMutableDictionaryRef)[LOPProps(entry) mutableCopy];
        return KERN_SUCCESS;
    }
    FORWARD(IORegistryEntryCreateCFProperties,KERN_FAILURE,entry,out,alloc,options);
}
CFTypeRef IORegistryEntrySearchCFProperty(LOPPort entry,const char *plane,CFStringRef key,CFAllocatorRef alloc,uint32_t options) {
    if (entry==LOPGPUParent || entry==LOPGPUChild) {
        return (__bridge_retained CFTypeRef)LOPProps(entry)[(__bridge NSString *)key];
    }
    FORWARD(IORegistryEntrySearchCFProperty,NULL,entry,plane,key,alloc,options);
}
kern_return_t IORegistryEntryGetRegistryEntryID(LOPPort entry,uint64_t *out) {
    if (entry==LOPGPUParent || entry==LOPGPUChild) {
        if (!out) return KERN_INVALID_ARGUMENT;
        *out=LOPGPU().registryID;
        NSLog(@"LOP GPU supplied %@ to Unreal",LOPGPU().name);
        return KERN_SUCCESS;
    }
    FORWARD(IORegistryEntryGetRegistryEntryID,KERN_FAILURE,entry,out);
}
