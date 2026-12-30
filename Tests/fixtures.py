import plistlib, pathlib
source = pathlib.Path("/System/Library/Extensions/IOPlatformPluginFamily.kext/Contents/PlugIns/X86PlatformPlugin.kext/Contents/Resources/Mac-E1008331FDC96864.plist")
profiles = plistlib.loads(source.read_bytes())["IOPlatformPowerProfile"]["FrequencyVectors"]
assert len(profiles) == 3
for index, data in enumerate(profiles):
    pathlib.Path("Build/fixture" + str(index)).write_bytes(data)
