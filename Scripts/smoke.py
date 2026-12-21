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
            "/first": b"""<h1>Orbit</h1><script>
                function checkSize() {
                    if (innerWidth >= 400 && innerHeight >= 250)
                        document.title = 6 * 7;
                }
                addEventListener('resize', checkSize);
                checkSize();
            </script>""",
            "/second": b"<title>Second</title>",
        }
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

server = ThreadingHTTPServer(("127.0.0.1", 0), Fixture)
Thread(target=server.serve_forever, daemon=True).start()
try:
    result = subprocess.run(
        [binary], env=dict(os.environ, ORBIT_SMOKE_PORT=str(server.server_port)),
        timeout=60, stdout=subprocess.PIPE, text=True,
    )
except subprocess.TimeoutExpired:
    sys.exit("Timed out waiting for Chromium navigation and shutdown")
finally:
    server.shutdown()
    server.server_close()
print(result.stdout)
result.check_returncode()
if "ORBIT_SMOKE_OK" not in result.stdout.splitlines():
    sys.exit("Chromium smoke test did not complete. Close other instances of Orbit.")
