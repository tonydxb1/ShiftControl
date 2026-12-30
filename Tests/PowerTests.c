// Test the real parser and control flow with no pmset, sysctl, IOKit or privilege calls.
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/ps/IOPowerSources.h>
#include <assert.h>
#include <stdbool.h>
#include <stdio.h>
#include <string.h>

#ifdef NDEBUG
#error Run the tests with assertions enabled
#endif

static char output[256], errorText[256];
#define POWER_SIMULATION
#define printf(...) ((void)snprintf(output,sizeof output,__VA_ARGS__))
#define fprintf(file,...) ((void)snprintf(errorText,sizeof errorText,__VA_ARGS__))
#include "../Helper/Power.c"
#undef printf
#undef fprintf

static struct {
    Profile saved;
    Source source, nextSource;
    int live;
    unsigned writes, polls, holds, delayed, errors, ignored, unconfirmed;
    bool switchDuringPoll, switchDuringHold, driftDuringHold, lateError;
    Source destinations[4];
    int modes[4];
} sim;

static void reset(Source source,int battery,int adapter) {
    memset(&sim,0,sizeof sim);
    sim.saved=(Profile){battery,adapter};
    sim.source=source;
    sim.live=source==BATTERY ? battery : adapter;
}

static Source currentSource(void) { return sim.source; }
static Profile settings(void) { return sim.saved; }
static int liveMode(void) { return sim.live; }
static bool change(Source source,int mode) {
    assert(source==BATTERY || source==ADAPTER);
    assert(mode==0 || mode==1);
    assert(sim.writes < 4);
    unsigned bit=1u<<sim.writes;
    sim.destinations[sim.writes]=source;
    sim.modes[sim.writes++]=mode;
    if (sim.errors & bit) return false;
    if (sim.ignored & bit) return true;
    if (source==BATTERY) sim.saved.battery=mode;
    else sim.saved.adapter=mode;
    if (sim.source==source && !(sim.unconfirmed & bit) && !sim.delayed) sim.live=mode;
    return !(sim.lateError && sim.writes==1);
}
static void pauseMs(unsigned ms) {
    if (ms==100) {
        ++sim.polls;
        if (sim.switchDuringPoll) sim.source=sim.nextSource;
        if (sim.delayed && --sim.delayed==0) sim.live=value(sim.saved,sim.source);
        return;
    }
    assert(ms==800);
    ++sim.holds;
    if (sim.switchDuringHold) sim.source=sim.nextSource;
    if (sim.driftDuringHold) sim.saved.adapter=0;
}

static Profile parse(const char *text) {
    char memory[1024];
    assert(strlen(text)<sizeof memory);
    strcpy(memory,text);
    FILE *f=fmemopen(memory,strlen(memory),"r");
    assert(f);
    Profile p=parseSettings(f);
    assert(fclose(f)==0);
    return p;
}

