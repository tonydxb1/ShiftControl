#!/usr/bin/python -E
"""ShiftControl Classic for Apple's Python 2.5+ and PyObjC on Intel OS X."""
import struct
import subprocess
import sys
import time
from ctypes import (CDLL, c_uint, c_void_p, c_size_t, create_string_buffer,
                    byref)

system = CDLL('/usr/lib/libSystem.B.dylib')
task = c_uint.in_dll(system, 'mach_task_self_')
io = CDLL('/System/Library/Frameworks/IOKit.framework/IOKit')
io.IOServiceMatching.restype = c_void_p
io.IOServiceGetMatchingService.argtypes = [c_uint, c_void_p]


def model(key):
    buf = create_string_buffer(256)
    size = c_size_t(len(buf))
    if system.sysctlbyname(key.encode('ascii'), buf, byref(size), None, 0):
        return u'Unavailable'
    return buf.value.decode('ascii', 'replace').strip() or u'Unavailable'


def snapshot():
    host = system.mach_host_self()
    # HOST_CPU_LOAD_INFO returns user, system, idle, nice.
    ticks, count = (c_uint * 4)(), c_uint(4)
    try:
        if not system.host_statistics(host, 3, ticks, byref(count)) and count.value == 4:
            return time.time(), list(ticks)
    finally:
        system.mach_port_deallocate(task, host)
    return None


def load(previous, current):
    if not previous or not current or not 0 < current[0] - previous[0] <= 10:
        return None
    difference = [new - old for old, new in zip(previous[1], current[1])]
    total = sum(difference)
    if min(difference) < 0 or not total:
        return None
    return (total - difference[2]) * 100.0 / total


def power():
    try:
        proc = subprocess.Popen(['/usr/bin/pmset', '-g', 'batt'], stdout=subprocess.PIPE)
        text = proc.communicate()[0].decode('ascii', 'replace')
        if proc.returncode == 0:
            first = text.split('\n')[0]
            if 'Battery Power' in first:
                return u'Battery'
            if 'AC Power' in first:
                return u'Power adapter'
    except (OSError, IOError):  # Distinct exceptions on Python 2.
        pass
    return u'Power source unavailable'


def packet(port, key, info):
    # AppleSMC metadata (9) or two-byte read (5). Never send writes.
    request = struct.pack('<4s24xI10xB37x', key[::-1].encode('ascii'),
                          0 if info else 2, 9 if info else 5)
    reply = create_string_buffer(80)
    size = c_size_t(80)
    if io.IOConnectCallStructMethod(port, 2, request, c_size_t(80), reply, byref(size)):
        return None
    if size.value == 80 and reply.raw[40:41] == struct.pack('B', 0):
        return reply.raw
    return None


# Prefer package/die, then the hottest valid core, then labelled proximity.
sensors = [('TCXC', u'CPU'), ('TC0D', u'CPU die'), ('TC0E', u'CPU')]
sensors += [('TC%d%s' % (i, suffix), u'CPU core') for i in range(9) for suffix in ('C', 'c')]
sensors.append(('TC0P', u'CPU proximity'))


def temperature(cache=None):
    missing = u'Temperature unavailable'
    if not hasattr(io, 'IOConnectCallStructMethod'):
        return missing
    matching = io.IOServiceMatching('AppleSMC'.encode('ascii'))
    if not matching:
        return missing
    service = io.IOServiceGetMatchingService(0, matching)
    if not service:
        return missing
    port = c_uint()
    try:
        if io.IOServiceOpen(service, task, 0, byref(port)) or not port.value:
            return missing
    finally:
        io.IOObjectRelease(service)
    try:
        found = []
        hottest = 0
        result = missing
        for key, label in cache or sensors:
            if key == 'TC0P' and found:
                break
            info = packet(port, key, True)
            if not info or info[28:36] != struct.pack('<I4s', 2, '87ps'.encode('ascii')):
                continue
            data = packet(port, key, False)
            if data:
                degrees = struct.unpack('>h', data[48:50])[0] / 256.0
                if 1 <= degrees <= 115:
                    found.append((key, label))
                    if degrees > hottest:
                        hottest = degrees
                        result = u'%s   %.1f \u00b0C  (%s)' % (label, degrees, key)
                    if label != u'CPU core':
                        break
        if cache is not None and (not cache or not found):
            cache[:] = found
        return result
    finally:
        io.IOServiceClose(port)


def sample():
    before = snapshot()
    time.sleep(1)
    value = load(before, snapshot())
    cpu = u'CPU unavailable' if value is None else u'CPU %.1f%%' % value
    lines = [model('hw.model'), model('machdep.cpu.brand_string'), cpu, temperature(), power()]
    output = u'\n'.join(lines) + u'\n'
    sys.stdout.write(output.encode('utf-8') if sys.version_info[0] == 2 else output)
    return int(value is None)


def run():
    from Foundation import NSObject, NSRunLoop, NSRunLoopCommonModes, NSTimer
    from AppKit import NSApplication, NSMenu, NSStatusBar, NSVariableStatusItemLength
    import objc

    class ClassicController(NSObject):
        @objc.IBAction
        def refresh_(self, timer):
            current = snapshot()
            # The next timer can fire long after sleep. Recheck the adapter
            # immediately, even when the previous CPU snapshot had failed.
            if current and (not self.previous or not 0 < current[0] - self.previous[0] <= 10):
                self.poll = 0
                self.sensors = []
            value = load(self.previous, current)
            self.previous = current
            self.item.setTitle_(u'CPU ...' if value is None else u'CPU %.0f%%' % value)
            if self.poll % 15 == 0:
                self.sensors = []
            self.sensor.setTitle_(temperature(self.sensors))
            if self.poll % 10 == 0:
                self.source.setTitle_(power())
            self.poll += 1

    app = NSApplication.sharedApplication()
    if hasattr(app, 'setActivationPolicy_'):
        app.setActivationPolicy_(1)  # NSApplicationActivationPolicyAccessory on 10.6+
    controller = ClassicController.alloc().init()
    controller.item = NSStatusBar.systemStatusBar().statusItemWithLength_(NSVariableStatusItemLength)
    controller.item.setHighlightMode_(True)
    menu = NSMenu.alloc().initWithTitle_(u'ShiftControl Classic')
    menu.setAutoenablesItems_(False)

    def label(title):
        row = menu.addItemWithTitle_action_keyEquivalent_(title, None, u'')
        row.setEnabled_(False)
        return row

    label(u'ShiftControl Classic   \u00b7   Monitor only')
    label(model('hw.model'))
    label(model('machdep.cpu.brand_string'))
    controller.sensor = label(u'Temperature')
    controller.source = label(u'Power source')
    menu.addItemWithTitle_action_keyEquivalent_(u'Quit ShiftControl Classic', 'terminate:', u'q').setTarget_(app)
    controller.item.setMenu_(menu)
    controller.previous = None
    controller.poll = 0
    controller.sensors = []
    controller.refresh_(None)
    timer = NSTimer.timerWithTimeInterval_target_selector_userInfo_repeats_(
        2.0, controller, 'refresh:', None, True)
    NSRunLoop.mainRunLoop().addTimer_forMode_(timer, NSRunLoopCommonModes)
    app.run()


if __name__ == '__main__':
    if '--sample' in sys.argv:
        sys.exit(sample())
    run()
