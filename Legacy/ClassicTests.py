"""Exercise Classic's launch path without importing AppKit or opening devices.

Run with Python 3 on a development machine. Supply a Classic .app argument to
check its executable, plist and actual entry point instead of the source file.
"""
import ctypes
import os
import plistlib
import runpy
import struct
import sys
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import MagicMock, Mock, patch


def executable():
    source = Path(__file__).with_name('Classic.py')
    if len(sys.argv) == 1:
        return source
    contents = Path(sys.argv[1]) / 'Contents'
    info = plistlib.loads((contents / 'Info.plist').read_bytes())
    assert info['LSMinimumSystemVersion'] == '10.5' and info['LSUIElement']
    assert info['CFBundleVersion'] == '5'
    script = contents / 'MacOS' / info['CFBundleExecutable']
    assert os.access(script, os.X_OK)
    assert script.read_bytes() == source.read_bytes()
    return script


class NSObject:
    @classmethod
    def alloc(cls):
        return cls()

    def init(self):
        return self


def native_api(width, system, io, cf):
    # Simulate Darwin's ILP32 or LP64 size_t and pointer widths. Mach ports
    # and CPU tick fields remain 32-bit on both. No native calls are made.
    size_type = {4: ctypes.c_uint32, 8: ctypes.c_uint64}[width]
    uint = MagicMock(side_effect=ctypes.c_uint32)
    uint.__mul__.side_effect = lambda n: ctypes.c_uint32 * n
    uint.in_dll.return_value = ctypes.c_uint32(19)
    def convert(value, buf, size, encoding):
        assert size == len(buf) and encoding == 0x0600
        buf.value = value
        return True

    io.IOPSCopyPowerSourcesInfo.return_value = (1 << (width * 8 - 1)) + 11
    io.IOPSGetProvidingPowerSourceType.return_value = b'Battery Power'
    cf.CFStringGetCString.side_effect = convert
    return SimpleNamespace(CDLL=Mock(side_effect=[system, io, cf]), c_uint=uint, c_void_p=size_type,
                           c_size_t=size_type, c_long={4: ctypes.c_int32, 8: ctypes.c_int64}[width],
                           c_ubyte=ctypes.c_ubyte, c_char_p=ctypes.c_char_p,
                           byref=ctypes.byref, create_string_buffer=ctypes.create_string_buffer)


def power_test(script, width):
    unavailable = 'Power source unavailable'

    def reader(missing=()):
        io, cf = Mock(), Mock()
        api = native_api(width, Mock(), io, cf)
        for name in missing:
            delattr(io, name)
        with patch.dict(sys.modules, ctypes=api):
            power = runpy.run_path(str(script))['power']
        return power, io, cf

    direct = 'IOPSGetProvidingPowerSourceType'
    for missing in [('IOPSCopyPowerSourcesInfo',), (direct, 'IOPSCopyPowerSourcesList')]:
        power, io, cf = reader(missing)
        assert power() == unavailable
        cf.CFRelease.assert_not_called()
    power, io, cf = reader()
    info = io.IOPSCopyPowerSourcesInfo.return_value
    assert ctypes.sizeof(io.IOPSCopyPowerSourcesInfo.restype) == width
    assert ctypes.sizeof(io.IOPSGetProvidingPowerSourceType.argtypes[0]) == width
    assert ctypes.sizeof(cf.CFStringGetCString.argtypes[2]) == width
    for value in (None, b'UPS Power', b'Unknown'):
        io.IOPSGetProvidingPowerSourceType.return_value = value
        assert power() == unavailable
        io.IOPSGetProvidingPowerSourceType.assert_called_with(info)
        cf.CFRelease.assert_called_once_with(info)
        cf.CFRelease.reset_mock()
    io.IOPSGetProvidingPowerSourceType.return_value = b'AC Power'
    cf.CFStringGetCString.side_effect = None
    cf.CFStringGetCString.return_value = False
    assert power() == unavailable
    cf.CFRelease.assert_called_once_with(info)
    cf.CFRelease.reset_mock()
    io.IOPSCopyPowerSourcesInfo.return_value = None
    assert power() == unavailable
    cf.CFRelease.assert_not_called()

    # Older IOKit exports only the list API. Do not mistake a UPS or an
    # empty battery bay for the Mac's internal battery.
    power, io, cf = reader((direct,))
    assert ctypes.sizeof(cf.CFArrayGetCount.restype) == width
    assert ctypes.sizeof(io.IOPSGetPowerSourceDescription.restype) == width
    sources = info + 1
    io.IOPSCopyPowerSourcesList.return_value = sources
    battery = {b'Transport Type': b'Internal', b'Power Source State': b'Battery Power'}
    present, absent = object(), object()
    descriptions = [None, {b'Type': b'UPS', b'Transport Type': b'Internal',
                           b'Power Source State': b'AC Power'},
                    {b'Type': b'InternalBattery', b'Is Present': absent,
                     b'Power Source State': b'AC Power'}, battery]
    cf.CFArrayGetCount.return_value = len(descriptions)
    cf.CFArrayGetValueAtIndex.side_effect = lambda array, index: index + 1
    io.IOPSGetPowerSourceDescription.side_effect = lambda snapshot, entry: descriptions[entry - 1]
    cf.CFStringCreateWithCString.side_effect = lambda allocator, key, encoding: key
    cf.CFDictionaryGetValue.side_effect = lambda desc, key: desc.get(key)
    cf.CFGetTypeID.side_effect = type
    cf.CFBooleanGetTypeID.return_value = object
    cf.CFStringGetTypeID.return_value = bytes
    cf.CFBooleanGetValue.side_effect = lambda value: value is present
    assert power() == 'Battery'
    assert [args[0][0] for args in cf.CFRelease.call_args_list] == [
        args[0][1] for args in cf.CFStringCreateWithCString.call_args_list] + [sources, info]
    battery.update({b'Type': b'InternalBattery', b'Is Present': present,
                    b'Power Source State': b'AC Power'})
    assert power() == 'Power adapter'
    for bad in (absent, b'False', 99):
        battery[b'Is Present'] = bad
        assert power() == unavailable
    del battery[b'Is Present']
    battery[b'Power Source State'] = b'Off Line'
    assert power() == unavailable
    io.IOPSCopyPowerSourcesList.return_value = None
    cf.CFRelease.reset_mock()
    assert power() == unavailable
    cf.CFRelease.assert_called_once_with(info)


