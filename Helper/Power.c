// Low Power Mode is persistent and separate for AC and battery. Never use -a.
#include <stdbool.h>
#include <signal.h>
#include <spawn.h>
#include <stdio.h>
#include <string.h>
#include <sys/sysctl.h>
#include <sys/wait.h>
#include <unistd.h>
#include <errno.h>

typedef enum { UNKNOWN, BATTERY, ADAPTER } Source;
#include "PowerSettings.h"
static int powerError(const char *error) {
    fprintf(stderr,"ShiftControl: %s\n",error);
    return 1;
}
static int value(Profile p,Source source) { return source==BATTERY?p.battery:p.adapter; }
static const char *name(Source source) { return source==BATTERY?"battery":"adapter"; }
#ifndef POWER_SIMULATION
#include "Supply.h"
static Source currentSource(void) {
    switch (activeSupply()) {
        case ON_BATTERY: return BATTERY;
        case PLUGGED_IN: return ADAPTER;
        default: return UNKNOWN;
    }
}
static int liveMode(void) {
    int result=-1; size_t len=sizeof(result);
    if (sysctlbyname("machdep.xcpm.lpm_enabled",&result,&len,NULL,0)!=0 || len!=sizeof(result)) return -1;
    return result;
}
static bool change(Source source,int mode) {
    if ((source!=BATTERY && source!=ADAPTER) || (mode!=0 && mode!=1)) return false;
    char *args[]={"/usr/bin/pmset",source==BATTERY?"-b":"-c","lowpowermode",mode?"1":"0",NULL};
    char *env[]={"PATH=/usr/bin:/bin:/usr/sbin:/sbin","LC_ALL=C",NULL};
    pid_t pid;
    if (posix_spawn(&pid,args[0],NULL,NULL,args,env)) return false;
    int status=0;
    pid_t done;
    do {done=waitpid(pid,&status,0);} while (done<0 && errno==EINTR);
    return done==pid && WIFEXITED(status) && WEXITSTATUS(status)==0;
}
static void pauseMs(unsigned ms) { usleep(ms*1000); }
#else
static Source currentSource(void);
static Profile settings(void);
static int liveMode(void);
static bool change(Source,int);
static void pauseMs(unsigned);
#endif
static bool confirm(Source source,int target) {
    for (int i=0;i<32;i++) {
        pauseMs(100);
        if (currentSource()!=source || liveMode()==target) {
            if (value(settings(),source)==target) return true;
        }
    }
    return false;
}
int runPower(const char *sourceArg,const char *op) {
    Source source=!strcmp(sourceArg,"battery")?BATTERY:!strcmp(sourceArg,"adapter")?ADAPTER:UNKNOWN;
    bool test=!strcmp(op,"check");
    if (!source || (!test && strcmp(op,"1") && strcmp(op,"0"))) return powerError("Invalid power option.");
    int desired=!strcmp(op,"1");
    Profile initial=settings();
    int before=value(initial,source);
    if (before<0 || initial.battery<0 || initial.adapter<0 || currentSource()!=source || liveMode()!=before)
        return powerError("Power source or mode changed. Wait a moment and try again.");
    if (test && before!=1) return powerError("The live check requires Low Power Mode to be on.");
    bool updated=before==desired || (change(source,desired) && confirm(source,desired));
    if (test && updated) { pauseMs(800); pauseMs(800); pauseMs(800); }
    if (test || !updated) {
        bool ok=false;
        for (int i=0;i<2 && !ok;i++) {
            if (value(settings(),source)!=before) change(source,before);
            ok=confirm(source,before);
        }
        if (!ok) return powerError("Restoration could not be verified. Check Low Power Mode in System Settings > Battery.");
        if (!updated) return powerError("Low Power Mode could not be changed. The previous setting was verified.");
        Profile final=settings();
        if (initial.adapter!=final.adapter || initial.battery!=final.battery) return powerError("The saved power profiles changed during testing.");
        printf("POWER %s %d TESTED %d RESTORED %d BATTERY %d AC %d\n",name(source),before,desired,before,final.battery,final.adapter);
        return 0;
    }
    printf("POWER %s %d\n",name(source),desired);
    return 0;
}
