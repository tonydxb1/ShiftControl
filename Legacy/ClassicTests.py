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


def menu_test(script, width, leopard):
    # Simulate Darwin's ILP32 or LP64 size_t and pointer widths. Mach ports
    # and CPU tick fields remain 32-bit on both. No native calls are made.
    size_type = {4: ctypes.c_uint32, 8: ctypes.c_uint64}[width]
    uint = MagicMock(side_effect=ctypes.c_uint32)
    uint.__mul__.side_effect = lambda n: ctypes.c_uint32 * n
    uint.in_dll.return_value = ctypes.c_uint32(19)
    system, io = Mock(), Mock()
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
    api = SimpleNamespace(CDLL=Mock(side_effect=[system, io]), c_uint=uint, c_void_p=size_type,
                          c_size_t=size_type, byref=ctypes.byref, create_string_buffer=ctypes.create_string_buffer)

    menu, item, timer, loop = Mock(), Mock(), Mock(), Mock()
    rows = [Mock() for _ in range(6)]
    menu.addItemWithTitle_action_keyEquivalent_.side_effect = rows
    app = Mock(spec=['run', 'terminate_'] + ([] if leopard else ['setActivationPolicy_']))
    kit = SimpleNamespace(NSApplication=Mock(), NSStatusBar=Mock(), NSMenu=Mock(),
                          NSVariableStatusItemLength=-1)
    kit.NSMenu.alloc.return_value.initWithTitle_.return_value = menu
    kit.NSApplication.sharedApplication.return_value = app
    kit.NSStatusBar.systemStatusBar.return_value.statusItemWithLength_.return_value = item
    foundation = SimpleNamespace(NSObject=NSObject, NSRunLoop=Mock(), NSRunLoopCommonModes='common', NSTimer=timer)
    foundation.NSRunLoop.mainRunLoop.return_value = loop
    timer_factory = timer.timerWithTimeInterval_target_selector_userInfo_repeats_
    modules = dict(ctypes=api, Foundation=foundation, AppKit=kit, objc=SimpleNamespace(IBAction=lambda f: f))
    pmset = Mock(returncode=0)
    pmset.communicate.side_effect = [(b"Currently drawing from 'Battery Power'", None),
                                     (b"Now drawing from 'AC Power'", None)]
    times = list(range(0, 24, 2)) + list(range(300, 400, 2))
    with patch.dict(sys.modules, modules), patch.object(sys, 'argv', [str(script), '-psn_0_1']), \
            patch('time.time', side_effect=times), patch('subprocess.Popen', return_value=pmset):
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
        for _ in range(10):
            getattr(target, selector.replace(':', '_'))(timer_factory.return_value)
        item.setTitle_.assert_called_with('CPU 40%')
        rows[3].setTitle_.assert_called_with('CPU proximity   45.5 °C  (TC0P)')
        rows[4].setTitle_.assert_called_with('Power adapter')
        assert pmset.communicate.call_count == 2
        io.IOServiceGetMatchingService.return_value = 0
        target.refresh_(None)
        rows[3].setTitle_.assert_called_with('Temperature unavailable')
        assert io.IOServiceClose.call_count == io.IOObjectRelease.call_count == 11
        assert system.mach_port_deallocate.call_count == 12
        # Simulate closing the lid on AC, unplugging and reopening on battery.
        io.IOServiceGetMatchingService.return_value = 33
        readings.update({b'TC0C': 60.5, b'TC2c': 70, b'TC1C': 120})
        pmset.communicate.side_effect = [(b"Now drawing from 'Battery Power'", None)]
        target.refresh_(None)
        item.setTitle_.assert_called_with('CPU ...')
        rows[4].setTitle_.assert_called_with('Battery')
        rows[3].setTitle_.assert_called_with('CPU core   70.0 °C  (TC2c)')
        readings[b'TC0C'] = 73
        calls = io.IOConnectCallStructMethod.call_count
        target.refresh_(None)
        assert io.IOConnectCallStructMethod.call_count - calls == 4  # Two cached keys.
        rows[3].setTitle_.assert_called_with('CPU core   73.0 °C  (TC0C)')
        item.setTitle_.assert_called_with('CPU 40%')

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
    for size, old_api in [(4, True), (4, False), (8, False)]:
        menu_test(path, size, old_api)
    print('Classic simulated menu and 32/64-bit sensor checks passed.')
