#pragma once
#include "Stock.h"
#include <IOKit/IOKitLib.h>
#include <cpuid.h>
#include <sys/sysctl.h>

static inline int integer(const char *key) {
    int x=-1; size_t len=sizeof(x);
    return sysctlbyname(key,&x,&len,NULL,0)==0 && len==sizeof(x) ? x : -1;
}
static inline bool sysText(const char *key,char *out,size_t cap) {
    size_t size=cap;
    return !sysctlbyname(key,out,&size,NULL,0) && size>1 && size<=cap && !out[size-1] && strlen(out)==size-1;
}
static inline int darwinVersion(void) {
    char release[64];
    if (!sysText("kern.osrelease",release,sizeof(release)) || strlen(release)<4 ||
        release[0]<'1' || release[0]>'9' || release[1]<'0' || release[1]>'9' || release[2]!='.') return 0;
    return (release[0]-'0')*10+release[1]-'0';
}
static inline bool intelNotebook(void) {
    char model[64],vendor[64];
    unsigned a,b,c,d;
    if (!sysText("machdep.cpu.vendor",vendor,sizeof(vendor)) || strcmp(vendor,"GenuineIntel") ||
        !sysText("hw.model",model,sizeof(model)) || !__get_cpuid(1,&a,&b,&c,&d) || (c & (1u<<31))) return false;
    if (lookupModel(model)) return true;
    static const char *older[]={
        "MacBookPro1,1","MacBookPro1,2","MacBookPro2,1","MacBookPro2,2",
        "MacBookPro3,1","MacBookPro4,1","MacBookPro5,1","MacBookPro5,2",
        "MacBookPro5,3","MacBookPro5,4","MacBookPro5,5","MacBookPro6,1",
        "MacBookPro6,2","MacBookPro7,1","MacBookPro8,1","MacBookPro8,2",
        "MacBookPro8,3","MacBookPro9,1","MacBookPro9,2","MacBookPro10,1",
        "MacBookPro10,2","MacBookPro11,1","MacBookPro11,2","MacBookPro11,3",
        "MacBookPro11,4","MacBookPro11,5","MacBookPro12,1"
    };
    for (size_t i=0;i<sizeof(older)/sizeof(*older);i++) if (!strcmp(model,older[i])) return true;
    return false;
}

#ifndef SHIFT_MOCK_BOARD
static inline bool boardMatches(const char *expected) {
    io_registry_entry_t entry=IORegistryEntryFromPath(0,"IOService:/");
    if (!entry) return false;
    CFTypeRef id=IORegistryEntryCreateCFProperty(entry,CFSTR("board-id"),NULL,0);
    IOObjectRelease(entry);
    if (!id) return false;
    bool ok=false;
    if (CFGetTypeID(id)==CFDataGetTypeID()) {
        size_t len=(size_t)CFDataGetLength(id),n=strlen(expected);
        ok=(len==n || len==n+1) && !memcmp(CFDataGetBytePtr(id),expected,len);
    } else if (CFGetTypeID(id)==CFStringGetTypeID()) {
        char board[40];
        ok=CFStringGetCString(id,board,sizeof(board),kCFStringEncodingASCII) && !strcmp(board,expected);
    }
    CFRelease(id);
    return ok;
}
#endif
static inline const Model *currentModel(void) {
    char name[64];
    if (!sysText("hw.model",name,sizeof(name))) return NULL;
    const Model *model=lookupModel(name);
    return model && boardMatches(model->board) ? model : NULL;
}
static inline bool supportsPower(void) {
    if (!intelNotebook() || darwinVersion()<21) return false;
    int mode=integer("machdep.xcpm.lpm_enabled");
    return mode==0 || mode==1;
}
// Return the observed override with the decision. A second sysctl read from
// the UI could otherwise pair a stale reason with a different value.
static inline const char *tableRequirements(int *overrideOut) {
    if (overrideOut) *overrideOut=-1;
    if (!intelNotebook()) return "Requires a physical Intel MacBook Pro.";
    unsigned a,b,c,d;
    if (!__get_cpuid(6,&a,&b,&c,&d) || !(a&(1u<<7)) || !(a&(1u<<10)))
        return "This CPU lacks hardware Speed Shift EPP.";
    if (!currentModel()) return "No matching Intel MacBook Pro board profile.";
    int darwin=darwinVersion();
    if (darwin<20 || darwin>25) return "Unsupported macOS kernel for EPP.";
    int override=integer("machdep.xcpm.epp_override");
    if (override<0 || override>255) return "The macOS EPP override state is unavailable or invalid.";
    if (overrideOut) *overrideOut=override;
    if (integer("machdep.xcpm.mode")!=1) return "macOS CPU power management (XCPM) is inactive or unavailable.";
    if (integer("machdep.xcpm.pcps_mode")!=0) return "The macOS per-core power mode is unsupported or unavailable.";
    if (integer("machdep.xcpm.vectors_loaded_count")<1) return "Waiting for macOS to load its CPU power profile.";
    return NULL;
}
// No write, installation, or saved confirmation may use tableRequirements
// alone. A nonzero override only permits a separate, read-only snapshot.
static inline const char *checkPolicy(int *overrideOut) {
    int observed=-1;
    const char *reason=tableRequirements(&observed);
    if (overrideOut) *overrideOut=observed;
    if (reason) return reason;
    return observed==0 ? NULL : "macOS has an active EPP override.";
}
static inline const char *compatible(void) { return checkPolicy(NULL); }
static inline const char *profileRequirements(Values *defaults) {
    if (!appleDefaults(currentModel(),NULL,defaults)) return "No compatible Apple frequency profile.";
    struct stat s;
    if (lstat("/dev/xcpm",&s) || !S_ISCHR(s.st_mode) || s.st_uid!=0) return "XCPM device unavailable.";
    return NULL;
}
static inline const char *probeEligibility(Values *defaults,int *overrideOut) {
    const char *problem=checkPolicy(overrideOut);
    return problem ? problem : profileRequirements(defaults);
}
static inline const char *eligibility(Values *defaults) { return probeEligibility(defaults,NULL); }
