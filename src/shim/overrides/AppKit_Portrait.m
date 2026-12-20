// A portrait-only center crop of the MetalFX 3D image. Slate draws later.
// Keep this separate from HUD scale and allow a live return to the normal view.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <MetalFX/MetalFX.h>
#import <objc/runtime.h>

extern void LOPSampleScalerBuffer(void *);
extern bool LOPEncodeFraming(void *, void *, void *, void *);
static IMP createScaler, encodeScaler;
static id<MTLComputePipelineState> zoomPSO;
static char scratchKey;
static void encodeZoom(id<MTLFXTemporalScaler> scaler, SEL sel, id<MTLCommandBuffer> cmd) {
    void (*original)(id,SEL,id)=(void *)encodeScaler;
    LOPSampleScalerBuffer((__bridge void *)cmd);
    id<MTLTexture> dst=scaler.outputTexture;
    if (scaler.outputHeight<=scaler.outputWidth || !dst || dst.width>=dst.height ||
        dst.width != scaler.outputWidth || dst.height != scaler.outputHeight || !zoomPSO ||
        (dst.hazardTrackingMode==MTLHazardTrackingModeUntracked && !scaler.fence) ||
        [NSUserDefaults.standardUserDefaults boolForKey:@"LOPWidePortrait"] ||
        !(dst.usage & MTLTextureUsageShaderWrite) || dst.textureType!=MTLTextureType2D) {
        static unsigned count;
        if (scaler.outputHeight>scaler.outputWidth && !__atomic_fetch_add(&count,1,__ATOMIC_RELAXED))
            NSLog(@"LOP zoom bypass %lu x %lu usage %lu hazard %lu fence %d",(unsigned long)dst.width,(unsigned long)dst.height,(unsigned long)dst.usage,(unsigned long)dst.hazardTrackingMode,scaler.fence!=nil);
        original(scaler,sel,cmd); return;
    }
    id<MTLTexture> scratch=objc_getAssociatedObject(scaler,&scratchKey);
    if (!scratch || scratch.width!=dst.width || scratch.height!=dst.height || scratch.pixelFormat!=dst.pixelFormat) {
        MTLTextureDescriptor *td=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:dst.pixelFormat width:dst.width height:dst.height mipmapped:NO];
        td.usage=scaler.outputTextureUsage | MTLTextureUsageShaderRead | MTLTextureUsageShaderWrite;
        td.storageMode=MTLStorageModePrivate;
        scratch=[dst.device newTextureWithDescriptor:td];
        if (!scratch) { original(scaler,sel,cmd); return; }
        objc_setAssociatedObject(scaler,&scratchKey,scratch,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        NSLog(@"LOP portrait scene zoom 1.12 at %lu x %lu",(unsigned long)dst.width,(unsigned long)dst.height);
    }
    if (!cmd.retainedReferences) [cmd addCompletedHandler:^(id<MTLCommandBuffer> b){ (void)scratch; }];
    scaler.outputTexture=scratch;
    original(scaler,sel,cmd);
    scaler.outputTexture=dst;
    if (!LOPEncodeFraming((__bridge void *)scaler,(__bridge void *)cmd,
                          (__bridge void *)zoomPSO,(__bridge void *)scratch)) {
        NSLog(@"LOP failed to open portrait encoder");
    }
}
typedef id (*LOPNewScaler)(id,SEL,id) NS_RETURNS_RETAINED;
static id newScaler(id obj,SEL cmd,id<MTLDevice> gpu) NS_RETURNS_RETAINED;
static id newScaler(id obj,SEL cmd,id<MTLDevice> gpu) {
    id scaler=((LOPNewScaler)createScaler)(obj,cmd,gpu);
    if (!scaler) return nil;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        NSString *source=@"#include <metal_stdlib>\nusing namespace metal;\n"
        @"kernel void portraitScene(texture2d<half,access::sample> scene [[texture(0)]], texture2d<half,access::write> outImage [[texture(1)]],uint2 p [[thread_position_in_grid]]) {"
        @"constexpr sampler s(coord::normalized,address::clamp_to_edge,filter::linear);"
        @"float2 uv=(float2(p)+0.5f)/float2(outImage.get_width(),outImage.get_height());"
        @"outImage.write(scene.sample(s,(uv-0.5f)/1.12f+0.5f),p);}";
        NSError *err=nil;
        id<MTLLibrary> lib=[gpu newLibraryWithSource:source options:nil error:&err];
        id<MTLFunction> fn=[lib newFunctionWithName:@"portraitScene"];
        if(fn) zoomPSO=[gpu newComputePipelineStateWithFunction:fn error:&err];
        Method method=class_getInstanceMethod(object_getClass(scaler),@selector(encodeToCommandBuffer:));
        if (zoomPSO && method) encodeScaler=method_setImplementation(method,(IMP)encodeZoom);
        NSLog(@"LOP portrait framing %@ %@",encodeScaler?@"ready":@"disabled",err?:@"");
    });
    return scaler;
}
__attribute__((constructor)) static void LOPEnablePortrait(void) {
    @autoreleasepool {
        Method m=class_getInstanceMethod(MTLFXTemporalScalerDescriptor.class,@selector(newTemporalScalerWithDevice:));
        if(m) createScaler=method_setImplementation(m,(IMP)newScaler);
    }
}
