"""Use the test host's own Apple resources. Never redistribute these fixtures."""
import pathlib
import plistlib
import re
import sys

resources = pathlib.Path("/System/Library/Extensions/IOPlatformPluginFamily.kext/Contents/PlugIns/X86PlatformPlugin.kext/Contents/Resources")
models = re.findall(r'MODEL\("(MacBookPro\d+,\d+)", "(Mac-[0-9A-F]{16})"\)', pathlib.Path("Helper/Models.def").read_text())
assert len(models) == len(dict(models)) == len({board for _, board in models}) == 14
folder = pathlib.Path("Build/models")
folder.mkdir(exist_ok=True)
paths = []
distinct = set()
missing = []
for model, board in models:
    source = resources / (board + ".plist")
    if not source.exists():
        missing.append(model)
        continue
    profiles = plistlib.loads(source.read_bytes())["IOPlatformPowerProfile"]["FrequencyVectors"]
    assert profiles, model
    for index, data in enumerate(profiles):
        assert len(data) == 7668, (model, index, len(data))
        path = folder / f"{model}-{index}"
        path.write_bytes(data)
        distinct.add(data)
        paths.append(str(path))
if missing:
    print("No local fixtures for " + ", ".join(missing), file=sys.stderr)
    sys.exit(1)
pathlib.Path("Build/models.list").write_text("\n".join(paths) + "\n")
print(f"Collected {len(paths)} Apple profiles ({len(distinct)} distinct byte sequences) across {len(models)} board IDs.")
