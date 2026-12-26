# Working on Orbit 0.5

Start with the [source build](README.md#build-from-source-on-your-mac). Open `build/Orbit.xcodeproj`, select **Orbit → My Mac** and press **⌘R**. In **Orbit → About Orbit**, look for **Orbit Development**. If you see only **Orbit**, quit and regenerate the project before trying a reset or working with test data.

## Dev 1 · Your Playground

Start with one edit and a way to undo it. In the generated Xcode scheme press ⌘R, then **Orbit → Developer Playground…** or **Settings → Playground**. Finder launches use the regular browser and omit this tab. This is a development profile switch, not an account restriction. Anyone building the public source can use their own checkout. No source edits or playground settings are saved by the preview.

| Page | Try this |
| --- | --- |
| Design | Choose Switch to top bar. Try `menubar.rectangle` and `rectangle.topthird.inset.filled`. Try a different weight and replay the symbol at 1.5×. Reset restores the compiled defaults. |
| Source | Pick SF Symbols & commands and open the file in its default editor. You can also use ⇧⌘O in Xcode. The note identifies the declaration or function to search for. |
| Tools | Pick a task and copy the command. It includes a quoted `cd` to the checkout. Review it in Terminal before pressing Return. Avoid sharing the local path. |
| Release | Practice with a local Git remote. Follow [the release checklist](RELEASING.md) when you want to push your own change. |

**Orbit → About Orbit → … → Diagnostics…** shows a report you can review before copying. It includes versions, physical RAM, profile type and Reduce Motion. It excludes paths, browsing data and signing identity. No report is uploaded. A normal launch and Xcode have separate website data and Keychain services.

### Choose a tool

Run commands from the checkout. A zero exit status means success. Use `echo $?` immediately after a command to check its status.

| Command | What it does |
| --- | --- |
| `./Scripts/doctor.sh` | Checks the Mac, SDK, CMake, build metadata, local CEF header, signing setting, existing Run scheme and Git branch. No engine download. |
| `./Scripts/test.sh --typecheck` | Fast Swift compiler pass. Catches bad names or types without a full engine build. |
| `./Scripts/test.sh --appkit` | Adds the logic, maintenance and native AppKit tests. |
| `JOBS=1 ./Scripts/verify.sh` | Builds Release, verifies app and helpers and runs the browser with a disposable profile. |
| `./Scripts/update.sh --check` | Reads the public tested engine manifest on main and compares it with this checkout. |
| `./Scripts/update.sh` | Tests a newer manifest locally, or verifies the current build. Defaults to one build job. |
| `./Scripts/clean.sh` | Previews removal of the entire generated build folder. Add `--include-sdk` for the downloaded SDK cache too. |
| `./Scripts/release.sh --rehearse` | Demonstrates a real commit, local push and tag in disposable repositories. |
| `./Scripts/release.sh` | Checks the local release candidate. Does not publish. |

**Cleaning.** Quit Orbit and Xcode. Inspect the preview and move any hand-written files and screenshots you want to keep out of `build/`. Only after reviewing, use `./Scripts/clean.sh --apply` or `./Scripts/clean.sh --include-sdk --apply`. These move whole folders to Trash, including custom contents and the generated Xcode project. Rebuild to recreate the project. Removing the SDK requires downloading it again. The tools leave `.orbit-development/`, signing preferences, Apple-managed caches, Downloads and Keychain alone. Interrupted tools can leave ignored temporary `.orbit-practice-*` or `.orbit-clean-*` folders at the checkout root.

### A practical week in Xcode

1. **Change one constant.** Use Design to copy a replacement declaration, find the existing line, and replace it once. `static let` is a named constant shared by the type. Rebuild to see the change outside the preview.
2. **Follow an event.** Set a breakpoint in `Browser.perform(_:)` in Menus.swift. Press ⌘K. Check `action` in the debugger, step into `searchCommands()`, and continue. A breakpoint pauses Chromium’s main thread too.
3. **Trace a tab.** Read `createTab`, `select`, then `navigate`. Compare a background tab’s `page` before and after selection. A Swift optional such as `OrbitPage?` can contain a value or be nil.
4. **Add a real action on an experiment branch.** For example, add a `copyurl` case to Action, a title, a symbol and a handler in `perform(_:)`. Use `canPerform` to disable it without a web address. Copy an HTTP(S) URL using NSPasteboard only on explicit request. Add it to the Edit menu. Add a `Destination.resolve` test in Tests/main.swift for `/copyurl`. Verify normal, blank and private tabs. Check shortcut conflicts before assigning a default.
5. **Learn the bridge boundary.** Swift owns views and interactions. OrbitEngine.h declares the API. OrbitEngine.mm converts CEF callbacks to Swift-facing events. Helper.cc starts Chromium subprocesses. Start with an existing callback like `progress`. Keep work on that callback small.
6. **Benchmark one change.** Use the same power mode, window size and local development profile. Close other browsers. Run Speedometer 3.1 three times per revision and record the median and spread. Compare Activity Monitor memory pressure and the Orbit helper processes with the same tabs opened. A single score cannot isolate the effect of a code change.
7. **Rehearse a release.** Practice locally first. Then review the diff and push an experiment branch yourself. The release guide covers tags and publishing separately.

### Troubleshooting

| Symptom | First check |
| --- | --- |
| Invalid redeclaration of OrbitIcons | Search the project with ⇧⌘F for `enum OrbitIcons`. Keep one declaration in Commands.swift. Replace the constant inside it. |
| No member such as allTabs | Check spelling and resolve duplicate declarations first. Start with the first red issue in ⌘5. |
| Window appears frozen | If Xcode says Paused, inspect the stop reason. Continue a breakpoint with ⌃⌘Y. For a crash, record the first failing frame and message. For a running hang, pause and inspect the main thread. |
| Repeated Keychain prompt | Check the requesting service. Rerun doctor. Use `./Scripts/sign.sh --configure` with an Apple Development certificate if available. Never delete a key still used by a profile. |
| Missing Playground | Check About for Orbit Development. Close Xcode, regenerate with `JOBS=1 ./Scripts/build.sh` and open the generated scheme. Launching from Finder uses the regular profile. |
| Old build number, missing file or moved checkout | Quit Xcode, regenerate the project, then reopen. Use the cleanup preview for a stale CMake cache. |
| CEF checksum or header mismatch | Stop the build. Recheck the manifest and download. Never skip the digest check. |
| CI waiting for a runner | The push already happened. Check the commit on GitHub. Cancel and retry a long queue instead of pushing the same change repeatedly. |
| Push rejected | Check `git status -sb`, remote and authentication. Fetch first, inspect the remote changes and resolve any conflict on your branch. Avoid a force push. |

## One small change

1. In Xcode, use **⇧⌘O** to open [Design.swift](Orbit/Design.swift). Search for `reloadSpeed`. Change `2.5` to `1.5` for a slower turn.
2. Press **⌘R**, open a site, then reload a page in Orbit with **⌘R**. Watch the arrow as loading finishes. Reduce Motion suppresses this effect. The whole button stays clickable while its SF Symbol rotates.
3. Change the value back or keep your edit. For heavier icons, change `symbolWeight` from `.light` to `.regular`. Test Compact and Sidebar with **⌃⌘S**, then try both appearances.
4. **⌘Q** in Orbit closes Chromium cleanly. **⌘B** in Xcode only builds. If Xcode pauses on a blue breakpoint, click it to disable it and use **Continue**.

For a quick compiler check from Terminal, run `./Scripts/test.sh --typecheck`. It checks all of Orbit’s Swift code against AppKit with your selected Xcode and the macOS 27.0 deployment target. It doesn’t download Chromium or open a profile.

## Where things live

| Edit | Start here |
| --- | --- |
| Developer preview and workflow shortcuts | [Playground.swift](Orbit/Playground.swift) |
| Startup, profile selection and shutdown | [main.swift](Orbit/main.swift) |
| Input parsing and web address validation | [Address.swift](Orbit/Address.swift) |
| Symbol names, slash commands, keyboard shortcuts, tab sizing algorithm | [Commands.swift](Orbit/Commands.swift) |
| Symbol weight, glass dimensions and animation timings | [Design.swift](Orbit/Design.swift) |
| URL field, reload effect, progress and suggestions | [CommandBar.swift](Orbit/CommandBar.swift) |
| Toolbar, start page, Full Mode | [Chrome.swift](Orbit/Chrome.swift) |
| Compact and sidebar views, drag and drop | [Tabs.swift](Orbit/Tabs.swift) |
| Window menus, shortcut dispatch, tab actions | [Menus.swift](Orbit/Menus.swift) |
| Tab lifetime, sleep, navigation and Chromium callbacks | [Browser.swift](Orbit/Browser.swift) |
| Application lifetime and window restore | [Application.swift](Orbit/Application.swift) |
| Profile selection, history, bookmarks and session files | [Library.swift](Orbit/Library.swift) |
| Website controls, appearance and data cleanup | [Settings.swift](Orbit/Settings.swift) |
| About layout and engine checks | [About.swift](Orbit/About.swift) and [EngineVersion.swift](Orbit/EngineVersion.swift) |
| Chromium version and archive digest | [Engine/version.json](Engine/version.json) |
| AppKit to CEF bridge | [OrbitEngine.h](Engine/OrbitEngine.h) and [OrbitEngine.mm](Engine/OrbitEngine.mm) |

To add a Swift file, save it under `Orbit/` and add its path to the Orbit target in [CMakeLists.txt](CMakeLists.txt). Close the project, run `JOBS=1 ./Scripts/build.sh`, then open `build/Orbit.xcodeproj`. Direct changes to the generated project can disappear next time CMake runs. There is no need to regenerate it after editing a Swift file already in the target.

## Check and share a change

From the project folder, create a personal branch before committing. Existing edits follow you onto the new branch.

```sh
git status -sb
git switch -c experiment/reload
git diff -- Orbit/Design.swift
./Scripts/test.sh --appkit
```

Quit Orbit and run the full check before publishing. It downloads the pinned engine if needed, signs a Release build and exercises real pages on a local server.

```sh
JOBS=1 ./Scripts/verify.sh
git add Orbit/Design.swift
git diff --cached
git commit -m "Slow the reload symbol animation"
git push -u origin HEAD
```

Substitute your actual file and message. Review the staged diff before committing. A push publishes the branch to the public repository and starts [macOS CI](https://github.com/numtag/orbit/actions/workflows/macos.yml). No merge is required. While a job says “Waiting for a runner”, GitHub has the commit and the Mac build has yet to start.

## Try a tested Chromium update

About checks GitHub’s main branch on demand. The scheduled updater writes only to main. A preview build can test the same engine separately. Quit Orbit, close Xcode, and start from a clean Git clone.

```sh
git switch -c experiment/engine
./Scripts/update.sh --check
./Scripts/update.sh
git diff -- Engine/version.json
```

The updater reads only the public main manifest, refuses a downgrade and checks for local edits to the pin before replacing it. Only the manifest changes in tracked source. Verification still checks the SDK against SHA-256. If the build fails, the tool restores the old manifest unless you changed it during the build. Run `JOBS=1 ./Scripts/verify.sh` again before launching a generated app. Generated outputs and cached SDKs are separate from the manifest. After a hard stop check `git diff -- Engine/version.json` before rebuilding. No commit, push or installed app replacement happens automatically.

## Keeping the checkout disposable

`build/`, `.vendor/`, `.orbit-development/` and `.signing-identity` are ignored. Keep your own work in Git before deleting the folder. Development bookmarks disappear with it. Export anything you need first. Xcode may keep separate DerivedData. Use **File → Project Settings** in the generated project to choose a project-relative Derived Data location if desired. Apple’s shared caches, certificates and Keychain items are managed separately. See [reset or uninstall](README.md#reset-orbit-or-remove-it-completely).
