#pragma once
#import <UIKit/UIKit.h>
#import <math.h>

extern double LOPLatestFPS(void);
extern NSString *LOPActivePreset(void);
extern NSString *LOPCloudStatus(void);

@interface LOPSplitPanel : UIView
// Local coordinates. CGRectZero selects the default zone, CGRectNull hides it.
@property(nonatomic) CGRect cameraHintRect;
@end

static UIColor *LOPBrass(CGFloat a) {
    return [UIColor colorWithRed:.91 green:.76 blue:.53 alpha:a];
}

// Only report an upload if the engine confirmed all files. A selected folder
// alone tells us nothing about the progress on another device.
static NSString *LOPShortCloudStatus(NSString *result) {
    if (!result.length) return @"Check";
    if ([result isEqual:@"Connected. Progress matches the folder and iCloud confirms the upload."])
        return @"Uploaded";
    if ([result containsString:@"not yet confirmed"] || [result hasPrefix:@"Upload pending"])
        return @"Pending";
    if ([result containsString:@"upload error"]) return @"Error";
    if ([result containsString:@"Conflicting"]) return @"Conflict";
    if ([result containsString:@"paused"]) return @"Paused";
    if ([result hasPrefix:@"Checking"] || [result containsString:@"still checking"]) return @"Checking";
    if ([result hasPrefix:@"Waiting"]) return @"Waiting";
    if ([result hasPrefix:@"Mac progress ready"]) return @"Restart";
    if ([result hasPrefix:@"Mac progress restored"]) return @"Restored";
    if ([result hasPrefix:@"Ready to check"]) return @"Ready";
    if ([result hasPrefix:@"Backup verified"] || [result hasPrefix:@"Local progress matches"]) return @"In folder";
    return @"Review";
}

// UIDevice monitoring is shared. Restore the original state on last release.
static NSUInteger LOPPanelBatteryUsers;
static BOOL LOPPanelStartedBattery;

@implementation LOPSplitPanel {
    UILabel *_fps, *_power;
    UIButton *_profile, *_cloud;
    NSTimer *_timer;
    CGFloat _columns[4];
    BOOL _compact;
}

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.opaque = YES;
        self.contentMode = UIViewContentModeRedraw;
        self.clipsToBounds = YES;
        self.multipleTouchEnabled = YES;
    }
    return self;
}

- (void)setCameraHintRect:(CGRect)r {
    if (CGRectEqualToRect(r,_cameraHintRect)) return;
    _cameraHintRect = r;
    [self setNeedsDisplay];
}

// The rest of the panel is artwork only. Sticks, camera and the separate
// settings button keep their own hit targets, including during multi-touch.
- (UIView *)hitTest:(CGPoint)point withEvent:(UIEvent *)event {
    UIView *v = [super hitTest:point withEvent:event];
    return v == self ? nil : v;
}

- (void)openSettings:(UIButton *)sender {
    [NSNotificationCenter.defaultCenter postNotificationName:
        sender == _cloud ? @"LOPOpenSync" : @"LOPOpenDisplay" object:nil];
}

- (UILabel *)metric:(NSString *)title {
    UILabel *label = [[UILabel alloc] initWithFrame:CGRectZero];
    label.accessibilityLabel = title;
    label.textAlignment = NSTextAlignmentCenter;
    label.textColor = [UIColor colorWithWhite:.95 alpha:1];
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = .72;
    [self addSubview:label];
    return label;
}

