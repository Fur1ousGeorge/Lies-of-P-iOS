// From the project root, use an already booted iOS simulator. No app install.
// xcrun --sdk iphonesimulator clang -target arm64-apple-ios17.0-simulator -Wall -fobjc-arc -fblocks -framework UIKit -framework QuartzCore -framework Foundation -framework CoreGraphics -framework GameController tests/TouchHighlights.m -o logs/TouchHighlights
// xcrun simctl spawn booted "$PWD/logs/TouchHighlights" "$PWD/logs/TouchHighlights.png"
#import "../src/shim/overrides/AppKit_LiesTouch.m"

// No scene, preferences, save data, or controller connection required.
double LOPLatestFPS(void) { return 0; }
NSString *LOPActivePreset(void) { return @"Beauty"; }
NSString *LOPCloudStatus(void) { return @""; }
void LOPInstallCloud(UIWindow *window) {}

@interface CaptureInput : NSObject
@property CGPoint position;
@property CGFloat value;
@end
@implementation CaptureInput
- (void)setPosition:(CGPoint)p forDirectionPadElement:(NSString *)name { self.position=p; }
- (void)setValue:(CGFloat)value forButtonElement:(NSString *)name { self.value=value; }
@end

static unsigned failures, checks, cases;
static NSMutableArray<UIImage *> *pairs;
static NSString *label;
#define CHECK(expr) do { ++checks; if (!(expr)) { ++failures; fprintf(stderr,"FAIL %s at line %d  %s\n",label.UTF8String,__LINE__,#expr); } } while (0)

static UIImage *render(LOPPadElement *v) {
    [v layoutIfNeeded];
    UIGraphicsImageRendererFormat *f=[UIGraphicsImageRendererFormat defaultFormat];
    f.scale=2;
    f.opaque=NO;
    f.preferredRange=UIGraphicsImageRendererFormatRangeStandard;
    UIGraphicsImageRenderer *r=[[UIGraphicsImageRenderer alloc] initWithSize:v.bounds.size format:f];
    return [r imageWithActions:^(UIGraphicsImageRendererContext *ctx){
        [v.layer renderInContext:ctx.CGContext];
    }];
}

// Normalize the rendered image to premultiplied RGBA, top left origin.
static NSData *pixels(UIImage *frame) {
    size_t w=CGImageGetWidth(frame.CGImage), h=CGImageGetHeight(frame.CGImage);
    NSMutableData *buf=[NSMutableData dataWithLength:w*h*4];
    CGColorSpaceRef space=CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx=CGBitmapContextCreate(buf.mutableBytes,w,h,8,4*w,space,
                                          kCGImageAlphaPremultipliedLast|kCGBitmapByteOrder32Big);
    CGContextDrawImage(ctx,CGRectMake(0,0,w,h),frame.CGImage);
    CGContextRelease(ctx);
    CGColorSpaceRelease(space);
    return buf;
}

static void checkFrames(LOPPadElement *v,UIImage *before,UIImage *after,CGPoint oldThumb,CGPoint dir) {
    NSData *idle=pixels(before), *held=pixels(after);
    const uint8_t *a=idle.bytes, *b=held.bytes;
    CGFloat w=before.size.width, h=before.size.height, r=MIN(w,h)/2;
    CGFloat s=before.scale;
    CGPoint newThumb=v.thumb.center;
    CGFloat thumbRadius=v.thumb.bounds.size.width*.5;
    unsigned changed=0, stray=0, corners=0, center=0, lit=0;
    for (NSUInteger y=0;y<h*s;y++) for (NSUInteger x=0;x<w*s;x++,a+=4,b+=4) {
        double px=(x+.5)/s, py=(y+.5)/s, dx=px-w/2, dy=h/2-py;
        double distance=hypot(px-fmax(r,fmin(w-r,px)),py-fmax(r,fmin(h-r,py)));
        // CALayer approximates its rounded outline. Allow a narrow rasterized
        // edge, but require both idle and held backgrounds to clear the corners.
        if (!v.camera && distance>r*1.03+1 && (a[3]>12 || b[3]>12)) ++corners;
        if (v.camera && (a[3]>0 || (b[3]>12 && hypot(px-newThumb.x,py-newThumb.y)>thumbRadius+1))) ++corners;
        if (v.digital && hypot(dx,dy)<.065*w && (a[3]>4 || b[3]>4)) ++center;
        if (abs(a[0]-b[0])+abs(a[1]-b[1])+abs(a[2]-b[2])+abs(a[3]-b[3])<12) continue;
        ++changed;
        if (b[1]>a[1]+16) ++lit;
        if (v.digital) {
            // Every changed pixel must belong to the selected cardinal sector.
            if (dx*dir.x+dy*dir.y<fabs(dx*dir.y-dy*dir.x)) ++stray;
        } else if (v.thumb) {
            double fromOld=hypot(px-oldThumb.x,py-oldThumb.y);
            double fromNew=hypot(px-newThumb.x,py-newThumb.y);
            if ((v.camera || fromOld>thumbRadius+1) && fromNew>thumbRadius+1) ++stray;
        }
    }
    CHECK(corners==0);
    CHECK(changed>100);
    CHECK(lit>100);
    CHECK(stray==0);
    CHECK(center==0);
    if (corners || stray || center || changed<=100 || lit<=100)
        fprintf(stderr,"  corners=%u changed=%u lit=%u stray=%u center=%u\n",corners,changed,lit,stray,center);
    [pairs addObject:before];
    [pairs addObject:after];
    ++cases;
}

