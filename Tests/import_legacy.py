"""Run the import against fixtures only, never the signed-in user's Library."""
from pathlib import Path
from tempfile import TemporaryDirectory
import json
import plistlib
import runpy

root = Path(__file__).resolve().parents[1]
import_profile = runpy.run_path(str(root / "Scripts/import_legacy.py"))["import_profile"]


def refused(library):
    try:
        import_profile(library)
    except SystemExit:
        return
    raise AssertionError("Expected import to stop")


with TemporaryDirectory(dir=root / "build") as temp:
    library = Path(temp)
    refused(library)
    profile = library / "com.numtag.orbit"
    old = library / "Application Support" / profile.name
    (old / "Default").mkdir(parents=True)
    (old / "Default/Cookies").write_bytes(b"fixture")
    lock = old / "SingletonLock"
    lock.symlink_to("host-123")
    refused(library)
    lock.unlink()
    preferences = library / "Preferences/com.numtag.orbit.plist"
    preferences.parent.mkdir()
    sites = [{"url": "https://example.org/", "title": "Example", "sleeping": False}]
    preferences.write_bytes(plistlib.dumps({
        "OrbitAppearance": 1, "bookmarks": json.dumps(sites).encode(),
        "session": json.dumps({"selected": 0, "tabs": sites}).encode(), "unrelated": 5
    }))
    import_profile(library)
    refused(library)
    assert not (profile / "Chromium").exists() and not (profile / "WebData").exists()
    assert (old / "Default/Cookies").read_bytes() == b"fixture"
    assert json.loads((profile / "State/bookmarks.json").read_text()) == sites
    assert json.loads((profile / "State/session.json").read_text())["tabs"] == sites
    assert json.loads((profile / "State/appearance.json").read_text()) == 1
    assert not (profile / "State/unrelated.json").exists()
    assert preferences.is_file()
print("Legacy import and overwrite protection checks passed")
