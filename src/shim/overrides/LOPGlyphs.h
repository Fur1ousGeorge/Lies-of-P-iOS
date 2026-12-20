#pragma once
#import <UIKit/UIKit.h>
#import <GameController/GameController.h>
#import <math.h>

// All artwork uses a transparent 32-point canvas. Filled paths and negative
// space keep the shapes readable when tinted and reduced for the gamepad.
static inline UIBezierPath *LOPGlyphOutline(const CGFloat *p, NSUInteger n) {
    UIBezierPath *path = [UIBezierPath bezierPath];
    [path moveToPoint:CGPointMake(p[0],p[1])];
    for (NSUInteger i=2; i<n; i+=2) [path addLineToPoint:CGPointMake(p[i],p[i+1])];
    return path;
}
#define LOP_POINTS(...) LOPGlyphOutline((const CGFloat[]){__VA_ARGS__}, sizeof((const CGFloat[]){__VA_ARGS__}) / sizeof(CGFloat))

static inline void LOPGlyphCut(UIBezierPath *path) {
    [path fillWithBlendMode:kCGBlendModeClear alpha:1];
}

static inline void LOPGlyphSword(CGContextRef ctx, BOOL heavy) {
    if (heavy) {
        // Two tapered arcs along the leading edge of the charged blade.
        for (int i=0; i<2; ++i) {
            CGFloat a = i ? 6.2 : 2.0, b = i ? 16.4 : 15.5, k = i ? 7.6 : 4.1;
            UIBezierPath *arc = [UIBezierPath bezierPath];
            [arc moveToPoint:CGPointMake(a,b)];
            [arc addQuadCurveToPoint:CGPointMake(b,a) controlPoint:CGPointMake(k,k)];
            [arc addQuadCurveToPoint:CGPointMake(a,b) controlPoint:CGPointMake(k+3.7,k+3.7)];
            [arc fill];
        }
    }

    CGContextSaveGState(ctx);
    CGContextTranslateCTM(ctx,16,16);
    CGContextRotateCTM(ctx,M_PI_4);
    if (heavy) {
        [LOP_POINTS(0,-18, 4.7,-12.5, 4.7,2, 3,4, 3,6, -3,6, -3,4, -4.7,2, -4.7,-12.5) fill];
        LOPGlyphCut(LOP_POINTS(0,-14, 1.2,-10, .75,2, -.75,2, -1.2,-10));
        [LOP_POINTS(-8,3.5, -5.4,5, 5.4,5, 8,3.5, 8,7.5, 3,8.5, 0,10, -3,8.5, -8,7.5) fill];
    } else {
        [LOP_POINTS(0,-18, 2.8,-11.7, 2.3,6.5, -2.3,6.5, -2.8,-11.7) fill];
        LOPGlyphCut(LOP_POINTS(0,-12, .8,3, -.8,3));
        [LOP_POINTS(-7,4, -4.8,5.6, 4.8,5.6, 7,4, 7,7, 4.6,8.2, -4.6,8.2, -7,7) fill];
    }
    CGFloat grip = heavy ? 2 : 1.55;
    [LOP_POINTS(-grip,7, grip,7, grip,16, -grip,16) fill];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(-2.5,14,5,5)] fill];
    CGContextRestoreGState(ctx);
}

static inline void LOPGlyphShield(void) {
    UIBezierPath *shield = LOP_POINTS(16,2, 28,6.7, 27.1,16);
    [shield addQuadCurveToPoint:CGPointMake(16,30) controlPoint:CGPointMake(26.4,24.9)];
    [shield addQuadCurveToPoint:CGPointMake(4.9,16) controlPoint:CGPointMake(5.6,24.9)];
    [shield addLineToPoint:CGPointMake(4,6.7)];
    [shield fill];
    UIBezierPath *facet = LOP_POINTS(16,5.4, 7.3,8.7, 8,15.7);
    [facet addQuadCurveToPoint:CGPointMake(16,26.4) controlPoint:CGPointMake(8.6,22.1)];
    LOPGlyphCut(facet);
}

