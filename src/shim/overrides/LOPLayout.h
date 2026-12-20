#pragma once
#include <math.h>
// Safe-area points. A circle's center and diameter include the touch target.
enum LOPSlot { Move, Switch, Arm, Art, Lock, Guard, Strike, Charge, Evade, Interact,
               Item, Details, GameMenu, SlotCount };
typedef struct { double x, y, d; } LOPCircle;
static void LOPLayoutMode(double w,double h,LOPCircle a[SlotCount],int split) {
    const int portrait=!split && h>w;
    const double s=split ? fmin(1.10,fmin(w/605,h/348)) : portrait ? fmin(1.10,fmin(w/600,h/786)) : fmin(1.10,fmin(w/754,h/535));
    double mx=portrait? 75*s : fmin(.089*w,80*s);
    double my=portrait? .698*h : .46*h;
    double ax=w-97*s, ay=portrait ? .69*h : .59*h;
    if (split) { mx=86*s; my=.49*h; ax=w-101*s; ay=.51*h; }
    a[Move]=(LOPCircle){mx,my,114*s};
    a[Switch]=(LOPCircle){split ? 192*s : portrait? 184*s : .232*w,split ? .746*h : portrait? .811*h : .753*h,110*s};
    a[Arm]=(LOPCircle){46*s,my-106*s,57*s};
    a[Art]=(LOPCircle){116*s,my-115*s,54*s};
    a[Lock]=(LOPCircle){ax-130*s,ay-74*s,51*s};
    a[Guard]=(LOPCircle){ax-87*s,ay-2*s,67*s};
    a[Strike]=(LOPCircle){ax,ay,79*s};
    a[Charge]=(LOPCircle){ax+17*s,ay-81*s,62*s};
    a[Evade]=(LOPCircle){ax-51*s,ay+72*s,68*s};
    a[Interact]=(LOPCircle){ax+30*s,ay+72*s,56*s};
    a[Item]=(LOPCircle){ax-57*s,ay-85*s,53*s};
    double d=fmin(46,46*s);
    a[Details]=(LOPCircle){w*.5-d*.63,h-d*.66,d};
    a[GameMenu]=(LOPCircle){w*.5+d*.63,h-d*.66,d};
}
static inline void LOPLayout(double w,double h,LOPCircle a[SlotCount]) {
    LOPLayoutMode(w,h,a,0);
}
