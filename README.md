# Orbit 0.3

A single-window browser for **Apple Silicon and macOS 27.3 or newer**. Swift and AppKit draw the interface, including the new tab and error views. Each live page is a windowed Chromium Embedded Framework (CEF) child view, hosted through an Objective-C++ bridge. The toolbar, sidebar, and New Tab search control use AppKit’s native Liquid Glass view (`NSGlassEffectView`) directly.

[Reset or uninstall Orbit](#reset-orbit-or-remove-it-completely) · [Import data from an older build before first launch](#upgrading-from-a-previous-build)

## Build from source on your Mac

**Orbit 0.3 requires a local build for testing.** This project has no Developer ID distribution signature or Apple notarization. Gatekeeper can block a downloaded, ad hoc signed app. Build the source on your Mac instead. The script signs the app and its nested components locally and checks their signatures. This does not notarize the app. Keep Gatekeeper enabled.

[Download the source ZIP](https://github.com/numtag/orbit/archive/refs/heads/main.zip), extract it, then open Terminal in the extracted folder. Alternatively, clone with `git clone https://github.com/numtag/orbit.git` and run `cd orbit`.

Use a native arm64 terminal on macOS 27.3 or newer. Select full Xcode 27.3 or newer with the macOS 27.3 SDK or later, complete its first-launch setup, and install CMake 3.25+. With Homebrew, install CMake using `brew install cmake`. Quit any running copy of Orbit, then build and test with one command

```sh
./Scripts/verify.sh
```

The smoke test opens a temporary browser window and closes it automatically. After `ORBIT_SMOKE_OK` and a successful exit, launch the verified app with

```sh
open build/Release/Orbit.app
```

The first build downloads the pinned arm64 CEF 156.0.35 minimal distribution (Chromium 156.0.8078.149), checks SHA-256, generates `build/Orbit.xcodeproj`, builds the wrapper and helper apps, then signs the bundle locally. For Xcode development, open the generated project and choose the Orbit scheme. Regenerate with the script after changing the source list or CEF version.

## Browse

- **New Tab** opens with a static AppKit wallpaper and an editable search field. Press Return or click the arrow to navigate. Choose Apple, GitHub, Wikipedia, YouTube, or Maps to open a site in that tab. No shortcut makes a network request until you click it.
- **Appearance** at the bottom of the sidebar switches between System, Light, and Dark. Orbit remembers your choice. A website can use its own colors.
- **Share** opens the native macOS share menu for the current web address.

- **⌘L** selects the address field. Enter an HTTP(S) address or search DuckDuckGo. Bare domains default to HTTPS and localhost defaults to HTTP.
- **⌘T / ⌘W** open and close tabs. Closing the last tab quits. **Control-Tab** and **Control-Shift-Tab** switch tabs. **Control-⌘S** toggles the sidebar.
- **⌘[ / ⌘]** navigate back and forward. **⌘R** reloads or stops the current load.
- **⇧⌘S** or the moon button offers to put a tab to sleep. Confirming releases its Chromium view and keeps its title and URL in memory. Select **Wake Tab** to reload it. Unsaved work, in-page state and navigation history are lost when sleeping.

## Library and privacy

Open the books button or press **⇧⌘B**. **⌘D** toggles a bookmark for the current regular page. Selecting a bookmark or recent page opens it in another tab. History keeps the latest 200 distinct addresses. Clear History removes this list only, leaving cookies, bookmarks and sessions alone.

Orbit suggests your usual Downloads folder in Chromium’s Save As dialog. Keep the tab open until the transfer finishes. Reopen Library → Downloads to refresh progress or reveal a saved file in Finder. The list holds up to 30 regular transfers from this run.

**⇧⌘P** creates a private tab with its own in-memory website storage. Each private tab is independent, including popups. Closing or sleeping it discards its context. Orbit excludes private tabs from bookmarks, history, session restore and the download list. Files you save remain on disk. Private tabs remain visible in the sidebar and do not hide traffic from websites or networks.

Quit with **⌘Q** or close the window to save regular tab URLs, titles and selection. At launch only the selected page loads. Other pages wait until selected and sleeping tabs stay asleep. Closing individual tabs removes them. Restore does not preserve form contents, back history or unsaved work.

## Reset Orbit or remove it completely

**Orbit keeps its browser data in `~/Library/com.numtag.orbit/`.** Downloads stay separate. Chromium on macOS normally mirrors profiles under Application Support into a second folder under Caches. Putting the profile directly under your user Library keeps Chromium’s profile and caches together.

1. Choose **Orbit → Quit and Show Data Folder in Finder**. Orbit closes its tabs, shuts down Chromium and selects the folder in Finder. If Orbit is already closed, press **⇧⌘G** in Finder and enter `~/Library/`, then select `com.numtag.orbit`.
2. Check the folder name and press **⌘⌫** to move that one folder to the Trash. This resets all bookmarks, history, restored tabs, site logins, cookies, website storage and appearance. Keep a copy first if you want to preserve anything.
3. Reopen Orbit for a fresh profile. To undo the reset, quit Orbit, move the new folder aside and put the original back from the Trash. To uninstall, also trash any copies of `Orbit.app` and the build files you no longer need.

Ordinary **⌘Q** keeps your data. The Finder command never deletes anything on its own. A file you deliberately saved inside the profile goes with it. Moving files to the Trash is reversible until you empty it and does not erase backups.

### Inside the data folder

| Relative path | Contents |
| --- | --- |
| `State/bookmarks.json` | Regular bookmarks with titles and addresses |
| `State/history.json` | Up to 200 recent regular addresses and titles. Clear History empties just this list. |
| `State/session.json` | Regular tabs, titles, selection and sleep state on quit |
| `State/appearance.json` | System, Light or Dark selection |
| `Chromium/Default/` | Regular Chromium profile. May include cookies, permissions, preferences, site databases, local and session storage, IndexedDB, service workers, network state, history, HTTP cache, code cache and GPU cache. |
| Other files under `Chromium/` | Engine state such as `Local State`, component data, shared caches, database journals, locks and socket links. The exact filenames vary by CEF version and sites visited. CEF file logging is disabled and its configured log path is `Chromium/debug.log`. |

The JSON files are plain text and appear as you use the features. Treat the whole folder as private. If a state file is damaged, quit Orbit and move just that file aside before relaunching. Avoid editing a live Chromium profile.

### Upgrading from a previous build

**This build starts fresh by default.** It never scans old locations on startup. To keep your previous profile, quit all copies of Orbit and run `python3 Scripts/import_legacy.py` in the source folder **before the first normal launch**. Running `./Scripts/verify.sh` first is fine. The importer copies the old Chromium profile and converts the Orbit preference keys. It refuses to overwrite an existing destination or copy a locked profile. Allow space for a second copy. If interrupted, move the incomplete destination aside before retrying.

Once you have checked your imported data, or if you prefer a clean start, review these previous locations with Orbit closed. The importer leaves them untouched.

| Previous location | What may remain |
| --- | --- |
| `~/Library/Application Support/com.numtag.orbit/` | Original Chromium profile, including site data and any test visits from older builds |
| `~/Library/Caches/com.numtag.orbit/` | Older Chromium caches and possible macOS framework caches |
| `~/Library/Preferences/com.numtag.orbit.plist` | Older bookmarks, history, session and `OrbitAppearance`. After any import, `defaults delete com.numtag.orbit` removes this whole preference domain, including any AppKit settings. |
| `~/Library/Logs/Orbit_debug.log` | CEF debug output from older builds, if generated |

### What stays outside the folder

- **Downloads and exports** remain in your usual Downloads folder or wherever you saved them, including files saved in private tabs. Interrupted transfers can leave partial files such as `.crdownload` beside the destination. Orbit’s own transfer list lives in memory.
- **Source and build files** stay in the extracted project or checkout. `.vendor/` holds CEF. `build/` holds the Xcode project, app, helpers, compiler caches, tests and optional `screenshots/`. Tests use disposable profiles inside `build/` and clean them up on exit. A hard interruption can leave a test directory behind. The downloaded source ZIP and any app copies you made are separate. Keep any source edits you need.
- **macOS and shared services** may retain AppKit preferences, window state, temporary files, caches, Finder and recent-item metadata, Keychain items, diagnostic reports and unified logs. Examples include `~/Library/Preferences/com.numtag.orbit.plist`, `~/Library/Saved Application State/com.numtag.orbit.savedState/`, `~/Library/Caches/com.numtag.orbit/`, `~/Library/HTTPStorages/com.numtag.orbit/`, `~/Library/Logs/DiagnosticReports/Orbit*.ips` and the system temporary directory. Xcode may keep DerivedData and shared build caches. These locations vary by system and may never appear. Leave shared folders, Keychain entries and system logs alone.

## On an 8 GB MacBook Neo

Only arm64 builds are supported. Compilation defaults to two parallel jobs. Use `JOBS=1 ./Scripts/verify.sh` to lower peak build pressure. Blank, sleeping and deferred tabs keep their sidebar rows but have no page host view or CEF browser. Switching tabs reuses existing controls. Regular live tabs share the default profile and keep normal Chromium process isolation and GPU acceleration. Background tabs stay live until explicitly closed or put to sleep. There is no fixed memory cap. To measure on your machine, compare Activity Monitor memory pressure and the Orbit Helper processes with the same sites active and asleep.

## Checks

```sh
Scripts/test.sh --appkit
# After building on macOS, quit any running Orbit instance first.
python3 Scripts/smoke.py
```

The tests cover address parsing, search, library persistence, reset, download preservation and legacy import. The `--appkit` option also checks the native glass view, sidebar row updates, button actions and shortcut symbols independently of Chromium. The smoke test launches the app against a temporary loopback HTTP server. It checks JavaScript, navigation, viewport size, tab switching, sidebar row reuse, sleep and wake, bookmarks, private storage isolation and clean shutdown.

The macOS workflow builds with Xcode 27.3. It verifies the signatures, the arm64 architecture of Orbit and CEF, and the minimum macOS version in the app and all five helpers. `.macos-version` sets the deployment target. If the runner has a newer SDK than its operating system, the build can succeed even when the app cannot launch. CI explicitly skips the smoke test and screenshots on hosts below macOS 27.3.

On supported hosts, CI captures New Tab, a local sample page and a collapsed sidebar in Light and Dark. Download the PNG files from the workflow’s Orbit-screenshots artifact. To reproduce them locally, run `ORBIT_SCREENSHOTS=ON ./Scripts/verify.sh` and look in `build/screenshots`. Normal builds exclude the capture code.

## Scope and safety

This is an early development build. The app uses CEF's sandbox initialization and ad hoc local signing. It has no automatic security updates, notarization, extension support, or extension marketplace. Avoid sensitive browsing. User-initiated HTTP(S) popups open in tabs without an opener connection. Other popups are blocked.

For CEF upgrades, select a stable macOS arm64 minimal archive from the [CEF index](https://cef-builds.spotifycdn.com/index.json), verify the published checksum and update both version and SHA-256 in `Scripts/cef.sh`. Rebuild and rerun the smoke test. The bundle includes the CEF license and Chromium credits.
