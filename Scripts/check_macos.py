"""Check Orbit's SDK, runtime or built bundle against a single deployment target."""
import argparse
import json
from pathlib import Path
import plistlib
import re
import subprocess
import sys


def version(value):
    parts = tuple(int(part) for part in value.split("."))
    return parts + (0,) * (3 - len(parts))


def verify_bundle(app, minimum):
    frameworks = app / "Contents/Frameworks"
    helpers = sorted(frameworks.glob("Orbit Helper*.app"))
    if len(helpers) != 5:
        sys.exit(f"Expected five CEF helpers, found {len(helpers)}")

    # CEF itself is a third-party binary. Its own deployment floor is independent.
    cef = frameworks / "Chromium Embedded Framework.framework/Chromium Embedded Framework"
    check_architecture(cef)
    pin = json.loads((root / "Engine/version.json").read_text())
    expected = pin["cef_version"].split("+")[0]
    info = plistlib.loads((cef.parent / "Resources/Info.plist").read_bytes())
    actual = info["CFBundleShortVersionString"]
    if version(actual)[:3] != version(expected):
        sys.exit(f"Expected CEF {expected} in the app, found {actual}. Rebuild before testing.")
    print(f"Verified bundled CEF {actual}")
    for bundle in [app, *helpers]:
        info = plistlib.loads((bundle / "Contents/Info.plist").read_bytes())
        if info.get("LSMinimumSystemVersion") != minimum:
            sys.exit(f"{bundle.name} must declare macOS {minimum}")
        binary = bundle / "Contents/MacOS" / info["CFBundleExecutable"]
        check_architecture(binary)
        commands = subprocess.check_output(["xcrun", "vtool", "-show-build", binary], text=True)
        versions = re.findall(r"^\s*minos\s+([\d.]+)", commands, re.MULTILINE)
        if len(versions) != 1 or version(versions[0]) != version(minimum):
            sys.exit(f"Expected macOS {minimum} for {binary}, found {versions}")
        print(f"{bundle.name}: arm64, macOS {minimum}")


def check_architecture(binary):
    arch = subprocess.check_output(["lipo", "-archs", binary], text=True).strip()
    if arch != "arm64":
        sys.exit(f"Expected arm64 for {binary}, found {arch}")


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1]
    minimum = (root / ".macos-version").read_text().strip()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("check", choices=("host", "runner", "sdk", "bundle"))
    check = parser.parse_args().check
    if check == "bundle":
        app = root / "build/Release/Orbit.app"
        verify_bundle(app, minimum)
        info = plistlib.loads((app / "Contents/Info.plist").read_bytes())
        resources = app / "Contents/Resources"
        catalog = resources / "Assets.car"
        if not catalog.is_file() or catalog.stat().st_size == 0:
            sys.exit("Missing compiled asset catalog for Resources/Orbit.icon")
        name = info.get("CFBundleIconName")
        filename = info.get("CFBundleIconFile")
        if name != "Orbit" and not (name is None and filename in ("Orbit", "Orbit.icns")
                                    and (resources / "Orbit.icns").is_file()):
            sys.exit(f"Unexpected application icon metadata: name={name!r}, file={filename!r}")
        print(f"Verified compiled Orbit icon: name={name!r}, file={filename!r}, Assets.car={catalog.stat().st_size} bytes")
    elif check == "sdk":
        sdk = subprocess.check_output(["xcrun", "--sdk", "macosx", "--show-sdk-version"], text=True).strip()
        if version(sdk) < version(minimum):
            sys.exit(f"Orbit needs the macOS {minimum} SDK or newer. Selected SDK: {sdk}.")
    else:
        host = subprocess.check_output(["sw_vers", "-productVersion"], text=True).strip()
        supported = version(host) >= version(minimum)
        if check == "runner":
            print(f"can_launch={str(supported).lower()}")
        elif not supported:
            sys.exit(f"Orbit needs macOS {minimum} or newer to run. This Mac has {host}.")
