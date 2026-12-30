#pragma once
#include <stdbool.h>
#include <stddef.h>
bool shiftIntelNotebook(void);
bool shiftPowerSupported(void);
const char *shiftEPPStatus(int *factoryEPP,int *overrideEPP);
bool shiftCanInspectOverride(int expected);
// For the one-shot read-only report, even when macOS has an active override.
void shiftDescribeAppleProfiles(char *out,size_t size);
bool shiftXCPMDevicePresent(void);
bool shiftCPUOffersEPP(void);