- (UIButton *)option:(NSString *)label icon:(NSString *)icon {
    UIButtonConfiguration *style = UIButtonConfiguration.plainButtonConfiguration;
    style.contentInsets = NSDirectionalEdgeInsetsMake(0,3,0,3);
    style.imagePadding = 6;
    style.baseForegroundColor = [UIColor colorWithWhite:.94 alpha:1];
    style.image = [[UIImage systemImageNamed:icon] imageWithTintColor:LOPBrass(1)
                                                       renderingMode:UIImageRenderingModeAlwaysOriginal];
    style.preferredSymbolConfigurationForImage =
        [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightMedium];
    UIButton *button = [UIButton buttonWithConfiguration:style primaryAction:nil];
    button.accessibilityLabel = label;
    [button addTarget:self action:@selector(openSettings:) forControlEvents:UIControlEventTouchUpInside];
    button.titleLabel.adjustsFontSizeToFitWidth = YES;
    button.titleLabel.minimumScaleFactor = .71;
    button.titleLabel.numberOfLines = 1;
    [self addSubview:button];
    return button;
}

- (void)updateOption:(UIButton *)button title:(NSString *)title value:(NSString *)value {
    if ([button.accessibilityValue isEqual:value] && [button.configuration.attributedTitle.string isEqual:title]) return;
    button.accessibilityValue = value;
    UIButtonConfiguration *style = button.configuration;
    style.attributedTitle = [[NSAttributedString alloc] initWithString:title attributes:@{
        NSFontAttributeName:[UIFont systemFontOfSize:_compact ? 12 : 15 weight:UIFontWeightMedium]}];
    button.configuration = style;
}

- (void)readMetrics {
    double fps = LOPLatestFPS();
    BOOL valid = isfinite(fps) && fps > 0;
    NSString *count = valid ? [NSString stringWithFormat:@"%.0f",fps] : @"—";
    _fps.text = [count stringByAppendingString:@" FPS"];
    _fps.accessibilityValue = valid ? count : @"Unavailable";
    float level = UIDevice.currentDevice.batteryLevel;
    NSString *percent = level < 0 ? @"—" : [NSString stringWithFormat:@"%.0f%%",100*level];
    NSString *powerValue = level < 0 ? @"Unavailable" : percent;
    if (![_power.accessibilityValue isEqual:powerValue]) {
        _power.accessibilityValue = powerValue;
        _power.text = percent;
        if (!_compact && level >= 0) {
            int step = (int)roundf(4*level)*25;
            NSString *name = [NSString stringWithFormat:@"battery.%dpercent",step];
            UIImage *battery = [UIImage systemImageNamed:name withConfiguration:
                [UIImageSymbolConfiguration configurationWithPointSize:15 weight:UIImageSymbolWeightMedium]];
            if (battery) {
                NSTextAttachment *symbol = [NSTextAttachment new];
                symbol.image = [battery imageWithTintColor:LOPBrass(1) renderingMode:UIImageRenderingModeAlwaysOriginal];
                NSMutableAttributedString *text = [[NSAttributedString attributedStringWithAttachment:symbol] mutableCopy];
                [text appendAttributedString:[[NSAttributedString alloc] initWithString:[@" " stringByAppendingString:percent]]];
                _power.attributedText = text;
            }
        }
    }
    NSString *preset = LOPActivePreset();
    [self updateOption:_profile title:preset ?: @"—" value:preset ?: @"Unavailable"];
    BOOL configured = [NSUserDefaults.standardUserDefaults dataForKey:@"LOPCloudFolderBookmark.v1"].length > 0;
    NSString *result = configured ? LOPCloudStatus() : nil;
    [self updateOption:_cloud title:configured ? LOPShortCloudStatus(result) : @"Off"
                         value:configured ? (result ?: @"Not checked") : @"Off"];
}

- (BOOL)visibleNow {
    if (!self.window || CGRectIsEmpty(self.bounds) ||
        self.window.windowScene.activationState != UISceneActivationStateForegroundActive) return NO;
    for (UIView *v = self; v; v = v.superview) if (v.hidden || v.alpha < .01) return NO;
    return YES;
}

- (void)stopMetrics {
    if (!_timer) return;
    [_timer invalidate];
    _timer = nil;
    if (--LOPPanelBatteryUsers == 0 && LOPPanelStartedBattery) UIDevice.currentDevice.batteryMonitoringEnabled = NO;
}

