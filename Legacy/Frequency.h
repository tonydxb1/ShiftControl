// The same active-time weighting as App/Frequency.swift. Older Macs and
// systems without libIOReport still have CPU load and power monitoring.
#include <dlfcn.h>

enum { maxThreads = 64 };
typedef struct { int64_t actual, reference; } Counts;
typedef struct {
    double ghz;
    int threads;
    Counts previous[maxThreads];
    NSTimeInterval time;
    void *library;
    CFMutableDictionaryRef channels;
    CFTypeRef subscription;
    CFDictionaryRef (*sample)(CFTypeRef, CFMutableDictionaryRef, CFTypeRef);
    CFStringRef (*name)(CFDictionaryRef);
    int64_t (*integer)(CFDictionaryRef, int32_t);
} Frequency;

static void startFrequency(Frequency *clock) {
#ifdef __x86_64__
    uint64_t hz = 0;
    size_t size = sizeof(hz);
    if (sysctlbyname("machdep.tsc.frequency", &hz, &size, NULL, 0) || size != sizeof(hz) || !hz) return;
    size = sizeof(clock->threads);
    if (sysctlbyname("hw.activecpu", &clock->threads, &size, NULL, 0)
        || size != sizeof(clock->threads) || clock->threads <= 0 || clock->threads > maxThreads) return;
    clock->ghz = hz / 1e9;
    void *lib = dlopen("/usr/lib/libIOReport.dylib", RTLD_LOCAL | RTLD_LAZY);
    if (!lib) return;
    clock->library = lib;
    CFDictionaryRef (*copyGroup)(CFStringRef, CFStringRef, uint64_t, uint64_t, uint64_t)
        = dlsym(lib, "IOReportCopyChannelsInGroup");
    CFTypeRef (*subscribe)(CFAllocatorRef, CFMutableDictionaryRef, CFMutableDictionaryRef *, uint64_t, CFTypeRef)
        = dlsym(lib, "IOReportCreateSubscription");
    clock->sample = dlsym(lib, "IOReportCreateSamples");
    clock->name = dlsym(lib, "IOReportChannelGetChannelName");
    clock->integer = dlsym(lib, "IOReportSimpleGetIntegerValue");
    if (!copyGroup || !subscribe || !clock->sample || !clock->name || !clock->integer) return;
    CFDictionaryRef group = copyGroup(CFSTR("pmtelemetry_cpu"), CFSTR("msr"), 0, 0, 0);
    if (!group) return;
    clock->channels = CFDictionaryCreateMutableCopy(NULL, 0, group);
    CFRelease(group);
    if (!clock->channels) return;
    CFMutableDictionaryRef accepted = NULL;
    clock->subscription = subscribe(NULL, clock->channels, &accepted, 0, NULL);
    if (accepted) CFRelease(accepted);
#else
    (void)clock;
#endif
}

static void stopFrequency(Frequency *clock) {
    if (clock->subscription) CFRelease(clock->subscription);
    if (clock->channels) CFRelease(clock->channels);
    if (clock->library) dlclose(clock->library);
    memset(clock, 0, sizeof(*clock));
}

static double nextGHz(Frequency *clock, const Counts *counters, NSTimeInterval now) {
    BOOL valid = clock->time > 0 && now-clock->time >= 0.05 && now-clock->time <= 10;
    double actual = 0, reference = 0;
    int i;
    for (i = 0; i < clock->threads; i++) {
        Counts old = clock->previous[i], fresh = counters[i];
        if (fresh.actual < 0 || fresh.reference < 0) { clock->time = 0; return -1; }
        clock->previous[i] = fresh;
        if (fresh.actual < old.actual || fresh.reference < old.reference) valid = NO;
        if (fresh.reference > old.reference) {
            actual += fresh.actual - old.actual;
            reference += fresh.reference - old.reference;
        }
    }
    clock->time = now;
    if (!valid || reference <= 0) return -1;
    double value = clock->ghz * actual / reference;
    return value >= 0.05 && value <= 6 ? value : -1;
}

static double activeGHz(Frequency *clock) {
    if (!clock->subscription) return -1;
    NSDictionary *data = (NSDictionary *)clock->sample(clock->subscription, clock->channels, NULL);
    NSArray *rows = [data isKindOfClass:[NSDictionary class]] ? [data objectForKey:@"IOReportChannels"] : nil;
    Counts counters[maxThreads];
    memset(counters, 0xff, sizeof(counters));
    if ([rows isKindOfClass:[NSArray class]]) {
        unsigned i;
        for (i = 0; i < [rows count]; i++) {
            NSDictionary *row = [rows objectAtIndex:i];
            if (![row isKindOfClass:[NSDictionary class]]) continue;
            NSString *name = (NSString *)clock->name((CFDictionaryRef)row);
            if (![name isKindOfClass:[NSString class]]) continue;
            BOOL actual = [name hasPrefix:@"MSR_IA32_ACNT "];
            if (!actual && ![name hasPrefix:@"MSR_IA32_MCNT "]) continue;
            NSString *suffix = [name substringFromIndex:14];
            int index = [suffix intValue];
            if (index < 0 || index >= clock->threads ||
                ![suffix isEqual:[NSString stringWithFormat:@"%d", index]]) continue;
            int64_t value = clock->integer((CFDictionaryRef)row, 0);
            if (actual) counters[index].actual = value;
            else counters[index].reference = value;
        }
    }
    [data release];
    return nextGHz(clock, counters, [NSDate timeIntervalSinceReferenceDate]);
}
