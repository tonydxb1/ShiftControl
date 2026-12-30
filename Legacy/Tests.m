#import "Readings.h"
#import "Frequency.h"
#include <assert.h>
#include <stdio.h>

static void checkLoad(void) {
    CPUHistory h = {0};
    host_cpu_load_info_data_t t = {{0}};
    assert(nextLoad(&h, &t, 1) < 0);
    t.cpu_ticks[CPU_STATE_USER] = 15;
    t.cpu_ticks[CPU_STATE_NICE] = 5;
    t.cpu_ticks[CPU_STATE_SYSTEM] = 10;
    t.cpu_ticks[CPU_STATE_IDLE] = 70;
    assert(nextLoad(&h, &t, 2) == 30);
    assert(nextLoad(&h, &t, 3) < 0);
    t.cpu_ticks[CPU_STATE_IDLE]++;
    assert(nextLoad(&h, &t, 4) == 0);
    t.cpu_ticks[CPU_STATE_USER]++;
    assert(nextLoad(&h, &t, 5) == 100);
    t.cpu_ticks[CPU_STATE_USER] = 0;
    assert(nextLoad(&h, &t, 6) < 0);
    t.cpu_ticks[CPU_STATE_IDLE]++;
    assert(nextLoad(&h, &t, 30) < 0);
    assert(nextLoad(&h, NULL, 31) < 0);
    assert(nextLoad(&h, &t, 32) < 0);
}

static void checkSMC(void) {
    SMCPacket info = {{0}}, sample = {{0}};
    info.bytes[28] = 2;
    memcpy(info.bytes+32, "87ps", 4);
    assert(isSP78(&info));
    info.bytes[29] = 1;
    assert(!isSP78(&info));
    info.bytes[29] = 0;
    memcpy(info.bytes+32, "2cpf", 4);
    assert(!isSP78(&info));
    assert(celsius(&sample) < 0);
    sample.bytes[48] = 47;
    sample.bytes[49] = 128;
    assert(celsius(&sample) == 47.5);
    sample.bytes[48] = 115;
    assert(celsius(&sample) < 0);
    sample.bytes[48] = 255;
    assert(celsius(&sample) < 0);
}

static int sensorPass, metadataCount;
static BOOL fakeSensor(io_connect_t port, const char *key, BOOL info, SMCPacket *reply) {
    assert(!port);
    memset(reply, 0, sizeof(*reply));
    if (info) metadataCount++;
    if (sensorPass == 3) return NO;
    int value;
    if (sensorPass == 4 && !strcmp(key, "TC0E")) value = 66;
    else if (sensorPass <= 1 && !strcmp(key, "TC0C")) value = sensorPass ? 78 : 58;
    else if (sensorPass <= 1 && !strcmp(key, "TC2c")) value = 72;
    else if (!strcmp(key, "TC1C")) value = 120; // Invalid sample.
    else if (!strcmp(key, "TC0P")) value = 40;
    else return NO;
    if (info) {
        reply->bytes[28] = 2;
        memcpy(reply->bytes+32, "87ps", 4);
    } else reply->bytes[48] = value;
    return YES;
}

static void checkSensorSelection(void) {
    Thermometer state = {0};
    assert([sensorReading(&state, fakeSensor) hasSuffix:@"(TC2c)"]);
    int initial = metadataCount;
    sensorPass = 1;
    assert([sensorReading(&state, fakeSensor) hasSuffix:@"(TC0C)"]);
    assert(initial == metadataCount);
    sensorPass = 2;
    assert([sensorReading(&state, fakeSensor) hasPrefix:@"CPU proximity"]);
    assert(metadataCount == initial + 1); // First access to the fallback key.
    sensorPass = 4;
    for (int i=3;i<15;i++) assert([sensorReading(&state, fakeSensor) hasPrefix:@"CPU proximity"]);
    assert(metadataCount == initial + 1);
    assert([sensorReading(&state, fakeSensor) hasSuffix:@"(TC0E)"]);
}