def menu_test(script, width, leopard):
    system, io, cf = Mock(), Mock(), Mock()
    api = native_api(width, system, io, cf)
    models = {b'hw.model': b'MacBookPro1,1', b'machdep.cpu.brand_string': b'Intel Core Duo'}

    def sysctl(key, buf, size, new, length):
        assert new is None and not length and ctypes.sizeof(size._obj) == width
        buf.value = models[key]
        return 0

    def ticks(host, flavor, values, count):
        assert host == 7 and flavor == 3 and count._obj.value == 4
        assert ctypes.sizeof(values) == 16
        n = system.host_statistics.call_count
        values[:] = (n, n, 6*n, 2*n)
        return 0

    readings = {b'TC0P': 45.5}

    def packet(port, selector, request, size, reply, out_size):
        assert selector == 2 and size.value == out_size._obj.value == len(request) == 80
        assert ctypes.sizeof(size) == ctypes.sizeof(out_size._obj) == width
        key, length, command = struct.unpack('<4s24xI10xB37x', request)
        assert (command, length) in [(9, 0), (5, 2)]
        key = key[::-1]
        if key == b'TCXC':
            assert command == 9
            return 0  # Invalid metadata must never be treated as a temperature.
        if key not in readings:
            assert command == 9
            return 1
        if command == 9:
            reply[28:36] = struct.pack('<I4s', 2, b'87ps')
        else:
            reply[48:50] = struct.pack('>h', int(readings[key] * 256))
        return 0

    def open_smc(service, task, kind, port):
        port._obj.value = 123
        return 0

    system.sysctlbyname.side_effect = sysctl
    system.mach_host_self.return_value = 7
    system.host_statistics.side_effect = ticks
    io.IOServiceOpen.side_effect = open_smc
    io.IOConnectCallStructMethod.side_effect = packet

    menu, item, timer, loop = Mock(), Mock(), Mock(), Mock()
    rows = [Mock() for _ in range(6)]
    menu.addItemWithTitle_action_keyEquivalent_.side_effect = rows
    app = Mock(spec=['run', 'terminate_'] + ([] if leopard else ['setActivationPolicy_']))
    kit = SimpleNamespace(NSApplication=Mock(), NSStatusBar=Mock(), NSMenu=Mock(),
                          NSVariableStatusItemLength=-1)
    if not leopard:
        kit.NSWorkspace = Mock()
        kit.NSWorkspaceDidWakeNotification = 'NSWorkspaceDidWakeNotification'
        center = kit.NSWorkspace.sharedWorkspace.return_value.notificationCenter.return_value
    kit.NSMenu.alloc.return_value.initWithTitle_.return_value = menu
    kit.NSApplication.sharedApplication.return_value = app
    kit.NSStatusBar.systemStatusBar.return_value.statusItemWithLength_.return_value = item
    foundation = SimpleNamespace(NSObject=NSObject, NSRunLoop=Mock(), NSRunLoopCommonModes='common', NSTimer=timer)
    foundation.NSRunLoop.mainRunLoop.return_value = loop
    timer_factory = timer.timerWithTimeInterval_target_selector_userInfo_repeats_
    modules = dict(ctypes=api, Foundation=foundation, AppKit=kit, objc=SimpleNamespace(IBAction=lambda f: f))
    times = list(range(0, 24, 2)) + list(range(300, 400, 2))
    with patch.dict(sys.modules, modules), patch.object(sys, 'argv', [str(script), '-psn_0_1']), \
            patch('time.time', side_effect=times) as clock, \
            patch('subprocess.Popen', side_effect=AssertionError('UI started a subprocess')):
        runpy.run_path(str(script), run_name='__main__')
        app.run.assert_called_once_with()
        if not leopard:
            app.setActivationPolicy_.assert_called_once_with(1)
        item.setMenu_.assert_called_once_with(menu)
        item.setTitle_.assert_called_once_with('CPU ...')
        loop.addTimer_forMode_.assert_called_once_with(timer_factory.return_value, 'common')
        interval, target, selector, payload, repeats = timer_factory.call_args[0]
        assert (interval, selector, payload, repeats) == (2, 'refresh:', None, True)
        rows[4].setTitle_.assert_called_once_with('Battery')
        io.IOPSGetProvidingPowerSourceType.return_value = b'AC Power'
        for _ in range(10):
            getattr(target, selector.replace(':', '_'))(timer_factory.return_value)
        item.setTitle_.assert_called_with('CPU 40%')
        rows[3].setTitle_.assert_called_with('CPU proximity   45.5 °C  (TC0P)')
        rows[4].setTitle_.assert_called_with('Power adapter')
        assert io.IOPSCopyPowerSourcesInfo.call_count == 2
        io.IOServiceGetMatchingService.return_value = 0
        target.refresh_(None)
        rows[3].setTitle_.assert_called_with('Temperature unavailable')
        assert io.IOServiceClose.call_count == io.IOObjectRelease.call_count == 11
        assert system.mach_port_deallocate.call_count == 12
        # Simulate closing the lid on AC, unplugging and reopening on battery.
        io.IOServiceGetMatchingService.return_value = 33
        readings.update({b'TC0C': 60.5, b'TC2c': 70, b'TC1C': 120})
        io.IOPSGetProvidingPowerSourceType.return_value = b'Battery Power'
        system.host_statistics.side_effect = lambda *args: 1
        target.refresh_(None)
        item.setTitle_.assert_called_with('CPU ...')
        rows[4].setTitle_.assert_called_with('Battery')
        rows[3].setTitle_.assert_called_with('CPU core   70.0 °C  (TC2c)')
        system.host_statistics.side_effect = ticks
        readings[b'TC1C'] = 73
        calls = io.IOConnectCallStructMethod.call_count
        target.refresh_(None)
        assert io.IOConnectCallStructMethod.call_count - calls == 6  # Three supported cores.
        rows[3].setTitle_.assert_called_with('CPU core   73.0 °C  (TC1C)')
        item.setTitle_.assert_called_with('CPU ...')
        target.refresh_(None)
        item.setTitle_.assert_called_with('CPU 40%')

        # Three misses pause SMC lookups for 30 seconds. CPU and power keep
        # refreshing. A time gap interrupts the pause and forces rediscovery.
        io.IOServiceGetMatchingService.return_value = 0
        lookups = io.IOServiceGetMatchingService.call_count
        io.IOPSGetProvidingPowerSourceType.return_value = b'AC Power'
        for _ in range(3 + 14):
            target.refresh_(None)
        assert io.IOServiceGetMatchingService.call_count == lookups + 3
        rows[3].setTitle_.assert_called_with('Temperature unavailable')
        rows[4].setTitle_.assert_called_with('Power adapter')
        target.refresh_(None)
        target.refresh_(None)
        assert io.IOServiceGetMatchingService.call_count == lookups + 4
        io.IOServiceGetMatchingService.return_value = 33
        if leopard:
            clock.side_effect = range(500, 530, 2)
        else:
            center.addObserver_selector_name_object_.assert_called_once_with(
                target, 'didWake:', kit.NSWorkspaceDidWakeNotification, None)
            target.didWake_(None)  # No timer gap is required.
        readings[b'TC0D'] = 65
        io.IOPSGetProvidingPowerSourceType.return_value = b'Battery Power'
        target.refresh_(None)
        item.setTitle_.assert_called_with('CPU ...')
        rows[4].setTitle_.assert_called_with('Battery')
        rows[3].setTitle_.assert_called_with('CPU die   65.0 °C  (TC0D)')
        assert io.IOServiceGetMatchingService.call_count == lookups + 5

        # Legacy IOKit or transient service failures should only hide the sensor.
        lookups = io.IOServiceGetMatchingService.call_count
        io.IOServiceMatching.return_value = None
        target.refresh_(None)
        assert io.IOServiceGetMatchingService.call_count == lookups
        io.IOServiceMatching.return_value = 77
        io.IOServiceGetMatchingService.return_value = 33
        del io.IOConnectCallStructMethod
        target.refresh_(None)
        rows[3].setTitle_.assert_called_with('Temperature unavailable')
        item.setTitle_.assert_called_with('CPU 40%')
        quit_title, action, shortcut = menu.addItemWithTitle_action_keyEquivalent_.call_args[0]
        assert (quit_title, action, shortcut) == ('Quit ShiftControl Classic', 'terminate:', 'q')
        rows[-1].setTarget_.assert_called_once_with(app)


if __name__ == '__main__':
    path = executable()
    assert path.read_bytes().startswith(b'#!/usr/bin/python -E\n')
    for size in (4, 8):
        power_test(path, size)
    for size, old_api in [(4, True), (4, False), (8, False)]:
        menu_test(path, size, old_api)
    print('Classic simulated menu, power and 32/64-bit sensor checks passed.')
