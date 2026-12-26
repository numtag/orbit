"""Exercise an actual app bundle with a WindowServer session on macOS."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread
import json
import os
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


def run_window(port, marker, **options):
    with TemporaryDirectory(prefix="orbit-smoke-", dir=app.parents[1]) as temp:
        profile = Path(temp) / "Profile"
        launch(port, marker, ORBIT_SMOKE_ROOT=str(profile), **options)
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


def launch(port, marker, **options):
    try:
        env = dict(ORBIT_SMOKE_PORT=str(port), **options)
        if os.environ.get("GITHUB_ACTIONS") == "true" and marker == "ORBIT_CAPTURE_OK":
            # LaunchServices can bring a window to the foreground for its capture.
            env['ORBIT_CI_CAPTURE'] = '1'
            folder = Path(options["ORBIT_SMOKE_ROOT"]).parent
            out, err = folder / "stdout.txt", folder / "stderr.txt"
            args = ["open", "-W", "-n", "--stdout", str(out), "--stderr", str(err)]
            for name, value in env.items():
                args.extend(["--env", f"{name}={value}"])
            subprocess.run([*args, str(app)], timeout=60, check=True)
            if err.exists():
                print(err.read_text(), file=sys.stderr)
            output = out.read_text() if out.exists() else ""
        else:
            result = subprocess.run(
                [binary], env=dict(os.environ, **env), timeout=60, stdout=subprocess.PIPE, text=True,
            )
            result.check_returncode()
            output = result.stdout
    except subprocess.TimeoutExpired:
        sys.exit(f"Timed out waiting for {marker} and shutdown")
    print(output)
    if os.environ.get("GITHUB_ACTIONS") == "true" and "Removed isolated Orbit test key" not in output.splitlines():
        sys.exit("Chromium did not use the isolated Orbit Keychain identity")
    if marker not in output.splitlines():
        sys.exit(f"Missing {marker}. Check the logs and close other instances of Orbit.")


with ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
    Thread(target=server.serve_forever, daemon=True).start()
    try:
        if os.environ.get("ORBIT_SCREENSHOTS") == "ON":
            directory = build / "screenshots"
            directory.mkdir(exist_ok=True)
            for mode in ("light", "dark"):
                run_window(server.server_port, "ORBIT_CAPTURE_OK",
                           ORBIT_CAPTURE_DIR=str(directory), ORBIT_CAPTURE_MODE=mode)
        run_window(server.server_port, "ORBIT_SMOKE_OK")
    finally:
        server.shutdown()
