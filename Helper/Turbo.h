#pragma once
#include "Platform.h"
#include <uuid/uuid.h>

// XCPM reports ratios in 100 MHz units. The limit ioctls take MHz.
// Neither the current clock nor Low Power Mode indicates the soft limit.
typedef struct { uint32_t maxMHz, minMHz; } TurboLimits;
typedef struct { uint32_t baseMHz; TurboLimits hard, soft; } TurboState;

#ifdef SHIFT_TURBO_FIXTURE
#define TURBO_RECORD "./turbo-session"
#define TURBO_OWNER getuid()
#else
#define TURBO_RECORD "/private/var/run/local.shiftcontrol.intel.turbo"
#define TURBO_OWNER 0
#endif

static inline const char *validateTurbo(TurboState t, unsigned peak, uint64_t nominalHz) {
    if (t.baseMHz<800 || t.baseMHz>=peak || peak>6000 || t.baseMHz%100 || peak%100 ||
        nominalHz!=(uint64_t)t.baseMHz*1000000)
        return "Cannot verify this processor’s base and Turbo Boost frequencies.";
    if (t.hard.maxMHz!=peak || !t.hard.minMHz || t.hard.minMHz>=t.baseMHz ||
        t.soft.minMHz!=t.hard.minMHz ||
        (t.soft.maxMHz!=peak && t.soft.maxMHz!=t.baseMHz))
        return "A different CPU limit is active or the limits are unavailable. ShiftControl will leave them alone.";
    return NULL;
}

static inline uint32_t ratioMHz(const char *key) {
    int r=integer(key);
    return r>0 && r<=60 ? (uint32_t)r*100 : 0;
}
static inline const char *readTurbo(TurboState *t) {
    unsigned base,peak,bus,d,a,b,c;
    int darwin=darwinVersion();
    if (!intelNotebook() || !currentModel() || darwin<20 || darwin>25 ||
        !__get_cpuid(6,&a,&b,&c,&d) || !(a&2u) || !(a&(1u<<7)) ||
        !__get_cpuid(0x16,&base,&peak,&bus,&d) || bus!=100)
        return "Requires a supported Intel MacBook Pro with Turbo Boost and a known base frequency.";
    struct stat s;
    if (integer("machdep.xcpm.mode")!=1 || integer("machdep.xcpm.pcps_mode")!=0 ||
        integer("machdep.xcpm.vectors_loaded_count")<1 ||
        lstat("/dev/xcpm",&s) || !S_ISCHR(s.st_mode) || s.st_uid!=0)
        return "The Intel CPU power service is unavailable or uses an unsupported mode.";
    uint64_t hz=0;
    size_t size=sizeof(hz);
    if (sysctlbyname("hw.cpufrequency",&hz,&size,NULL,0) || size!=sizeof(hz))
        return "Waiting for macOS to report the base frequency.";
    t->baseMHz=base;
    t->hard.maxMHz=ratioMHz("machdep.xcpm.hard_plimit_max_100mhz_ratio");
    t->hard.minMHz=ratioMHz("machdep.xcpm.hard_plimit_min_100mhz_ratio");
    t->soft.maxMHz=ratioMHz("machdep.xcpm.soft_plimit_max_100mhz_ratio");
    t->soft.minMHz=ratioMHz("machdep.xcpm.soft_plimit_min_100mhz_ratio");
    return validateTurbo(*t,peak,hz);
}

// Only lift a base-frequency cap that we set during this boot. The record
// grants no control over numeric limits. Recompute those from the CPU.
static inline int turboRecord(char out[96],TurboState t) {
    char boot[37];
    uuid_t id;
    if (!sysText("kern.bootsessionuuid",boot,sizeof(boot)) || uuid_parse(boot,id)) return -1;
    return snprintf(out,96,"SC1 %s %u %u %u\n",boot,t.baseMHz,t.hard.maxMHz,t.hard.minMHz);
}
static inline bool trustedTurboFile(int fd) {
    struct stat s;
    return fstat(fd,&s)==0 && S_ISREG(s.st_mode) && s.st_uid==TURBO_OWNER &&
        s.st_nlink==1 && !(s.st_mode&0022);
}
static inline bool hasTurboRecord(int fd,TurboState t) {
    char record[96],expected[96];
    int n=turboRecord(expected,t);
    return n>0 && n<96 && trustedTurboFile(fd) &&
        pread(fd,record,sizeof(record),0)==n && !memcmp(record,expected,(size_t)n);
}
static inline bool ownsTurboLimit(TurboState t) {
    int fd=open(TURBO_RECORD,O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK);
    if (fd<0) return false;
    bool ok=hasTurboRecord(fd,t);
    close(fd);
    return ok;
}
