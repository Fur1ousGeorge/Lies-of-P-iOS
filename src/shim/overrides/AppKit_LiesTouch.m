// iOS touch gamepad. Show on first launch unless a physical gamepad is present.
// The manual visibility preference survives gamepad connections and restarts.
// The game still receives standard GameController events and owns all handlers.
#import <UIKit/UIKit.h>
#import <GameController/GameController.h>
#import <math.h>

#import "LOPGlyphs.h"
#import "LOPLayout.h"
#import "LOPArrows.h"

static NSString *const LOPPadPreference = @"LOPShowTouchController";

@interface LOPPadElement : UIView
@property(nonatomic,weak) GCVirtualController *pad;
@property(nonatomic,copy) NSString *input;
@property(nonatomic,strong) UILabel *caption;
@property(nonatomic,strong) UIImageView *symbol;
@property(nonatomic,strong) UIView *thumb;
@property(nonatomic,strong) LOPArrows *arrows;
@property(nonatomic,strong) UIColor *accent;
@property(nonatomic) BOOL digital, camera, moved, jumped, classic, thumbLit;
@property(nonatomic,strong) UITouch *finger;
@property(nonatomic) CGPoint origin;
@property(nonatomic) NSTimeInterval began;
- (void)applyPoint:(CGPoint)pos pressed:(BOOL)pressed;
- (void)resetInput;
@end

@implementation LOPPadElement
- (void)installArrows {
    self.backgroundColor=UIColor.clearColor;
    _arrows=[[LOPArrows alloc] initWithFrame:self.bounds];
    [self addSubview:_arrows];
}
- (instancetype)initClassic:(NSString *)input text:(NSString *)text axis:(BOOL)axis {
    if ((self = [super initWithFrame:CGRectZero])) {
        _classic = YES;
        _input = [input copy];
        _digital = [input isEqualToString:GCInputDirectionPad];
        self.exclusiveTouch = NO;
        self.multipleTouchEnabled = NO;
        self.userInteractionEnabled = YES;
        self.accessibilityLabel = input;
        self.isAccessibilityElement = YES;
        self.accessibilityTraits = axis ? UIAccessibilityTraitAdjustable : UIAccessibilityTraitButton;
        self.opaque=NO;
        if (_digital) { [self installArrows]; return self; }
        self.layer.masksToBounds=YES;
        self.layer.borderWidth = 1;
        self.layer.borderColor = [UIColor colorWithWhite:1 alpha:.38].CGColor;
        self.backgroundColor = [UIColor colorWithWhite:.05 alpha:.32];
        if (axis) {
            _thumb = [UIView new];
            _thumb.layer.masksToBounds=YES;
            _thumb.backgroundColor = [UIColor colorWithWhite:.95 alpha:.35];
            _thumb.userInteractionEnabled = NO;
            [self addSubview:_thumb];
        }
        _caption = [UILabel new];
        _caption.userInteractionEnabled = NO;
        _caption.text = text;
        _caption.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        _caption.textAlignment = NSTextAlignmentCenter;
        _caption.textColor = [UIColor colorWithWhite:1 alpha:.9];
        _caption.shadowColor = [UIColor colorWithWhite:0 alpha:.6];
        _caption.shadowOffset = CGSizeMake(0,1);
        [self addSubview:_caption];
    }
    return self;
}
- (void)layoutClassic {
    CGFloat w = CGRectGetWidth(self.bounds), h = CGRectGetHeight(self.bounds);
    self.layer.cornerRadius = MIN(w,h)/2;
    _caption.frame = self.bounds;
    if (_thumb) {
        CGFloat s = .4 * w;
        _thumb.layer.cornerRadius = s/2;
        _thumb.bounds = CGRectMake(0,0,s,s);
        if (!_finger) _thumb.center = CGPointMake(w/2,h/2);
    }
}