static void expect(const char *source,const char *op,const char *success,const char *reason) {
    output[0]=errorText[0]=0;
    int status=runPower(source,op);
    if (success) {
        assert(status==0 && !strcmp(output,success) && errorText[0]==0);
    } else {
        assert(status!=0 && output[0]==0 && strstr(errorText,reason));
    }
}
static void state(int battery,int adapter,unsigned writes,Source destination) {
    assert(sim.saved.battery==battery && sim.saved.adapter==adapter && sim.writes==writes);
    for (unsigned i=0;i<writes;i++) assert(sim.destinations[i]==destination);
}
static void parserTests(void) {
    Profile p=parse("Battery Power:\n lidwake 1\n lowpowermode   1\n standby 70\nAC Power:\n lowpowermode   0\n");
    assert(p.battery==1 && p.adapter==0);
    p=parse("AC Power:\n\tlowpowermode\t1\nUPS Power:\n lowpowermode 0\nBattery Power:\n lowpowermode 0");
    assert(p.battery==0 && p.adapter==1);
    p=parse(" lowpowermode 0\nBattery Power:\n lowpowermode 2\n lowpowermodefoo 1\nAC Power:\n lowpowermode unknown\n");
    assert(p.battery==-1 && p.adapter==-1);
    p=parse("Battery Power:\n lowpowermode 0\n");
    assert(p.battery==0 && p.adapter==-1);
}
int main(void) {
    parserTests();
    reset(BATTERY,1,1);
    expect("battery","0","POWER battery 0\n",NULL);
    state(0,1,1,BATTERY);
    assert(sim.modes[0]==0 && sim.live==0);
    expect("battery","0","POWER battery 0\n",NULL);
    state(0,1,1,BATTERY); // already set
    expect("battery","1","POWER battery 1\n",NULL);
    state(1,1,2,BATTERY);
    reset(ADAPTER,0,0);
    sim.delayed=4;
    expect("adapter","1","POWER adapter 1\n",NULL);
    state(0,1,1,ADAPTER);
    assert(sim.polls==4 && sim.live==1);
    expect("adapter","0","POWER adapter 0\n",NULL);
    state(0,0,2,ADAPTER);

    reset(BATTERY,1,0);
    expect("battery","check","POWER battery 1 TESTED 0 RESTORED 1 BATTERY 1 AC 0\n",NULL);
    state(1,0,2,BATTERY);
    assert(sim.modes[0]==0 && sim.modes[1]==1 && sim.holds==3 && sim.live==1);
    reset(ADAPTER,0,1);
    expect("adapter","check","POWER adapter 1 TESTED 0 RESTORED 1 BATTERY 0 AC 1\n",NULL);
    state(0,1,2,ADAPTER);

    reset(BATTERY,0,1);
    expect("battery","check",NULL,"requires Low Power Mode");
    expect("adapter","0",NULL,"Power source or mode changed");
    expect("all","1",NULL,"Invalid power option");
    expect("battery","2",NULL,"Invalid power option");
    expect("battery","1;0",NULL,"Invalid power option");
    sim.live=1;
    expect("battery","1",NULL,"Power source or mode changed");
    sim.source=UNKNOWN;
    expect("adapter","0",NULL,"Power source or mode changed");
    state(0,1,0,UNKNOWN);
    reset(ADAPTER,-1,1);
    expect("adapter","0",NULL,"Power source or mode changed");
    state(-1,1,0,UNKNOWN);

    reset(BATTERY,1,0); sim.errors=1;
    expect("battery","0",NULL,"previous setting was verified");
    state(1,0,1,BATTERY);
    reset(BATTERY,1,0); sim.ignored=1;
    expect("battery","0",NULL,"previous setting was verified");
    state(1,0,1,BATTERY);
    assert(sim.polls>=32);
    reset(BATTERY,1,0); sim.unconfirmed=1;
    expect("battery","0",NULL,"previous setting was verified");
    state(1,0,2,BATTERY);
    assert(sim.polls>=32);
    reset(ADAPTER,1,1); sim.lateError=true;
    expect("adapter","0",NULL,"previous setting was verified");
    state(1,1,2,ADAPTER);
    reset(BATTERY,1,1); sim.errors=2; // first restore fails
    expect("battery","check","POWER battery 1 TESTED 0 RESTORED 1 BATTERY 1 AC 1\n",NULL);
    state(1,1,3,BATTERY);
    reset(BATTERY,1,1); sim.errors=2|4;
    expect("battery","check",NULL,"Restoration could not be verified");
    state(0,1,3,BATTERY);

    // An unplug during confirmation or during the probe must never retarget the write.
    reset(ADAPTER,1,1); sim.switchDuringPoll=true; sim.nextSource=BATTERY;
    expect("adapter","0","POWER adapter 0\n",NULL);
    state(1,0,1,ADAPTER);
    reset(BATTERY,1,0); sim.switchDuringHold=true; sim.nextSource=ADAPTER;
    expect("battery","check","POWER battery 1 TESTED 0 RESTORED 1 BATTERY 1 AC 0\n",NULL);
    state(1,0,2,BATTERY);
    reset(BATTERY,1,1); sim.driftDuringHold=true;
    expect("battery","check",NULL,"saved power profiles changed");
    state(1,0,2,BATTERY);
    puts("Passed offline Low Power Mode tests for parsing, profile selection, confirmation, source switches, retries and recovery.");
    return 0;
}
