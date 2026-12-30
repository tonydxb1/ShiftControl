// Standalone AppKit smoke test. Never linked into the distributed app.
#define main monitorMain
#import "Monitor.m"
#undef main
#include <assert.h>

@interface LegacyMonitor (MenuChecks)
- (void)checkMenu;
@end

@implementation LegacyMonitor (MenuChecks)
- (void)checkMenu {
    [self applicationDidFinishLaunching:nil];
    NSMenu *menu = [item menu];
    assert([menu numberOfItems] == 11);
    NSMenuItem *quit = (NSMenuItem *)[menu itemAtIndex:10];
    assert([quit action] == @selector(terminate:) && [quit target] == NSApp);
    assert([[loadRow title] isEqual:@"Waiting for CPU load"]);
    assert(![loadRow isEnabled] && ![sensorRow isEnabled] && ![clockRow isEnabled]);
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2.5]];
    assert([[loadRow title] hasSuffix:@"%"] && [[item title] hasSuffix:@"%"]);
    assert([[clockRow title] hasPrefix:@"Active speed"]);
    assert([[sensorRow title] length] && [[powerRow title] length]);
    printf("%s | %s | %s | %s\n", [[loadRow title] UTF8String], [[clockRow title] UTF8String],
           [[sensorRow title] UTF8String], [[powerRow title] UTF8String]);
    // Call our handler directly. Do not send any system wake notification.
    [self wake:nil];
    assert([[loadRow title] isEqual:@"Waiting for CPU load"]);
    [[NSRunLoop mainRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:2.5]];
    assert([[loadRow title] hasSuffix:@"%"]);
    [[NSStatusBar systemStatusBar] removeStatusItem:item];
}
@end

int main(void) {
    NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
    [NSApplication sharedApplication];
    LegacyMonitor *control = [[LegacyMonitor alloc] init];
    [control checkMenu];
    [control release];
    [pool drain];
    puts("Passed native status item, timer, sensor rows, simulated wake and Quit wiring.");
    return 0;
}
