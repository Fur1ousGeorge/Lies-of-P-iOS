// Real Metal uploads, framing, and readback, with only the temporal scaler mocked.
#import <Foundation/Foundation.h>
#import <Metal/Metal.h>
#include <math.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>

extern bool LOPEncodeFraming(void *, void *, void *, void *);
extern void LOPSampleScalerBuffer(void *);

@interface TestScaler : NSObject
@property(nonatomic,strong) id<MTLTexture> outputTexture;
@property(nonatomic,strong) id<MTLFence> fence;
@end
@implementation TestScaler
@end

// Match UE's 0x5c (RG11B10Float). Pin all channels to exponent 14 so
// mantissas are linear in value. Blue detects subpixel sampling errors.
static uint32_t pixel(unsigned x,unsigned y,unsigned w,unsigned h) {
    unsigned r = x*63/(w-1), g = y*63/(h-1), b = (x*7+y*3)%31;
    return (14u<<6 | r) | ((14u<<6 | g)<<11) | ((14u<<5 | b)<<22);
}

static bool verify(const uint32_t *src,const uint32_t *dst,unsigned w,unsigned h,unsigned pitch) {
    unsigned bad=0, edges=0;
    double maxError=0;
    for (unsigned y=0;y<h;y++) {
        double sy=((y+.5)-h*.5)/1.12+h*.5-.5;
        unsigned iy=(unsigned)sy;
        double fy=sy-iy;
        for (unsigned x=0;x<w;x++) {
            double sx=((x+.5)-w*.5)/1.12+w*.5-.5;
            unsigned ix=(unsigned)sx;
            double fx=sx-ix;
            const uint32_t *a=src+iy*pitch+ix;
            uint32_t output=dst[y*pitch+x];
            bool pass=true;
            for (unsigned c=0;c<3;c++) {
                unsigned offset=c*11, mask=c==2 ? 1023 : 2047;
                double top=((a[0]>>offset)&mask)*(1-fx)+((a[1]>>offset)&mask)*fx;
                double bottom=((a[pitch]>>offset)&mask)*(1-fx)+((a[pitch+1]>>offset)&mask)*fx;
                double expected=top*(1-fy)+bottom*fy;
                double error=fabs(((output>>offset)&mask)-expected);
                if (error>maxError) maxError=error;
                if (error>1.1) pass=false; // One packing step plus sampler weight precision.
            }
            if (!pass) {
                if (!bad) fprintf(stderr,"First mismatch (%u,%u) packed=0x%08x\n",x,y,output);
                bad++;
            }
            if (!x || !y || x+1==w || y+1==h) edges++;
        }
    }
    printf("%u pixels, %u edge pixels, max error %.3f quantization steps, %u failures\n",
           w*h,edges,maxError,bad);
    return !bad;
}

static bool run(id<MTLCommandQueue> queue,id<MTLComputePipelineState> pso,unsigned w,unsigned h,BOOL fenced) {
    id<MTLDevice> device=queue.device;
    unsigned pitch=(w+63u)&~63u;
    NSUInteger stride=pitch*4, bytes=stride*h;
    id<MTLBuffer> src=[device newBufferWithLength:bytes options:MTLResourceStorageModeShared];
    id<MTLBuffer> dst=[device newBufferWithLength:bytes options:MTLResourceStorageModeShared];
    MTLTextureDescriptor *td=[MTLTextureDescriptor texture2DDescriptorWithPixelFormat:MTLPixelFormatRG11B10Float
        width:w height:h mipmapped:NO];
    td.storageMode=MTLStorageModePrivate;
    td.usage=MTLTextureUsageShaderRead|MTLTextureUsageShaderWrite;
    td.hazardTrackingMode=fenced ? MTLHazardTrackingModeUntracked : MTLHazardTrackingModeTracked;
    TestScaler *scaler=[TestScaler new];
    scaler.outputTexture=[device newTextureWithDescriptor:td];
    if (fenced) scaler.fence=[device newFence];
    id<MTLTexture> input=[device newTextureWithDescriptor:td];
    id<MTLCommandBuffer> cmd=[queue commandBuffer];
    if (!src || !dst || !cmd || !input || !scaler.outputTexture || (fenced && !scaler.fence)) {
        fprintf(stderr,"Metal allocation failed\n"); return false;
    }
    for (unsigned y=0;y<h;y++)
        for (unsigned x=0;x<w;x++) ((uint32_t *)src.contents)[y*pitch+x]=pixel(x,y,w,h);
    memset(dst.contents,0xff,bytes);
    MTLSize size=MTLSizeMake(w,h,1);
    MTLOrigin zero=MTLOriginMake(0,0,0);
    id<MTLBlitCommandEncoder> upload=[cmd blitCommandEncoder];
    [upload copyFromBuffer:src sourceOffset:0 sourceBytesPerRow:stride sourceBytesPerImage:bytes
        sourceSize:size toTexture:input destinationSlice:0 destinationLevel:0 destinationOrigin:zero];
    if (fenced) [upload updateFence:scaler.fence];
    [upload endEncoding];
    LOPSampleScalerBuffer((__bridge void *)cmd);
    if (!LOPEncodeFraming((__bridge void *)scaler,(__bridge void *)cmd,
                          (__bridge void *)pso,(__bridge void *)input)) {
        fprintf(stderr,"LOPEncodeFraming returned false\n"); return false;
    }
    id<MTLBlitCommandEncoder> download=[cmd blitCommandEncoder];
    if (fenced) [download waitForFence:scaler.fence];
    [download copyFromTexture:scaler.outputTexture sourceSlice:0 sourceLevel:0 sourceOrigin:zero
        sourceSize:size toBuffer:dst destinationOffset:0 destinationBytesPerRow:stride destinationBytesPerImage:bytes];
    [download endEncoding];
    [cmd commit]; [cmd waitUntilCompleted];
    if (cmd.status!=MTLCommandBufferStatusCompleted) {
        NSLog(@"GPU command failed %@",cmd.error); return false;
    }
    printf("%ux%u %s  ",w,h,fenced ? "fenced" : "tracked");
    return verify(src.contents,dst.contents,w,h,pitch);
}

int main(int argc,char **argv) {
    @autoreleasepool {
        if (argc!=2) return 2;
        id<MTLDevice> device=MTLCreateSystemDefaultDevice();
        if (!device) { fprintf(stderr,"No Metal device\n"); return 2; }
        NSError *error=nil;
        NSString *source=[NSString stringWithContentsOfFile:@(argv[1]) encoding:NSUTF8StringEncoding error:&error];
        id<MTLLibrary> lib=source?[device newLibraryWithSource:source options:nil error:&error]:nil;
        id<MTLFunction> fn=[lib newFunctionWithName:@"portraitScene"];
        id<MTLComputePipelineState> pso=fn?[device newComputePipelineStateWithFunction:fn error:&error]:nil;
        id<MTLCommandQueue> queue=[device newCommandQueue];
        if (!pso || !queue) { NSLog(@"Failed to initialize framing %@",error); return 2; }
        printf("%s, RG11B10Float, real portraitScene kernel\n",device.name.UTF8String);
        unsigned sizes[][2]={{1014,1440},{810,1152},{678,960},{676,960},{672,960}};
        bool ok=true;
        for (unsigned i=0;i<sizeof(sizes)/sizeof(*sizes);i++)
            for (int f=0;f<2;f++) @autoreleasepool {
                if (!run(queue,pso,sizes[i][0],sizes[i][1],f)) ok=false;
            }
        puts(ok?"PASS":"FAIL");
        return ok?0:1;
    }
}
