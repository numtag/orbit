"""Offline tests of the developer commands with disposable checkouts."""
from contextlib import ExitStack, redirect_stderr, redirect_stdout
import io
import json
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Scripts"))
import maintenance as tools


class MaintenanceChecks(unittest.TestCase):
    def setUp(self):
        stack = ExitStack()
        self.addCleanup(stack.close)
        self.root = Path(stack.enter_context(TemporaryDirectory(dir=tools.ROOT / "build", prefix="Orbit's test ")))
        self.old = tools.PIN.read_bytes()
        self.new = json.dumps(dict(cef_version="999.0.1+g123+chromium-999.0.1.0",
                                   archive="tar.xz", sha256="c"*64)).encode()
        self.pin = self.root / "Engine/version.json"
        self.pin.parent.mkdir()
        self.pin.write_bytes(self.old)
        (self.root / ".git").mkdir()
        stack.enter_context(patch.multiple(tools, ROOT=self.root, PIN=self.pin))
        stack.enter_context(patch.object(tools, "mac", return_value="27.0"))
        self.git = stack.enter_context(patch.object(tools, "output", return_value=""))
        self.download = stack.enter_context(patch.object(tools.cef, "download", return_value=self.new))
        self.run = stack.enter_context(patch.object(tools.subprocess, "run"))
        stack.enter_context(redirect_stdout(io.StringIO()))

    def test_check_and_update(self):
        tools.update(True)
        self.assertEqual(self.pin.read_bytes(), self.old)
        self.run.assert_not_called()
        tools.update(False)
        self.assertEqual(self.pin.read_bytes(), self.new)
        self.assertEqual(self.run.call_args.args[0], [self.root / "Scripts/verify.sh"])
        self.download.assert_called_with(tools.MANIFEST)
        self.download.return_value = self.old
        tools.update(False)
        self.assertEqual(self.pin.read_bytes(), self.new)

    def test_preserve_uncommitted_edit(self):
        self.git.return_value = " M Engine/version.json"
        with self.assertRaises(ValueError):
            tools.update(False)
        self.assertEqual(self.pin.read_bytes(), self.old)
        self.run.assert_not_called()

    def test_bad_candidate(self):
        self.download.return_value = b'{"archive":"not real"}'
        with self.assertRaises(TypeError):
            tools.update(False)
        self.assertEqual(self.pin.read_bytes(), self.old)
        self.run.assert_not_called()

    def test_restore_on_build_failure_or_interrupt(self):
        for failure in [subprocess.CalledProcessError(1, "build"), KeyboardInterrupt()]:
            self.run.side_effect = failure
            with self.assertRaises(type(failure)), redirect_stderr(io.StringIO()):
                tools.update(False)
            self.assertEqual(self.pin.read_bytes(), self.old)

    def test_preserve_concurrent_edit(self):
        def edit(*args, **kwargs):
            self.pin.write_bytes(b"new user edit")
        self.run.side_effect = edit
        with self.assertRaises(ValueError):
            tools.update(False)
        self.assertEqual(self.pin.read_bytes(), b"new user edit")

    def test_cleanup(self):
        build, sdk = self.root / "build", self.root / ".vendor"
        (build / "ModuleCache").mkdir(parents=True)
        (sdk / "cef_binary_example").mkdir(parents=True)
        (self.root / ".signing-identity").touch()
        (self.root / ".orbit-development").mkdir()
        tools.clean(True, False)
        self.run.assert_not_called()
        self.assertEqual(tools.cleanup_targets(False), [build])
        self.assertEqual(tools.cleanup_targets(True), [build, sdk])
        tools.clean(False, True)
        self.assertEqual(self.run.call_args.args[0][-1], build)
        (build / ".git").touch()
        with self.assertRaises(ValueError):
            tools.cleanup_targets(True)

    def test_reject_symlink_and_unknown_build(self):
        build = self.root / "build"
        build.symlink_to(self.pin.parent, target_is_directory=True)
        with self.assertRaises(ValueError):
            tools.cleanup_targets(False)
        build.unlink()
        build.mkdir()
        with self.assertRaises(ValueError):
            tools.cleanup_targets(False)

    def test_release_gate(self):
        (self.root / "CMakeLists.txt").write_text(
            'project(Orbit VERSION 0.6 LANGUAGES C CXX Swift)\nset(ORBIT_BUILD 9)\nset(ORBIT_CHANNEL "")\n')
        (self.root / "build/Release/Orbit.app").mkdir(parents=True)
        for answers in [[""], ["main", " M source"], ["main", "", "abc", "orbit-0.6"]]:
            self.git.side_effect = answers
            with self.assertRaises(ValueError):
                tools.release()
        self.run.assert_not_called()
        self.git.side_effect = ["feature", "", "abc", ""]
        tools.release()
        self.assertEqual(self.run.call_count, 2)
        self.assertEqual(self.run.call_args.args[0][0], "codesign")


if __name__ == "__main__":
    unittest.main()
