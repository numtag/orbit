"""Opt in to copying a pre-consolidation Orbit profile before first launch."""
from pathlib import Path
import json
import os
import plistlib
import shutil
import sys


def import_profile(library):
    identifier = "com.numtag.orbit"
    destination = library / identifier
    old = library / "Application Support" / identifier
    preferences = library / "Preferences" / (identifier + ".plist")
    if os.path.lexists(destination):
        sys.exit(f"Refusing to overwrite {destination}.")
    if old.is_symlink() or (old / "Default").is_symlink():
        sys.exit("Refusing to import a linked browser profile.")
    if os.path.lexists(old / "SingletonLock"):
        sys.exit("The old profile has a Chromium lock. Quit the old Orbit cleanly before importing.")
    settings = plistlib.loads(preferences.read_bytes()) if preferences.is_file() else {}
    data = {}
    for key in ("bookmarks", "history", "session"):
        if key in settings:
            data[key] = json.loads(settings[key])
    if "OrbitAppearance" in settings:
        data["appearance"] = settings["OrbitAppearance"]
    if not data and not old.is_dir():
        sys.exit("No previous Orbit profile found.")

    # Never merge profiles or remove the user's originals.
    destination.mkdir(mode=0o700)
    state = destination / "State"
    state.mkdir(mode=0o700)
    for key, value in data.items():
        (state / (key + ".json")).write_text(json.dumps(value), encoding="utf-8")
    if old.is_dir():
        shutil.copytree(old, destination / "Chromium", symlinks=True)
    print(f"Copied previous Orbit data to {destination}. Originals are unchanged.")


if __name__ == "__main__":
    import_profile(Path.home() / "Library")