static int die, core0, core1;
static BOOL recoveringSensor(io_connect_t port, const char *key, BOOL info, SMCPacket *reply) {
    assert(!port);
    if (info) metadataCount++;
    int value;
    if (!strcmp(key, "TC0D")) value = die;
    else if (!strcmp(key, "TC0C")) value = core0;
    else if (!strcmp(key, "TC1C")) value = core1;
    else if (!strcmp(key, "TC0P")) value = 40;
    else return NO;
    memset(reply, 0, sizeof(*reply));
    if (info) {
        reply->bytes[28] = 2;
        memcpy(reply->bytes+32, "87ps", 4);
    } else if (value < 0) return NO;
    else reply->bytes[48] = value;
    return YES;
}

static void checkSensorRecovery(void) {
    Thermometer state = {0};
    // On wake, metadata can be valid before a sensor produces valid data.
    die = -1;
    core0 = 58;
    core1 = 120;
    assert([sensorReading(&state, recoveringSensor) hasSuffix:@"(TC0C)"]);
    int initial = metadataCount;
    core1 = 82;
    assert([sensorReading(&state, recoveringSensor) hasSuffix:@"(TC1C)"]);
    die = 67;
    assert([sensorReading(&state, recoveringSensor) hasSuffix:@"(TC0D)"]);
    assert(metadataCount == initial);
    die = core0 = core1 = -1;
    assert([sensorReading(&state, recoveringSensor) hasPrefix:@"CPU proximity"]);
    die = 63;
    assert([sensorReading(&state, recoveringSensor) hasSuffix:@"(TC0D)"]);
    assert(metadataCount == initial + 1);
}

static int temperatureProbes;
static NSString *fakeTemperature(Thermometer *state) {
    temperatureProbes++;
    return sensorReading(state, fakeSensor);
}

static void checkTemperatureCooldown(void) {
    Thermometer state = {0};
    sensorPass = 3;
    assert(!pollTemperature(&state, 1, fakeTemperature));
    assert(!pollTemperature(&state, 3, fakeTemperature) && state.misses == 2);
    sensorPass = 2; // Even a proximity-only reading ends the failure streak.
    assert([pollTemperature(&state, 5, fakeTemperature) hasPrefix:@"CPU proximity"]);
    assert(state.sensors && !state.misses);
    sensorPass = 3;
    assert(!pollTemperature(&state, 7, fakeTemperature)); // Cached sensor lost.
    assert(!state.sensors && !state.misses);
    assert(!pollTemperature(&state, 9, fakeTemperature));
    assert(!pollTemperature(&state, 11, fakeTemperature));
    assert(!pollTemperature(&state, 13, fakeTemperature) && temperatureProbes == 7);
    assert(!pollTemperature(&state, 15, fakeTemperature));
    assert(!pollTemperature(&state, 42, fakeTemperature) && temperatureProbes == 7);
    assert(!pollTemperature(&state, 43, fakeTemperature) && temperatureProbes == 8);
    assert(!pollTemperature(&state, 45, fakeTemperature) && temperatureProbes == 8);
    closeThermometer(&state); // Wake with no open port cancels the cooldown.
    assert(!state.misses && !state.lastMiss);
    assert(!pollTemperature(&state, 46, fakeTemperature) && temperatureProbes == 9);
    assert(!pollTemperature(&state, 48, fakeTemperature));
    assert(!pollTemperature(&state, 50, fakeTemperature));
    sensorPass = 4;
    assert([pollTemperature(&state, 20, fakeTemperature) hasSuffix:@"(TC0E)"]); // Clock rollback.
    assert(!state.misses && temperatureProbes == 12);
}

static void checkSource(void) {
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    assert(!batterySource(d));
    [d setObject:@"Internal" forKey:@"Transport Type"];
    [d setObject:@"Battery Power" forKey:@"Power Source State"];
    assert([batterySource(d) isEqual:@"Battery"]);
    [d setObject:@"UPS" forKey:@"Type"];
    assert(!batterySource(d));
    [d setObject:@"InternalBattery" forKey:@"Type"];
    [d setObject:@"AC Power" forKey:@"Power Source State"];
    assert([batterySource(d) isEqual:@"Power adapter"]);
    assert(!batterySource((NSDictionary *)[NSNull null]));
    [d setObject:[NSNull null] forKey:@"Is Present"];
    assert(!batterySource(d));
    [d setObject:[NSNumber numberWithBool:YES] forKey:@"Is Present"];
    assert([batterySource(d) isEqual:@"Power adapter"]);
    [d setObject:[NSNumber numberWithBool:NO] forKey:@"Is Present"];
    assert(!batterySource(d));
}

