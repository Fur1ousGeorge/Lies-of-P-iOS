#import <Metal/Metal.h>
// Once a second: "SHIM STATS fps=.. cpu=.. mem=.. avail=.. threads=.. thermal=.."
// (Info.plist SHIMStats). fps counts CAMetalLayer drawables handed out; cpu sums all threads
// (100 = one core); mem is the physical footprint iOS's memory limit is measured against;
// avail is what's left before that limit.
#import <Foundation/Foundation.h>
#import <GameController/GameController.h>
#import <QuartzCore/CAMetalLayer.h>
#import <QuartzCore/CABase.h>
#import <UIKit/UIScene.h>
#import <mach/mach.h>
#import <objc/runtime.h>
#import <os/lock.h>
#import <os/proc.h>
#import <stdatomic.h>
#import <stdlib.h>

static atomic_uint gDrawables, gPresented, gNil;
static IMP gNextDrawable;

// Measure displayed frames without taking ownership of UE's render loop.
// The target is the launch preset, even if the next launch's settings change.
extern NSString *LOPPreset(void);
static NSString *gActivePreset;
NSString *LOPActivePreset(void) { return gActivePreset; }
static unsigned gPacingFPS;
static BOOL gMetalHUD;
static atomic_uint gPacingGeneration, gLayerID;
static char gPacingKey;
enum { LOPPacingCapacity = 240 };

static os_unfair_lock gFPSLock=OS_UNFAIR_LOCK_INIT;
static double gLatestFPS, gLatestTime;
static unsigned gLatestGeneration;
double LOPLatestFPS(void) {
    os_unfair_lock_lock(&gFPSLock);
    double fps=gLatestFPS, time=gLatestTime;
    unsigned generation=gLatestGeneration;
    os_unfair_lock_unlock(&gFPSLock);
    return generation==atomic_load(&gPacingGeneration) && CACurrentMediaTime()-time<=3.0 ? fps : 0;
}

static void publishGameFPS(CAMetalLayer *layer,unsigned generation,double time,double fps) {
    // AppKit attaches UE's layer directly to the ShimHostView backing layer.
    // Check that hierarchy on main, once per window, excluding probe layers.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (generation!=atomic_load(&gPacingGeneration) ||
            ![layer.superlayer.delegate isKindOfClass:NSClassFromString(@"ShimHostView")]) return;
        os_unfair_lock_lock(&gFPSLock);
        if (generation!=gLatestGeneration || time>gLatestTime) {
            gLatestGeneration=generation;
            gLatestTime=time;
            gLatestFPS=fps;
        }
        os_unfair_lock_unlock(&gFPSLock);
    });
}

static int compareTimes(const void *a, const void *b) {
    double x=*(const double *)a, y=*(const double *)b;
    return (x>y)-(x<y);
}
static double percentile95(double *values,unsigned n) {
    qsort(values,n,sizeof *values,compareTimes);
    return values[(95*n-1)/100];
}

@interface LOPPresentationStats : NSObject {
    double _intervals[LOPPacingCapacity], _waits[LOPPacingCapacity];
    double _start, _last;
    unsigned _identifier, _generation, _count, _late;
    NSUInteger _width, _height;
    atomic_uint_fast64_t _acquiredSize;
}
@end
@implementation LOPPresentationStats
- (void)acquiredWidth:(NSUInteger)w height:(NSUInteger)h {
    uint64_t size=((uint64_t)w<<32)|h;
    if (atomic_exchange_explicit(&_acquiredSize,size,memory_order_relaxed)!=size)
        NSLog(@"LOP drawable %lu x %lu",(unsigned long)w,(unsigned long)h);
}
- (void)presented:(double)time wait:(double)wait generation:(unsigned)generation
            width:(NSUInteger)w height:(NSUInteger)h metalLayer:(CAMetalLayer *)metalLayer {
    @synchronized(self) {
        if (generation!=atomic_load(&gPacingGeneration)) return;
        if (!_identifier) _identifier=atomic_fetch_add(&gLayerID,1)+1;
        if (_generation==generation && time<=_last) return;
        // Treat launch, foregrounding, a mode switch or a pause as a fresh
        // baseline. Long stalls remain visible in the existing SHIM STATS.
        if (_generation!=generation || w!=_width || h!=_height || time-_last>=1.0) {
            _generation=generation;
            _width=w; _height=h;
            _count=_late=0;
            _last=_start=time;
            return;
        }
        double dt=time-_last;
        _last=time;
        _intervals[_count]=dt*1000.;
        _waits[_count]=wait*1000.;
        ++_count;
        if (dt>1.5/gPacingFPS) ++_late;
        double seconds=time-_start;
        if (seconds<1.0 && _count<LOPPacingCapacity) return;
        unsigned layer=_identifier, count=_count, late=_late;
        double p95=percentile95(_intervals,count), wait95=percentile95(_waits,count);
        _count=_late=0;
        _start=time;
        publishGameFPS(metalLayer,generation,time,count/seconds);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY,0), ^{
            NSLog(@"LOP PACING layer=%u size=%lux%lu target=%u presented=%u seconds=%.4f fps=%.2f p95ms=%.3f late=%u wait95ms=%.3f",
                  layer,(unsigned long)w,(unsigned long)h,gPacingFPS,count,seconds,count/seconds,p95,late,wait95);
        });
    }
}
@end

