#import <Foundation/Foundation.h>
#import <IOKit/pwr_mgt/IOPM.h>
#include <dlfcn.h>

// The Leopard SDK lacks this optional IOPMLib.h entry point. Keep both
// slices loadable even if the running IOKit does not export the function.
typedef IOReturn (*CopyCPUPowerStatus)(CFDictionaryRef *);
static CopyCPUPowerStatus resolvePowerStatus(void *(*lookup)(void *, const char *)) {
    return (CopyCPUPowerStatus)lookup(RTLD_DEFAULT, "IOPMCopyCPUPowerStatus");
}

#ifndef kIOPMCPUPowerLimitProcessorSpeedKey
#define kIOPMCPUPowerLimitProcessorSpeedKey "CPU_Speed_Limit"
#endif

// This percentage is an OS limit. It cannot replace an active GHz reading.
static NSString *cpuSpeedLimit(CopyCPUPowerStatus copyStatus) {
    if (!copyStatus) return nil;
    CFDictionaryRef status = NULL;
    IOReturn result = copyStatus(&status);
    if (!status) return nil;
    NSString *line = nil;
    if (result == kIOReturnSuccess && CFGetTypeID(status) == CFDictionaryGetTypeID()) {
        CFTypeRef value = CFDictionaryGetValue(status, CFSTR(kIOPMCPUPowerLimitProcessorSpeedKey));
        double percent = 0;
        if (value && CFGetTypeID(value) == CFNumberGetTypeID() &&
            CFNumberGetValue((CFNumberRef)value, kCFNumberDoubleType, &percent) &&
            percent >= 0 && percent <= 100 && percent == (int)percent)
            line = [NSString stringWithFormat:@"CPU speed limit   %d%%", (int)percent];
    }
    CFRelease(status);
    return line;
}
