#!/usr/bin/python -E
"""ShiftControl Classic for Apple's Python 2.5+ and PyObjC on Intel OS X."""
import struct
import sys
import time
from ctypes import (CDLL, c_uint, c_void_p, c_size_t, c_long, c_ubyte,
                    c_char_p, create_string_buffer, byref)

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


def snapshot(now=None):
    host = system.mach_host_self()
    # HOST_CPU_LOAD_INFO returns user, system, idle, nice.
    ticks, count = (c_uint * 4)(), c_uint(4)
    try:
        if not system.host_statistics(host, 3, ticks, byref(count)) and count.value == 4:
            return (time.time() if now is None else now), list(ticks)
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


def function(library, name, result, *arguments):
    # ctypes otherwise assumes a C int as the return type, truncating LP64
    # pointers. CFIndex is a signed long on both Intel ABIs.
    method = getattr(library, name)
    method.restype = result
    method.argtypes = list(arguments)
    return method


class PowerSources(object):
    def __init__(self):
        cf = CDLL('/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation')
        self.copy = function(io, 'IOPSCopyPowerSourcesInfo', c_void_p)
        self.release = function(cf, 'CFRelease', None, c_void_p)
        self.convert = function(cf, 'CFStringGetCString', c_ubyte,
                                c_void_p, c_void_p, c_long, c_uint)
        if hasattr(io, 'IOPSGetProvidingPowerSourceType'):
            self.providing = function(io, 'IOPSGetProvidingPowerSourceType', c_void_p, c_void_p)
        else:
            # Older IOKit versions expose the individual source dictionaries.
            self.providing = None
            self.sources = function(io, 'IOPSCopyPowerSourcesList', c_void_p, c_void_p)
            self.describe = function(io, 'IOPSGetPowerSourceDescription', c_void_p, c_void_p, c_void_p)
            self.count = function(cf, 'CFArrayGetCount', c_long, c_void_p)
            self.entry = function(cf, 'CFArrayGetValueAtIndex', c_void_p, c_void_p, c_long)
            self.make_key = function(cf, 'CFStringCreateWithCString', c_void_p,
                                     c_void_p, c_char_p, c_uint)
            self.get = function(cf, 'CFDictionaryGetValue', c_void_p, c_void_p, c_void_p)
            self.type_id = function(cf, 'CFGetTypeID', c_size_t, c_void_p)
            self.string_id = function(cf, 'CFStringGetTypeID', c_size_t)
            self.boolean_id = function(cf, 'CFBooleanGetTypeID', c_size_t)
            self.boolean = function(cf, 'CFBooleanGetValue', c_ubyte, c_void_p)

    def text(self, value):
        buf = create_string_buffer(64)
        if value and self.convert(value, buf, len(buf), 0x0600):  # kCFStringEncodingASCII
            return buf.value.decode('ascii', 'replace')
        return None

    def field(self, desc, name):
        key = self.make_key(None, name.encode('ascii'), 0x0600)
        if not key:
            return False
        try:
            value = self.get(desc, key)
            if not value:
                return None
            if self.type_id(value) == self.string_id():
                return self.text(value) or False
            if self.type_id(value) == self.boolean_id():
                return bool(self.boolean(value))
            return False
        finally:
            self.release(key)

    def internal(self, info):
        sources = self.sources(info)
        if not sources:
            return None
        try:
            for index in range(self.count(sources)):
                source = self.entry(sources, index)
                desc = source and self.describe(info, source)
                if not desc:
                    continue
                kind = self.field(desc, 'Type')
                if kind is None:
                    if self.field(desc, 'Transport Type') != u'Internal':
                        continue
                elif kind != u'InternalBattery':
                    continue
                present = self.field(desc, 'Is Present')
                if present is not None and present is not True:
                    continue
                state = self.field(desc, 'Power Source State')
                if state in (u'Battery Power', u'AC Power'):
                    return state
        finally:
            self.release(sources)

    def read(self):
        info = self.copy()
        if not info:
            return None
        try:
            if self.providing is not None:
                return self.text(self.providing(info))
            return self.internal(info)
        finally:
            self.release(info)