static void addReading(CounterSet *set, NSString *name, int64_t value) {
    BOOL actual;
    int64_t threadID;
    assert(counterName(name, &threadID, &actual));
    recordCounter(set, threadID, actual, value);
}

static void checkFrequency(void) {
    int64_t index;
    BOOL actual;
    assert(!counterName(nil, &index, &actual));
    assert(!counterName(@"MSR_IA32_ACNT", &index, &actual));
    assert(!counterName(@"MSR_IA32_MCNT -1", &index, &actual));
    assert(!counterName(@"MSR_IA32_APERF 1x", &index, &actual));
    assert(!counterName(@"MSR_IA32_MPERF 2 3", &index, &actual));
    assert(!counterName(@"MSR_IA32_OTHER 2", &index, &actual));
    assert(!counterName(@"MSR_IA32_ACNT 9223372036854775808", &index, &actual));
    assert(counterName(@" MSR_IA32_APERF\t9223372036854775807 ", &index, &actual));
    assert(index == INT64_MAX && actual);

    Frequency f = {0};
    f.ghz = 2;
    CounterSet first = {0}, second = {0};
    addReading(&first, @"MSR_IA32_MPERF  4096", 100);
    addReading(&first, @"MSR_IA32_APERF 4096", 100);
    addReading(&first, @"MSR_IA32_MCNT 03", 100);
    addReading(&first, @"MSR_IA32_ACNT 3", 100);
    addReading(&first, @"MSR_IA32_APERF 3", 100); // Identical alias.
    addReading(&first, @"MSR_IA32_MCNT 7", -1);
    addReading(&first, @"MSR_IA32_ACNT 7", 100);   // Incomplete.
    assert(completePairs(&first) && first.count == 2 && first.rows[0].threadID == 3);
    assert(nextGHz(&f, &first, 1) < 0);
    addReading(&second, @"MSR_IA32_APERF 3", 250);
    addReading(&second, @"MSR_IA32_MCNT 3", 150);
    addReading(&second, @"MSR_IA32_ACNT 4096", 150);
    addReading(&second, @"MSR_IA32_MPERF 4096", 250);
    assert(completePairs(&second));
    assert(nextGHz(&f, &second, 2) == 2);
    assert(nextGHz(&f, &second, 3) < 0); // No elapsed active time.
    second.rows[1].threadID++;
    second.rows[1].actual += 5;
    second.rows[1].reference += 10;
    assert(nextGHz(&f, &second, 4) < 0); // Same count, different IDs.
    second.rows[1].actual += 5;
    second.rows[1].reference += 10;
    assert(nextGHz(&f, &second, 5) == 1);
    second.rows[0].actual = 0;
    second.rows[1].reference++;
    assert(nextGHz(&f, &second, 6) < 0);
    second.rows[0].reference++;
    second.rows[0].actual++;
    assert(nextGHz(&f, &second, 25) < 0);
    addReading(&second, @"MSR_IA32_ACNT 3", 999);
    assert(!completePairs(&second) && second.ambiguous);
    assert(nextGHz(&f, &second, 26) < 0);
    assert(nextGHz(&f, &first, 27) < 0);

    CounterSet limit = {0};
    int i;
    for (i = 0; i <= maxThreads; i++) recordCounter(&limit, i, YES, 1);
    assert(!completePairs(&limit) && limit.ambiguous);
}

