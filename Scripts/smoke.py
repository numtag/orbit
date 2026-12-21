"""Exercise an actual app bundle with a WindowServer session on macOS."""
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread
import os
import subprocess
import sys


class Fixture(BaseHTTPRequestHandler):
    def do_GET(self):
        if self.path == "/favicon.ico":
            self.send_response(204)
            self.end_headers()
            return
        pages = {
            "/private": b"<script>document.title=localStorage.orbit ? 'Shared' : 'Isolated'</script>",
            "/first": b"""<h1>Orbit</h1><script>
                localStorage.orbit = 'normal';
                function checkSize() {
                    if (innerWidth >= 400 && innerHeight >= 250)
                        document.title = 6 * 7;
                }
                addEventListener('resize', checkSize);
                checkSize();
            </script>""",
            "/second": b"<title>Second</title>",
        }
        if self.path == "/moonrise":
            pages[self.path] = (Path(__file__).resolve().parents[1] / "Tests/Moonrise.html").read_bytes()
        if self.path not in pages:
            self.send_error(404)
            return
        self.send_response(200)
        self.send_header("Content-Type", "text/html")
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(pages[self.path])


app = Path(__file__).resolve().parents[1] / "build/Release/Orbit.app"
binary = app / "Contents/MacOS/Orbit"
frameworks = app / "Contents/Frameworks"
cef = frameworks / "Chromium Embedded Framework.framework/Chromium Embedded Framework"
helpers = list(frameworks.glob("*.app/Contents/MacOS/*"))
if len(helpers) != 5:
    sys.exit(f"Expected five CEF helpers, found {len(helpers)}")
for executable in [binary, cef, *helpers]:
    arch = subprocess.check_output(["lipo", "-archs", executable], text=True).strip()
    if arch != "arm64":
        sys.exit(f"Expected arm64 for {executable}, found {arch}")

def run_window(port, marker, **options):
    try:
        result = subprocess.run(
            [binary], env=dict(os.environ, ORBIT_SMOKE_PORT=str(port), **options),
            timeout=60, stdout=subprocess.PIPE, text=True,
        )
    except subprocess.TimeoutExpired:
        sys.exit(f"Timed out waiting for {marker} and shutdown")
    print(result.stdout)
    result.check_returncode()
    if marker not in result.stdout.splitlines():
        sys.exit(f"Missing {marker}. Check the logs and close other instances of Orbit.")


with ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as server:
    Thread(target=server.serve_forever, daemon=True).start()
    try:
        run_window(server.server_port, "ORBIT_SMOKE_OK")
        if os.environ.get("ORBIT_SCREENSHOTS") == "ON":
            directory = app.parents[1] / "screenshots"
            directory.mkdir(exist_ok=True)
            for mode in ("light", "dark"):
                run_window(server.server_port, "ORBIT_CAPTURE_OK",
                           ORBIT_CAPTURE_DIR=str(directory), ORBIT_CAPTURE_MODE=mode)
    finally:
        server.shutdown()
