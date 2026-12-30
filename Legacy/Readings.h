#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOKit/ps/IOPowerSources.h>
#import <IOKit/ps/IOPSKeys.h>
#include <mach/mach.h>
#include <sys/sysctl.h>
#include <string.h>

// The first Core Duo is 32-bit and lacks SSSE3. Early Core 2 Macs lack SSE4.
#if defined(__SSE4_1__) || defined(__SSE4_2__) || defined(__AVX__) || (defined(__i386__) && defined(__SSSE3__))
#error "Compile for the original Intel Mac CPU baseline."
#endif

// The compiler bundled with early Xcode versions may lack <cpuid.h>.
static unsigned cpuLeaf(unsigned leaf) {
    unsigned a,b,c,d;
#ifdef __i386__
    // Keep the 32-bit position-independent code base register intact.
    __asm__ volatile ("xchgl %%ebx, %1; cpuid; xchgl %%ebx, %1"
                      : "=a"(a), "=&S"(b), "=c"(c), "=d"(d) : "0"(leaf), "2"(0));
#else
    __asm__ volatile ("cpuid" : "=a"(a), "=b"(b), "=c"(c), "=d"(d) : "0"(leaf), "2"(0));
#endif
    return a;
}

static BOOL supportsEPP(unsigned maxLeaf, unsigned thermal) {
    const unsigned required = (1u<<7) | (1u<<10); // HWP and HWP_EPP
    return maxLeaf >= 6 && (thermal & required) == required;
}

