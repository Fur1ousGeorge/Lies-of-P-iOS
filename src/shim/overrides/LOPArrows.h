#pragma once
#import <UIKit/UIKit.h>
#import <math.h>

// The parent handles gestures. This view only reflects the selected direction.
@interface LOPArrows : UIView
- (void)setDirectionX:(CGFloat)x y:(CGFloat)y;
@end

@implementation LOPArrows {
    NSInteger _pressedKey;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self=[super initWithFrame:frame])) {
        self.userInteractionEnabled=NO;
        self.isAccessibilityElement=NO;
        self.opaque=NO;
        self.backgroundColor=UIColor.clearColor;
        self.contentMode=UIViewContentModeRedraw;
    }
    return self;
}
- (void)setDirectionX:(CGFloat)x y:(CGFloat)y {
    // Clockwise from the top, with zero reserved for neutral.
    NSInteger key=0;
    if (fabs(x)>fabs(y)) key=x>0 ? 2 : 4;
    else if (y!=0) key=y>0 ? 1 : 3;
    if (_pressedKey==key) return;
    _pressedKey=key;
    [self setNeedsDisplay];
}
- (void)drawRect:(CGRect)rect {
    CGRect bounds=self.bounds;
    CGFloat scale=MIN(bounds.size.width,bounds.size.height)/112.;
    CGContextRef c=UIGraphicsGetCurrentContext();
    if (!c || scale<=0) return;
    CGContextSaveGState(c);
    CGContextTranslateCTM(c,CGRectGetMidX(bounds),CGRectGetMidY(bounds));
    CGContextScaleCTM(c,scale,scale);
    CGContextSetLineCap(c,kCGLineCapRound);
    CGContextSetLineJoin(c,kCGLineJoinRound);
    for (NSInteger key=1;key<=4;++key) {
        BOOL pressed=key==_pressedKey;
        // The tapered ends follow the cardinal hit regions and leave a clear hub.
        CGContextMoveToPoint(c,-12,-53);
        CGContextAddLineToPoint(c,12,-53);
        CGContextAddQuadCurveToPoint(c,21,-53,20,-44);
        CGContextAddLineToPoint(c,18,-26);
        CGContextAddQuadCurveToPoint(c,17.6,-22.5,14.5,-20.5);
        CGContextAddLineToPoint(c,3.5,-12.5);
        CGContextAddQuadCurveToPoint(c,0,-10,-3.5,-12.5);
        CGContextAddLineToPoint(c,-14.5,-20.5);
        CGContextAddQuadCurveToPoint(c,-17.6,-22.5,-18,-26);
        CGContextAddLineToPoint(c,-20,-44);
        CGContextAddQuadCurveToPoint(c,-21,-53,-12,-53);
        CGContextClosePath(c);
        if (pressed) CGContextSetRGBFillColor(c,1,.83,.55,.91);
        else CGContextSetRGBFillColor(c,.035,.04,.055,.54);
        CGContextSetRGBStrokeColor(c,1,.88,.67,pressed ? 1 : .58);
        CGContextSetLineWidth(c,pressed ? 1.5 : 1);
        CGContextDrawPath(c,kCGPathFillStroke);

        // Inset brass lip and a single high-contrast chevron.
        if (pressed) CGContextSetRGBStrokeColor(c,.12,.07,.035,.50);
        else CGContextSetRGBStrokeColor(c,1,.83,.57,.40);
        CGContextSetLineWidth(c,.85);
        CGContextMoveToPoint(c,-11,-49.5);
        CGContextAddLineToPoint(c,11,-49.5);
        CGContextStrokePath(c);
        if (pressed) CGContextSetRGBStrokeColor(c,.10,.07,.045,1);
        else CGContextSetRGBStrokeColor(c,1,.89,.70,.98);
        CGContextSetLineWidth(c,2.8);
        CGContextMoveToPoint(c,-8.5,-30);
        CGContextAddLineToPoint(c,0,-38);
        CGContextAddLineToPoint(c,8.5,-30);
        CGContextStrokePath(c);
        CGContextRotateCTM(c,M_PI_2);
    }
    CGContextRestoreGState(c);
}
@end
