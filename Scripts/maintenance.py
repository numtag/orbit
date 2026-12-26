"""Local developer tools. Run via Scripts/{doctor,update,clean,release}.sh."""
import argparse
import json
import os
from pathlib import Path
import platform
import re
import subprocess
import sys
from tempfile import NamedTemporaryFile, TemporaryDirectory

import cef
from check_macos import metadata, version, verify_scheme

ROOT = Path(__file__).resolve().parents[1]
MANIFEST = "https://raw.githubusercontent.com/numtag/orbit/main/Engine/version.json"
PIN = ROOT / "Engine/version.json"


def output(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True, stderr=subprocess.PIPE).strip()


def mac():
    if platform.system() != "Darwin" or platform.machine() != "arm64":
        raise ValueError("Use a native Terminal on an Apple Silicon Mac.")
    return platform.mac_ver()[0]


def doctor():
    failed = []

    def check(label, read, hint, minimum=None):
        try:
            value = read()
            if minimum and version(value) < version(minimum):
                raise ValueError(f"Found {value}. Need {minimum} or newer.")
            print(f"OK    {label}  {value}")
        except (OSError, ValueError, TypeError, IndexError, subprocess.CalledProcessError, SystemExit) as error:
            failed.append(label)
            print(f"FIX   {label}  {hint}")
            if isinstance(error, (ValueError, SystemExit)):
                print(f"      {error}")

    target = (ROOT / ".macos-version").read_text().strip()
    check("Apple Silicon", mac, "Check macOS and turn off Rosetta for Terminal.", target)
    check("Xcode", lambda: output("xcodebuild", "-version").split()[1],
          "Open full Xcode and select it in Settings → Locations.", "27.0")
    check("SDK", lambda: output("xcrun", "--sdk", "macosx", "--show-sdk-version"),
          "Install the macOS SDK in Xcode.", target)
    check("CMake", lambda: output("cmake", "--version").split()[2], "Install CMake 3.25+.", "3.25")
    check("Source", lambda: " ".join(metadata(ROOT)), "Check CMakeLists.txt.")

    def engine():
        pin = cef.Pin(**json.loads(PIN.read_bytes()))
        sdk = ROOT / ".vendor" / cef.directory(pin.cef_version)
        if not sdk.exists():
            return pin.cef_version + " (download on first build)"
        if not (sdk / (".installed-" + pin.sha256)).is_file():
            raise ValueError("The installation marker is missing.")
        cef.verify_sdk(sdk, pin)
        return pin.cef_version + " (cached header matches)"

    def signing():
        file = ROOT / ".signing-identity"
        if not file.exists():
            return "Ad hoc by default. Rebuilds can prompt for Keychain access."
        saved = file.read_text().strip()
        if not re.fullmatch(r"[a-fA-F0-9]{40}", saved) or saved not in output(
                "security", "find-identity", "-v", "-p", "codesigning"):
            raise ValueError("No matching valid identity.")
        return "Checkout identity available"

    check("CEF", engine, "Check Engine/version.json and the local .vendor cache.")
    check("Signing", signing, "Use ./Scripts/sign.sh --configure to select a valid identity.")
    if (ROOT / "build/Orbit.xcodeproj").is_dir():
        check("Run scheme", lambda: verify_scheme(ROOT) or "Isolated", "Regenerate with ./Scripts/build.sh.")
    else:
        print("INFO  Generate build/Orbit.xcodeproj with JOBS=1 ./Scripts/build.sh.")
    if (ROOT / ".git").exists():
        check("Git", lambda: output("git", "status", "-sb").splitlines()[0], "Check git status.")
    else:
        print("INFO  Source ZIP. Clone the repository for commits and releases.")
    if failed:
        raise ValueError(f"Fix {len(failed)} setup issue(s) above, then rerun ./Scripts/doctor.sh.")


def replace_pin(data):
    with NamedTemporaryFile(dir=PIN.parent, delete=False) as temp:
        temp.write(data)
    path = Path(temp.name)
    try:
        path.chmod(PIN.stat().st_mode & 0o777)
        path.replace(PIN)
    finally:
        path.unlink(missing_ok=True)


