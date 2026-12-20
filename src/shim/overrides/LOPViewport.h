#pragma once
#import <UIKit/UIKit.h>
static inline BOOL LOPSplitActive(CGRect scene) {
    return scene.size.height>scene.size.width &&
        [NSUserDefaults.standardUserDefaults boolForKey:@"LOPSplitPortrait"];
}
static inline CGRect LOPViewport(CGRect scene) {
    if (LOPSplitActive(scene)) scene.size.height*=.5;
    return scene;
}