- (void)updateVisibility {
    if (![self visibleNow]) { [self stopMetrics]; return; }
    if (_timer) return;
    if (!_fps) {
        _fps = [self metric:@"Frames per second"];
        _power = [self metric:@"Battery"];
        _profile = [self option:@"Graphics preset" icon:@"display"];
        _cloud = [self option:@"iCloud saves" icon:@"icloud"];
        [self setNeedsLayout];
    }
    if (LOPPanelBatteryUsers++ == 0) {
        LOPPanelStartedBattery = !UIDevice.currentDevice.batteryMonitoringEnabled;
        if (LOPPanelStartedBattery) UIDevice.currentDevice.batteryMonitoringEnabled = YES;
    }
    __weak LOPSplitPanel *weakPanel = self;
    _timer = [NSTimer timerWithTimeInterval:1 repeats:YES block:^(NSTimer *timer) {
        LOPSplitPanel *panel = weakPanel;
        if (!panel) { [timer invalidate]; return; }
        if (![panel visibleNow]) [panel stopMetrics];
        else [panel readMetrics];
    }];
    _timer.tolerance = .12;
    [NSRunLoop.mainRunLoop addTimer:_timer forMode:NSRunLoopCommonModes];
    [self readMetrics];
}
- (void)sceneEvent:(NSNotification *)note {
    if ([note.name isEqual:UISceneWillDeactivateNotification] ||
        [note.name isEqual:UIWindowDidBecomeHiddenNotification]) [self stopMetrics];
    else [self updateVisibility];
}
- (void)didMoveToWindow {
    [super didMoveToWindow];
    NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
    [nc removeObserver:self];
    if (self.window) {
        for (NSString *name in @[UISceneWillDeactivateNotification,UISceneDidActivateNotification])
            [nc addObserver:self selector:@selector(sceneEvent:) name:name object:self.window.windowScene];
        for (NSString *name in @[UIWindowDidBecomeHiddenNotification,UIWindowDidBecomeVisibleNotification])
            [nc addObserver:self selector:@selector(sceneEvent:) name:name object:self.window];
    }
    [self updateVisibility];
}
- (void)setHidden:(BOOL)hidden {
    [super setHidden:hidden];
    [self updateVisibility];
}
- (void)setAlpha:(CGFloat)alpha {
    [super setAlpha:alpha];
    [self updateVisibility];
}
- (void)dealloc { [self stopMetrics]; }

- (void)layoutSubviews {
    [super layoutSubviews];
    [self updateVisibility];
    if (!_fps) return;
    CGFloat available = MAX(0,self.bounds.size.width - 60);
    BOOL compact = available < 430;
    if (_columns[3] != available) [self setNeedsDisplay];
    _columns[0] = floor(available*(compact ? .19 : .185));
    _columns[1] = floor(available*(compact ? .35 : .39));
    _columns[2] = floor(available*(compact ? .705 : .71));
    _columns[3] = available;
    _fps.frame = CGRectMake(3,0,MAX(0,_columns[0]-6),57);
    _power.frame = CGRectMake(_columns[0]+2,0,MAX(0,_columns[1]-_columns[0]-4),57);
    _profile.frame = CGRectMake(_columns[1],0,_columns[2]-_columns[1],57);
    _cloud.frame = CGRectMake(_columns[2],0,_columns[3]-_columns[2],57);
    _fps.font = _power.font = [UIFont monospacedDigitSystemFontOfSize:compact ? 12 : 15 weight:UIFontWeightSemibold];
    if (compact != _compact) {
        _compact = compact;
        _profile.accessibilityValue = _cloud.accessibilityValue = _power.accessibilityValue = nil;
        if (_timer) [self readMetrics];
    }
}