def update(check_only):
    if PIN.is_symlink() or PIN.parent.is_symlink():
        raise ValueError("Expected a regular engine manifest in this checkout.")
    before = PIN.read_bytes()
    current = cef.Pin(**json.loads(before))
    proposed = cef.download(MANIFEST)
    candidate = cef.Pin(**json.loads(proposed))
    print(f"Checkout   {current.cef_version}\nGitHub     {candidate.cef_version}", flush=True)
    newer = cef.version_key(candidate.cef_version) > cef.version_key(current.cef_version)
    if not newer and candidate.cef_version == current.cef_version and current != candidate:
        raise ValueError("Archive or checksum changed for the same CEF version. Inspect the manifest.")
    if check_only:
        print("Newer engine available." if newer else "No newer tested engine.")
        return
    mac()
    if newer:
        if not (ROOT / ".git").exists():
            raise ValueError("Use a Git clone so the previous pin can be recovered.")
        if output("git", "status", "--porcelain", "--", "Engine/version.json") or PIN.read_bytes() != before:
            raise ValueError("Local engine changes found. Commit or set them aside first.")
    else:
        print("Keeping the current pin. Verifying the checkout.", flush=True)
    env = dict(os.environ)
    env.setdefault("JOBS", "1")
    try:
        if newer:
            replace_pin(proposed)
        subprocess.run([ROOT / "Scripts/verify.sh"], cwd=ROOT, env=env, check=True)
        if PIN.read_bytes() != (proposed if newer else before):
            raise ValueError("Manifest changed during verification.")
    except BaseException:
        if newer and PIN.read_bytes() == proposed:
            replace_pin(before)
            print("Restored the old manifest. Rebuild before launching any generated app.", file=sys.stderr)
        raise
    if newer:
        print("Verified. Review git diff -- Engine/version.json. Nothing was committed or pushed.")


def cleanup_targets(include_sdk):
    targets = []
    for name in (["build", ".vendor"] if include_sdk else ["build"]):
        path = ROOT / name
        if path.is_symlink():
            raise ValueError(f"Refusing a symlink at {name}.")
        if not path.exists():
            continue
        if not path.is_dir() or (ROOT / ".git").exists() and output("git", "ls-files", "--", name):
            raise ValueError(f"Unexpected or tracked content at {name}. Inspect it first.")
        if name == "build":
            markers = ["CMakeCache.txt", "Orbit.xcodeproj", "ModuleCache", "address-tests"]
            if not any((path / marker).exists() for marker in markers):
                raise ValueError("Unrecognized build folder. Inspect it in Finder.")
        elif any(not item.name.startswith(("cef_binary_", ".download.")) or item.is_symlink()
                 for item in path.iterdir()):
            raise ValueError("Unexpected files in .vendor. Inspect them in Finder.")
        for folder, dirs, files in os.walk(path):
            if ".git" in dirs or ".git" in files:
                raise ValueError(f"Nested repository at {folder}. Move it to safety first.")
        targets.append(path)
    return targets


def clean(include_sdk, apply):
    targets = cleanup_targets(include_sdk)
    if not targets:
        print("No generated folders to clean.")
        return
    for path in targets:
        print(f"Entire folder including any files inside  {path}")
    if not apply:
        print("Preview only. Quit Orbit and Xcode, then repeat with --apply to move these folders to Trash.")
        return
    mac()
    with TemporaryDirectory(prefix=".orbit-clean-", dir=ROOT) as cache:
        subprocess.run(["xcrun", "swift", "-module-cache-path", cache, ROOT / "Scripts/Trash.swift", *targets],
                       cwd=ROOT, check=True)


