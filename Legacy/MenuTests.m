// Standalone AppKit smoke test. Never linked into the distributed app.
#define main monitorMain
#import "Monitor.m"
#undef main
#include <assert.h>

static id powerStatus;
static IOReturn powerResult;
static IOReturn fakeCopyStatus(CFDictionaryRef *out) {
    assert(out && !*out);
    if (powerStatus) *out = (CFDictionaryRef)CFRetain((CFTypeRef)powerStatus);
    return powerResult;
}

static void *missingPowerSymbol(void *handle, const char *name) {
    assert(handle == RTLD_DEFAULT && !strcmp(name, "IOPMCopyCPUPowerStatus"));
    return NULL;
}

static NSDictionary *limitDictionary(id value) {
    return [NSDictionary dictionaryWithObject:value forKey:@"CPU_Speed_Limit"];
}

static void checkLimits(void) {
    assert(!cpuSpeedLimit(resolvePowerStatus(missingPowerSymbol)));
    powerResult = kIOReturnSuccess;
    powerStatus = nil;
    assert(!cpuSpeedLimit(fakeCopyStatus));
    powerStatus = @"not a dictionary";
    assert(!cpuSpeedLimit(fakeCopyStatus));
    powerStatus = [NSDictionary dictionaryWithObject:[NSNumber numberWithInt:55] forKey:@"CPU_Scheduler_Limit"];
    assert(!cpuSpeedLimit(fakeCopyStatus));
    id bad[] = {@"80", (id)kCFBooleanTrue, (id)kCFBooleanFalse, [NSNumber numberWithInt:-1],
                [NSNumber numberWithInt:101], [NSNumber numberWithDouble:55.5]};
    unsigned i;
    for (i = 0; i < sizeof(bad)/sizeof(*bad); ++i) {
        powerStatus = limitDictionary(bad[i]);
        assert(!cpuSpeedLimit(fakeCopyStatus));
    }
    for (i = 0; i <= 100; ++i) {
        powerStatus = limitDictionary([NSNumber numberWithInt:(int)i]);
        NSString *expected = [NSString stringWithFormat:@"CPU speed limit   %u%%", i];
        assert([cpuSpeedLimit(fakeCopyStatus) isEqual:expected]);
    }
    powerResult = kIOReturnNotFound;
    assert(!cpuSpeedLimit(fakeCopyStatus));
    powerStatus = nil;
    assert(!cpuSpeedLimit(fakeCopyStatus));
    puts("Passed optional CPU speed limit lookup, missing data, invalid types, errors and all 101 percentages.");
}

@interface LegacyMonitor (MenuChecks)
- (void)checkMenu;
@end

@implementation LegacyMonitor (MenuChecks)
- (void)checkMenu {
    copyStatus = resolvePowerStatus(missingPowerSymbol);
    [self applicationDidFinishLaunching:nil];
    NSMenu *menu = [item menu];
    assert([menu numberOfItems] == 12);
    NSMenuItem *quit = (NSMenuItem *)[menu itemAtIndex:11];
    assert([quit action] == @selector(terminate:) && [quit target] == NSApp);
    assert([[loadRow title] isEqual:@"Waiting for CPU load"]);
    assert(![loadRow isEnabled] && ![sensorRow isEnabled] && ![clockRow isEnabled]);
    assert([limitRow isHidden] && ![limitRow isEnabled]);
    copyStatus = fakeCopyStatus;
    powerResult = kIOReturnSuccess;
    powerStatus = limitDictionary([NSNumber numberWithInt:63]);
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2.5]];
    assert(![limitRow isHidden] && [[limitRow title] isEqual:@"CPU speed limit   63%"]);
    assert([[loadRow title] hasSuffix:@"%"] && [[item title] hasSuffix:@"%"]);
    assert([[clockRow title] hasPrefix:@"Active speed"]);
    assert([[sensorRow title] length] && [[powerRow title] length]);
    printf("%s | %s | %s | %s\n", [[loadRow title] UTF8String], [[clockRow title] UTF8String],
           [[sensorRow title] UTF8String], [[powerRow title] UTF8String]);
    // Call our handler directly. Do not send any system wake notification.
    powerResult = kIOReturnNotFound;
    [self wake:nil];
    assert([limitRow isHidden]);
    assert([[loadRow title] isEqual:@"Waiting for CPU load"]);
    powerResult = kIOReturnSuccess;
    powerStatus = limitDictionary([NSNumber numberWithInt:100]);
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2.5]];
    assert(![limitRow isHidden] && [[limitRow title] isEqual:@"CPU speed limit   100%"]);
    assert([[loadRow title] hasSuffix:@"%"]);
    [[NSStatusBar systemStatusBar] removeStatusItem:item];
}
@end

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    checkLimits();
    if (argc == 2 && !strcmp(argv[1], "--limits-only")) {
        [pool drain];
        return 0;
    }
    [NSApplication sharedApplication];
    LegacyMonitor *control = [[LegacyMonitor alloc] init];
    [control checkMenu];
    [control release];
    [pool drain];
    puts("Passed native status item, timer, sensor rows, simulated wake and Quit wiring.");
    return 0;
}