// Fake IOReport rows test the actual source-selection and parsing path.
static int attempts;
static CFDictionaryRef fakeGroup(CFStringRef group, CFStringRef sub, uint64_t a, uint64_t b, uint64_t c) {
    assert(CFEqual(group, CFSTR("pmtelemetry_cpu")) && !a && !b && !c);
    assert(attempts == 0 ? sub && CFEqual(sub, CFSTR("msr")) : !sub);
    attempts++;
    NSDictionary *actual = [NSDictionary dictionaryWithObject:@"MSR_IA32_APERF 73" forKey:@"name"];
    NSDictionary *nominal = [NSDictionary dictionaryWithObject:@"MSR_IA32_MPERF 73" forKey:@"name"];
    NSArray *rows = sub ? [NSArray arrayWithObject:actual] : [NSArray arrayWithObjects:actual, nominal, nil];
    return (CFDictionaryRef)[[NSDictionary alloc] initWithObjectsAndKeys:rows, @"IOReportChannels", nil];
}
static CFTypeRef fakeSubscribe(CFAllocatorRef a, CFMutableDictionaryRef channels,
                               CFMutableDictionaryRef *accepted, uint64_t b, CFTypeRef c) {
    assert(!a && !b && !c);
    *accepted = CFDictionaryCreateMutableCopy(NULL, 0, channels);
    return CFRetain(channels);
}
static CFDictionaryRef fakeSample(CFTypeRef subscription, CFMutableDictionaryRef channels, CFTypeRef context) {
    assert(subscription == channels && !context);
    return (CFDictionaryRef)CFRetain(channels);
}
static CFStringRef fakeName(CFDictionaryRef row) {
    return CFDictionaryGetValue(row, CFSTR("name"));
}
static int64_t fakeValue(CFDictionaryRef row, int32_t index) {
    assert(row && index == 0);
    return 2222;
}
static int reconnects;
static void reconnect(Frequency *f) {
    if (++reconnects==1) return; // still waiting for the driver
    attempts=0;
    f->name=fakeName;
    f->integer=fakeValue;
    f->sample=fakeSample;
    discoverChannels(f,fakeGroup,fakeSubscribe);
}
static CFDictionaryRef droppedSample(CFTypeRef subscription, CFMutableDictionaryRef channels, CFTypeRef context) {
    assert(subscription && channels && !context);
    return NULL;
}
static void checkDiscovery(void) {
    Frequency f = {0};
    f.name = fakeName;
    f.integer = fakeValue;
    f.sample = fakeSample;
    discoverChannels(&f, fakeGroup, fakeSubscribe);
    assert(attempts == 2 && f.subscription);
    assert(activeGHz(&f) < 0);
    assert(f.previous.count == 1 && f.previous.rows[0].threadID == 73);
    stopFrequency(&f);
    assert(!f.subscription && !f.channels);
    assert(pollFrequency(&f,1,reconnect)<0 && pollFrequency(&f,30,reconnect)<0 && !reconnects);
    assert(pollFrequency(&f,31,reconnect)<0 && reconnects==1 && !f.subscription);
    assert(pollFrequency(&f,60,reconnect)<0 && reconnects==1);
    assert(pollFrequency(&f,61,reconnect)<0 && reconnects==2 && f.previous.count==1);
    f.sample=droppedSample;
    for (int i=1;i<=3;i++) assert(pollFrequency(&f,61+i,reconnect)<0 && !f.previous.count);
    assert(!f.subscription && !f.channels);
    assert(pollFrequency(&f,93,reconnect)<0 && reconnects==2);
    assert(pollFrequency(&f,94,reconnect)<0 && reconnects==3 && f.previous.count==1);
    stopFrequency(&f);
}

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    assert(!supportsEPP(5, ~0u));
    assert(!supportsEPP(6, 0));
    assert(!supportsEPP(6, 1u<<7));
    assert(!supportsEPP(6, 1u<<10));
    assert(supportsEPP(6, (1u<<7) | (1u<<10)));
    checkLoad();
    checkSMC();
    checkSensorRecovery();
    checkSensorSelection();
    checkTemperatureCooldown();
    checkSource();
    checkFrequency();
    checkDiscovery();
    [pool drain];
    puts("Legacy monitor checks passed.");
    return 0;
}