def rehearse():
    # Restrict transport to local files. Ignore the developer's Git configuration,
    # repository environment and hooks, including any URL rewriting rules.
    with TemporaryDirectory(dir=ROOT, prefix=".orbit-practice-") as folder:
        base = Path(folder)
        env = dict(PATH=os.environ["PATH"], HOME=folder, GIT_CONFIG_NOSYSTEM="1",
                   GIT_CONFIG_GLOBAL=os.devnull, GIT_ALLOW_PROTOCOL="file")

        def git(*args):
            return subprocess.check_output(["git", "-c", "core.hooksPath=/dev/null", *args],
                                           text=True, cwd=base, env=env).strip()

        git("init", "-q", "--bare", "remote.git")
        git("init", "-q", "practice")

        def local(*args):
            print("  git", *args, flush=True)
            return git("-C", "practice", *args)

        git("-C", "practice", "config", "user.name", "Orbit Practice")
        git("-C", "practice", "config", "user.email", "practice@example.invalid")
        git("-C", "practice", "remote", "add", "origin", "../remote.git")
        print("1. Save a change on a branch. This repository is temporary.")
        local("switch", "-q", "-c", "my-first-release")
        (base / "practice/notes.md").write_text("My first Orbit release\n")
        local("add", "notes.md")
        print(local("diff", "--cached", "--stat"))
        local("commit", "-q", "-m", "Practice")
        print("2. Send the commit to a local stand-in for GitHub.")
        local("push", "-q", "-u", "origin", "my-first-release")
        commit = local("rev-parse", "HEAD")
        print("3. In a real release, check macOS CI for this exact commit before tagging.")
        local("tag", "-a", "orbit-practice", "-m", "Practice", commit)
        local("push", "-q", "origin", "refs/tags/orbit-practice")
        for ref in ("refs/heads/my-first-release", "refs/tags/orbit-practice^{}"):
            if git("--git-dir=remote.git", "rev-parse", ref) != commit:
                raise ValueError("The practice tag and branch did not match.")
        print(f"Verified both refs at {commit[:10]}. The practice files disappear on exit.")


def release():
    number, build, channel = metadata(ROOT)
    suffix = "-" + channel.lower().replace(" ", ".") if channel else ""
    tag = f"orbit-{number}{suffix}"
    if not (ROOT / ".git").exists():
        raise ValueError("Clone the repository before checking a release.")
    branch = output("git", "branch", "--show-current")
    if not branch:
        raise ValueError("Switch to the branch you intend to publish first.")
    if output("git", "status", "--porcelain"):
        raise ValueError("Review git status -sb. Commit the intended changes before checking a release.")
    commit = output("git", "rev-parse", "HEAD")
    print(f"Orbit {number} {channel} · build {build}\nBranch  {branch}\nCommit  {commit}\nSuggested tag  {tag}")
    if output("git", "tag", "--list", tag):
        raise ValueError("That tag already exists locally. Do not move a published tag.")
    bundle = ROOT / "build/Release/Orbit.app"
    if not bundle.is_dir():
        raise ValueError("Run JOBS=1 ./Scripts/verify.sh before the local release check.")
    subprocess.run([sys.executable, ROOT / "Scripts/check_macos.py", "bundle"], check=True, cwd=ROOT)
    subprocess.run(["codesign", "--verify", "--deep", "--strict", bundle], check=True)
    print("Local checks passed. Verify the remote branch, tag availability and CI separately. See RELEASING.md.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="task", required=True)
    commands.add_parser("doctor", help="Inspect the local development environment")
    updater = commands.add_parser("update", help="Test the engine pinned on GitHub main")
    updater.add_argument("--check", action="store_true", help="Compare only, without building")
    cleaner = commands.add_parser("clean", help="Preview generated folders or move them to Trash")
    cleaner.add_argument("--include-sdk", action="store_true", help="Also include downloaded Chromium SDKs")
    cleaner.add_argument("--apply", action="store_true", help="Move the listed folders to Trash")
    publishing = commands.add_parser("release", help="Check the local release candidate without publishing")
    publishing.add_argument("--rehearse", action="store_true", help="Practice offline with disposable Git repositories")
    args = parser.parse_args()
    if args.task == "doctor":
        doctor()
    elif args.task == "update":
        update(args.check)
    elif args.task == "clean":
        clean(args.include_sdk, args.apply)
    elif args.rehearse:
        rehearse()
    else:
        release()


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, TypeError, subprocess.CalledProcessError) as error:
        sys.exit(f"Orbit developer tools — {error}")
