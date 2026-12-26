"""Check stable CEF releases, prepare a version pin, or install exactly that pin."""

import argparse
from dataclasses import asdict, dataclass
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
from tempfile import TemporaryDirectory
from urllib.parse import quote

ROOT = Path(__file__).resolve().parents[1]
PIN = ROOT / "Engine/version.json"
CDN = "https://cef-builds.spotifycdn.com/"
ARCHIVES = ("tar.xz", "tar.bz2")
VERSION = re.compile(r"([0-9]+\.[0-9]+\.[0-9]+)\+g[0-9a-f]+\+chromium-([0-9]+(?:\.[0-9]+){3})")


def version_key(version):
    """Compare Chromium first, then CEF rebuilds of that Chromium release."""
    match = VERSION.fullmatch(version)
    if not match:
        raise ValueError(f"Unexpected CEF version: {version!r}")
    cef, chromium = match.groups()
    return tuple(map(int, chromium.split("."))), tuple(map(int, cef.split(".")))


def directory(version):
    return f"cef_binary_{version}_macosarm64_minimal"


def url(version, archive):
    return CDN + quote(f"{directory(version)}.{archive}", safe="")


@dataclass(frozen=True)
class Pin:
    cef_version: str
    archive: str
    sha256: str

    def __post_init__(self):
        version_key(self.cef_version)
        if self.archive not in ARCHIVES or not re.fullmatch("[0-9a-f]{64}", self.sha256):
            raise ValueError("Invalid CEF archive type or SHA-256")


def download(address, destination=None):
    args = ["curl", "--fail", "--silent", "--show-error", "--location", "--retry", "3",
            "--connect-timeout", "20", "--max-time", "600", "--proto", "=https"]
    if destination is not None:
        args.extend(["--output", str(destination)])
    return subprocess.check_output([*args, address])


def latest(index):
    # The index is ordered by upload date. An older branch can appear first.
    builds = [build for build in index["macosarm64"]["versions"]
              if build["channel"] == "stable" and any(f["type"] == "minimal" for f in build["files"])]
    if not builds:
        raise ValueError("No stable macOS arm64 minimal CEF packages found")
    build = max(builds, key=lambda b: version_key(b["cef_version"]))
    version = build["cef_version"]
    if version.split("+chromium-")[1] != build["chromium_version"]:
        raise ValueError("Inconsistent Chromium version in CEF index")
    names = {f["name"] for f in build["files"] if f["type"] == "minimal"}
    for archive in ARCHIVES:
        if f"{directory(version)}.{archive}" in names:
            return version, archive
    raise ValueError(f"Unexpected arm64 minimal archive name for {version}")


def check(current):
    version, archive = latest(json.loads(download(CDN + "index.json")))
    print(f"Orbit   {current.cef_version}")
    print(f"Stable  {version}")
    if version_key(version) <= version_key(current.cef_version):
        print("No newer stable CEF package. Keeping the existing pin.")
        return None
    # Require the publisher's SHA-256 before proposing any change.
    digest = download(url(version, archive) + ".sha256").decode("ascii").strip()
    return Pin(version, archive, digest)


def verify_sdk(sdk, pin):
    header = (sdk / "include/cef_version.h").read_text()
    if f'#define CEF_VERSION "{pin.cef_version}"' not in header.splitlines():
        raise ValueError("CEF SDK header does not match the requested version")


def install(pin, vendor):
    """Use the committed SHA-256, even if the upstream index changes."""
    name = directory(pin.cef_version)
    target = vendor / name
    marker = ".installed-" + pin.sha256
    if (target / marker).is_file():
        verify_sdk(target, pin)
        return target
    if target.exists():
        raise ValueError(f"Unexpected cached SDK. Move {target} aside and rebuild.")
    vendor.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix=".download.", dir=vendor) as tmp:
        package = Path(tmp) / ("cef." + pin.archive)
        print(f"Downloading {name}.{pin.archive}", file=sys.stderr)
        download(url(pin.cef_version, pin.archive), package)
        digest = hashlib.sha256()
        with package.open("rb") as stream:
            for chunk in iter(lambda: stream.read(1024 * 1024), b""):
                digest.update(chunk)
        if digest.hexdigest() != pin.sha256:
            raise ValueError("CEF SHA-256 mismatch. Refusing to extract the archive.")
        subprocess.run(["tar", "-xf", str(package), "-C", tmp], check=True)
        sdk = Path(tmp) / name
        verify_sdk(sdk, pin)
        (sdk / marker).touch()
        sdk.rename(target)
    return target


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("command", choices=("check", "update", "install"),
                        help="check only, update Engine/version.json, or install the pinned SDK")
    args = parser.parse_args()
    pin = Pin(**json.loads(PIN.read_text()))
    if args.command == "install":
        print(install(pin, ROOT / ".vendor"))
        return
    candidate = check(pin)
    if candidate is not None:
        if args.command == "update":
            PIN.write_text(json.dumps(asdict(candidate), indent=2) + "\n")
            print("Prepared Engine/version.json. Verify the build before publishing.")
        else:
            print("Update available. No files changed.")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, KeyError, TypeError, subprocess.CalledProcessError) as error:
        sys.exit(f"CEF: {error}")
