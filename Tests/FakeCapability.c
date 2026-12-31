// Fixed host capability fixture for Swift parsing and non-elevated transport.
// The real hardware checks are exercised separately in TransactionTests.
#include "../App/Capability.h"
#include <stdio.h>

bool shiftIntelNotebook(void) { return true; }
bool shiftPowerSupported(void) { return true; }
const char *shiftTurboStatus(int *base,int *peak,int *disabled) {
    *base=2300; *peak=4800; *disabled=0; return NULL;
}
bool shiftCanInspectOverride(int expected) { return expected==120; }
const char *shiftEPPStatus(int *epp,int *overrideEPP) { *epp=128; *overrideEPP=0; return NULL; }
void shiftDescribeAppleProfiles(char *out,size_t size) {
    snprintf(out,size,"Board matched, 3 of 3 Apple vectors valid (v2, 7 steps)\n"
                      "Apple profile Base EPP 128, stored override absent");
}
bool shiftXCPMDevicePresent(void) { return true; }
bool shiftCPUOffersEPP(void) { return true; }
