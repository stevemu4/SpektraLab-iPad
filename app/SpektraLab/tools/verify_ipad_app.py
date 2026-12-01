"""Check the generated iPad product, including the keys read by UIKit and PhotoKit."""
import plistlib
import subprocess
import sys
from pathlib import Path

app = Path(sys.argv[1])
simulator = sys.argv[2] == "iphonesimulator"
info = plistlib.loads((app / "Info.plist").read_bytes())
expected = {
    "CFBundleSupportedPlatforms": ["iPhoneSimulator" if simulator else "iPhoneOS"],
    "UIDeviceFamily": [2],
    "UIFileSharingEnabled": True,
    "LSSupportsOpeningDocumentsInPlace": True,
    "UIRequiresFullScreen": True,
}
for key, value in expected.items():
    if info.get(key) != value:
        sys.exit(f"{key}: expected {value!r}, got {info.get(key)!r}")
if info.get("UIUserInterfaceStyle", "Automatic") != "Automatic":
    sys.exit("The iPad app must allow the user's appearance setting")
orientations = {"UIInterfaceOrientationLandscapeLeft", "UIInterfaceOrientationLandscapeRight",
                "UIInterfaceOrientationPortrait", "UIInterfaceOrientationPortraitUpsideDown"}
if set(info.get("UISupportedInterfaceOrientations~ipad", [])) != orientations:
    sys.exit("The iPad bundle does not support portrait and landscape in both directions")
for key in ("NSPhotoLibraryAddUsageDescription", "NSPhotoLibraryUsageDescription"):
    if not info.get(key):
        sys.exit(f"Missing Photos usage description: {key}")
for name in ("spektralab.metallib", "LICENSE-spklib.txt"):
    resource = app / "EngineResources" / name
    if not resource.is_file() or resource.stat().st_size == 0:
        sys.exit(f"Missing engine resource: {name}")
executable = app / info["CFBundleExecutable"]
load_commands = subprocess.check_output(["xcrun", "vtool", "-show-build", executable], text=True)
platform = "IOSSIMULATOR" if simulator else "IOS"
if ["platform", platform] not in [line.split() for line in load_commands.splitlines()]:
    sys.exit(f"The executable was not linked for {platform}")
print(f"Verified {info['CFBundleShortVersionString']} ({platform}): {app}")
