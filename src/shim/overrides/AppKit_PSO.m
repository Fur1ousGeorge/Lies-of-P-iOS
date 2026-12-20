// Optional development diagnostics for the five synchronous UE4 Metal PSO methods.
// Build with ARC. All "new" IMPs and their original-function types return at +1.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#import <objc/runtime.h>
#import <stdatomic.h>

typedef id<MTLRenderPipelineState> LOPRenderState;
typedef id<MTLComputePipelineState> LOPComputeState;
typedef NSError *__autoreleasing *LOPError;
typedef MTLAutoreleasedRenderPipelineReflection *LOPRReflection;
typedef MTLAutoreleasedComputePipelineReflection *LOPCReflection;
typedef LOPRenderState (*LOPR)(id, SEL, MTLRenderPipelineDescriptor *, LOPError) NS_RETURNS_RETAINED;
typedef LOPRenderState (*LOPROpts)(id, SEL, MTLRenderPipelineDescriptor *, MTLPipelineOption, LOPRReflection, LOPError) NS_RETURNS_RETAINED;
typedef LOPComputeState (*LOPC)(id, SEL, id<MTLFunction>, LOPError) NS_RETURNS_RETAINED;
typedef LOPComputeState (*LOPCOpts)(id, SEL, id<MTLFunction>, MTLPipelineOption, LOPCReflection, LOPError) NS_RETURNS_RETAINED;
typedef LOPComputeState (*LOPCDesc)(id, SEL, MTLComputePipelineDescriptor *, MTLPipelineOption, LOPCReflection, LOPError) NS_RETURNS_RETAINED;
static IMP originalR, originalROpts, originalC, originalCOpts, originalCDesc;
static _Thread_local unsigned nesting;
typedef struct { atomic_uint passed, failed; } LOPStats;
static LOPStats renderStats, computeStats;

static void reportPSO(SEL sel, BOOL passed, NSError *error,
                      MTLRenderPipelineDescriptor *render, id<MTLFunction> kernel,
                      MTLComputePipelineDescriptor *compute) {
    LOPStats *stats = render ? &renderStats : &computeStats;
    unsigned n = atomic_fetch_add_explicit(passed ? &stats->passed : &stats->failed,
                                           1, memory_order_relaxed) + 1;
    if (passed ? (n > 3 && n % 100) : (n > 12 && n % 100)) return;
    @autoreleasepool {
        NSString *kind = render ? @"render" : @"compute";
        unsigned successes = atomic_load_explicit(&stats->passed, memory_order_relaxed);
        unsigned failures = atomic_load_explicit(&stats->failed, memory_order_relaxed);
        if (n % 100 == 0) {
            NSLog(@"LOP PSO %@ counts ok=%u failed=%u",kind,successes,failures);
            return;
        }
        NSString *info;
        if (render) {
            NSMutableString *formats = [NSMutableString string];
            for (NSUInteger i=0;i<8;i++) {
                MTLPixelFormat fmt = render.colorAttachments[i].pixelFormat;
                if (fmt != MTLPixelFormatInvalid)
                    [formats appendFormat:@"%lu:%lu ",(unsigned long)i,(unsigned long)fmt];
            }
            info = [NSString stringWithFormat:@"label=%@ VS=%@ FS=%@ colors=[%@] depth=%lu stencil=%lu samples=%lu",
                 render.label ?: @"-", render.vertexFunction.name ?: @"-", render.fragmentFunction.name ?: @"-",
                 formats,(unsigned long)render.depthAttachmentPixelFormat,
                 (unsigned long)render.stencilAttachmentPixelFormat,(unsigned long)render.rasterSampleCount];
        } else {
            info = [NSString stringWithFormat:@"label=%@ CS=%@",compute.label ?: @"-",
                    kernel.name ?: compute.computeFunction.name ?: @"-"];
        }
        NSLog(@"LOP PSO %@ %@ ok=%u failed=%u %@ %@ %@", kind, passed ? @"OK" : @"FAIL",
              successes, failures, NSStringFromSelector(sel), info,
              passed ? @"" : (error.description ?: @"Metal returned nil without NSError"));
    }
}