# Never start a subprocess or wait for a child on the AppKit timer.
try:
    power_sources = PowerSources()
except (AttributeError, OSError):
    power_sources = None


def power():
    source = power_sources and power_sources.read()
    if source == u'Battery Power':
        return u'Battery'
    if source == u'AC Power':
        return u'Power adapter'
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
no_temperature = u'Temperature unavailable'


def temperature(cache=None):
    if not hasattr(io, 'IOConnectCallStructMethod'):
        return no_temperature
    matching = io.IOServiceMatching('AppleSMC'.encode('ascii'))
    if not matching:
        return no_temperature
    service = io.IOServiceGetMatchingService(0, matching)
    if not service:
        return no_temperature
    port = c_uint()
    try:
        if io.IOServiceOpen(service, task, 0, byref(port)) or not port.value:
            return no_temperature
    finally:
        io.IOObjectRelease(service)
    try:
        supported = []
        hottest = 0
        result = no_temperature
        for key, label in cache or sensors:
            if key == 'TC0P' and hottest:
                break
            info = packet(port, key, True)
            if not info or info[28:36] != struct.pack('<I4s', 2, '87ps'.encode('ascii')):
                continue
            # A package or core that is temporarily unreadable can recover
            # while other cores keep returning temperatures.
            supported.append((key, label))
            data = packet(port, key, False)
            if data:
                degrees = struct.unpack('>h', data[48:50])[0] / 256.0
                if 1 <= degrees <= 115:
                    if degrees > hottest:
                        hottest = degrees
                        result = u'%s   %.1f \u00b0C  (%s)' % (label, degrees, key)
                    if label != u'CPU core':
                        break
        if cache is not None and (not cache or not hottest):
            cache[:] = supported if hottest else []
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
        def didWake_(self, notification):
            # Even a short sleep invalidates the interval and probe cooldown.
            self.last_tick = None

        @objc.IBAction
        def refresh_(self, timer):
            now = time.time()
            current = snapshot(now)
            # Wake can coincide with a failed host_statistics call. Power
            # source and SMC discovery must not depend on a valid CPU sample.
            if self.last_tick is None or not 0 < now - self.last_tick <= 10:
                self.poll = 0
                self.previous = None
                self.sensor_failures = 0
                self.retry_sensor_at = now
            self.last_tick = now
            value = load(self.previous, current)
            self.previous = current
            self.item.setTitle_(u'CPU ...' if value is None else u'CPU %.0f%%' % value)
            if self.poll % 15 == 0:
                self.sensors = []
            if now >= self.retry_sensor_at:
                reading = temperature(self.sensors)
                self.sensor.setTitle_(reading)
                if reading == no_temperature:
                    self.sensor_failures += 1
                    if self.sensor_failures >= 3:
                        self.retry_sensor_at = now + 30
                else:
                    self.sensor_failures = 0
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
    controller.last_tick = None
    controller.refresh_(None)
    try:
        from AppKit import NSWorkspace, NSWorkspaceDidWakeNotification
    except ImportError:
        pass  # The timer still resets on a gap or backward clock jump.
    else:
        center = NSWorkspace.sharedWorkspace().notificationCenter()
        center.addObserver_selector_name_object_(controller, 'didWake:', NSWorkspaceDidWakeNotification, None)
    timer = NSTimer.timerWithTimeInterval_target_selector_userInfo_repeats_(
        2.0, controller, 'refresh:', None, True)
    NSRunLoop.mainRunLoop().addTimer_forMode_(timer, NSRunLoopCommonModes)
    app.run()


if __name__ == '__main__':
    if '--sample' in sys.argv:
        sys.exit(sample())
    run()
