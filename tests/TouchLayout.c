#include "../src/shim/overrides/LOPLayout.h"
#include <stdio.h>
#include <assert.h>
static void checkMode(double w,double h,int split) {
    LOPCircle a[SlotCount]; LOPLayoutMode(w,h,a,split);
    for (int i=0;i<SlotCount;++i) {
        LOPCircle c=a[i];double r=c.d/2;
        if (c.x<r||c.x+r>w||c.y<r||c.y+r>h) {printf("edge %g %g %d\n",w,h,i);assert(0);}
        for (int j=0;j<i;++j){
            double delta=hypot(c.x-a[j].x,c.y-a[j].y)-r-a[j].d/2;
            if(delta<0){printf("overlap %g %g %d %d by %.1f\n",w,h,i,j,-delta);assert(0);}
        }
        if (split && w==669 && h>=350) assert(c.d>=44);
        if (!split && ((w==951 && h>=600) || (w==669 && h>=850))) {
            assert(c.d>=44);
            double nx=fmax(0,fabs(c.x-(w-26))-22), ny=fmax(0,fabs(c.y-h/2)-22);
            if (hypot(nx,ny)<r){printf("slider clash %g %g %d\n",w,h,i);assert(0);}
        }
    }
}
static void check(double w,double h) {
    checkMode(w,h,0);
    checkMode(w,h,1);
}
int main(void) {
    setbuf(stdout,NULL);
    for(int w=320;w<=1152;w+=4)for(int h=300;h<=1200;h+=4)check(w,h);
    for(int i=0;i<80;++i) { check(951,669-i); check(669,951-i); }
    puts("PASS safe area, independent targets, Duo sliders and hit sizes");
}