// Metal can implement one overload by calling another. Count the outer call only.
// Request an NSError even if the caller did not, then preserve its output semantics.
#define LOP_CALL(TYPE, RENDER, KERNEL, COMPUTE, CALL) \
    NSError *__autoreleasing detail = nil; \
    ++nesting; \
    TYPE state = (CALL); \
    if (outError) *outError = detail; \
    if (--nesting == 0) reportPSO(sel, state != nil, detail, RENDER, KERNEL, COMPUTE); \
    return state

static LOPRenderState hookR(id obj, SEL sel, MTLRenderPipelineDescriptor *desc,
                            LOPError outError) NS_RETURNS_RETAINED {
    LOP_CALL(LOPRenderState, desc, nil, nil, ((LOPR)originalR)(obj,sel,desc,&detail));
}
static LOPRenderState hookROpts(id obj, SEL sel, MTLRenderPipelineDescriptor *desc,
                   MTLPipelineOption opts, LOPRReflection ref, LOPError outError) NS_RETURNS_RETAINED {
    LOP_CALL(LOPRenderState, desc, nil, nil, ((LOPROpts)originalROpts)(obj,sel,desc,opts,ref,&detail));
}
static LOPComputeState hookC(id obj, SEL sel, id<MTLFunction> fn, LOPError outError) NS_RETURNS_RETAINED {
    LOP_CALL(LOPComputeState, nil, fn, nil, ((LOPC)originalC)(obj,sel,fn,&detail));
}
static LOPComputeState hookCOpts(id obj, SEL sel, id<MTLFunction> fn,
                  MTLPipelineOption opts, LOPCReflection ref, LOPError outError) NS_RETURNS_RETAINED {
    LOP_CALL(LOPComputeState, nil, fn, nil, ((LOPCOpts)originalCOpts)(obj,sel,fn,opts,ref,&detail));
}
static LOPComputeState hookCDesc(id obj, SEL sel, MTLComputePipelineDescriptor *desc,
                  MTLPipelineOption opts, LOPCReflection ref, LOPError outError) NS_RETURNS_RETAINED {
    LOP_CALL(LOPComputeState, nil, nil, desc, ((LOPCDesc)originalCDesc)(obj,sel,desc,opts,ref,&detail));
}
#undef LOP_CALL

static unsigned installPSO(Class cls, SEL sel, IMP hook, IMP *orig) {
    Method method = class_getInstanceMethod(cls,sel);
    if (!method) return 0;
    *orig = method_getImplementation(method);
    // Add an override on the actual device class if the method is inherited.
    if (!class_addMethod(cls,sel,hook,method_getTypeEncoding(method)))
        method_setImplementation(method,hook);
    return 1;
}

__attribute__((constructor)) static void LOPInstallPSODiagnostics(void) {
    @autoreleasepool {
        if ([NSBundle.mainBundle.infoDictionary[@"SHIMNoEarlyMetal"] boolValue]) return;
        id<MTLDevice> gpu = MTLCreateSystemDefaultDevice();
        if (!gpu) return;
        Class cls = object_getClass(gpu);
        unsigned count = installPSO(cls,@selector(newRenderPipelineStateWithDescriptor:error:),(IMP)hookR,&originalR);
        count += installPSO(cls,@selector(newRenderPipelineStateWithDescriptor:options:reflection:error:),(IMP)hookROpts,&originalROpts);
        count += installPSO(cls,@selector(newComputePipelineStateWithFunction:error:),(IMP)hookC,&originalC);
        count += installPSO(cls,@selector(newComputePipelineStateWithFunction:options:reflection:error:),(IMP)hookCOpts,&originalCOpts);
        count += installPSO(cls,@selector(newComputePipelineStateWithDescriptor:options:reflection:error:),(IMP)hookCDesc,&originalCDesc);
        NSLog(@"LOP PSO diagnostics installed %u/5 on %@",count,NSStringFromClass(cls));
    }
}
