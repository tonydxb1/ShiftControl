#pragma once
#include <stdbool.h>
bool shiftIntelNotebook(void);
bool shiftPowerSupported(void);
const char *shiftEPPStatus(int *factoryEPP);
// For the one-shot read-only report, even when macOS has an active override.
int shiftAppleProfileCount(void);
bool shiftCPUOffersEPP(void);