- (instancetype)initWithInput:(NSString *)input text:(NSString *)text axis:(BOOL)axis {
    if ((self=[super initWithFrame:CGRectZero])) {
        _input=[input copy];
        _digital=[input isEqual:GCInputDirectionPad];
        _camera=[input isEqual:GCInputRightThumbstick];
        self.accessibilityLabel=text;
        self.isAccessibilityElement=YES;
        self.accessibilityTraits=axis?UIAccessibilityTraitAdjustable:UIAccessibilityTraitButton;
        self.multipleTouchEnabled=NO;
        self.opaque=NO;
        if (_digital) { [self installArrows]; return self; }
        _accent=[UIColor colorWithRed:1 green:.88 blue:.67 alpha:.96];
        if ([input isEqual:GCInputLeftShoulder] || [input isEqual:GCInputButtonY])
            _accent=[UIColor colorWithRed:.65 green:.87 blue:1 alpha:.98];
        if ([input isEqual:GCInputButtonB]) _accent=[UIColor colorWithRed:1 green:.68 blue:.48 alpha:.98];
        if (axis) {
            _thumb=[UIView new];
            _thumb.layer.masksToBounds=YES;
            _thumb.userInteractionEnabled=NO;
            _thumb.backgroundColor=[UIColor colorWithRed:.96 green:.88 blue:.76 alpha:.40];
            _thumb.layer.borderWidth=1;
            _thumb.layer.borderColor=[_accent colorWithAlphaComponent:.68].CGColor;
            _thumb.hidden=_camera;
            [self addSubview:_thumb];
        } else {
            NSString *glyph=[input isEqual:GCInputRightThumbstickButton] ? GCInputRightThumbstick : input;
            UIImage *icon=LOPGlyph(glyph);
            if (!icon && [input isEqual:GCInputButtonMenu]) icon=[UIImage systemImageNamed:@"line.3.horizontal"];
            if (!icon && [input isEqual:GCInputButtonOptions]) icon=[UIImage systemImageNamed:@"rectangle.on.rectangle"];
            _symbol=[[UIImageView alloc] initWithImage:[icon imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate]];
            _symbol.contentMode=UIViewContentModeScaleAspectFit;
            _symbol.tintColor=_accent;
            _symbol.userInteractionEnabled=NO;
            [self addSubview:_symbol];
            _caption=[UILabel new];
            _caption.userInteractionEnabled=NO;
            _caption.textAlignment=NSTextAlignmentCenter;
            _caption.textColor=[UIColor colorWithWhite:1 alpha:.93];
            _caption.shadowColor=[UIColor colorWithWhite:0 alpha:.9];
            _caption.shadowOffset=CGSizeMake(0,1);
            _caption.text=@{GCInputButtonA:@"A",GCInputButtonB:@"B",GCInputButtonX:@"X",GCInputButtonY:@"Y",
                GCInputLeftShoulder:@"LB",GCInputRightShoulder:@"RB",GCInputLeftTrigger:@"LT",
                GCInputRightTrigger:@"RT",GCInputRightThumbstickButton:@"R3"}[input];
            if (!icon) _caption.text=_caption.text ?: text;
            [self addSubview:_caption];
        }
        if (!_camera) {
            self.layer.masksToBounds=YES;
            self.layer.borderWidth=1;
            self.layer.borderColor=[_accent colorWithAlphaComponent:.52].CGColor;
            self.backgroundColor=[UIColor colorWithRed:.035 green:.04 blue:.055 alpha:axis?.26:.48];
        }
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    if (_digital) { _arrows.frame=self.bounds; return; }
    if (_classic) { [self layoutClassic]; return; }
    CGFloat w=self.bounds.size.width;
    if (!_camera) self.layer.cornerRadius=w*.5;
    if (_thumb) {
        CGFloat d=_camera ? 36 : w*.40;
        _thumb.layer.cornerRadius=d/2;
        _thumb.bounds=CGRectMake(0,0,d,d);
        if (!_finger) _thumb.center=CGPointMake(w/2,w/2);
        return;
    }
    BOOL labelled=_caption.text.length && _symbol.image;
    CGFloat size=labelled ? w*.47 : w*.43;
    _symbol.frame=CGRectMake((w-size)/2, (labelled?.14:.285)*w,size,size);
    _caption.font=[UIFont systemFontOfSize:MAX(9,MIN(12,w*.18)) weight:UIFontWeightBold];
    _caption.frame=labelled ? CGRectMake(0,w*.60,w,w*.27) : self.bounds;
}
- (void)drawRect:(CGRect)rect {
    if (_camera || _classic || _digital) return;
    CGFloat w=self.bounds.size.width,r=w/2;
    CGContextRef c=UIGraphicsGetCurrentContext();
    CGContextTranslateCTM(c,r,r);
    CGContextSetLineCap(c,kCGLineCapRound);
    CGContextSetLineJoin(c,kCGLineJoinRound);
    for (int i=0;i<4;i++) {
        if (_thumb) {
            CGFloat x=r*.072,y=r*.85;
            CGContextSetStrokeColorWithColor(c,[_accent colorWithAlphaComponent:.62].CGColor);
            CGContextSetLineWidth(c,1.5);
            CGContextMoveToPoint(c,-x,-y+x*.6);
            CGContextAddLineToPoint(c,0,-y-x*.35);
            CGContextAddLineToPoint(c,x,-y+x*.6);
            CGContextStrokePath(c);
        } else {
            CGContextSetStrokeColorWithColor(c,[_accent colorWithAlphaComponent:.40].CGColor);
            CGContextSetLineWidth(c,.75);
            CGContextAddArc(c,0,0,r-3.4,.18,1.39,0);
            CGContextStrokePath(c);
        }
        CGContextRotateCTM(c,M_PI_2);
    }
}
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)event {
    if (_camera) return [super pointInside:p withEvent:event];
    // The classic shoulder keys are wider than they are tall.
    CGFloat w=self.bounds.size.width,h=self.bounds.size.height,r=MIN(w,h)/2;
    return hypot(p.x-MAX(r,MIN(w-r,p.x)),p.y-MAX(r,MIN(h-r,p.y)))<=r;
}
- (void)applyPoint:(CGPoint)pos pressed:(BOOL)pressed {
    if (!_thumb && !_digital) {
        if (_classic) {
            self.backgroundColor=pressed ? [UIColor colorWithRed:.15 green:.38 blue:.42 alpha:.65] :
                [UIColor colorWithWhite:.05 alpha:.32];
        } else {
            self.backgroundColor=pressed ? [_accent colorWithAlphaComponent:.82] :
                [UIColor colorWithRed:.035 green:.04 blue:.055 alpha:.48];
            _symbol.tintColor=pressed ? UIColor.blackColor : _accent;
            _caption.textColor=pressed ? UIColor.blackColor : [UIColor colorWithWhite:1 alpha:.93];
        }
        [_pad setValue:pressed ? 1 : 0 forButtonElement:_input];
        return;
    }
    CGFloat r=_camera ? 58 : MAX(1,self.bounds.size.width/2);
    CGPoint center=_camera ? _origin : CGPointMake(r,r);
    if (!pressed) pos=center;
    CGFloat x=(pos.x-center.x)/(r*.68),y=(center.y-pos.y)/(r*.68);
    CGFloat d=hypot(x,y);
    if (d<(_digital?.32:.14)) x=y=0;
    else if (_digital) {
        // A cardinal press changes just one belt slot or weapon.
        if (fabs(x)>fabs(y)) {x=copysign(1,x); y=0;} else {x=0; y=copysign(1,y);}
    } else {
        CGFloat k=MIN(1,(d-.14)/.86)/d;
        x*=k; y*=k;
        if (_camera && d>1) {
            center=CGPointMake(pos.x-x*r*.68,pos.y+y*r*.68);
            _origin=center;
        }
    }
    if (_digital) {
        [_arrows setDirectionX:x y:y];
    } else {
        _thumb.center=CGPointMake(center.x+x*r*(_camera?.68:.45),center.y-y*r*(_camera?.68:.45));
        if (_camera) _thumb.hidden=!pressed || !_moved;
        BOOL lit=pressed && (x!=0 || y!=0);
        if (_thumbLit!=lit) {
            _thumbLit=lit;
            if (_classic) _thumb.backgroundColor=lit ? [UIColor colorWithRed:.34 green:.84 blue:.91 alpha:.85] :
                [UIColor colorWithWhite:.95 alpha:.35];
            else _thumb.backgroundColor=lit ? [_accent colorWithAlphaComponent:.86] :
                [UIColor colorWithRed:.96 green:.88 blue:.76 alpha:.40];
        }
    }
    [_pad setPosition:CGPointMake(x,y) forDirectionPadElement:_input];
}
- (void)jump {
    _jumped=YES;
    GCVirtualController *target=_pad;
    [target setValue:1 forButtonElement:GCInputLeftThumbstickButton];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,95*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if (self.pad==target) [target setValue:0 forButtonElement:GCInputLeftThumbstickButton];
    });
}
- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (_finger || !_pad) return;
    _finger=touches.anyObject;
    if (!_finger) return;
    _origin=[_finger locationInView:self];
    _began=_finger.timestamp;
    _moved=NO; _jumped=NO;
    [self applyPoint:_origin pressed:YES];
    static unsigned count;
    if (count++<20) NSLog(@"LOP touch began %@ connected=%d",_input,_pad.controller!=nil);
}
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_finger || ![touches containsObject:_finger]) return;
    CGPoint p=[_finger locationInView:self];
    if (hypot(p.x-_origin.x,p.y-_origin.y)>7) _moved=YES;
    if (_thumb || _digital) [self applyPoint:p pressed:YES];
    if (!_classic && [_input isEqual:GCInputButtonB] && !_jumped && _finger.timestamp-_began>.26 &&
        _origin.y-p.y>38 && _origin.y-p.y>fabs(p.x-_origin.x)) [self jump];
}
- (void)resetInput {
    _finger=nil;
    [self applyPoint:CGPointZero pressed:NO];
}
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    if (!_finger || ![touches containsObject:_finger]) return;
    if (!_classic && [_input isEqual:GCInputLeftThumbstick] && !_moved && _finger.timestamp-_began<.24 &&
        hypot(_origin.x-self.bounds.size.width/2,_origin.y-self.bounds.size.height/2)<15) [self jump];
    [self resetInput];
}
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event {
    [self resetInput];
}
@end

