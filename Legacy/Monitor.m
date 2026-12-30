#import <AppKit/NSApplication.h>
#import <AppKit/NSMenu.h>
#import <AppKit/NSMenuItem.h>
#import <AppKit/NSStatusBar.h>
#import <AppKit/NSStatusItem.h>
#import <AppKit/NSWorkspace.h>
#import "Readings.h"
#import "Frequency.h"
#import "PowerLimit.h"
#include <stdio.h>
#include <unistd.h>

// Manual reference counting keeps the i386 Objective-C runtime usable.
@interface LegacyMonitor : NSObject {
    NSStatusItem *item;
    NSMenuItem *loadRow, *sensorRow, *powerRow, *clockRow, *limitRow;
    CopyCPUPowerStatus copyStatus;
    CPUHistory cpu;
    Thermometer thermometer;
    Frequency frequency;
}
- (int)sample;
@end

static NSString *machine(void) { return systemString("hw.model") ?: @"Model unavailable"; }
static NSString *processor(void) { return systemString("machdep.cpu.brand_string") ?: @"CPU name unavailable"; }
static NSString *speed(double ghz) {
    return ghz < 0 ? @"Active speed unavailable" : [NSString stringWithFormat:@"Active speed   %.2f GHz", ghz];
}
static NSMenuItem *label(NSMenu *menu, NSString *title) {
    NSMenuItem *row = (NSMenuItem *)[menu addItemWithTitle:title action:NULL keyEquivalent:@""];
    [row setEnabled:NO];
    return row;
}

@implementation LegacyMonitor

- (id)init {
    if ((self = [super init])) {
        startFrequency(&frequency);
        copyStatus = resolvePowerStatus(dlsym);
    }
    return self;
}

- (void)dealloc {
    if (item) [[[NSWorkspace sharedWorkspace] notificationCenter] removeObserver:self];
    closeThermometer(&thermometer);
    stopFrequency(&frequency);
    [item release];
    [super dealloc];
}

- (int)sample {
    cpuLoad(&cpu);
    activeGHz(&frequency);
    sleep(1);
    double load = cpuLoad(&cpu);
    NSString *loadText = load < 0 ? @"Load unavailable" : [NSString stringWithFormat:@"CPU %.1f%%", load];
    NSString *result = [NSString stringWithFormat:@"%@\n%@\n%@\n%@\n%@\n%@\n%@",
        machine(), processor(), capability(), loadText, speed(activeGHz(&frequency)),
        temperature(&thermometer) ?: @"Temperature unavailable", powerSource()];
    puts([result UTF8String]);
    NSString *limit = cpuSpeedLimit(copyStatus);
    if (limit) puts([limit UTF8String]);
    return load < 0;
}

- (void)refresh:(NSTimer *)timer {
    (void)timer;
    double load = cpuLoad(&cpu);
    [item setTitle:load < 0 ? @"CPU —" : [NSString stringWithFormat:@"CPU %.0f%%", load]];
    [loadRow setTitle:load < 0 ? @"Waiting for CPU load" : [NSString stringWithFormat:@"CPU load   %.1f%%", load]];
    [clockRow setTitle:speed(activeGHz(&frequency))];
    NSString *limit = cpuSpeedLimit(copyStatus);
    if (limit) [limitRow setTitle:limit];
    [limitRow setHidden:limit == nil];
    [sensorRow setTitle:temperature(&thermometer) ?: @"Temperature unavailable"];
    [powerRow setTitle:powerSource()];
}

- (void)wake:(NSNotification *)note {
    (void)note;
    closeThermometer(&thermometer);
    stopFrequency(&frequency);
    startFrequency(&frequency);
    cpu.ready = NO;
    [self refresh:nil];
}

- (void)applicationDidFinishLaunching:(NSNotification *)note {
    (void)note;
    item = [[[NSStatusBar systemStatusBar] statusItemWithLength:NSVariableStatusItemLength] retain];
    [item setHighlightMode:YES];
    [item setToolTip:@"ShiftControl Legacy"];
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:@"ShiftControl Legacy"] autorelease];
    [menu setAutoenablesItems:NO];
    label(menu, @"ShiftControl Legacy   ·   Monitor only");
    label(menu, machine());
    label(menu, processor());
    label(menu, capability());
    [menu addItem:[NSMenuItem separatorItem]];
    loadRow = label(menu, @"CPU load");
    clockRow = label(menu, @"Active speed");
    limitRow = label(menu, @"CPU speed limit");
    sensorRow = label(menu, @"Temperature");
    powerRow = label(menu, @"Power source");
    [menu addItem:[NSMenuItem separatorItem]];
    [[menu addItemWithTitle:@"Quit ShiftControl Legacy" action:@selector(terminate:) keyEquivalent:@"q"] setTarget:NSApp];
    [item setMenu:menu];
    [self refresh:nil];
    NSTimer *timer = [NSTimer timerWithTimeInterval:2 target:self selector:@selector(refresh:) userInfo:nil repeats:YES];
    [[NSRunLoop mainRunLoop] addTimer:timer forMode:NSRunLoopCommonModes];
    [[[NSWorkspace sharedWorkspace] notificationCenter] addObserver:self selector:@selector(wake:)
        name:NSWorkspaceDidWakeNotification object:nil];
}
@end

int main(int argc, char **argv) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    int result = 0;
    LegacyMonitor *monitor = [[LegacyMonitor alloc] init];
    if (argc == 2 && !strcmp(argv[1], "--sample")) {
        result = [monitor sample];
    } else {
        [NSApplication sharedApplication];
        [NSApp setDelegate:(id)monitor];
        [NSApp run];
    }
    [monitor release];
    [pool drain];
    return result;
}
