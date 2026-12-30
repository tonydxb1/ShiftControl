"""Verify the shipped native monitor against both Intel slices of the 10.5 SDK."""
import re
import subprocess
import sys
from pathlib import Path


def output(*args):
    return subprocess.check_output(args, text=True)


def require(condition, reason):
    if not condition:
        raise SystemExit(reason)


def inspect(executable, sdk, arch):
    def otool(flags, path=executable):
        return output("otool", "-arch", arch, flags, path)

    def nm(flags, path=executable):
        return output("nm", "-arch", arch, flags, path)

    header = otool("-hv").splitlines()[-1].split()
    require(header[1:3] == [arch.upper(), "ALL"] and "EXECUTE" in header and
            "TWOLEVEL" in header and "NOUNDEFS" in header, f"{arch}: wrong Mach header")
    commands = otool("-l")
    require(re.search(r"cmd LC_VERSION_MIN_MACOSX\s+cmdsize \d+\s+version 10\.5\s+sdk 10\.5\s", commands),
            f"{arch}: unexpected deployment target or SDK")
    for cmd in ["LC_MAIN", "LC_DYLD_INFO_ONLY", "LC_DYLD_CHAINED_FIXUPS", "LC_RPATH"]:
        require("cmd " + cmd not in commands, f"{arch}: unexpected load command {cmd}")
    start = re.search(r"^([0-9a-f]+) T start$", nm("-g"), re.M)
    thread = re.search(r"cmd LC_UNIXTHREAD\b.*?\b[er]ip (0x[0-9a-f]+)", commands, re.S)
    require(start and thread and int(start[1], 16) == int(thread[1], 16),
            f"{arch}: thread entry point differs from startup routine")

    # Check every recorded import against the library that will provide it,
    # including the different Objective-C runtimes on i386 and x86_64.
    exports = {}
    require(re.search(r"cmd LC_LOAD_DYLINKER\s+cmdsize \d+\s+name /usr/lib/dyld ", commands),
            f"{arch}: nonstandard dynamic loader")
    paths = re.findall(r"cmd LC_LOAD_DYLIB\s+cmdsize \d+\s+name (/\S+) \(offset \d+\)", commands)
    require(len(paths) == 6 and len(re.findall(r"cmd LC_.*DYLIB", commands)) == 6,
            f"{arch}: unexpected library load commands")
    for name in paths:
        require(name.startswith(("/System/Library/Frameworks/", "/usr/lib/")) and
                ".." not in name.split("/"), f"{arch}: unexpected library path {name}")
        stub = sdk / name[1:]
        require("DYLIB_STUB" in otool("-hv", stub), f"{arch}: expected a library stub for {name}")
        require(otool("-D", stub).splitlines()[-1] == name, f"{arch}: install name mismatch")
        key = stub.name.split(".")[0]
        exports[key] = set(nm("-gUj", stub).splitlines())
    require(set(exports) == {"AppKit", "Foundation", "CoreFoundation", "IOKit", "libobjc", "libSystem"},
            f"{arch}: unexpected dependencies {sorted(exports)}")
    imports = [line for line in nm("-um").splitlines() if "(undefined)" in line]
    require(imports, f"{arch}: no dynamic bindings found")
    for line in imports:
        match = re.search(r"external (\S+) \(from (\w+)\)$", line)
        require(match and match[1] in exports.get(match[2], ()), f"{arch}: unknown Leopard import {line}")
    print(f"{arch}: verified Leopard entry point and all {len(imports)} imports")


if __name__ == "__main__":
    binary, root = map(Path, sys.argv[1:])
    require(set(output("lipo", "-archs", binary).split()) == {"i386", "x86_64"},
            "Expected both Intel architectures")
    for cpu in ["i386", "x86_64"]:
        inspect(binary, root, cpu)