#import "LOPViewport.h"
#import "LOPSplitPanel.h"
@interface LOPPadHUD : UIView
@property(nonatomic,strong) LOPSplitPanel *panel;
@property(nonatomic,strong) UIButton *toggle;
@property(nonatomic,strong) NSMutableDictionary<NSString *,LOPPadElement *> *controls;
@property(nonatomic,strong) GCVirtualController *pad;
@property(nonatomic,strong) GCController *lastVirtual;
@property(nonatomic) NSUInteger generation;
@property(nonatomic) NSUInteger attempts;
@property(nonatomic) BOOL pending, classic;
@property(nonatomic) CGSize lastBounds;
- (void)buildControls;
- (void)refresh;
- (void)retirePad;
@property(nonatomic) BOOL connecting;
@property(nonatomic) BOOL active;
@property(nonatomic) BOOL failed;
@end

@implementation LOPPadHUD
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *hit = [super hitTest:point withEvent:event];
    return hit == self ? nil : hit; // let touches outside the controls reach the game
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        self.multipleTouchEnabled = YES;
        self.hidden = YES;
        [NSUserDefaults.standardUserDefaults registerDefaults:@{LOPPadPreference:@YES}];
        [self buildControls];
        _toggle = [UIButton buttonWithType:UIButtonTypeSystem];
        _toggle.tintColor = UIColor.whiteColor;
        _toggle.layer.cornerRadius = 22;
        [_toggle addTarget:self action:@selector(togglePad) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_toggle];
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        for (NSString *event in @[@"LOPLayoutChanged",@"LOPVirtualDisplayChanged",@"LOPTouchPreferenceChanged",GCControllerDidConnectNotification,GCControllerDidDisconnectNotification,
                                 UISceneDidActivateNotification,UISceneWillDeactivateNotification,
                                 UISceneDidDisconnectNotification]) {
            [nc addObserver:self selector:@selector(event:) name:event object:nil];
        }
    }
    return self;
}
- (void)buildControls {
    _classic=[NSUserDefaults.standardUserDefaults boolForKey:@"LOPClassicControls"];
    // Keep the virtual GCController connected when changing the artwork.
    for (LOPPadElement *el in _controls.allValues) {
        [el resetInput];
        el.pad=nil;
        [el removeFromSuperview];
    }
    [_pad setValue:0 forButtonElement:GCInputLeftThumbstickButton];
    _controls=[NSMutableDictionary new];
    NSArray *keys=@[GCInputLeftThumbstick,GCInputDirectionPad,GCInputLeftTrigger,GCInputButtonY,
        GCInputRightThumbstickButton,GCInputLeftShoulder,GCInputRightShoulder,GCInputRightTrigger,
        GCInputButtonB,GCInputButtonA,GCInputButtonX,GCInputButtonOptions,GCInputButtonMenu,
        GCInputRightThumbstick,GCInputLeftThumbstickButton];
    NSArray *classic=@[@"L",@"✛",@"LT",@"Y",@"R3",@"LB",@"RB",@"RT",@"B",@"A",@"X",@"⋯",@"☰",@"R",@"L3"];
    NSArray *names=@[@"Move, tap center to jump",@"Belts, Legion Arm and weapon",@"Legion Arm",@"Fable Art",
        @"Lock on",@"Guard",@"Attack",@"Heavy attack",@"Dodge or sprint",@"Interact",@"Use belt item",
        @"Details",@"Menu",@"Camera",@"Jump"];
    for (NSUInteger i=0;i<keys.count;i++) {
        NSString *key=keys[i];
        BOOL axis=i==Move || i==Switch || [key isEqual:GCInputRightThumbstick];
        LOPPadElement *el=_classic ? [[LOPPadElement alloc] initClassic:key text:classic[i] axis:axis]
                                  : [[LOPPadElement alloc] initWithInput:key text:names[i] axis:axis];
        el.hidden=YES;
        _controls[key]=el;
        if (el.camera) [self insertSubview:el atIndex:0];
        else [self addSubview:el];
    }
    if (_toggle) [self bringSubviewToFront:_toggle];
    [self setNeedsLayout];
    NSLog(@"LOP touch layout %@",_classic?@"Default":@"Krat Combat");
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGRect safe = UIEdgeInsetsInsetRect(self.bounds,self.safeAreaInsets);
    BOOL split=LOPSplitActive(self.bounds);
    CGFloat half=self.bounds.size.height*.5;
    _panel.hidden=!split;
    if (split) {
        _panel.frame=CGRectMake(0,half,self.bounds.size.width,half);
        safe.origin.y=half+57;
        safe.size.height=half-57-self.safeAreaInsets.bottom;
    }
    _panel.cameraHintRect=_classic || self.hidden || _controls[GCInputRightThumbstick].hidden ? CGRectNull :
        CGRectMake(safe.origin.x+safe.size.width*.5,57+safe.size.height*.53,
                   safe.size.width*.115,safe.size.height*.23);
    CGFloat w = safe.size.width, h = safe.size.height;
    if (w < 1 || h < 1) return;
    if (!CGSizeEqualToSize(_lastBounds,safe.size)) {
        _lastBounds=safe.size;
        for (LOPPadElement *el in _controls.allValues) if (el.finger) [el resetInput];
    }
    if (!_classic) {
        LOPCircle a[SlotCount]; LOPLayoutMode(w,h,a,split);
        NSArray *keys=@[GCInputLeftThumbstick,GCInputDirectionPad,GCInputLeftTrigger,GCInputButtonY,
            GCInputRightThumbstickButton,GCInputLeftShoulder,GCInputRightShoulder,GCInputRightTrigger,
            GCInputButtonB,GCInputButtonA,GCInputButtonX,GCInputButtonOptions,GCInputButtonMenu];
        for (int i=0;i<SlotCount;i++) {
            LOPCircle v=a[i];
            _controls[keys[i]].frame=CGRectMake(safe.origin.x+v.x-v.d/2,safe.origin.y+v.y-v.d/2,v.d,v.d);
        }
        _controls[GCInputRightThumbstick].frame=CGRectMake(CGRectGetMidX(safe),safe.origin.y+(split?0:.115*h),w*.5,split?h:h*.885);
        _toggle.frame=CGRectMake(CGRectGetMidX(safe)-22,CGRectGetMaxY(safe)-51,44,44);
        return;
    }
    CGFloat l = CGRectGetMinX(safe), r = CGRectGetMaxX(safe), c = CGRectGetMidX(safe);
    CGFloat t = CGRectGetMinY(safe), b = CGRectGetMaxY(safe);
    void (^place)(NSString *,CGFloat,CGFloat,CGFloat,CGFloat) =
    ^(NSString *key,CGFloat x,CGFloat y,CGFloat width,CGFloat height) {
        UIView *v = key ? self.controls[key] : self.toggle;
        v.frame = CGRectMake(x-width/2,y-height/2,width,height);
        if (!key) v.layer.cornerRadius = MIN(width,height)/2;
    };
    void (^face)(CGFloat,CGFloat,CGFloat) = ^(CGFloat x,CGFloat y,CGFloat scale) {
        CGFloat d = 44*scale, side = 49*scale;
        place(GCInputButtonA,x,y+d,side,side);
        place(GCInputButtonB,x+d,y,side,side);
        place(GCInputButtonX,x-d,y,side,side);
        place(GCInputButtonY,x,y-d,side,side);
    };
    void (^menu)(CGFloat,CGFloat) = ^(CGFloat y,CGFloat scale) {
        CGFloat d = MIN(44,44*scale);
        place(GCInputButtonOptions,c-52*scale,y,d,d);
        place(nil,c,y,d,d);
        place(GCInputButtonMenu,c+52*scale,y,d,d);
    };

    if (!split && h > w) {
        // 16:10 is the tallest game viewport. Reserve the letterboxed bands
        // above and below it for the controls when the Duo is upright.
        CGFloat bar = MIN((h - w/1.6)/2, .36*h);
        CGFloat k = MIN(1.16, MIN(w/520,bar/168));
        BOOL narrow = w < 485 && bar > 189;
        CGFloat key = MIN(1, MIN(w/330,bar/112));
        CGFloat shoulderY = t + bar - 34*key;
        CGFloat shoulderW = 64*key;
        place(GCInputLeftShoulder,l+42*key,shoulderY,shoulderW,44*key);
        place(GCInputLeftTrigger,l+114*key,shoulderY,shoulderW,44*key);
        place(GCInputRightShoulder,r-42*key,shoulderY,shoulderW,44*key);
        place(GCInputRightTrigger,r-114*key,shoulderY,shoulderW,44*key);
        menu(w >= 470 ? shoulderY : shoulderY-51*key,key);
        if (narrow) {
            // On compact phones stack the sticks and buttons in two rows.
            CGFloat s = MIN(1.08, MIN(w/352,bar/258));
            CGFloat x = 87*s, y = b-64*s;
            place(GCInputLeftThumbstick,l+x,y,116*s,116*s);
            place(GCInputRightThumbstick,r-x,y,116*s,116*s);
            place(GCInputLeftThumbstickButton,c-24*s,y,44*s,44*s);
            place(GCInputRightThumbstickButton,c+24*s,y,44*s,44*s);
            place(GCInputDirectionPad,l+x,b-186*s,102*s,102*s);
            face(r-x,b-189*s,.94*s);
        } else {
            CGFloat y = b - 75*k;
            place(GCInputLeftThumbstick,l+69*k,y,120*k,120*k);
            place(GCInputDirectionPad,l+186*k,b-54*k,96*k,96*k);
            place(GCInputLeftThumbstickButton,l+186*k,b-130*k,44*k,44*k);
            place(GCInputRightThumbstick,r-210*k,b-58*k,106*k,106*k);
            place(GCInputRightThumbstickButton,r-210*k,b-137*k,44*k,44*k);
            face(r-76*k,y,k);
        }
    } else {
        // Keep the top status bars clear. The inner controls leave the bottom
        // item and weapon panels visible. The center strip sits below prompts.
        CGFloat s = MIN(1.18, MIN(w/620,h/365));
        CGFloat shoulderY = t + .235*h;
        CGFloat left = l + MAX(78*s, .095*w);
        CGFloat right = r - MAX(113*s, 46+69*s);
        CGFloat dx = 93*s;
        place(GCInputLeftShoulder,left-34*s,shoulderY,65*s,44*s);
        place(GCInputLeftTrigger,left+39*s,shoulderY,65*s,44*s);
        place(GCInputRightShoulder,right+35*s,shoulderY,65*s,44*s);
        place(GCInputRightTrigger,right-38*s,shoulderY,65*s,44*s);
        CGFloat stickY = t + MAX(.46*h, .235*h+86*s);
        place(GCInputLeftThumbstick,left,stickY,118*s,118*s);
        place(GCInputLeftThumbstickButton,left+dx,stickY-3*s,44*s,44*s);
        place(GCInputRightThumbstickButton,right-dx,stickY-3*s,44*s,44*s);
        CGFloat inset = MAX(212*s,.245*w);
        place(GCInputDirectionPad,l+inset,t+.70*h,100*s,100*s);
        place(GCInputRightThumbstick,r-inset,t+.71*h,116*s,116*s);
        face(right,t+.53*h,s);
        menu(b-26*s,s);
    }
}
- (void)safeAreaInsetsDidChange {
    [super safeAreaInsetsDidChange];
    [self setNeedsLayout];
}
- (BOOL)hasPhysical {
    GCController *own = _pad.controller;
    for (GCController *gc in GCController.controllers) {
        if (gc == own || gc == _lastVirtual || !gc.extendedGamepad) continue;
        // iOS can deliver the connect before the virtual pad's reply, and
        // still list a retiring touch controller during a Bluetooth handoff.
        if ([gc.productCategory isEqualToString:@"Touch Controller"]) continue;
        return YES;
    }
    return NO;
}
- (void)event:(NSNotification *)note {
    if ([note.name isEqual:@"LOPLayoutChanged"] || [note.name isEqual:@"LOPVirtualDisplayChanged"]) {
        [self setNeedsLayout];
        return;
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([note.name isEqual:@"LOPTouchPreferenceChanged"] &&
            self.classic!=[NSUserDefaults.standardUserDefaults boolForKey:@"LOPClassicControls"]) [self buildControls];
        if ([note.object isKindOfClass:UIWindowScene.class] && note.object != self.window.windowScene) return;
        if ([note.name isEqual:UISceneDidActivateNotification]) {
            self.active = YES;
            self.failed = NO;
            self.attempts = 0;
        }
        if ([note.name isEqual:UISceneWillDeactivateNotification] ||
            [note.name isEqual:UISceneDidDisconnectNotification]) self.active = NO;
        if ([note.name isEqual:UISceneDidDisconnectNotification] ||
            ([note.name isEqual:GCControllerDidDisconnectNotification] &&
             self.pad && (note.object == self.lastVirtual || note.object == self.pad.controller))) {
            [self retirePad];
        }
        [self refresh];
        // The framework's live list can lag its notification.
        for (NSNumber *ms in @[@350,@1100]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,ms.intValue*NSEC_PER_MSEC),
                           dispatch_get_main_queue(),^{ if (self.window) [self refresh]; });
        }
    });
}
- (void)togglePad {
    BOOL want = _failed || ![NSUserDefaults.standardUserDefaults boolForKey:LOPPadPreference];
    _failed = NO;
    _attempts = 0;
    [NSUserDefaults.standardUserDefaults setBool:want forKey:LOPPadPreference];
    [self refresh];
}
- (void)retirePad {
    ++_generation;
    _pending = NO;
    _connecting = NO;
    GCVirtualController *retired = _pad;
    for (LOPPadElement *el in _controls.allValues) {
        [el resetInput];
        el.pad = nil;
        el.hidden = YES;
    }
    if (retired.controller) [retired setValue:0 forButtonElement:GCInputLeftThumbstickButton];
    _pad = nil;
    if (retired.controller) _lastVirtual = retired.controller;
    [retired disconnect];
}
- (void)connectionFailed {
    [self retirePad];
    _failed = ++_attempts >= 2;
    [self refresh];
}
- (void)scheduleConnection {
    if (_pending || _pad || _failed) return;
    _pending = YES;
    NSUInteger token = ++_generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,300*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
        if (token != self.generation) return;
        self.pending = NO;
        if (!self.active || !self.window || [self hasPhysical] ||
            ![NSUserDefaults.standardUserDefaults boolForKey:LOPPadPreference]) {
            [self refresh];
            return;
        }
        GCVirtualControllerConfiguration *config = [GCVirtualControllerConfiguration new];
        config.hidden = YES;
        config.elements = [NSSet setWithArray:self.controls.allKeys];
        self.connecting = YES;
        self.lastVirtual = nil;
        self.pad = [[GCVirtualController alloc] initWithConfiguration:config];
        __weak GCVirtualController *attempt = self.pad;
        [self.pad connectWithReplyHandler:^(NSError *error) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (token != self.generation) {
                    if (!error && attempt != self.pad) [attempt disconnect];
                    return;
                }
                self.connecting = NO;
                if (error || !self.pad.controller.extendedGamepad) {
                    NSLog(@"LOP touch connection failed %@",error);
                    [self connectionFailed];
                    return;
                }
                self.lastVirtual = self.pad.controller;
                // Allow the controller list to catch up before marking the
                // connection usable. A timed-out attempt cannot replace a newer one.
                if (![GCController.controllers containsObject:self.lastVirtual]) {
                    self.connecting = YES;
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,350*NSEC_PER_MSEC),dispatch_get_main_queue(),^{
                        if (token != self.generation) return;
                        self.connecting = NO;
                        [self refresh];
                    });
                    return;
                }
                NSLog(@"LOP touch controller ready %@", self.lastVirtual.productCategory);
                [self refresh];
            });
        }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,4*NSEC_PER_SEC),dispatch_get_main_queue(),^{
            if (token == self.generation && self.connecting) [self connectionFailed];
        });
    });
}
- (void)refresh {
    BOOL physical = [self hasPhysical];
    BOOL want = [NSUserDefaults.standardUserDefaults boolForKey:LOPPadPreference];
    if (physical) { _attempts = 0; _failed = NO; }
    if (physical || !want || !_active || !self.window) {
        if (_pad || _pending) [self retirePad];
    } else if (_pad && !_connecting &&
               (!_pad.controller.extendedGamepad || _pad.controller != _lastVirtual ||
                ![GCController.controllers containsObject:_lastVirtual])) {
        NSLog(@"LOP touch replacing stale controller");
        [self connectionFailed];
        return;
    }
    if (_active && self.window && !physical && want && !_failed && !_pad) [self scheduleConnection];
    self.hidden = !_active || physical || _connecting || _pending;
    BOOL ready = !self.hidden && _pad.controller.extendedGamepad != nil;
    if (ready) _attempts = 0;
    [self setNeedsLayout];
    _toggle.hidden=!_classic && !_failed && want;
    _toggle.accessibilityLabel = _failed ? @"Retry touch controls" : ready ? @"Hide touch controls" : @"Show touch controls";
    NSString *icon = _failed ? @"exclamationmark.triangle" : ready ? @"gamecontroller.fill" : @"gamecontroller";
    [_toggle setImage:[UIImage systemImageNamed:icon] forState:UIControlStateNormal];
    _toggle.backgroundColor = [UIColor colorWithWhite:.04 alpha:ready ? .46 : .29];
    for (LOPPadElement *el in _controls.allValues) {
        if (!ready && (el.pad || el.finger)) [el resetInput];
        el.pad = ready ? _pad : nil;
        el.hidden = !ready || (!_classic && [el.input isEqual:GCInputLeftThumbstickButton]);
    }
}
@end


// The host window stays key. Adding a transparent sibling of the game's root
// view keeps the button above the Metal layer without stealing keyboard focus.
__attribute__((constructor)) static void LOPObserveTouchScene(void) {
    @autoreleasepool {
        [NSNotificationCenter.defaultCenter addObserverForName:UISceneDidActivateNotification
            object:nil queue:nil usingBlock:^(NSNotification *note) {
            if (![note.object isKindOfClass:UIWindowScene.class]) return;
            UIWindowScene *scene = note.object;
            dispatch_async(dispatch_get_main_queue(), ^{
                UIWindow *window = scene.keyWindow;
                if (!window || scene.activationState != UISceneActivationStateForegroundActive) return;
                for (UIView *v in window.subviews) if ([v isKindOfClass:LOPPadHUD.class]) return;
                LOPPadHUD *hud = [[LOPPadHUD alloc] initWithFrame:window.bounds];
                hud.panel=[[LOPSplitPanel alloc] initWithFrame:CGRectZero];
                hud.panel.hidden=YES;
                [window addSubview:hud.panel];
                [window addSubview:hud];
                extern void LOPInstallCloud(UIWindow *); LOPInstallCloud(window);
                hud.active = YES;
                [hud refresh];
            });
        }];
    }
}
