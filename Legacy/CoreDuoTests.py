"""Exercise the actual Legacy i386 monitor methods on a simulated Core Duo.

Development test only. Run on a Mac with Xcode tools and Python 3 + Unicorn.
The host never loads the Intel app. AppKit, Foundation, Mach and IOKit are
fixtures. This does not test the OS loader or replace a Leopard launch test.
"""
import re
import struct
import subprocess
import sys
import tempfile
from pathlib import Path

import unicorn as u
from unicorn import x86_const as x


def words(*values):
    return struct.pack('<%dI' % len(values), *values)


class CoreDuo:
    monitor = 0x21000
    snapshot = 0x23000
    finish = 0x24000

    def __init__(self, path):
        executable = Path(path)
        assert executable.name == 'ShiftControlLegacy'
        self.cpu = cpu = u.Uc(u.UC_ARCH_X86, u.UC_MODE_32)
        cpu.ctl_set_cpu_model(x.UC_CPU_X86_COREDUO)
        # There is no guest kernel here to enable the Core Duo's SSE state.
        cpu.reg_write(x.UC_X86_REG_CR4, cpu.reg_read(x.UC_X86_REG_CR4) | (1 << 9))
        with tempfile.TemporaryDirectory() as work:
            thin = Path(work) / 'Legacy'
            subprocess.check_call(['lipo', executable, '-thin', 'i386', '-output', thin])
            binary = thin.read_bytes()
            objc = subprocess.check_output(['otool', '-ov', thin], text=True)
            symbols = subprocess.check_output(['otool', '-Iv', thin], text=True)
        # Map only the locally built monitor's unslid code and data.
        magic, arch, _, kind, count = struct.unpack_from('<5I', binary)
        assert (magic, arch, kind) == (0xfeedface, 7, 2)
        offset = 28
        for _ in range(count):
            cmd, length = struct.unpack_from('<II', binary, offset)
            if cmd == 1:
                address, size, pos, n = struct.unpack_from('<4I', binary, offset+24)
                if n:
                    assert 0 < address and address + size <= 0x20000 and n <= size
                    cpu.mem_map(address, size)
                    cpu.mem_write(address, binary[pos:pos+n])
            offset += length
        cpu.mem_map(0x20000, 0x60000)
        self.methods = {name: int(pc, 16) for pc, name in re.findall(
            r'method_imp (0x\w+) -\[LegacyMonitor (\S+)\]', objc)}
        self.rows = {}
        for name, pos in re.findall(r'ivar_name \S+ (\w+)\s+ivar_type [^\n]+\s+ivar_offset (\S+)', objc):
            if name == 'item' or name.endswith('Row'):
                row = self.monitor + int(pos, 16)
                cpu.mem_write(row, words(row))
                self.rows[row] = name
        assert {'item', 'sensorRow', 'powerRow', 'clockRow', 'loadRow'} <= set(self.rows.values())
        self.strings, self.labels = {}, {}
        self.now, self.tick, self.closed = 100, 0, 0
        self.temps = {'TC0C': 58, 'TC1C': 120, 'TC0P': 40}
        self.source = 'Battery Power'
        self.output = ''
        self.limit_lookup = False
        self.limit_hidden = False
        for section in symbols.split('Indirect symbols for ')[1:]:
            for entry, name in re.findall(r'^(0x\w+)\s+\d+\s+(\S+)$', section, re.M):
                pc = int(entry, 16)
                if '__symbol_stub' in section:
                    cpu.hook_add(u.UC_HOOK_CODE, self.call, name, begin=pc, end=pc)
                elif '__nl_symbol_ptr' in section:
                    cpu.mem_write(pc, words(0x20000))

    def uint(self, addr):
        return struct.unpack('<I', self.cpu.mem_read(addr, 4))[0]

    def cstring(self, addr):
        return self.cpu.mem_read(addr, 256).split(b'\0')[0].decode()

    def text(self, obj):
        if obj in self.strings:
            return self.strings[obj]
        _, flags, start, n = struct.unpack('<4I', self.cpu.mem_read(obj, 16))
        assert flags in (0x7c8, 0x7d0) and n < 128
        wide = flags == 0x7d0
        return self.cpu.mem_read(start, n*(2 if wide else 1)).decode('utf-16le' if wide else 'ascii')

    def string(self, value):
        if value is None:
            return 0
        ptr = 0x30000 + len(self.strings)*256
        assert ptr < 0x70000 and len(value.encode()) < 256
        self.cpu.mem_write(ptr, value.encode() + b'\0')
        self.strings[ptr] = value
        return ptr

    def message(self, obj, op, args):
        if not obj:
            return 0
        if op == 'stringWithUTF8String:':
            return self.string(self.cstring(args[0]))
        if op in ('class', 'whitespaceAndNewlineCharacterSet', 'UTF8String',
                  'stringByTrimmingCharactersInSet:'):
            return obj
        if op == 'isKindOfClass:':
            return int(obj == self.snapshot and self.cstring(args[0]) == 'NSDictionary')
        if op == 'objectForKey:':
            assert obj == self.snapshot
            return self.string({'Transport Type': 'Internal',
                                'Power Source State': self.source}.get(self.text(args[0])))
        if op == 'isEqual:':
            return int(self.text(obj) == self.text(args[0]))
        if op == 'stringWithFormat:':
            fmt = self.text(args[0])
            if '%@' in fmt:
                return self.string(fmt.replace('%@', '%s') % tuple(
                    self.text(i) for i in args[1:1+fmt.count('%@')]))
            if '%s' in fmt:
                value = struct.unpack('<d', words(*args[2:4]))[0]
                return self.string(fmt % (self.cstring(args[1]), value, self.cstring(args[4])))
            return self.string(fmt % struct.unpack('<d', words(*args[1:3])))
        if op == 'setTitle:':
            self.labels[self.rows[obj]] = self.text(args[0])
            return 0
        if op == 'setHidden:':
            assert self.rows[obj] == 'limitRow' and args[0] & 255
            self.limit_hidden = True
            return 0
        raise AssertionError(op)

    def smc(self, port, selector, request, size, out, length):
        assert (port, selector, size, self.uint(length)) == (77, 2, 80, 80)
        data = self.cpu.mem_read(request, 80)
        key, command = data[:4][::-1].decode(), data[42]
        assert command in (5, 9) and self.uint(request+28) == (2 if command == 5 else 0)
        if key not in self.temps:
            return 1
        result = bytearray(80)
        if command == 9:
            result[28:36] = words(2) + b'87ps'
        else:
            result[48:50] = struct.pack('>h', self.temps[key]*256)
        self.cpu.mem_write(out, bytes(result))
        return 0

    def call(self, cpu, pc, size, name):
        sp = cpu.reg_read(x.UC_X86_REG_ESP)
        ret, *args = struct.unpack('<16I', cpu.mem_read(sp, 64))
        a, b, c, d = args[:4]
        result = 0
        if name == '_objc_msgSend':
            op = self.cstring(b)
            if a == self.monitor and op == 'refresh:':
                cpu.reg_write(x.UC_X86_REG_EIP, self.methods[op])
                return
            result = self.message(a, op, args[2:])
        elif name == '_objc_msgSendSuper':
            assert self.cstring(b) == 'init'
            result = self.uint(a)
        elif name == '_objc_msgSend_fpret':
            assert self.cstring(b) == 'timeIntervalSinceReferenceDate'
            exponent = self.now.bit_length()-1
            cpu.reg_write(x.UC_X86_REG_FPSW, 0)
            cpu.reg_write(x.UC_X86_REG_FP0, (self.now << (63-exponent), 16383+exponent))
        elif name == '_host_statistics':
            assert b == 3 and self.uint(d) == 4
            self.tick += 1
            cpu.mem_write(c, words(*(v*self.tick for v in (20, 10, 70, 0))))
        elif name == '_sysctlbyname':
            value = {'hw.model': b'MacBookPro1,1', 'machdep.cpu.brand_string': b'Intel Core Duo'}[self.cstring(a)]
            assert len(value) < self.uint(c)
            cpu.mem_write(b, value + b'\0')
            cpu.mem_write(c, words(len(value)+1))
        elif name == '_IOServiceOpen':
            cpu.mem_write(d, words(77))
        elif name == '_IOConnectCallStructMethod':
            result = self.smc(*args[:6])
        elif name == '_IOServiceClose':
            assert a == 77
            self.closed += 1
        elif name == '_IOPSGetPowerSourceDescription':
            result = self.snapshot
        elif name in ('_mach_host_self', '_IOServiceMatching', '_IOServiceGetMatchingService',
                      '_IOPSCopyPowerSourcesInfo', '_IOPSCopyPowerSourcesList',
                      '_CFArrayGetCount', '_CFArrayGetValueAtIndex'):
            result = 1
        elif name == '_dlsym':
            assert a == 0xfffffffe and self.cstring(b) == 'IOPMCopyCPUPowerStatus'
            self.limit_lookup = True  # Simulate the missing symbol on Leopard.
        elif name.startswith('_sleep'):
            self.now += a
        elif name == '_puts':
            self.output = self.cstring(a)
        elif name in ('_memset', '_memmove', '_memcpy'):
            assert c < 4096
            cpu.mem_write(a, bytes([b])*c if name == '_memset' else bytes(cpu.mem_read(b, c)))
            result = a
        elif name not in ('_IOObjectRelease', '_CFRelease', '_mach_port_deallocate'):
            raise AssertionError(name)
        cpu.reg_write(x.UC_X86_REG_EAX, result)
        cpu.reg_write(x.UC_X86_REG_ESP, sp+4)
        cpu.reg_write(x.UC_X86_REG_EIP, ret)

    def run(self, method):
        stack = 0x7fefc
        self.now += 2
        self.labels.clear()
        self.cpu.mem_write(stack, words(self.finish, self.monitor, 0, 0))
        self.cpu.reg_write(x.UC_X86_REG_ESP, stack)
        self.cpu.emu_start(self.methods[method], self.finish, count=200000)
        assert self.cpu.reg_read(x.UC_X86_REG_EIP) == self.finish
        return self.cpu.reg_read(x.UC_X86_REG_EAX)


