# Working on Orbit 0.5

Start with the [source build](README.md#build-from-source-on-your-mac). Open `build/Orbit.xcodeproj`, select **Orbit → My Mac** and press **⌘R**. In **Orbit → About Orbit**, look for **Orbit Development**. If you see only **Orbit**, quit and regenerate the project before trying a reset or working with test data.

## One small change

1. In Xcode, use **⇧⌘O** to open [Design.swift](Orbit/Design.swift). Search for `reloadSpeed`. Change `2.5` to `1.5` for a slower turn.
2. Press **⌘R**, open a site, then reload a page in Orbit with **⌘R**. Watch the arrow as loading finishes. Reduce Motion suppresses this effect. The whole button stays clickable while its SF Symbol rotates.
3. Change the value back or keep your edit. For heavier icons, change `symbolWeight` from `.light` to `.regular`. Test Compact and Sidebar with **⌃⌘S**, then try both appearances.
4. **⌘Q** in Orbit closes Chromium cleanly. **⌘B** in Xcode only builds. If Xcode pauses on a blue breakpoint, click it to disable it and use **Continue**.

For a quick compiler check from Terminal, run `./Scripts/test.sh --typecheck`. It checks all of Orbit’s Swift code against AppKit with your selected Xcode and the macOS 27.0 deployment target. It doesn’t download Chromium or open a profile.

## Where things live

| Edit | Start here |
| --- | --- |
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

**About Orbit → Check for Engine Updates…** compares your build with the tested pin on `main`. GitHub’s scheduled updater writes to `main` only. On a clean 0.5 checkout, close Xcode, quit Orbit and check that `git status --short` prints nothing before using these commands.

```sh
git switch -c experiment/engine
git fetch origin main
git restore --source=FETCH_HEAD -- Engine/version.json
git diff -- Engine/version.json
JOBS=1 ./Scripts/verify.sh
```

This copies only the pinned manifest from the fetched revision. It leaves the AppKit code at 0.5. A newer CEF API may still need bridge changes. If verification fails, read the first failing step and keep the working engine until the problem is fixed. To discard just this experiment’s uncommitted manifest edit, use `git restore -- Engine/version.json`, then rebuild.

## Keeping the checkout disposable

`build/`, `.vendor/`, `.orbit-development/` and `.signing-identity` are ignored. Keep your own work in Git before deleting the folder. Development bookmarks disappear with it. Export anything you need first. Xcode may keep separate DerivedData. Use **File → Project Settings** in the generated project to choose a project-relative Derived Data location if desired. Apple’s shared caches, certificates and Keychain items are managed separately. See [reset or uninstall](README.md#reset-orbit-or-remove-it-completely).
