// Fixed host capability fixture for Swift parsing and non-elevated transport.
// The real hardware checks are exercised separately in TransactionTests.
#include "../App/Capability.h"
#include <stddef.h>

bool shiftIntelNotebook(void) { return true; }
bool shiftPowerSupported(void) { return true; }
const char *shiftEPPStatus(int *epp) { *epp=128; return NULL; }
int shiftAppleProfileCount(void) { return 3; }
bool shiftCPUOffersEPP(void) { return true; }
