"""Exercise local certificate selection without requesting access to a real key."""
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory


with TemporaryDirectory(dir="build", prefix="Orbit signing ") as tmp:
    root = Path(tmp).resolve()
    scripts = root / "Scripts"
    scripts.mkdir()
    sign = scripts / "sign.sh"
    shutil.copy("Scripts/sign.sh", sign)
    config = root / ".signing-identity"
    app = root / "Orbit.app"
    frameworks = app / "Contents/Frameworks"
    cef = frameworks / "Chromium Embedded Framework.framework"
    library = cef / "Libraries/libcef_sandbox.dylib"
    helper = frameworks / "Orbit Helper.app"
    library.parent.mkdir(parents=True)
    library.touch()
    helper.mkdir()
    env = dict(os.environ, PATH=f"{scripts}:{os.environ['PATH']}", GITHUB_ACTIONS="false")

    def tool(name, body):
        path = scripts / name
        path.write_text("#!/bin/bash\n" + body + "\n")
        path.chmod(0o755)

    tool("codesign", 'echo "$3|$4"')
    tool("security", f"""echo ' 1) {"A" * 40} "Apple Development: Orbit"'
echo ' 2) {"B" * 40} "Apple Distribution: Orbit"'
echo ' 3) {"C" * 40} "Apple Development: Second"'""")

    def run(*args, answer="", success=True):
        result = subprocess.run([sign, *args], env=env, text=True, input=answer,
                                stdout=subprocess.PIPE, stderr=subprocess.PIPE)
        assert (result.returncode == 0) == success, result
        return result.stdout.splitlines()

    def expected(identity):
        return [f"{identity}|{path}" for path in (library, cef, helper, app)]

    assert run(app) == expected("-")
    run("--configure", answer="3\n", success=False)
    assert not config.exists()
    run("--configure", answer="2\n")
    assert config.read_text().strip() == "C" * 40
    assert run(app) == expected("C" * 40)
    run("--configure", answer="0\n", success=False)
    assert run(app) == expected("C" * 40)
    config.write_text("malformed\nidentity\n")
    assert run(app, success=False) == []
    env["GITHUB_ACTIONS"] = "true"
    assert run(app) == expected("-")
print("Verified optional checkout signing, nested order, invalid settings and CI defaults")