static inline void LOPGlyphGauntlet(void) {
    // Independent knuckle plates, hinged thumb, pivot and flared wrist cuff.
    const CGFloat top[] = {5,2.5,3.4,5.7};
    for (int i=0; i<4; ++i) {
        CGRect finger = CGRectMake(5.7+5.55*i,top[i],4.05,10.5-top[i]);
        [[UIBezierPath bezierPathWithRoundedRect:finger cornerRadius:1.25] fill];
    }
    [LOP_POINTS(6,12, 26.4,12, 26.4,18.8, 22.5,22.6, 9.4,22.6, 6,19) fill];
    LOPGlyphCut(LOP_POINTS(5,11, 15.8,11, 16.8,14, 13.4,17.4, 10,17.4, 7.7,21, 5,21));
    [LOP_POINTS(3,14.7, 5.6,12, 14.3,12, 14.6,13.6, 12.5,15.7, 9,15.7, 6.7,19.7, 3,17.8) fill];
    LOPGlyphCut([UIBezierPath bezierPathWithOvalInRect:CGRectMake(18,14.5,4.8,4.8)]);
    [LOP_POINTS(9,24.3, 22.7,24.3, 24.8,29.3, 7,29.3) fill];
}

static inline void LOPGlyphHand(void) {
    // A raised, open palm with a bent thumb.
    UIBezierPath *hand = LOP_POINTS(11,29, 10.4,25.7, 3,16.7);
    [hand addCurveToPoint:CGPointMake(5.8,14.1) controlPoint1:CGPointMake(1,14.1) controlPoint2:CGPointMake(3.6,12)];
    [hand addLineToPoint:CGPointMake(10,17.7)];
    [hand addLineToPoint:CGPointMake(8.3,6.7)];
    [hand addCurveToPoint:CGPointMake(12,6.1) controlPoint1:CGPointMake(7.9,4) controlPoint2:CGPointMake(11.6,3.4)];
    [hand addLineToPoint:CGPointMake(13.7,14.4)];
    [hand addLineToPoint:CGPointMake(13.7,4)];
    [hand addCurveToPoint:CGPointMake(17.5,4) controlPoint1:CGPointMake(13.7,1.3) controlPoint2:CGPointMake(17.5,1.3)];
    [hand addLineToPoint:CGPointMake(17.8,14)];
    [hand addLineToPoint:CGPointMake(19.4,6.1)];
    [hand addCurveToPoint:CGPointMake(23,6.8) controlPoint1:CGPointMake(19.9,3.6) controlPoint2:CGPointMake(23.4,4.2)];
    [hand addLineToPoint:CGPointMake(21.9,15.4)];
    [hand addLineToPoint:CGPointMake(24.7,10.5)];
    [hand addCurveToPoint:CGPointMake(28,12) controlPoint1:CGPointMake(26,8.3) controlPoint2:CGPointMake(29.1,9.7)];
    [hand addLineToPoint:CGPointMake(24.8,21.4)];
    [hand addQuadCurveToPoint:CGPointMake(22.5,26) controlPoint:CGPointMake(24.1,23.9)];
    [hand addLineToPoint:CGPointMake(22,29)];
    [hand fill];
}

