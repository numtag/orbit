"""Offline tests. No network, Apple SDK or changes to the real pin required."""
from dataclasses import asdict
import hashlib
from io import BytesIO
import json
from pathlib import Path
import sys
import tarfile
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Scripts"))
import cef

OLD = "156.0.35+gee5e2fa+chromium-156.0.8078.149"
NEW = "158.0.7+g8900448+chromium-158.0.8127.108"
CURRENT = cef.Pin(OLD, "tar.xz", "a" * 64)


def build(version, suffix="tar.xz", channel="stable", kind="minimal"):
    return {
        "cef_version": version, "chromium_version": version.split("-")[-1],
        "channel": channel,
        "files": [{"type": kind, "name": f"cef_binary_{version}_macosarm64_minimal.{suffix}"}],
    }


def listing(*builds):
    return {"macosarm64": {"versions": builds}}


class Updates(unittest.TestCase):
    def test_real_pin_is_valid(self):
        cef.Pin(**json.loads(cef.PIN.read_text()))

    def test_latest_stable_arm64_minimal_by_numeric_version(self):
        older = NEW.replace(".108", ".99")
        newer = NEW.replace(".108", ".121")
        feed = listing(build(OLD), build(newer, channel="beta"), build(older),
                       build(newer, kind="standard"), build(NEW, "tar.bz2"))
        feed["macosx64"] = {"versions": [build(newer)]}
        self.assertEqual(cef.latest(feed), (NEW, "tar.bz2"))
        self.assertGreater(cef.version_key(NEW.replace("158.0.7", "158.0.10")), cef.version_key(NEW))

    def test_no_update_or_downgrade(self):
        for version in (OLD, OLD.replace(".149", ".123")):
            with patch.object(cef, "download", return_value=json.dumps(listing(build(version)))) as get:
                self.assertIsNone(cef.check(CURRENT))
                get.assert_called_once_with(cef.CDN + "index.json")

    def test_reject_inconsistent_or_unsafe_metadata(self):
        for invalid in (listing(), listing(build(NEW, "zip")), listing(build(NEW, channel="beta")),
                        listing(dict(build(NEW), chromium_version="99.0.1.0")),
                        listing(dict(build(NEW), files=[{"type": "minimal", "name": "../bad.tar.xz"}]))):
            with self.assertRaises(ValueError):
                cef.latest(invalid)
        with self.assertRaises(ValueError):
            cef.Pin("../" + OLD, "tar.xz", "a" * 64)
        with self.assertRaises(ValueError):
            cef.Pin(OLD, "../sdk", "a" * 64)

    def test_update_only_writes_a_new_valid_pin(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "version.json"
            before = json.dumps(asdict(CURRENT))
            path.write_text(before)
            index = json.dumps(listing(build(NEW, "tar.bz2")))
            with patch.object(cef, "PIN", path), patch.object(sys, "argv", ["cef.py", "update"]):
                with patch.object(cef, "download", side_effect=[index, b"malformed"]):
                    with self.assertRaises(ValueError):
                        cef.main()
                self.assertEqual(path.read_text(), before)
                with patch.object(cef, "download", side_effect=[index, b"b" * 64 + b"\n"]) as get:
                    cef.main()
                    get.assert_called_with(cef.CDN + "cef_binary_158.0.7%2Bg8900448%2Bchromium-"
                                           "158.0.8127.108_macosarm64_minimal.tar.bz2.sha256")
                self.assertEqual(json.loads(path.read_text()), asdict(cef.Pin(NEW, "tar.bz2", "b" * 64)))

    def test_bad_download_never_extracted(self):
        with tempfile.TemporaryDirectory() as directory:
            vendor = Path(directory)
            with patch.object(cef, "download", lambda _, out: out.write_bytes(b"damaged")), \
                    patch.object(cef.subprocess, "run") as extract:
                with self.assertRaisesRegex(ValueError, "SHA-256"):
                    cef.install(CURRENT, vendor)
                extract.assert_not_called()
            self.assertEqual(list(vendor.iterdir()), [])

    def test_install_both_formats_and_reuse_offline(self):
        for suffix in cef.ARCHIVES:
            with self.subTest(suffix=suffix), tempfile.TemporaryDirectory() as directory:
                vendor = Path(directory)
                data = BytesIO()
                with tarfile.open(mode="w:" + suffix.split(".")[1], fileobj=data) as sdk:
                    header = f'#define CEF_VERSION "{NEW}"\n'.encode()
                    info = tarfile.TarInfo(cef.directory(NEW) + "/include/cef_version.h")
                    info.size = len(header)
                    sdk.addfile(info, BytesIO(header))
                pin = cef.Pin(NEW, suffix, hashlib.sha256(data.getvalue()).hexdigest())
                with patch.object(cef, "download", side_effect=lambda _, out: out.write_bytes(data.getvalue())) as get:
                    path = cef.install(pin, vendor)
                    self.assertEqual(cef.install(pin, vendor), path)
                    (path / "include/cef_version.h").write_text("stale")
                    with self.assertRaisesRegex(ValueError, "header"):
                        cef.install(pin, vendor)
                    get.assert_called_once()


if __name__ == "__main__":
    unittest.main(buffer=True)
