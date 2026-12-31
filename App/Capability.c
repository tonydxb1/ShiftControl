#include "Capability.h"
#include "../Helper/Platform.h"
#include "../Helper/PowerSettings.h"
#include "../Helper/Turbo.h"

const char *shiftTurboStatus(int *baseMHz,int *peakMHz,int *disabled) {
    TurboState t={0};
    const char *reason=readTurbo(&t);
    if (reason) return reason;
    if (t.soft.maxMHz==t.baseMHz && !ownsTurboLimit(t))
        return "A base speed limit is already active. ShiftControl cannot remove a limit it didn’t set.";
    *baseMHz=(int)t.baseMHz;
    *peakMHz=(int)t.hard.maxMHz;
    *disabled=t.soft.maxMHz==t.baseMHz;
    return NULL;
}

bool shiftIntelNotebook(void) { return intelNotebook(); }
bool shiftPowerSupported(void) {
    if (!supportsPower()) return false;
    Profile p=settings();
    return p.battery>=0 && p.adapter>=0;
}
const char *shiftEPPStatus(int *factoryEPP,int *overrideEPP) {
    Values defaults={0};
    const char *reason=probeEligibility(&defaults,overrideEPP);
    if (factoryEPP) *factoryEPP=reason ? -1 : defaults.base;
    return reason;
}

bool shiftXCPMDevicePresent(void) {
    struct stat s;
    return !lstat("/dev/xcpm",&s) && S_ISCHR(s.st_mode) && s.st_uid==0;
}
bool shiftCanInspectOverride(int expected) {
    int observed=-1;
    Values defaults={0};
    return expected>0 && !tableRequirements(&observed) && observed==expected &&
           !profileRequirements(&defaults);
}

void shiftDescribeAppleProfiles(char *out,size_t size) {
    if (!out || !size) return;
    const Model *model=currentModel();
    if (!model) {
        snprintf(out,size,"No matching board in the EPP model list.");
        return;
    }
    CFPropertyListRef root=loadResource(model);
    StockSummary s=summarizeResource(root);
    if (root) CFRelease(root);
    if (!s.total) {
        snprintf(out,size,"Board matched. %s",s.problem);
    } else if (s.problem[0]) {
        snprintf(out,size,"Board matched, %d of %d vectors valid individually.\n              %s",s.valid,s.total,s.problem);
    } else {
        char steps[32],override[32];
        if (s.steps>0) snprintf(steps,sizeof(steps),"%d steps",s.steps);
        else snprintf(steps,sizeof(steps),"varying step counts");
        switch (s.fileOverride) {
            case NoOverride: snprintf(override,sizeof(override),"absent"); break;
            case MixedOverride: snprintf(override,sizeof(override),"varies by vector"); break;
            case InvalidOverride: snprintf(override,sizeof(override),"invalid or duplicated"); break;
            default: snprintf(override,sizeof(override),"%d",s.fileOverride);
        }
        snprintf(out,size,"Board matched, %d of %d Apple vectors valid (v2, %s%s)\n"
                          "Apple profile Base EPP %d, stored override %s",
                 s.valid,s.total,steps,s.scale13 ? ", 13% scale" : "",s.baseEPP,override);
    }
}
bool shiftCPUOffersEPP(void) {
    unsigned a,b,c,d;
    return __get_cpuid(6,&a,&b,&c,&d) && (a&(1u<<7)) && (a&(1u<<10));
}