static LOPPresentationStats *pacingForLayer(CAMetalLayer *layer) {
    LOPPresentationStats *stats=objc_getAssociatedObject(layer,&gPacingKey);
    if (!stats) {
        @synchronized(LOPPresentationStats.class) {
            stats=objc_getAssociatedObject(layer,&gPacingKey);
            if (!stats) {
                stats=[LOPPresentationStats new];
                objc_setAssociatedObject(layer,&gPacingKey,stats,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
        }
    }
    return stats;
}

static id ShimNextDrawable(id self, SEL _cmd) {
    atomic_fetch_add(&gDrawables, 1);
    // Metal HUD follows a layer; games that swap or reconfigure layers lose it (Crimson Desert)
    if (gMetalHUD && !((CAMetalLayer *)self).developerHUDProperties)
        ((CAMetalLayer *)self).developerHUDProperties = @{@"mode": @"default"};
    unsigned generation=atomic_load(&gPacingGeneration);
    double begin=CACurrentMediaTime();
    id<CAMetalDrawable> result=((id (*)(id, SEL))gNextDrawable)(self, _cmd);
    if (!result) { atomic_fetch_add(&gNil,1); return nil; }
    double wait=CACurrentMediaTime()-begin;
    LOPPresentationStats *stats=pacingForLayer(self);
    NSUInteger width=result.texture.width, height=result.texture.height;
    [stats acquiredWidth:width height:height];
    [result addPresentedHandler:^(id<MTLDrawable> drawable) {
        double time=drawable.presentedTime;
        if (time>0) {
            atomic_fetch_add(&gPresented,1);
            [stats presented:time wait:wait generation:generation width:width height:height
                  metalLayer:((id<CAMetalDrawable>)drawable).layer];
        }
    }];
    return result;
}

static double CPUPercent(int *threadCount) {
    thread_act_array_t threads;
    mach_msg_type_number_t count;
    if (task_threads(mach_task_self(), &threads, &count) != KERN_SUCCESS) return -1;
    double total = 0;
    for (mach_msg_type_number_t i = 0; i < count; i++) {
        thread_basic_info_data_t info;
        mach_msg_type_number_t n = THREAD_BASIC_INFO_COUNT;
        if (thread_info(threads[i], THREAD_BASIC_INFO, (thread_info_t)&info, &n) == KERN_SUCCESS && !(info.flags & TH_FLAGS_IDLE))
            total += info.cpu_usage * 100.0 / TH_USAGE_SCALE;
        mach_port_deallocate(mach_task_self(), threads[i]);
    }
    vm_deallocate(mach_task_self(), (vm_address_t)threads, count * sizeof(thread_t));
    *threadCount = count;
    return total;
}

static _Atomic unsigned gLoops;

static double FootprintMB(void) {
    task_vm_info_data_t info;
    mach_msg_type_number_t n = TASK_VM_INFO_COUNT;
    return task_info(mach_task_self(), TASK_VM_INFO, (task_info_t)&info, &n) == KERN_SUCCESS ? info.phys_footprint / 1048576.0 : -1;
}

__attribute__((constructor)) static void ShimStatsInit(void) {
    gActivePreset=[LOPPreset() copy];
    NSNumber *on = NSBundle.mainBundle.infoDictionary[@"SHIMStats"];
    if (on && !on.boolValue) return;
    gMetalHUD=[NSBundle.mainBundle.infoDictionary[@"MetalHudEnabled"] boolValue];
    gPacingFPS=[gActivePreset isEqual:@"Performance"] ? 60 : 30;
    [NSNotificationCenter.defaultCenter addObserverForName:UISceneDidActivateNotification
        object:nil queue:nil usingBlock:^(__unused NSNotification *note) {
        atomic_fetch_add(&gPacingGeneration,1);
    }];
    gNextDrawable = method_setImplementation(class_getInstanceMethod(CAMetalLayer.class, @selector(nextDrawable)), (IMP)ShimNextDrawable);
    // main run-loop passes per second: ~0 means the main thread never returns to deliver input
    CFRunLoopAddObserver(CFRunLoopGetMain(), CFRunLoopObserverCreateWithHandler(NULL, kCFRunLoopBeforeSources, true, 0,
        ^(CFRunLoopObserverRef o, CFRunLoopActivity a) { atomic_fetch_add(&gLoops, 1); }), kCFRunLoopCommonModes);
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_global_queue(QOS_CLASS_UTILITY, 0));
    dispatch_source_set_timer(timer, dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), NSEC_PER_SEC, NSEC_PER_SEC / 10);
    dispatch_source_set_event_handler(timer, ^{
        static const char *thermal[] = {"nominal", "fair", "serious", "critical"};
        int threads = 0;
        double cpu = CPUPercent(&threads);
        NSLog(@"SHIM STATS fps=%u presented=%u nil=%u cpu=%.0f mem=%.0f avail=%.0f threads=%d controllers=%lu loops=%u thermal=%s",
              atomic_exchange(&gDrawables, 0), atomic_exchange(&gPresented,0), atomic_exchange(&gNil,0), cpu, FootprintMB(), os_proc_available_memory() / 1048576.0, threads, (unsigned long)GCController.controllers.count, atomic_exchange(&gLoops, 0),
              thermal[MIN(3, (int)NSProcessInfo.processInfo.thermalState)]);
    });
    dispatch_resume(timer);
    static dispatch_source_t keep;
    keep = timer;
}

// MARK: game controllers as iOS reports them (main thread), to compare with what the game sees
__attribute__((constructor)) static void ShimControllerLogInit(void) {
    [NSNotificationCenter.defaultCenter addObserverForName:GCControllerDidConnectNotification object:nil
        queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *n) {
        NSLog(@"SHIM GC controller connected: %@ (now %lu)", [n.object vendorName], (unsigned long)GCController.controllers.count);
    }];
    dispatch_async(dispatch_get_main_queue(), ^{
        NSLog(@"SHIM GC controllers at startup (main thread): %lu", (unsigned long)GCController.controllers.count);
    });
}