static inline void LOPGlyphVial(void) {
    [[UIBezierPath bezierPathWithRoundedRect:CGRectMake(10,2.5,12,3.5) cornerRadius:1] fill];
    UIBezierPath *glass = LOP_POINTS(11.5,7.5, 20.5,7.5, 20.5,11);
    [glass addCurveToPoint:CGPointMake(23.2,28.2) controlPoint1:CGPointMake(27.4,14.2) controlPoint2:CGPointMake(28.1,23.7)];
    [glass addQuadCurveToPoint:CGPointMake(8.8,28.2) controlPoint:CGPointMake(16,30.5)];
    [glass addCurveToPoint:CGPointMake(11.5,11) controlPoint1:CGPointMake(3.9,23.7) controlPoint2:CGPointMake(4.6,14.2)];
    [glass fill];
    UIBezierPath *air = LOP_POINTS(14,9.6, 18,9.6, 18,12.8);
    [air addQuadCurveToPoint:CGPointMake(23.2,19.1) controlPoint:CGPointMake(22.5,14.5)];
    [air addCurveToPoint:CGPointMake(8.8,19.1) controlPoint1:CGPointMake(17.2,23) controlPoint2:CGPointMake(14.8,15.2)];
    [air addQuadCurveToPoint:CGPointMake(14,12.8) controlPoint:CGPointMake(9.5,14.5)];
    LOPGlyphCut(air);
    LOPGlyphCut([UIBezierPath bezierPathWithOvalInRect:CGRectMake(11.3,21.2,3.3,3.3)]);
}

static inline void LOPGlyphSpark(void) {
    [LOP_POINTS(16,1.5, 20.3,11.7, 29.5,16, 20.3,20.3, 16,30.5, 11.7,20.3, 2.5,16, 11.7,11.7) fill];
    LOPGlyphCut(LOP_POINTS(16,9.8, 19.6,16, 16,22.2, 12.4,16));
    [LOP_POINTS(25.4,3, 26.7,6.3, 30,7.6, 26.7,8.9, 25.4,12.2, 24.1,8.9, 20.8,7.6, 24.1,6.3) fill];
    [LOP_POINTS(6.2,21, 7.4,23.8, 10.2,25, 7.4,26.2, 6.2,29, 5,26.2, 2.2,25, 5,23.8) fill];
}

static inline void LOPGlyphLock(void) {
    UIBezierPath *ring = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(6,6,20,20)];
    ring.lineWidth = 2.35;
    [ring stroke];
    [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(13.4,13.4,5.2,5.2)] fill];
    for (int i=0; i<4; ++i) {
        CGRect tick = i<2 ? CGRectMake(14.7,i ? 22 : 2,2.6,8) : CGRectMake(i==2 ? 2 : 22,14.7,8,2.6);
        [[UIBezierPath bezierPathWithRoundedRect:tick cornerRadius:1] fill];
    }
}

static UIImage *LOPGlyph(NSString *input) {
    if (!input) return nil;
    if ([input isEqual:GCInputButtonMenu]) return [UIImage systemImageNamed:@"line.3.horizontal"];
    if ([input isEqual:GCInputButtonOptions]) return [UIImage systemImageNamed:@"rectangle.on.rectangle"];
    if ([input isEqual:GCInputRightThumbstickButton]) input = GCInputRightThumbstick;
    NSUInteger index = [@[GCInputRightShoulder, GCInputRightTrigger, GCInputLeftShoulder, GCInputLeftTrigger,
                          GCInputButtonB, GCInputButtonA, GCInputButtonX, GCInputButtonY, GCInputRightThumbstick]
                        indexOfObject:input];
    if (index == NSNotFound) return nil;

    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(32,32)];
    UIImage *image = [renderer imageWithActions:^(UIGraphicsImageRendererContext *context) {
        [UIColor.whiteColor set];
        switch (index) {
            case 0: LOPGlyphSword(context.CGContext,NO); break;
            case 1: LOPGlyphSword(context.CGContext,YES); break;
            case 2: LOPGlyphShield(); break;
            case 3: LOPGlyphGauntlet(); break;
            case 4:
                [LOP_POINTS(2,6, 8.4,6, 16.3,16, 8.4,26, 2,26, 9.9,16) fill];
                [LOP_POINTS(14.8,6, 21.2,6, 29.1,16, 21.2,26, 14.8,26, 22.7,16) fill];
                break;
            case 5: LOPGlyphHand(); break;
            case 6: LOPGlyphVial(); break;
            case 7: LOPGlyphSpark(); break;
            case 8: LOPGlyphLock(); break;
        }
    }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

#undef LOP_POINTS
