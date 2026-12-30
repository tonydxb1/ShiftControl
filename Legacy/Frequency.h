// The same active-time weighting as App/Frequency.swift. Older Macs and
// systems without libIOReport still have CPU load and power monitoring.
#include <dlfcn.h>
#include <stdint.h>

// Limit the number of records, never use a channel's thread ID as an index.
enum { maxThreads = 64 };
typedef struct { int64_t threadID, actual, reference; } Counts;
typedef struct { Counts rows[maxThreads]; unsigned count; BOOL ambiguous; } CounterSet;
typedef struct {
    double ghz;
    CounterSet previous;
    NSTimeInterval time;
    NSTimeInterval retryAt;
    unsigned failedSamples;
    void *library;
    CFMutableDictionaryRef channels;
    CFTypeRef subscription;
    CFDictionaryRef (*sample)(CFTypeRef, CFMutableDictionaryRef, CFTypeRef);
    CFStringRef (*name)(CFDictionaryRef);
    int64_t (*integer)(CFDictionaryRef, int32_t);
} Frequency;

// Accept exactly a known register and a nonnegative decimal ID. intValue
// silently accepts trailing junk and can map several names to the same ID.
static BOOL counterName(NSString *name, int64_t *threadID, BOOL *actual) {
    if (![name isKindOfClass:[NSString class]]) return NO;
    NSArray *parts = [name componentsSeparatedByCharactersInSet:
                           [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *field = nil, *digits = nil;
    NSUInteger i;
    for (i = 0; i < [parts count]; i++) {
        NSString *part = [parts objectAtIndex:i];
        if (![part length]) continue;
        if (!field) field = part;
        else if (!digits) digits = part;
        else return NO;
    }
    if (!digits) return NO;
    *actual = [field isEqual:@"MSR_IA32_ACNT"] || [field isEqual:@"MSR_IA32_APERF"];
    if (!*actual && ![field isEqual:@"MSR_IA32_MCNT"] && ![field isEqual:@"MSR_IA32_MPERF"]) return NO;
    int64_t number = 0;
    for (i = 0; i < [digits length]; i++) {
        int digit = [digits characterAtIndex:i] - '0';
        // Constant cutoffs avoid the 64-bit division runtime on 32-bit Leopard.
        if (digit < 0 || digit > 9 || number > INT64_MAX/10 ||
            (number == INT64_MAX/10 && digit > INT64_MAX%10)) return NO;
        number = 10*number + digit;
    }
    *threadID = number;
    return YES;
}

// Keep IDs sorted so a different channel order cannot change a pairing.
static void recordCounter(CounterSet *set, int64_t threadID, BOOL actual, int64_t value) {
    if (value < 0 || set->ambiguous) return;
    unsigned i = 0;
    while (i < set->count && set->rows[i].threadID < threadID) i++;
    if (i == set->count || set->rows[i].threadID != threadID) {
        if (set->count == maxThreads) { set->ambiguous = YES; return; }
        if (i < set->count)
            memmove(&set->rows[i+1], &set->rows[i], (set->count-i)*sizeof(Counts));
        set->rows[i] = (Counts){threadID, -1, -1};
        set->count++;
    }
    int64_t *field = actual ? &set->rows[i].actual : &set->rows[i].reference;
    if (*field >= 0 && *field != value) set->ambiguous = YES;
    *field = value;
}

static BOOL completePairs(CounterSet *set) {
    unsigned i, count = 0;
    if (!set->ambiguous) {
        for (i = 0; i < set->count; i++) {
            Counts pair = set->rows[i];
            if (pair.actual >= 0 && pair.reference >= 0) set->rows[count++] = pair;
        }
    }
    set->count = count;
    return count > 0;
}

static NSArray *reportRows(CFDictionaryRef data) {
    NSDictionary *dict = (NSDictionary *)data;
    if (![dict isKindOfClass:[NSDictionary class]]) return nil;
    NSArray *rows = [dict objectForKey:@"IOReportChannels"];
    return [rows isKindOfClass:[NSArray class]] ? rows : nil;
}

static BOOL snapshot(Frequency *clock, CounterSet *set) {
    CFDictionaryRef data = clock->sample(clock->subscription, clock->channels, NULL);
    NSArray *rows = reportRows(data);
    NSUInteger i;
    for (i = 0; i < [rows count]; i++) {
        NSDictionary *row = [rows objectAtIndex:i];
        if (![row isKindOfClass:[NSDictionary class]]) continue;
        int64_t threadID;
        BOOL actual;
        NSString *name = (NSString *)clock->name((CFDictionaryRef)row);
        if (counterName(name, &threadID, &actual))
            recordCounter(set, threadID, actual, clock->integer((CFDictionaryRef)row, 0));
    }
    if (data) CFRelease(data);
    return completePairs(set);
}

static void closeChannels(Frequency *clock) {
    if (clock->subscription) CFRelease(clock->subscription);
    if (clock->channels) CFRelease(clock->channels);
    clock->subscription = NULL;
    clock->channels = NULL;
}

typedef CFDictionaryRef (*CopyGroup)(CFStringRef, CFStringRef, uint64_t, uint64_t, uint64_t);
typedef CFTypeRef (*SubscribeGroup)(CFAllocatorRef, CFMutableDictionaryRef, CFMutableDictionaryRef *, uint64_t, CFTypeRef);

static inline void discoverChannels(Frequency *clock, CopyGroup copyGroup, SubscribeGroup subscribe) {
    // A subgroup can exist without any usable pairs. Probe it before
    // accepting it, then try the full CPU group independently.
    int i;
    for (i = 0; i < 2; i++) {
        CFDictionaryRef group = copyGroup(CFSTR("pmtelemetry_cpu"), i == 0 ? CFSTR("msr") : NULL, 0, 0, 0);
        if (!group) continue;
        if ([reportRows(group) count]) clock->channels = CFDictionaryCreateMutableCopy(NULL, 0, group);
        CFRelease(group);
        if (!clock->channels) continue;
        CFMutableDictionaryRef accepted = NULL;
        clock->subscription = subscribe(NULL, clock->channels, &accepted, 0, NULL);
        if (accepted) CFRelease(accepted);
        CounterSet probe = {0};
        if (clock->subscription && snapshot(clock, &probe)) return;
        closeChannels(clock);
    }
}

static void startFrequency(Frequency *clock) {
#ifdef __x86_64__
    uint64_t hz = 0;
    size_t size = sizeof(hz);
    if (sysctlbyname("machdep.tsc.frequency", &hz, &size, NULL, 0) || size != sizeof(hz) || !hz) return;
    clock->ghz = hz / 1e9;
    void *lib = dlopen("/usr/lib/libIOReport.dylib", RTLD_LOCAL | RTLD_LAZY);
    if (!lib) return;
    clock->library = lib;
    CopyGroup copyGroup = dlsym(lib, "IOReportCopyChannelsInGroup");
    SubscribeGroup subscribe = dlsym(lib, "IOReportCreateSubscription");
    clock->sample = dlsym(lib, "IOReportCreateSamples");
    clock->name = dlsym(lib, "IOReportChannelGetChannelName");
    clock->integer = dlsym(lib, "IOReportSimpleGetIntegerValue");
    if (!copyGroup || !subscribe || !clock->sample || !clock->name || !clock->integer) return;
    discoverChannels(clock, copyGroup, subscribe);
#else
    (void)clock;
#endif
}

static void stopFrequency(Frequency *clock) {
    closeChannels(clock);
    if (clock->library) dlclose(clock->library);
    memset(clock, 0, sizeof(*clock));
}

static double nextGHz(Frequency *clock, const CounterSet *current, NSTimeInterval now) {
    const CounterSet *old = &clock->previous;
    BOOL valid = old->count && old->count == current->count &&
                 now-clock->time >= 0.05 && now-clock->time <= 10;
    double actual = 0, reference = 0;
    unsigned i;
    for (i = 0; valid && i < current->count; i++) {
        Counts a = old->rows[i], b = current->rows[i];
        if (b.threadID != a.threadID || b.actual < a.actual || b.reference < a.reference) {
            valid = NO;
        } else if (b.reference > a.reference) {
            actual += b.actual - a.actual;
            reference += b.reference - a.reference;
        }
    }
    clock->previous = *current;
    clock->time = now;
    if (!valid || reference <= 0) return -1;
    double value = clock->ghz * actual / reference;
    return value >= 0.05 && value <= 6 ? value : -1;
}

// Some Intel machines publish the channels after the app starts. Retry
// discovery at most every 30 s, and discard both baselines after a loss.
static double pollFrequency(Frequency *clock, NSTimeInterval now, void (*start)(Frequency *)) {
    if (!clock->subscription) {
        if (!clock->retryAt) clock->retryAt = now + 30;
        if (now < clock->retryAt && clock->retryAt-now <= 30) return -1;
        stopFrequency(clock);
        start(clock);
        if (!clock->subscription) { clock->retryAt = now + 30; return -1; }
    }
    CounterSet current = {0};
    if (snapshot(clock, &current)) clock->failedSamples = 0;
    else if (++clock->failedSamples >= 3) {
        stopFrequency(clock);
        clock->retryAt = now + 30;
        return -1;
    }
    return nextGHz(clock, &current, now);
}

static double activeGHz(Frequency *clock) {
    return pollFrequency(clock, [NSDate timeIntervalSinceReferenceDate], startFrequency);
}
