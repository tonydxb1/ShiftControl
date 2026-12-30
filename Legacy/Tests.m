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
    [d setObject:[NSNumber numberWithBool:NO] forKey:@"Is Present"];
    assert(!batterySource(d));
}

static void checkFrequency(void) {
    Frequency f = {0};
    f.threads = 2;
    f.ghz = 2;
    Counts data[2] = {{100,100}, {100,100}};
    assert(nextGHz(&f, data, 1) < 0);
    data[0].actual += 150;
    data[0].reference += 50;
    data[1].actual += 50;
    data[1].reference += 150;
    assert(nextGHz(&f, data, 2) == 2);
    assert(nextGHz(&f, data, 3) < 0);
    data[1].actual = -1;
    assert(nextGHz(&f, data, 4) < 0);
    data[1].actual = 200;
    assert(nextGHz(&f, data, 5) < 0);
    data[0].reference++;
    data[0].actual = 0;
    assert(nextGHz(&f, data, 6) < 0);
    data[0].reference++;
    data[0].actual++;
    assert(nextGHz(&f, data, 25) < 0);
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
    checkSource();
    checkFrequency();
    [pool drain];
    puts("Legacy monitor checks passed.");
    return 0;
}
