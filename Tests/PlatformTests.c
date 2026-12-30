// Feed synthetic hardware into the same predicates used by the app and daemon.
#include <assert.h>
#include <cpuid.h>
#include <sys/sysctl.h>
#include <IOKit/IOKitLib.h>
#include "../Helper/Stock.h"

static const char *cpu="GenuineIntel", *machine, *board, *release="22.6.0";
static bool virtualized;
static unsigned bits=(1u<<7)|(1u<<10);
static int overrideValue, mode=1, power, pcps,revision=1;
static bool boardMatches(const char *id) { return board && !strcmp(board,id); }
static int simulatedCPU(unsigned leaf,unsigned *a,unsigned *b,unsigned *c,unsigned *d) {
    *a=*b=*c=*d=0;
    if (leaf==1) *c=virtualized?(1u<<31):0;
    else if (leaf==6) *a=bits;
    else return 0;
    return 1;
}
static int simulatedInfo(const char *name,void *out,size_t *size,void *input,size_t count) {
    assert(!input && !count);
    const char *str=NULL;
    int value=0;
    if (!strcmp(name,"hw.model")) str=machine;
    else if (!strcmp(name,"kern.osrelease")) str=release;
    else if (!strcmp(name,"machdep.cpu.vendor")) str=cpu;
    else if (!strcmp(name,"machdep.xcpm.lpm_enabled")) value=power;
    else if (!strcmp(name,"machdep.xcpm.pcps_mode")) value=pcps;
    else if (!strcmp(name,"machdep.xcpm.mode")) value=mode;
    else if (!strcmp(name,"machdep.xcpm.epp_override")) value=overrideValue;
    else if (!strcmp(name,"machdep.xcpm.vectors_loaded_count")) value=revision;
    else return -1;
    size_t n=str?strlen(str)+1:sizeof(value);
    if (*size<n) return -1;
    *size=n;
    memcpy(out,str?(const void *)str:(const void *)&value,n);
    return 0;
}
#define SHIFT_MOCK_BOARD
#define sysctlbyname simulatedInfo
#define __get_cpuid simulatedCPU
#include "../Helper/Platform.h"

int main(void) {
    const char *older[]={"MacBookPro1,1","MacBookPro1,2","MacBookPro2,1","MacBookPro2,2",
        "MacBookPro3,1","MacBookPro4,1","MacBookPro5,1","MacBookPro5,2","MacBookPro5,3","MacBookPro5,4",
        "MacBookPro5,5","MacBookPro6,1","MacBookPro6,2","MacBookPro7,1","MacBookPro8,1","MacBookPro8,2",
        "MacBookPro8,3","MacBookPro9,1","MacBookPro9,2","MacBookPro10,1","MacBookPro10,2","MacBookPro11,1",
        "MacBookPro11,2","MacBookPro11,3","MacBookPro11,4","MacBookPro11,5","MacBookPro12,1"};
    for (size_t i=0;i<sizeof(older)/sizeof(*older);i++) {
        machine=older[i];
        assert(intelNotebook() && compatible() && !currentModel());
    }
    const char *others[]={"MacBookPro17,1","MacBookPro18,1","MacBookAir9,1","MacBookPro13,0",
        "MacBookPro16,1X","MacBookPro16,10","MacBookPro11,6","VirtualMac2,1","MacPro7,1"};
    for (size_t i=0;i<sizeof(others)/sizeof(*others);i++) {
        machine=others[i];
        assert(!intelNotebook() && compatible() && !supportsPower());
    }
    const size_t count=sizeof(models)/sizeof(*models);
    assert(count==14);
    for (size_t i=0;i<count;i++) {
        machine=models[i].model;
        board=models[(i+1)%count].board;
        assert(compatible() && !currentModel());
        board=models[i].board;
        assert(currentModel()==&models[i] && !compatible());
        int observed=-2;
        assert(!checkPolicy(&observed) && observed==0);
        for (overrideValue=1;overrideValue<=255;overrideValue++) {
            assert(!tableRequirements(&observed) && observed==overrideValue);
            assert(checkPolicy(&observed) && observed==overrideValue);
            assert(compatible());
        }
        assert(checkPolicy(&observed) && observed==-1);
        overrideValue=-1;
        assert(checkPolicy(&observed) && observed==-1);
        overrideValue=0;
        Values actual={0};
        assert(appleDefaults(&models[i],NULL,&actual));
        int expected=!strcmp(machine,"MacBookPro13,2") || !strcmp(machine,"MacBookPro14,2") ? 146 :
            !strcmp(machine,"MacBookPro15,2") || !strcmp(machine,"MacBookPro15,4") || !strcmp(machine,"MacBookPro16,3") ? 144 : 128;
        assert(actual.base==expected && !actual.qos[1]);
    }
    release="20.1.0";assert(!compatible() && !supportsPower());
    release="19.6.0";assert(compatible() && !supportsPower());
    release="26.0.0";assert(compatible());
    release="25.0.0";assert(!compatible() && supportsPower());
    release="unknown";assert(compatible() && !supportsPower());
    release="21.1.0";assert(!compatible() && supportsPower());
    cpu="Apple";assert(!intelNotebook() && compatible() && !supportsPower());cpu="GenuineIntel";
    virtualized=true;assert(!intelNotebook() && compatible());virtualized=false;
    overrideValue=120;assert(compatible() && supportsPower());
    int observed=0;
    pcps=1;assert(tableRequirements(&observed));pcps=0;
    mode=0;assert(tableRequirements(&observed));mode=1;
    revision=0;assert(tableRequirements(&observed));revision=1;
    overrideValue=0;
    mode=0;assert(compatible());mode=1;
    pcps=1;assert(compatible());pcps=0;
    revision=0;assert(compatible());revision=1;
    power=-1;assert(!supportsPower() && !compatible());
    bits=1u<<7;assert(compatible());
    bits=1u<<10;assert(compatible());
    bits=0;assert(compatible());
    assert(!validateResource(NULL,NULL,NULL));
    assert(!validateResource(CFSTR("unexpected"),NULL,NULL));
    puts("Passed 27 earlier and 14 Speed Shift MacBook Pro IDs, per-board defaults, wrong boards, VMs, OS, CPUID, power and override gates.");
}