if __name__ == '__main__':
    if not __debug__:
        raise SystemExit('Run with assertions enabled.')
    app = CoreDuo(sys.argv[1])
    assert app.run('init') == app.monitor
    assert app.run('sample') == 0
    print(app.output)
    for line in ['MacBookPro1,1', 'Speed Shift EPP unavailable', 'CPU 30.0%',
                 'Active speed unavailable', '58.0 °C  (TC0C)', 'Battery']:
        assert line in app.output
    app.temps['TC1C'] = 76
    app.source = 'AC Power'
    app.run('refresh:')
    assert app.labels['loadRow'].endswith('30.0%') and app.labels['powerRow'] == 'Power adapter'
    assert app.labels['sensorRow'].endswith('76.0 °C  (TC1C)'), app.labels
    app.temps = {'TC0P': 39}
    app.run('refresh:')
    assert app.labels['sensorRow'].startswith('CPU proximity')
    app.temps = {'TC0D': 65}
    app.run('wake:')
    assert app.closed == 1 and app.labels['loadRow'] == 'Waiting for CPU load'
    assert app.labels['sensorRow'].endswith('65.0 °C  (TC0D)')
    app.run('refresh:')
    assert app.labels['item'] == 'CPU 30%'
    assert app.limit_lookup and app.limit_hidden and 'limitRow' not in app.labels
    app.temps = {}
    app.source = None
    for _ in range(5):
        app.run('refresh:')
        assert app.labels['item'] == 'CPU 30%'
        assert app.labels['sensorRow'] == 'Temperature unavailable'
        assert app.labels['powerRow'] == 'Source unavailable'
    app.temps = {'TC0P': 41}
    app.source = 'Battery Power'
    app.run('wake:')
    assert app.labels['sensorRow'].endswith('41.0 °C  (TC0P)')
    assert app.labels['powerRow'] == 'Battery'
    print('Passed i386 sample, load, power, sensor recovery and wake with simulated system calls.')