static void exercise(BOOL classic,NSString *key,NSString *text,BOOL axis,CGSize size) {
    label=[NSString stringWithFormat:@"%@ %@",classic?@"Classic":@"Krat",text];
    LOPPadElement *v=classic ? [[LOPPadElement alloc] initClassic:key text:text axis:axis]
                             : [[LOPPadElement alloc] initWithInput:key text:text axis:axis];
    CaptureInput *capture=[CaptureInput new];
    v.pad=(GCVirtualController *)capture;
    v.frame=(CGRect){CGPointZero,size};
    [v setNeedsLayout];
    [v layoutIfNeeded];
    CGPoint c=CGPointMake(size.width/2,size.height/2);
    if (!v.camera && !v.digital) {
        CHECK(v.layer.masksToBounds);
        CHECK(v.layer.cornerRadius==MIN(size.width,size.height)/2);
    }
    v.origin=c;
    v.moved=YES;
    CHECK([v hitTest:c withEvent:nil]==v);
    if (!v.camera) CHECK(![v pointInside:CGPointMake(1,1) withEvent:nil]);
    UIImage *before=render(v);
    CGPoint oldThumb=v.thumb.center;
    if (v.digital) {
        CHECK(!v.arrows.userInteractionEnabled && v.thumb==nil);
        const CGPoint directions[]={{0,1},{1,0},{0,-1},{-1,0}};
        for (int i=0;i<4;i++) {
            CGPoint dir=directions[i];
            label=[NSString stringWithFormat:@"%@ arrow %d",classic?@"Classic":@"Krat",i];
            CGPoint p=CGPointMake(c.x+dir.x*size.width*.32,c.y-dir.y*size.height*.32);
            CHECK([v hitTest:p withEvent:nil]==v);
            [v applyPoint:p pressed:YES]; // Includes sliding without a release.
            CHECK(CGPointEqualToPoint(capture.position,dir));
            checkFrames(v,before,render(v),oldThumb,dir);
        }
        [v applyPoint:c pressed:YES];
        CHECK(CGPointEqualToPoint(capture.position,CGPointZero));
        CHECK([pixels(before) isEqual:pixels(render(v))]);
    } else {
        CGPoint p=axis ? CGPointMake(c.x+size.width*.27,c.y-size.height*.10) : c;
        [v applyPoint:p pressed:YES];
        if (axis) {
            CHECK(capture.position.x>0 && capture.position.y>0);
            CHECK(v.thumbLit && !v.thumb.hidden);
        } else CHECK(capture.value==1);
        checkFrames(v,before,render(v),oldThumb,CGPointZero);
    }
    [v resetInput];
    CHECK(capture.value==0 && CGPointEqualToPoint(capture.position,CGPointZero));
    CHECK([pixels(before) isEqual:pixels(render(v))]);
}

static void testStyle(BOOL classic) {
    NSArray *keys=@[GCInputButtonA,GCInputButtonB,GCInputButtonX,GCInputButtonY,
                    GCInputLeftShoulder,GCInputRightShoulder,GCInputLeftTrigger,GCInputRightTrigger,
                    GCInputButtonOptions,GCInputButtonMenu,GCInputLeftThumbstickButton,GCInputRightThumbstickButton,
                    GCInputLeftThumbstick,GCInputRightThumbstick,GCInputDirectionPad];
    NSArray *names=@[@"A",@"B",@"X",@"Y",@"LB",@"RB",@"LT",@"RT",@"⋯",@"☰",@"L3",@"R3",@"L",@"R",@"D-pad"];
    unsigned start=failures;
    for (unsigned i=0;i<keys.count;i++) {
        CGSize size=i>=12 ? CGSizeMake(112,112) : CGSizeMake(60,60);
        if (classic && i>=4 && i<8) size=CGSizeMake(65,44);
        if (!classic && i==13) size=CGSizeMake(160,140);
        exercise(classic,keys[i],names[i],i>=12,size);
    }
    printf("%s  %s  12 buttons, 2 sticks and 4 directions\n",failures==start?"PASS":"FAIL",classic?"Classic":"Krat Combat");
}

static void preview(NSString *path) {
    UIGraphicsImageRendererFormat *f=[UIGraphicsImageRendererFormat defaultFormat];
    f.scale=1;
    UIGraphicsImageRenderer *r=[[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(920,1080) format:f];
    NSData *png=[r PNGDataWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [[UIColor colorWithRed:.19 green:.22 blue:.25 alpha:1] setFill];
        UIRectFill(CGRectMake(0,0,920,1080));
        for (unsigned i=0;i<pairs.count;i++) {
            UIImage *im=pairs[i];
            CGFloat side=MIN(1,94/MAX(im.size.width,im.size.height));
            CGFloat w=im.size.width*side, h=im.size.height*side;
            CGFloat x=230*((i/2)%4)+61+108*(i%2), y=60+120*(i/8);
            [im drawInRect:CGRectMake(x-w/2,y-h/2,w,h)];
        }
    }];
    CHECK([png writeToFile:path atomically:YES]);
}
int main(int argc,char **argv) {
    @autoreleasepool {
        pairs=[NSMutableArray array];
        testStyle(NO);
        testStyle(YES);
        if (argc==2) preview(@(argv[1]));
        printf("%u states, %u checks, %u failures\n",cases,checks,failures);
        return failures ? 1 : 0;
    }
}
