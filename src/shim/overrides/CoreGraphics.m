// Mac-style render modes on one iOS screen. The UIKit host aspect-fits the result.
#import <UIKit/UIKit.h>
#import <Metal/Metal.h>

typedef uint32_t CGDirectDisplayID;
typedef struct ShimDisplayMode *CGDisplayModeRef;
struct ShimDisplayMode { size_t width,height; };
static struct ShimDisplayMode modes[] = {{960,540},{1024,576},{1152,720},{1280,720},{1280,800},{1440,810},{1440,900},{1600,900},{1920,1080}};
static _Atomic(CGDisplayModeRef) activeMode=&modes[6];
static _Atomic(CGDisplayModeRef) sceneMode;
static _Atomic(BOOL) pinScene;
// Keep stable records for as long as a game might retain a mode pointer.
static struct ShimDisplayMode compactFallback={480,270};
__attribute__((constructor)) static void LOPWatchDisplay(void) {
    @autoreleasepool {
        NSMutableDictionary<NSString *,NSData *> *records=[NSMutableDictionary dictionary];
        [NSNotificationCenter.defaultCenter addObserverForName:@"LOPVirtualDisplayChanged" object:nil queue:nil
            usingBlock:^(NSNotification *note) {
                CGSize sz=[note.object CGSizeValue];
                if (sz.width<=0 || sz.height<=0) return;
                CGDisplayModeRef mode=NULL;
                for (size_t i=0;i<sizeof(modes)/sizeof(modes[0]);i++)
                    if (modes[i].width==sz.width && modes[i].height==sz.height) mode=&modes[i];
                if (!mode) {
                    NSString *key=NSStringFromCGSize(sz);
                    if (!records[key]) {
                        struct ShimDisplayMode record={(size_t)sz.width,(size_t)sz.height};
                        records[key]=[NSData dataWithBytes:&record length:sizeof(record)];
                    }
                    mode=(CGDisplayModeRef)records[key].bytes;
                }
                sceneMode=mode;
                pinScene=[note.userInfo[@"native"] boolValue];
                activeMode=mode;
            }];
    }
}
enum { kShimDisplay = 1 };

static const double gHz=60.0;
static CGSize ScreenPixels(void) { CGDisplayModeRef m=activeMode; return CGSizeMake(m->width, m->height); }
#define EXPORT __attribute__((visibility("default")))

EXPORT int32_t CGGetActiveDisplayList(uint32_t max, CGDirectDisplayID *displays, uint32_t *count) {
    if (displays && max) displays[0] = kShimDisplay;
    if (count) *count = 1;
    return 0;
}
EXPORT int32_t CGGetOnlineDisplayList(uint32_t max, CGDirectDisplayID *displays, uint32_t *count) {
    return CGGetActiveDisplayList(max, displays, count);
}
EXPORT CGDirectDisplayID CGMainDisplayID(void) { return kShimDisplay; }
EXPORT CGDisplayModeRef CGDisplayCopyDisplayMode(CGDirectDisplayID d) { return activeMode; }
EXPORT CFArrayRef CGDisplayCopyAllDisplayModes(CGDirectDisplayID d, CFDictionaryRef options) {
    enum { count=sizeof(modes)/sizeof(modes[0]) };
    const void *entries[count+2];
    CGDisplayModeRef current=sceneMode;
    BOOL listed=NO;
    int n=0;
    for(int i=0;i<count;++i) {
        entries[n++]=&modes[i];
        listed|=(current==&modes[i]);
    }
    // ULGraphicOption drops aspect ratios below 1.6. Never replace the standard
    // list. A small 16:9 mode also fits compact portrait window metrics.
    if (current && !listed) entries[n++]=current;
    if (current && current->width<1440) entries[n++]=&compactFallback;
    NSLog(@"LOP returning %d virtual display modes",n);
    return CFArrayCreate(NULL, entries, n, NULL);  // non-CF elements: no retain/release callbacks
}
EXPORT int32_t CGDisplaySetDisplayMode(CGDirectDisplayID d,CGDisplayModeRef mode,CFDictionaryRef options) {
    CGDisplayModeRef scene=sceneMode;
    BOOL valid=mode && (mode==scene || mode==&compactFallback);
    for(size_t i=0;i<sizeof(modes)/sizeof(modes[0]);i++) valid|=mode==&modes[i];
    if (!valid) return 1001;
    CGDisplayModeRef selected=(pinScene && scene) ? scene : mode;
    activeMode=selected;
    NSLog(@"LOP requested %zu x %zu selected render mode %zu x %zu",mode->width,mode->height,selected->width,selected->height);
    return 0;
}
EXPORT void CGDisplayModeRelease(CGDisplayModeRef m) {}
EXPORT CGDisplayModeRef CGDisplayModeRetain(CGDisplayModeRef m) { return m; }
EXPORT size_t CGDisplayModeGetWidth(CGDisplayModeRef m) { return (m ?: activeMode)->width; }
EXPORT size_t CGDisplayModeGetHeight(CGDisplayModeRef m) { return (m ?: activeMode)->height; }
EXPORT size_t CGDisplayModeGetPixelWidth(CGDisplayModeRef m) { return (m ?: activeMode)->width; }
EXPORT size_t CGDisplayModeGetPixelHeight(CGDisplayModeRef m) { return (m ?: activeMode)->height; }
EXPORT double CGDisplayModeGetRefreshRate(CGDisplayModeRef m) { return gHz; }
EXPORT CGRect CGDisplayBounds(CGDirectDisplayID d) { CGSize p = ScreenPixels(); return CGRectMake(0, 0, p.width / 1.5, p.height / 1.5); }
EXPORT size_t CGDisplayPixelsWide(CGDirectDisplayID d) { return ScreenPixels().width; }
EXPORT size_t CGDisplayPixelsHigh(CGDirectDisplayID d) { return ScreenPixels().height; }
EXPORT int32_t CGWarpMouseCursorPosition(CGPoint p) { return 0; }
EXPORT int32_t CGAssociateMouseAndMouseCursorPosition(int connected) { return 0; }
EXPORT int CGDisplayIsBuiltin(CGDirectDisplayID d) { return 1; }
EXPORT int CGDisplayIsInMirrorSet(CGDirectDisplayID d) { return 0; }
EXPORT int CGDisplayModeIsUsableForDesktopGUI(CGDisplayModeRef m) { return 1; }
EXPORT uint32_t CGDisplayModeGetIOFlags(CGDisplayModeRef m) { return 0x3; }  // valid + safe
EXPORT uint32_t CGDisplayVendorNumber(CGDirectDisplayID d) { return 0x610; }  // Apple
EXPORT uint32_t CGDisplayModelNumber(CGDirectDisplayID d) { return 1; }
EXPORT uint32_t CGDisplaySerialNumber(CGDirectDisplayID d) { return 1; }
EXPORT CGSize CGDisplayScreenSize(CGDirectDisplayID d) {  // millimetres; iPad Pro/Air panels are 264 ppi
    CGSize p = ScreenPixels(); return CGSizeMake(p.width / 264.0 * 25.4, p.height / 264.0 * 25.4);
}
EXPORT id<MTLDevice> CGDirectDisplayCopyCurrentMetalDevice(CGDirectDisplayID d) NS_RETURNS_RETAINED {
    return MTLCreateSystemDefaultDevice();
}
