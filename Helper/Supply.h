#pragma once
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/ps/IOPowerSources.h>
#include <IOKit/ps/IOPSKeys.h>

enum { NO_SOURCE=0, ON_BATTERY=1, PLUGGED_IN=2 };

// Match Supply.batterySnapshot() in Engine.swift. On this Mac the internal
// battery reports its source even when it is full and charging has stopped.
static inline int batterySupply(CFDictionaryRef description) {
    if (!description) return NO_SOURCE;
    CFTypeRef type=CFDictionaryGetValue(description,CFSTR(kIOPSTypeKey));
    if (!type || !CFEqual(type,CFSTR(kIOPSInternalBatteryType))) return NO_SOURCE;
    CFTypeRef present=CFDictionaryGetValue(description,CFSTR(kIOPSIsPresentKey));
    if (present && !CFEqual(present,kCFBooleanTrue)) return NO_SOURCE;
    CFTypeRef state=CFDictionaryGetValue(description,CFSTR(kIOPSPowerSourceStateKey));
    if (state && CFEqual(state,CFSTR(kIOPSBatteryPowerValue))) return ON_BATTERY;
    if (state && CFEqual(state,CFSTR(kIOPSACPowerValue))) return PLUGGED_IN;
    return NO_SOURCE;
}

static inline int activeSupply(void) {
    CFTypeRef info=IOPSCopyPowerSourcesInfo();
    if (!info) return NO_SOURCE;
    CFArrayRef sources=IOPSCopyPowerSourcesList(info);
    int source=NO_SOURCE;
    if (sources) {
        CFIndex count=CFArrayGetCount(sources);
        for (CFIndex i=0;i<count && source==NO_SOURCE;i++) {
            CFTypeRef item=CFArrayGetValueAtIndex(sources,i);
            source=batterySupply(IOPSGetPowerSourceDescription(info,item));
        }
        CFRelease(sources);
    }
    CFRelease(info);
    return source;
}
