"""Exercise the CI keychain lifecycle with a stand-in for the security CLI."""
import io
import os
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
from uuid import uuid4

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Scripts"))
import smoke


class KeychainChecks(unittest.TestCase):
    @patch("smoke.subprocess")
    def test_refuse_local_or_self_hosted(self, commands):
        for host in ("", "self-hosted"):
            env = dict(GITHUB_ACTIONS="true", RUNNER_OS="macOS", RUNNER_ENVIRONMENT=host)
            with patch.dict(os.environ, env), self.assertRaises(SystemExit), smoke.hosted_keychain():
                self.fail("A developer's keychain must never be changed")
        self.assertEqual(commands.mock_calls, [])

    @patch("sys.stdout", io.StringIO())
    @patch("smoke.subprocess")
    def test_verify_and_restore_on_failure(self, commands):
        with TemporaryDirectory(dir=smoke.build) as folder:
            original = Path(folder) / "Original test keychain"
            original.touch()
            default = original
            service = f"Orbit UI Test {uuid4()}"

            def security(args, **kwargs):
                nonlocal default
                self.assertEqual(args[0], "security")
                path = args[-1]
                if args[1] == "create-keychain":
                    path.touch()
                elif args[1] == "default-keychain":
                    default = path
                elif args[1] == "find-generic-password":
                    self.assertEqual(args[2:], ["-a", "Orbit", "-s", service, default])
                    self.assertNotEqual(default, original)
                elif args[1] == "delete-keychain":
                    self.assertEqual(default, original)
                    self.assertNotEqual(path, original)
                    path.unlink()
                else:
                    self.assertEqual(args[1], "unlock-keychain")
                return commands.run.return_value
            commands.run.side_effect = security
            commands.run.return_value.returncode = 0
            commands.check_output.side_effect = lambda *args, **kwargs: f'    "{default}"\n'
            env = dict(GITHUB_ACTIONS="true", RUNNER_OS="macOS", RUNNER_ENVIRONMENT="github-hosted")
            with patch.dict(os.environ, env), self.assertRaises(RuntimeError), smoke.hosted_keychain() as keys:
                self.assertEqual(keys, default)
                with self.assertRaises(SystemExit):
                    smoke.verify_test_key(keys, "ORBIT_TEST_SERVICE=Orbit Safe Storage")
                smoke.verify_test_key(keys, f"ORBIT_TEST_SERVICE={service}")
                raise RuntimeError("Simulated browser exit")
            self.assertEqual(default, original)
            self.assertFalse(keys.exists())
            self.assertTrue(original.exists())


if __name__ == "__main__":
    unittest.main()
