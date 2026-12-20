// Desktop selectors referenced by UE4's mtlpp. Bridge Mac methods to the
// concrete objects created by the current device. Shared buffers are coherent.
#import <Metal/Metal.h>
#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <objc/message.h>

static void LOPAddIfAbsent(id obj, NSString *name, IMP fn, const char *types) {
    if (!obj) return;
    Class cls = object_getClass(obj);
    SEL sel = NSSelectorFromString(name);
    if ([name hasPrefix:@"synchronize"]) class_replaceMethod(cls,sel,fn,types);
    else if (!class_getInstanceMethod(cls, sel)) class_addMethod(cls, sel, fn, types);
}
static void LOPDidModify(id obj, SEL cmd, NSRange range) { static int n; if (!__atomic_fetch_add(&n,1,__ATOMIC_RELAXED)) NSLog(@"LOP didModifyRange handled for %@",NSStringFromClass([obj class])); }
static void LOPSync(id obj, SEL cmd, id resource) {}
static void LOPSyncSlice(id obj, SEL cmd, id tex, NSUInteger slice, NSUInteger level) {}
static BOOL LOPNo(id obj, SEL cmd) { return NO; }
static void LOPBarrier(id obj, SEL cmd) {
    ((void(*)(id,SEL,NSUInteger,NSUInteger,NSUInteger))objc_msgSend)(obj,
        NSSelectorFromString(@"memoryBarrierWithScope:afterStages:beforeStages:"),
        MTLBarrierScopeTextures, MTLRenderStageFragment, MTLRenderStageFragment);
}
static void LOPRenderSelector(id<MTLRenderCommandEncoder> encoder) {
    if ([encoder respondsToSelector:NSSelectorFromString(@"memoryBarrierWithScope:afterStages:beforeStages:")])
        LOPAddIfAbsent(encoder, @"textureBarrier", (IMP)LOPBarrier, "v@:");
    [encoder endEncoding];
}
__attribute__((constructor)) static void LOPMetalSelectors(void) {
    @autoreleasepool {
        if ([NSBundle.mainBundle.infoDictionary[@"SHIMNoEarlyMetal"] boolValue]) return;
        id<MTLDevice> gpu = MTLCreateSystemDefaultDevice();
        if (!gpu) return;
        for (NSString *name in @[@"isDepth24Stencil8PixelFormatSupported", @"depth24Stencil8PixelFormatSupported", @"isHeadless", @"isLowPower", @"isRemovable"])
            LOPAddIfAbsent(gpu,name,(IMP)LOPNo,"B@:");
        id<MTLBuffer> buffer = [gpu newBufferWithLength:1024 options:MTLResourceStorageModeShared];
        if (buffer) {
            SEL s = NSSelectorFromString(@"didModifyRange:");
            Class cls = object_getClass(buffer);
            // mtlpp can cache the implementation on MTLBuffer's concrete base.
            Method m = class_getInstanceMethod(cls,s);
            if (m) method_setImplementation(m,(IMP)LOPDidModify);
            else class_addMethod(cls,s,(IMP)LOPDidModify,"v@:{_NSRange=QQ}");
            NSLog(@"LOP coherent buffer adapter %@", NSStringFromClass(cls));
        }
        id<MTLCommandQueue> queue = [gpu newCommandQueue];
        id<MTLCommandBuffer> probe = [queue commandBuffer];
        id<MTLBlitCommandEncoder> blit = [probe blitCommandEncoder];
        class_replaceMethod(object_getClass(blit), NSSelectorFromString(@"synchronizeResource:"), (IMP)LOPSync, "v@:@");
        class_replaceMethod(object_getClass(blit), NSSelectorFromString(@"synchronizeTexture:slice:level:"), (IMP)LOPSyncSlice, "v@:@QQ");
        [blit endEncoding];
        MTLTextureDescriptor *td = [MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatBGRA8Unorm width:8 height:8 mipmapped:NO];
        td.storageMode = MTLStorageModePrivate;
        td.usage = MTLTextureUsageRenderTarget;
        id<MTLTexture> target = [gpu newTextureWithDescriptor:td];
        if (target) {
            MTLRenderPassDescriptor *pass = [MTLRenderPassDescriptor renderPassDescriptor];
            pass.colorAttachments[0].texture = target;
            pass.colorAttachments[0].loadAction = MTLLoadActionDontCare;
            pass.colorAttachments[0].storeAction = MTLStoreActionDontCare;
            LOPRenderSelector([probe renderCommandEncoderWithDescriptor:pass]);
            id<MTLParallelRenderCommandEncoder> parallel = [probe parallelRenderCommandEncoderWithDescriptor:pass];
            LOPRenderSelector([parallel renderCommandEncoder]);
            [parallel endEncoding];
        }
        [probe commit];
    }
}
