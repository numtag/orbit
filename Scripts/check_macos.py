"""Check Orbit's SDK, runtime or built bundle against a single deployment target."""
import argparse
import json
from pathlib import Path
import plistlib
import re
import subprocess
import sys
import xml.etree.ElementTree as ET


def metadata(root):
    cmake = (root / "CMakeLists.txt").read_text()

    def field(pattern):
        match = re.search(pattern, cmake, re.M)
        if not match:
            raise ValueError("Check the version, build and channel in CMakeLists.txt.")
        return match[1]

    return (field(r"^project\(Orbit VERSION ([0-9]+(?:\.[0-9]+){1,2}) LANGUAGES "),
            field(r"^set\(ORBIT_BUILD ([1-9][0-9]*)\)$"),
            field(r'^set\(ORBIT_CHANNEL "([A-Za-z0-9 ]*)"\)$'))


def version(value):
    parts = tuple(int(part) for part in value.split("."))
    return parts + (0,) * (3 - len(parts))


def deployment_target(binary):
    commands = subprocess.check_output(["xcrun", "vtool", "-show-build", binary], text=True)
    targets = re.findall(r"^\s*minos\s+([\d.]+)", commands, re.MULTILINE)
    if len(targets) != 1:
        sys.exit(f"Expected one deployment target for {binary}, found {targets}")
    return targets[0]


def verify_scheme(root):
    scheme = root / "build/Orbit.xcodeproj/xcshareddata/xcschemes/Orbit.xcscheme"
    variables = ET.parse(scheme).findall("./LaunchAction/EnvironmentVariables/EnvironmentVariable")
    paths = [item.get("value") for item in variables
             if item.get("key") == "ORBIT_DEVELOPMENT_ROOT" and item.get("isEnabled") == "YES"]
    if paths != [str(root)]:
        sys.exit("Xcode Run must use an isolated development profile in the checkout")
    print("Verified Xcode Run profile isolation")


def verify_bundle(app, minimum):
    frameworks = app / "Contents/Frameworks"
    helpers = sorted(frameworks.glob("Orbit Helper*.app"))
    if len(helpers) != 5:
        sys.exit(f"Expected five CEF helpers, found {len(helpers)}")

    # A future CEF upgrade must not silently raise the minimum for the app.
    cef = frameworks / "Chromium Embedded Framework.framework/Chromium Embedded Framework"
    for binary in [cef, *sorted((cef.parent / "Libraries").glob("*.dylib"))]:
        check_architecture(binary)
        target = deployment_target(binary)
        if version(target) > version(minimum):
            sys.exit(f"{binary.name} requires macOS {target}, above Orbit's {minimum} minimum")
        print(f"{binary.name}: arm64, macOS {target}")
    pin = json.loads((root / "Engine/version.json").read_text())
    resources = app / "Contents/Resources"
    if json.loads((resources / "version.json").read_text()) != pin:
        sys.exit("About Orbit has stale engine metadata")
    for filename in ("CEF-LICENSE.txt", "CEF-CREDITS.html"):
        if not (resources / filename).is_file():
            sys.exit(f"Missing {filename}")
    expected = pin["cef_version"].split("+")[0]
    info = plistlib.loads((cef.parent / "Resources/Info.plist").read_bytes())
    actual = info["CFBundleShortVersionString"]
    if version(actual)[:3] != version(expected):
        sys.exit(f"Expected CEF {expected} in the app, found {actual}. Rebuild before testing.")
    print(f"Verified bundled CEF {actual}")
    number, build, channel = metadata(root)
    for bundle in [app, *helpers]:
        info = plistlib.loads((bundle / "Contents/Info.plist").read_bytes())
        if (info.get("CFBundleShortVersionString"), info.get("CFBundleVersion"), info.get("OrbitChannel")) != (number, build, channel):
            sys.exit(f"Stale version information for {bundle.name}. Regenerate the project.")
        if info.get("LSMinimumSystemVersion") != minimum:
            sys.exit(f"{bundle.name} must declare macOS {minimum}")
        binary = bundle / "Contents/MacOS" / info["CFBundleExecutable"]
        check_architecture(binary)
        target = deployment_target(binary)
        if version(target) != version(minimum):
            sys.exit(f"Expected macOS {minimum} for {binary}, found {target}")
        print(f"{bundle.name}: arm64, macOS {minimum}")


def check_architecture(binary):
    arch = subprocess.check_output(["lipo", "-archs", binary], text=True).strip()
    if arch != "arm64":
        sys.exit(f"Expected arm64 for {binary}, found {arch}")


if __name__ == "__main__":
    root = Path(__file__).resolve().parents[1]
    minimum = (root / ".macos-version").read_text().strip()
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("check", choices=("host", "sdk", "bundle"))
    parser.add_argument("--configuration", choices=("Release", "Debug"), default="Release")
    args = parser.parse_args()
    check = args.check
    if check == "bundle":
        app = root / "build" / args.configuration / "Orbit.app"
        verify_scheme(root)
        verify_bundle(app, minimum)
        print("Verified release metadata for app and helpers", *metadata(root))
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
        if version(host) < version(minimum):
            sys.exit(f"Orbit needs macOS {minimum} or newer to run. This Mac has {host}.")
