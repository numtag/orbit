"""Exercise an actual app bundle with a WindowServer session on macOS."""
from contextlib import contextmanager, nullcontext
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread
import json
import os
import re
import secrets
import subprocess
import sys
import time
from tempfile import TemporaryDirectory


class Fixture(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/favicon.ico":
            self.send_response(204)
            self.end_headers()
            return
        if self.path == "/engine":
            self.send_response(200)
            self.send_header("Content-Type", "application/json")
            self.end_headers()
            self.wfile.write(b'{"cef_version":"999.0.1+g1234567+chromium-999.0.1.0"}')
            return
        if self.path == "/download":
            self.send_response(200)
            self.send_header("Content-Type", "application/octet-stream")
            self.send_header("Content-Disposition", 'attachment; filename="orbit-check.txt"')
            self.send_header("Content-Length", "5")
            self.end_headers()
            self.wfile.write(b"Orbit")
            return
        pages = {
            "/dialog": b"""<script>
                document.title=confirm('Test native dialog') ? 'Accepted' : 'Cancelled'
            </script>""",
            "/private": b"<script>document.title=localStorage.orbit ? 'Shared' : 'Isolated'</script>",
            "/first": b"""<h1>Orbit</h1><script>
                localStorage.orbit = 'normal';
                document.cookie = 'orbit_fixture=regular; Max-Age=600; SameSite=Lax';
                function checkSize() {
                    if (typeof Notification !== 'undefined' && Notification.permission !== 'denied')
                        document.title = 'Notification prompts enabled';
                    else if (innerWidth >= 400 && innerHeight >= 250)
                        document.title = 6 * 7;
                }
                addEventListener('resize', checkSize);
                checkSize();
            </script>""",
            "/second": b"<title>Second</title>",
        }
        if self.path == "/reading":
            pages[self.path] = (Path(__file__).resolve().parents[1] / "Tests/Reading.html").read_bytes()
        if self.path not in pages:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(pages[self.path])
        if self.path == "/reading":
            # Hold only the final byte so CI can see Chromium's real loading state.
            self.wfile.flush()
            time.sleep(3)
            self.wfile.write(b"\n")


build = Path(__file__).resolve().parents[1] / "build"
app = build / ("Debug" if "--debug" in sys.argv else "Release") / "Orbit.app"
binary = app / "Contents/MacOS/Orbit"


@contextmanager
def hosted_keychain():
    # SecItemDelete can refuse an item-level ownership change (-25244).
    # Use a dedicated keychain on disposable GitHub Macs only. Never switch the
    # default keychain when a developer runs verify.sh on their Mac.
    if (os.environ.get("GITHUB_ACTIONS") != "true" or os.environ.get("RUNNER_OS") != "macOS"
            or os.environ.get("RUNNER_ENVIRONMENT") != "github-hosted"):
        sys.exit("The isolated CI keychain requires a GitHub-hosted Mac")

    def default_keychain():
        name = subprocess.check_output(["security", "default-keychain", "-d", "user"], text=True)
        return Path(name.strip().strip('"'))

    original = default_keychain()
    if not original.is_absolute():
        sys.exit("Could not identify the runner's original default keychain")
    with TemporaryDirectory(prefix="orbit-ui-keychain-", dir=build) as temp:
        keychain = Path(temp) / "OrbitTests.keychain-db"
        password = secrets.token_urlsafe(32)
        subprocess.run(["security", "create-keychain", "-p", password, keychain], check=True)
        try:
            subprocess.run(["security", "unlock-keychain", "-p", password, keychain], check=True)
            subprocess.run(["security", "default-keychain", "-d", "user", "-s", keychain], check=True)
            if not default_keychain().samefile(keychain):
                sys.exit("Could not select the disposable Orbit test keychain")
            yield keychain
        finally:
            try:
                subprocess.run(["security", "default-keychain", "-d", "user", "-s", original], check=True)
            finally:
                subprocess.run(["security", "delete-keychain", keychain], check=True)
            if keychain.exists() or not default_keychain().samefile(original):
                sys.exit("Failed to restore the runner's keychain settings")
            print("Removed the disposable Orbit test keychain and restored the runner default")


def verify_test_key(keychain, output):
    # Check only the item's metadata in the new keychain. Never read passwords.
    services = re.findall(r"^ORBIT_TEST_SERVICE=(Orbit UI Test [0-9A-Fa-f-]{36})$", output, re.MULTILINE)
    if len(services) != 1:
        sys.exit("Expected exactly one disposable Orbit service for this launch")
    result = subprocess.run(["security", "find-generic-password", "-a", "Orbit", "-s", services[0], keychain],
                            stdout=subprocess.DEVNULL)
    if result.returncode:
        sys.exit("Missing Chromium item in the disposable Orbit test keychain")
    print("Verified Chromium used the unique Orbit service in the disposable keychain")


def run_window(port, marker, keychain, **options):
    with TemporaryDirectory(prefix="orbit-smoke-", dir=app.parents[1]) as temp:
        profile = Path(temp) / "Profile"
        launch(port, marker, keychain, ORBIT_SMOKE_ROOT=str(profile), **options)
        if marker == "ORBIT_SMOKE_OK":
            if not (profile / "WebData/Default/Local Storage").is_dir():
                sys.exit("Expected Chromium site storage in the disposable profile")
            state = profile / "State"
            bookmarks = json.loads((state / "bookmarks.json").read_text())
            history = json.loads((state / "history.json").read_text())
            session = json.loads((state / "session.json").read_text())
            if not bookmarks or not history or len(session["tabs"]) != 1:
                sys.exit("Missing saved regular browsing state")
            if not session["tabs"][0].get("pinned") or not session["tabs"][0].get("selected"):
                sys.exit("Missing pin or selection in the saved regular session")
            if any(name in site["url"] for name in ("/private", "/dialog", "/download")
                   for site in bookmarks + history + session["tabs"]):
                sys.exit("Private navigation leaked into saved state")
            print("Verified isolated Chromium and Orbit storage")


def launch(port, marker, keychain, **options):
    try:
        env = dict(ORBIT_SMOKE_PORT=str(port), **options)
        if keychain:
            env["ORBIT_SMOKE_CI_KEYCHAIN"] = "1"
        if os.environ.get("GITHUB_ACTIONS") == "true" and marker == "ORBIT_CAPTURE_OK":
            # LaunchServices can bring a window to the foreground for its capture.
            env['ORBIT_CI_CAPTURE'] = '1'
            folder = Path(options["ORBIT_SMOKE_ROOT"]).parent
            out, err = folder / "stdout.txt", folder / "stderr.txt"
            args = ["open", "-W", "-n", "--stdout", str(out), "--stderr", str(err)]
            for name, value in env.items():
                args.extend(["--env", f"{name}={value}"])
            subprocess.run([*args, str(app)], timeout=120, check=True)
            if err.exists():
                print(err.read_text(), file=sys.stderr)
            output = out.read_text() if out.exists() else ""
        else:
            launch_env = dict(os.environ)
            launch_env.pop("ORBIT_SMOKE_CI_KEYCHAIN", None)
            result = subprocess.run(
                [binary], env=dict(launch_env, **env), timeout=60, stdout=subprocess.PIPE, text=True,
            )
            result.check_returncode()
            output = result.stdout
    except subprocess.TimeoutExpired:
        sys.exit(f"Timed out waiting for {marker} and shutdown")
    print(output)
    if marker not in output.splitlines():
        sys.exit(f"Missing {marker}. Check the logs and close other instances of Orbit.")
    if keychain:
        verify_test_key(keychain, output)
    elif os.environ.get("GITHUB_ACTIONS") == "true" and "Removed isolated Orbit test key" not in output.splitlines():
        sys.exit("Missing confirmation of disposable Orbit Keychain cleanup")


def main():
    keys = hosted_keychain() if "--ci-keychain" in sys.argv else nullcontext(None)
    with keys as keychain, ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
        Thread(target=server.serve_forever, daemon=True).start()
        try:
            if os.environ.get("ORBIT_SCREENSHOTS") == "ON":
                directory = build / "screenshots"
                directory.mkdir(exist_ok=True)
                for mode in ("light", "dark"):
                    run_window(server.server_port, "ORBIT_CAPTURE_OK", keychain,
                               ORBIT_CAPTURE_DIR=str(directory), ORBIT_CAPTURE_MODE=mode)
            run_window(server.server_port, "ORBIT_SMOKE_OK", keychain)
        finally:
            server.shutdown()


if __name__ == "__main__":
    main()