static NSString *systemString(const char *name) {
    char text[256] = {0};
    size_t size = sizeof(text)-1;
    if (sysctlbyname(name, text, &size, NULL, 0) || !size || !text[0]) return nil;
    return [[NSString stringWithUTF8String:text]
             stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *capability(void) {
    unsigned limit = cpuLeaf(0);
    return supportsEPP(limit, limit >= 6 ? cpuLeaf(6) : 0)
        ? @"Speed Shift EPP exposed by CPU" : @"Speed Shift EPP unavailable";
}

static NSString *batterySource(NSDictionary *battery) {
    if (![battery isKindOfClass:[NSDictionary class]]) return nil;
    // Older systems can report the transport without a Type field.
    NSString *type = [battery objectForKey:@"Type"];
    if (type ? ![type isEqual:@"InternalBattery"] :
        ![[battery objectForKey:@kIOPSTransportTypeKey] isEqual:@kIOPSInternalType]) return nil;
    NSNumber *present = [battery objectForKey:@kIOPSIsPresentKey];
    if (present && (![present isKindOfClass:[NSNumber class]] || ![present boolValue])) return nil;
    NSString *state = [battery objectForKey:@kIOPSPowerSourceStateKey];
    if ([state isEqual:@kIOPSBatteryPowerValue]) return @"Battery";
    if ([state isEqual:@kIOPSACPowerValue]) return @"Power adapter";
    return nil;
}

static NSString *powerSource(void) {
    CFTypeRef info = IOPSCopyPowerSourcesInfo();
    CFArrayRef sources = info ? IOPSCopyPowerSourcesList(info) : NULL;
    NSString *source = nil;
    if (sources) {
        CFIndex i;
        for (i = 0; i < CFArrayGetCount(sources) && !source; i++) {
            CFTypeRef entry = CFArrayGetValueAtIndex(sources, i);
            source = batterySource((NSDictionary *)IOPSGetPowerSourceDescription(info, entry));
        }
        CFRelease(sources);
    }
    if (info) CFRelease(info);
    return source ? source : @"Source unavailable";
}

typedef struct {
    host_cpu_load_info_data_t ticks;
    NSTimeInterval time;
    BOOL ready;
} CPUHistory;

static double nextLoad(CPUHistory *state, const host_cpu_load_info_data_t *ticks, NSTimeInterval now) {
    CPUHistory last = *state;
    state->ready = ticks != NULL;
    if (!ticks) return -1;
    state->ticks = *ticks;
    state->time = now;
    if (!last.ready || now <= last.time || now-last.time > 10) return -1;
    double total = 0, idle = 0;
    int i;
    for (i = 0; i < CPU_STATE_MAX; i++) {
        if (ticks->cpu_ticks[i] < last.ticks.cpu_ticks[i]) return -1;
        double delta = ticks->cpu_ticks[i] - last.ticks.cpu_ticks[i];
        total += delta;
        if (i == CPU_STATE_IDLE) idle = delta;
    }
    return total > 0 ? 100 * (total-idle) / total : -1;
}

static double cpuLoad(CPUHistory *history) {
    mach_port_t host = mach_host_self();
    host_cpu_load_info_data_t ticks;
    mach_msg_type_number_t count = HOST_CPU_LOAD_INFO_COUNT;
    kern_return_t rc = host_statistics(host, HOST_CPU_LOAD_INFO, (host_info_t)&ticks, &count);
    mach_port_deallocate(mach_task_self(), host);
    return nextLoad(history, rc == KERN_SUCCESS && count == HOST_CPU_LOAD_INFO_COUNT ? &ticks : NULL,
                    [NSDate timeIntervalSinceReferenceDate]);
}

// AppleSMC's private Intel wire format. Only readKeyInfo (9) and readBytes (5).
typedef struct { uint8_t bytes[80]; } SMCPacket;
typedef struct {
    io_connect_t port;
    uint32_t probed, sensors;
    unsigned polls, misses;
    NSTimeInterval lastMiss;
} Thermometer;
static const char *const keys[] = {
    "TCXC", "TC0D", "TC0E",
    "TC0C", "TC0c", "TC1C", "TC1c", "TC2C", "TC2c", "TC3C", "TC3c",
    "TC4C", "TC4c", "TC5C", "TC5c", "TC6C", "TC6c", "TC7C", "TC7c",
    "TC8C", "TC8c", "TC0P"
};
enum { firstCore = 3, proximity = sizeof(keys)/sizeof(*keys)-1 };

static BOOL smcRead(io_connect_t port, const char *key, BOOL metadata, SMCPacket *reply) {
    SMCPacket request = {{0}};
    size_t size = sizeof(*reply);
    int i;
    for (i = 0; i < 4; i++) request.bytes[i] = key[3-i];
    request.bytes[42] = metadata ? 9 : 5;
    request.bytes[28] = metadata ? 0 : 2;
    return IOConnectCallStructMethod(port, 2, &request, sizeof(request), reply, &size) == KERN_SUCCESS
           && size == sizeof(*reply) && reply->bytes[40] == 0;
}

static BOOL isSP78(const SMCPacket *info) {
    return !memcmp(info->bytes+28, "\002\000\000\00087ps", 8);
}

static double celsius(const SMCPacket *data) {
    double value = (int16_t)((data->bytes[48]<<8) | data->bytes[49]) / 256.0;
    return value >= 1 && value <= 115 ? value : -1;
}

static void closeThermometer(Thermometer *state) {
    if (state->port) IOServiceClose(state->port);
    // Wake calls this even when a failed probe has already closed the port.
    memset(state, 0, sizeof(*state));
}

typedef BOOL (*SensorReader)(io_connect_t, const char *, BOOL, SMCPacket *);

// MacBookPro5,4 can expose a digital die as TC0C. Other models use
// zero- or one-based core numbers. Keep all readable cores and report the
// hottest current sample before falling back to the separate proximity key.
static NSString *sensorReading(Thermometer *state, SensorReader readSensor) {
    // Retry a preferred sensor that was temporarily absent during discovery.
    if (++state->polls > 15) { state->probed = state->sensors = 0; state->polls = 1; }
    SMCPacket packet;
    // Cache key formats even when the first value is invalid. Track failed
    // metadata probes separately so a fallback is probed only when needed.
    uint32_t probed = state->probed, sensors = state->sensors;
    double hottest = -1;
    unsigned best = 0, i;
    for (i = 0; i <= proximity; i++) {
        if (i == proximity && hottest >= 0) break;
        uint32_t flag = 1u << i;
        if (!(probed & flag)) {
            probed |= flag;
            if (readSensor(state->port, keys[i], YES, &packet) && isSP78(&packet)) sensors |= flag;
        }
        if (!(sensors & flag)) continue;
        if (!readSensor(state->port, keys[i], NO, &packet)) continue;
        double t = celsius(&packet);
        if (t < 0) continue;
        if (t > hottest) { hottest = t; best = i; }
        if (i < firstCore) break;
    }
    if (hottest < 0) return nil;
    state->probed = probed;
    state->sensors = sensors;
    const char *label = best == proximity ? "CPU proximity" : best >= firstCore ? "CPU core" :
                        best == 1 ? "CPU die" : "CPU";
    return [NSString stringWithFormat:@"%s   %.1f °C  (%s)", label, hottest, keys[best]];
}

static NSString *readTemperature(Thermometer *state) {
    if (!state->port) {
        CFMutableDictionaryRef matching = IOServiceMatching("AppleSMC");
        if (!matching) return nil;
        io_service_t service = IOServiceGetMatchingService(kIOMasterPortDefault, matching);
        if (!service) return nil;
        io_connect_t port = 0;
        kern_return_t rc = IOServiceOpen(service, mach_task_self(), 0, &port);
        IOObjectRelease(service);
        if (rc != KERN_SUCCESS || !port) return nil;
        state->port = port;
    }
    return sensorReading(state, smcRead);
}

// After three complete misses, retry once every 30 seconds. A backward
// clock adjustment must never leave the probe waiting for the old time.
static NSString *pollTemperature(Thermometer *state, NSTimeInterval now,
                                 NSString *(*probe)(Thermometer *)) {
    if (state->misses >= 3 && now >= state->lastMiss && now - state->lastMiss < 30) return nil;
    NSString *reading = probe(state);
    if (reading) {
        state->misses = 0;
        return reading;
    }
    // Losing only the cached keys warrants fresh discovery on the next tick.
    unsigned misses = state->sensors ? 0 : (state->misses < 3 ? state->misses + 1 : 3);
    closeThermometer(state);
    state->misses = misses;
    state->lastMiss = now;
    return nil;
}

static NSString *temperature(Thermometer *state) {
    return pollTemperature(state, [NSDate timeIntervalSinceReferenceDate], readTemperature);
}
