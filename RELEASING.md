# Publish your first Orbit release

Use this for one small pre-1.0 release you own. The example is **0.5.1** after 0.5 has landed on main. Pick an unused number and a build higher than the last build. Dev 1 is 0.5 build 8. Ship source only while Orbit lacks Developer ID signing and notarization.

## Practice before going public

From a checkout, run `./Scripts/release.sh --rehearse`. It creates two temporary local Git repositories, commits a practice file, pushes a branch and an annotated tag between them, compares the commit IDs and removes the practice files. It never touches a GitHub branch, your Git identity or any tag in Orbit.

A **commit** records a snapshot. A **branch** moves as you add commits. A **push** sends commits or tags to a remote. A **tag** names one snapshot permanently by convention. A **GitHub Release** is a page of notes and downloads associated with a tag. You control all five steps below.

## 1. Choose a change

Use a Git clone. In Terminal, type `cd `, drag the folder from Finder and press Return. Check the repository before touching anything.

```sh
git status -sb
git remote -v
git log -1 --oneline
./Scripts/doctor.sh
```

Expect the Orbit repository and no pending files. Stop and save any edits on their own branch first. For the **preview**, base experiments on `orbit-0.5`. For a real 0.5.1 release after 0.5 is integrated, start from an up-to-date main.

```sh
git switch main
git pull --ff-only
git switch -c release/0.5.1
```

Make one change you can explain and verify, such as tuning the reload effect and respecting Reduce Motion. Edit the three metadata fields at the top of CMakeLists.txt. For example, if build 8 was the last build, use

```cmake
project(Orbit VERSION 0.5.1 LANGUAGES C CXX Swift)
set(ORBIT_BUILD 9)
set(ORBIT_CHANNEL "")
```

An empty channel means a numbered release. A preview such as `"Dev 2"` gets a suffix like `-dev.2`. Update the README and write short release notes covering the change, how to try it and known limitations. Never edit the generated plist or change the version only inside Xcode.

## 2. Test and commit

Quit Orbit and close Xcode. Run the checks in order and stop at the first failure.

```sh
./Scripts/test.sh --appkit
JOBS=1 ./Scripts/verify.sh
open build/Orbit.xcodeproj
```

Expect `ORBIT_SMOKE_OK` and a successful exit. Press ⌘R in Xcode and confirm About shows Orbit Development with your version and build. Test the change in both appearances and both tab layouts. Check a private tab, an ordinary tab and a relaunch. Quit Orbit.

```sh
git status -sb
git diff
git add CMakeLists.txt Orbit/Design.swift README.md
git diff --cached
git diff --cached --check
git commit -m "Tune the reload animation for Orbit 0.5.1"
./Scripts/release.sh
```

Adapt the file list and message. The staged diff is exactly what your commit includes. To unstage one file while keeping its edits, use `git restore --staged -- path/to/file`. The release check reads metadata, verifies a clean branch, looks for a local tag collision and checks the Release bundle and signature. It cannot prove that the binary came from this exact commit. Rebuild whenever you change source.

## 3. Push your branch

The next command publishes the branch to the public repository. Review names, email, source and screenshots for personal information first.

```sh
git push -u origin HEAD
git rev-parse HEAD
```

In [Actions](https://github.com/numtag/orbit/actions/workflows/macos.yml), match the branch and commit. Wait for the green macOS job. Download Orbit-screenshots and inspect all eight PNGs. A waiting runner has not started compiling. If queued longer than five minutes, you can cancel and rerun it later. A cancelled check does not count as a pass.

Open a pull request into main and review the changes. If the engine updater has advanced main, integrate those changes and retest. Merge only when you are ready. The merge may produce a new commit ID.

## 4. Tag the tested commit

After merging, switch to main, pull and verify again. Match the **full** commit ID with a successful push run on main, including any engine update. Never assume a branch still points to the commit you reviewed.

```sh
git switch main
git pull --ff-only
JOBS=1 ./Scripts/verify.sh
./Scripts/release.sh
git rev-parse HEAD
git ls-remote --tags origin refs/tags/orbit-0.5.1
```

The last command should succeed with no matching tag. If the name exists, choose another version and rebuild. If the check fails, resolve the connection issue. If the current commit is different from the tested commit, stop and check CI again.

Only when the release candidate is ready, publish that specific tag. Replace `TESTED_SHA` with the full ID you verified.

```sh
git tag -a orbit-0.5.1 TESTED_SHA -m "Orbit 0.5.1"
git show --no-patch orbit-0.5.1
git push origin refs/tags/orbit-0.5.1
```

Pushing the tag can trigger another macOS run. Confirm it succeeds. Never force-push a release branch or move a published tag to fix a mistake.

## 5. Publish the source

Open [New release](https://github.com/numtag/orbit/releases/new), choose the **existing** tag and enter the title, changes, minimum macOS version, Apple Silicon requirement and any limitations. Mark development releases as prereleases. GitHub supplies the source ZIP and tarball. Leave Orbit.app, the CEF SDK, signing files and profiles out of the uploads.

Before announcing, download the tag’s source ZIP, extract it into a fresh folder, run `JOBS=1 ./Scripts/verify.sh` there and confirm About matches the tag. Publish when you are satisfied. Anyone building from the ZIP still needs full Xcode, CMake and network access for the pinned engine.

If a published release breaks, explain the issue on its release page, revert the offending change on a new branch with `git revert COMMIT_ID`, verify it and issue a new patch version with a higher build.
