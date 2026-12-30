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
