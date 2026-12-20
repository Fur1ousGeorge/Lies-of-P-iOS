// One active screen. UE4 asks for the Mac CVDisplayLink callback API.
// Feed it timestamps from CADisplayLink on the main run loop, with a serial
// callback queue so that the render thread can synchronize independently.
#import <UIKit/UIKit.h>
#import <CoreVideo/CoreVideo.h>
#import <mach/mach_time.h>
typedef struct { uint32_t version; int32_t videoTimeScale; int64_t videoTime;
 uint64_t hostTime; double rateScalar; int64_t videoRefreshPeriod;
 uint8_t smpteTime[24]; uint64_t flags, reserved; } LOPTime;
_Static_assert(sizeof(LOPTime)==80,"timestamp ABI");
typedef int32_t (*LOPOutput)(void *, const LOPTime *, const LOPTime *, uint64_t, uint64_t *, void *);
@interface LOPLink : NSObject
@property CADisplayLink *link;
@property dispatch_queue_t queue;
@property LOPOutput output;
@property void *context;
@property double interval;
@property BOOL busy;
@end
@implementation LOPLink
static LOPTime Stamp(double t, double period) {
    mach_timebase_info_data_t scale; mach_timebase_info(&scale);
    return (LOPTime){.videoTimeScale=1000000000,.videoTime=llround(t*1e9),
        .hostTime=(uint64_t)(t*1e9*scale.denom/scale.numer),.rateScalar=1.0,
        .videoRefreshPeriod=llround(period*1e9),.flags=1|2|8|16};
}
- (void)tick:(CADisplayLink *)link {
    double dt = link.targetTimestamp-link.timestamp;
    if (dt<=0) return;
    self.interval=dt;
    LOPOutput cb; void *ctx;
    @synchronized(self) {
        if (_busy || !_output) return;
        _busy=YES; cb=_output; ctx=_context;
    }
    LOPTime t=Stamp(CACurrentMediaTime(),dt), next=Stamp(link.targetTimestamp,dt);
    dispatch_async(self.queue, ^{
        uint64_t flags=0;
        cb((__bridge void *)self,&t,&next,0,&flags,ctx);
        @synchronized(self) { self->_busy=NO; }
    });
}
@end
static LOPLink *screen;
int32_t CVDisplayLinkCreateWithActiveCGDisplays(void **out) {
    if (!out) return -6661;
    static dispatch_once_t once;
    dispatch_once(&once,^{
        screen=[LOPLink new]; screen.interval=1./60.;
        screen.queue=dispatch_queue_create("lop.display",DISPATCH_QUEUE_SERIAL);
    });
    *out=(__bridge void *)screen; return 0;
}
double CVDisplayLinkGetActualOutputVideoRefreshPeriod(void *ref) { return screen.interval; }
uint32_t CVDisplayLinkGetCurrentCGDisplay(void *ref) { return 1; }
int32_t CVDisplayLinkSetCurrentCGDisplay(void *ref,uint32_t d) {return d==1?0:-6661;}
int32_t CVDisplayLinkSetOutputCallback(void *ref,LOPOutput cb,void *ctx) {
    if (!ref) return -6661;
    @synchronized(screen) { screen.output=cb; screen.context=ctx; } return 0;
}
int32_t CVDisplayLinkStart(void *ref) {
    if (!ref) return -6661;
    dispatch_async(dispatch_get_main_queue(),^{
        if (screen.link) return;
        screen.link=[CADisplayLink displayLinkWithTarget:screen selector:@selector(tick:)];
        screen.link.preferredFramesPerSecond=60;
        [screen.link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
        NSLog(@"LOP display callback started");
    });
    return 0;
}