- (void)drawHint:(CGRect)r {
    if (CGRectIsNull(r) || r.size.width < 64 || r.size.height < 42) return;
    CGFloat x = CGRectGetMidX(r), y = CGRectGetMidY(r);
    CGFloat dx = MIN(65,r.size.width/2-2), dy = MIN(55,r.size.height/2-2);
    UIBezierPath *corners = [UIBezierPath bezierPath];
    for (int i=-1;i<=1;i+=2) for (int j=-1;j<=1;j+=2) {
        [corners moveToPoint:CGPointMake(x+i*(dx-10),y+j*dy)];
        [corners addLineToPoint:CGPointMake(x+i*(dx-4),y+j*dy)];
        [corners addLineToPoint:CGPointMake(x+i*dx,y+j*(dy-4))];
        [corners addLineToPoint:CGPointMake(x+i*dx,y+j*(dy-10))];
    }
    [LOPBrass(.30) setStroke];
    [corners stroke];
    UIImage *pan = [UIImage systemImageNamed:@"arrow.left.and.right" withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:17 weight:UIImageSymbolWeightRegular]];
    pan = [pan imageWithTintColor:LOPBrass(.66) renderingMode:UIImageRenderingModeAlwaysOriginal];
    [pan drawAtPoint:CGPointMake(x-pan.size.width/2,y-pan.size.height/2-8)];
    NSDictionary *style = @{NSFontAttributeName:[UIFont systemFontOfSize:10 weight:UIFontWeightSemibold],
        NSForegroundColorAttributeName:LOPBrass(.74), NSKernAttributeName:@1.25};
    NSString *title = @"LOOK";
    [title drawAtPoint:CGPointMake(x-[title sizeWithAttributes:style].width/2,y+5) withAttributes:style];
}

- (void)drawRect:(CGRect)rect {
    CGFloat w = self.bounds.size.width, h = self.bounds.size.height;
    CGContextRef ctx = UIGraphicsGetCurrentContext();
    UIColor *top = [UIColor colorWithRed:.077 green:.112 blue:.158 alpha:1];
    UIColor *bottom = [UIColor colorWithRed:.021 green:.035 blue:.061 alpha:1];
    NSArray *colors = @[(__bridge id)top.CGColor,(__bridge id)bottom.CGColor];
    CGGradientRef wash = CGGradientCreateWithColors(NULL,(__bridge CFArrayRef)colors,NULL);
    CGContextDrawLinearGradient(ctx,wash,CGPointZero,CGPointMake(0,h),0);
    CGGradientRelease(wash);
    [[UIColor colorWithWhite:0 alpha:.31] setFill];
    CGContextFillRect(ctx,CGRectMake(0,0,w,57));
    [LOPBrass(.28) setFill];
    CGContextFillRect(ctx,CGRectMake(0,0,w,1));
    for (int i=0;i<4;i++) CGContextFillRect(ctx,CGRectMake(_columns[i],18,.5,21));
    // A single brass rule with a pierced lozenge at the fold.
    UIBezierPath *rule = [UIBezierPath bezierPath];
    [rule moveToPoint:CGPointMake(0,56.5)];
    [rule addLineToPoint:CGPointMake(w/2-5,56.5)];
    [rule addLineToPoint:CGPointMake(w/2,53.5)];
    [rule addLineToPoint:CGPointMake(w/2+5,56.5)];
    [rule addLineToPoint:CGPointMake(w,56.5)];
    [rule moveToPoint:CGPointMake(w/2-5,56.5)];
    [rule addLineToPoint:CGPointMake(w/2,59.5)];
    [rule addLineToPoint:CGPointMake(w/2+5,56.5)];
    [LOPBrass(.43) setStroke];
    [rule stroke];
    CGRect zone = _cameraHintRect;
    if (CGRectEqualToRect(zone,CGRectZero))
        zone = CGRectMake(w*.46,h*.49,w*.20,h*.22);
    [self drawHint:CGRectIntersection(zone,CGRectMake(0,63,w,MAX(0,h-63)))];
}
@end
