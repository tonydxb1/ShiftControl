#include "Capability.h"
#include "../Helper/Platform.h"
#include "../Helper/PowerSettings.h"

bool shiftIntelNotebook(void) { return intelNotebook(); }
bool shiftPowerSupported(void) {
    if (!supportsPower()) return false;
    Profile p=settings();
    return p.battery>=0 && p.adapter>=0;
}
const char *shiftEPPStatus(int *factoryEPP) {
    Values defaults={0};
    const char *reason=eligibility(&defaults);
    if (factoryEPP) *factoryEPP=reason ? -1 : defaults.base;
    return reason;
}

int shiftAppleProfileCount(void) {
    const Model *model=currentModel();
    if (!model) return -1;
    Values defaults={0};
    return appleDefaults(model,NULL,&defaults);
}
bool shiftCPUOffersEPP(void) {
    unsigned a,b,c,d;
    return __get_cpuid(6,&a,&b,&c,&d) && (a&(1u<<7)) && (a&(1u<<10));
}
