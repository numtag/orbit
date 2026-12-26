# Orbit

A Chromium browser for **Apple Silicon Macs running macOS 27.0 or newer**. Orbit uses Swift and AppKit for the Liquid Glass toolbar, sidebar and Command Bar. The Chromium Embedded Framework (CEF) renders web pages.

[Build from source](#build-from-source-on-your-mac) · [Open in Xcode](#open-in-xcode) · [Chromium updates](#chromium-updates) · [Command Bar](#command-bar) · [Reset or uninstall](#reset-orbit-or-remove-it-completely)

**Orbit 0.5 Dev 1 (build 8)** lives on [`orbit-0.5`](https://github.com/numtag/orbit/tree/orbit-0.5). It supports macOS 27.0, 27.1, 27.2 and 27.3 on Apple Silicon. [`main`](https://github.com/numtag/orbit/tree/main) is the separate stable development line. [Archived versions](https://github.com/numtag/orbit/tags) preserve earlier snapshots.

**Developer Playground**  Run the generated Xcode scheme with ⌘R, then choose **Orbit → Developer Playground…** or **Settings → Playground**. Preview symbols, weight and reload speed, open the source map, copy local commands or practice a release. The tab is hidden for regular launches. See [the developer guide](DEVELOPMENT.md) and [your first source release](RELEASING.md). Run `./Scripts/doctor.sh` to check the toolchain and `./Scripts/release.sh --rehearse` to practice Git offline.

**New in 0.5** Open **Orbit → About Orbit** for the app, Chromium and CEF versions. Use **…** to copy those details, review local diagnostics or read the bundled credits and license. **Check for Engine Updates…** compares your engine with the tested version on GitHub using one user-initiated request. Xcode runs now use an isolated profile, and you can choose a signing identity once per checkout.

**Before upgrading from 0.4** read [Safe Storage and notifications](#safe-storage-and-notifications). Your Orbit library carries over, but websites start with fresh storage and may require signing in again.

## Build from source on your Mac

**Build Orbit 0.5 from source on your Mac.** There is no Developer ID distribution signature or Apple notarization. Gatekeeper can block a downloaded, ad hoc signed app. The build signs and verifies the app and nested components locally. This does not notarize the app. Keep Gatekeeper enabled.

Use a native arm64 terminal on macOS 27.0 or newer, full Xcode 27 with the macOS 27 SDK or later, and CMake 3.25+. Open Xcode once to complete setup. With Homebrew, install CMake using `brew install cmake`. Quit any running copy of Orbit.

Start in a fresh folder alongside any existing copy. This leaves your Xcode playground and uncommitted edits intact. On an 8 GB Mac, one build job limits peak memory use.

```sh
cd ~/Downloads
git clone --branch orbit-0.5 https://github.com/numtag/orbit.git Orbit-0.5
cd Orbit-0.5
JOBS=1 ./Scripts/verify.sh
```

Alternatively, [download the 0.5 source ZIP](https://github.com/numtag/orbit/archive/refs/heads/orbit-0.5.zip), extract it and run `JOBS=1 ./Scripts/verify.sh` in the extracted folder. A ZIP has no Git history.

The smoke test opens a temporary browser window and closes it automatically. After `ORBIT_SMOKE_OK` and a successful exit, launch the verified app with

```sh
open build/Release/Orbit.app
```

The first build downloads the arm64 CEF minimal distribution pinned in [Engine/version.json](Engine/version.json), checks SHA-256, generates `build/Orbit.xcodeproj`, builds the wrapper and helper apps, then signs the bundle locally.

### Open in Xcode

After building, run this from the project folder

```sh
open build/Orbit.xcodeproj
```

Choose **Orbit** and **My Mac**, then press **⌘R**. The generated Run scheme points `ORBIT_DEVELOPMENT_ROOT` at this checkout. Use **Orbit → About Orbit** to confirm that the title says **Orbit Development** before experimenting. Quit any other running copy first.

| Launch | Data folder | Keychain service |
| --- | --- | --- |
| Xcode **⌘R** with the generated scheme | `.orbit-development/` in this checkout | Orbit Development Safe Storage |
| Finder or `open build/Release/Orbit.app` | `~/Library/com.numtag.orbit/` | Orbit Safe Storage |
| `Scripts/verify.sh` smoke tests | Temporary directory under `build/` | Unique Orbit UI Test item, removed on normal shutdown |

The development folder is hidden and ignored by Git. Use **Settings → Data → Show in Finder** to locate it, or press **⇧⌘.** in Finder. It survives regenerating `build/` and disappears if you delete the checkout. Xcode checkouts have separate files and share the development Keychain service. Files saved to Downloads stay separate in every mode. A custom scheme without the environment setting uses the regular profile. If you move the checkout, regenerate the project.

Edit the source files in [Orbit](Orbit/). Xcode project files are generated. After changing CMake, adding files, or updating CEF, run `JOBS=1 ./Scripts/build.sh` and reopen the project. See the [development guide](DEVELOPMENT.md) for the code map, a small first change, testing and Git steps.

### Optional signing for Xcode

Ad hoc signing is the default. It can cause another Keychain prompt when your app changes. If you already have a valid **Apple Development** certificate with its private key, run this once in the checkout and choose its number.

```sh
./Scripts/sign.sh --configure
JOBS=1 ./Scripts/verify.sh
```

The ignored `.signing-identity` file contains only the certificate fingerprint. Both Xcode and Terminal use it on subsequent builds. You can open Xcode normally. If no certificate is available, keep the default or manage certificates in **Xcode → Settings → Accounts**. Reconfigure an expired identity or remove only that file to return to ad hoc signing. The build fails if the configured identity cannot be used. GitHub CI signs ad hoc.

A consistent signature can reduce repeat prompts. macOS controls Keychain authorization and may ask again, especially after changing identities. Verify the app and the service before granting access. Signing does not bypass Keychain permissions or provide notarization.

### Application icon

Orbit includes its [Icon Composer project](Resources/Orbit.icon). Xcode compiles the layered icon automatically during the build. To edit it, see [Resources](Resources/README.md).

## Chromium updates

[Update Chromium](https://github.com/numtag/orbit/actions/workflows/chromium.yml) checks the [CEF release index](https://cef-builds.spotifycdn.com/index.json) every six hours on GitHub. It follows the highest stable Chromium version packaged as **macOS arm64 minimal**, including newer CEF builds of the same Chromium version. Chrome releases can precede a compatible CEF package. Beta builds are excluded.

1. A Linux job compares versions numerically. It stops here if Orbit is current.
2. For a newer release it prepares [Engine/version.json](Engine/version.json) with the archive format and publisher’s SHA-256. The regular macOS workflow verifies the downloaded archive before extraction, builds Orbit, checks the embedded framework version and exercises Chromium with a disposable profile.
3. A separate job commits just that tested file to `main` if all checks passed and `main` still points at the commit that was tested. Only this job gets write permission. There is no personal token to configure.

A failed test, missing checksum, unavailable runner or concurrent push leaves the existing version in place. The next scheduled run checks again. For an immediate retry, use **Actions → Update Chromium → Run workflow** on `main`. GitHub can delay scheduled runs and may disable them after 60 days of inactivity in public repositories. To pause updates, disable that workflow under Actions.

**On the 0.5 preview**, the scheduled workflow still updates only `main`. Pulling `orbit-0.5` alone will not import an engine change from `main`. About Orbit reads only the public [engine manifest](https://raw.githubusercontent.com/numtag/orbit/main/Engine/version.json) when you click the check button. No browser history or page address is sent. Run `./Scripts/update.sh --check` to compare or `./Scripts/update.sh` to build and verify the tested engine locally. See [the branch instructions](DEVELOPMENT.md#try-a-tested-chromium-update).

**To update a local build on main**, quit Orbit, close Xcode and run these commands from a clean checkout on `main`. Back up your profile before a major upgrade if you may want to go back.

```sh
git pull --ff-only && JOBS=1 ./Scripts/verify.sh
```

Launch `build/Release/Orbit.app` after verification succeeds. Replace any older copy you launch from Applications. GitHub only updates the source. Orbit has no background updater and never replaces a running framework. Cached SDKs stay in `.vendor/` in the checkout.

For a read-only comparison run `python3 Scripts/cef.py check`. To try a candidate on a local branch, use `python3 Scripts/cef.py update` followed by `JOBS=1 ./Scripts/verify.sh`. The first command changes the pin only when a newer candidate exists. The build downloads and verifies the archive. Ordinary builds always use the committed or locally selected version.

## Choose a layout

**Compact** is the default. A real `NSToolbar` in the unified style keeps the standard traffic lights, tabs, address and actions on one line. The tabs form one centered group with pinned tabs first. The selected tab expands into the address field in its place in the group. As tabs accumulate, the address field shrinks and narrow tabs switch to initials. Use **Show All Tabs** to reach tabs that no longer fit. Click the symbol in the address field for Site Settings on a loaded page. Choose **View → Customize Toolbar…** to rearrange controls or add Back, Forward, Downloads, Share and other actions. Orbit saves the item order inside its profile.

**Sidebar** keeps the unified title bar. The address field beneath the traffic lights is the active tab. The other tabs appear in one list, with pin symbols marking pinned tabs at the top. Use the glass controls at the bottom for Library (including Downloads) and New Tab. Double-click the free title-bar space above the address to fill the desktop between the menu bar and Dock. Double-click again to restore. General settings are in **Orbit → Settings…**. Drag the divider to resize. Use the sidebar button or **⌃⌘S** to switch between layouts. Each window can switch independently. Settings → Appearance changes the layout across windows.

**Full Mode** hides the toolbar, sidebar and traffic lights in a regular desktop window. Use **⇧⌘F** to toggle it. Escape dismisses the current search or Find field first, then restores the layout. **⌃⌘F** is the separate macOS full-screen command.

A new tab opens on a system material with a centered search field and up to four text links from your bookmarks. With no bookmarks, Orbit offers Apple, GitHub, Wikipedia and Maps. These links are local until selected. Turn off **Show search and favorite links** in Appearance for a plain blank tab. System, Light and Dark follow AppKit appearance rules. Websites may choose their own colors.

## Command Bar

Press **⌘L** to select the full address, or **⌘K** to browse commands in the middle of the window. Both fields accept HTTP(S) addresses, searches, commands and bangs. Bare domains open over HTTPS. Localhost uses HTTP. The resting field shows the host and any port. HTTP stays explicit. Enable the entire address in Appearance. The progress line and reload animation follow Chromium’s page load and respect Reduce Motion.

- Type `/` to browse actions. Try `/pin`, `/duplicate`, `/sleep`, `/reopen`, `/mute`, `/site`, `/history`, `/compact`, `/sidebar`, `/full` or `/settings`.
- Type `!` to pick a search service, or enter a query such as `!gh swift appkit` or `!w Saturn`. Unknown commands and bangs stay local.
- Use ↑, ↓, Tab or Shift-Tab, then Return. Escape cancels. Command-Return opens a web destination in another tab.
- Text suggestions come from matching open tabs in this window, bookmarks and recent history. Private tabs only suggest other private tabs. You can disable local suggestions in General. Search terms are sent to the selected provider on submission.

| Prefix | Search service | Prefix | Search service |
| --- | --- | --- | --- |
| `!d` | DuckDuckGo, the default | `!g` | Google |
| `!b` | Brave Search | `!bing` | Bing |
| `!w` | Wikipedia | `!yt` | YouTube |
| `!gh` | GitHub | `!maps` | Apple Maps |

## Keyboard, mouse and trackpad

| Default | Action |
| --- | --- |
| ⌘N / ⇧⌘N | New window / new private window |
| ⌘T / ⇧⌘P | New tab / new private tab |
| ⌘W / ⇧⌘W / ⇧⌘T | Close tab / close window / reopen a recently closed regular page |
| ⌃Tab / ⌃⇧Tab | Next / previous tab |
| ⌘1 through ⌘8 / ⌘9 | Numbered tab / last tab |
| ⌘[ / ⌘] / ⌘R | Back / forward / reload or stop |
| ⌘F / ⌘G / ⇧⌘G | Find / next match / previous match |
| ⌘= / ⌘− / ⌘0 | Zoom in / zoom out / actual size |
| ⌘D / ⇧⌘B / ⌘Y / ⌥⌘J | Toggle bookmark / Library / history / downloads |
| ⇧⌘S / ⌘P | Sleep or wake tab / print |
| ⌘, | Settings |

In **Settings → Shortcuts**, select an action, then press a key with Command or Control. Orbit checks for conflicts with its other actions and reserved Mac shortcuts. Escape cancels recording. Delete restores the selected action. Restore Defaults resets all custom bindings.

Drag tabs to reorder within the pinned or regular group. Control-click a tab for actions or middle-click to close it. In Compact mode the symbol inside the address field does the same for the active tab. Command-clicked links can open in the background. Mouse Back and Forward buttons and horizontal trackpad swipe events navigate the page.

## Settings, library and privacy

- **Site Settings** shows the current host and connection status. Choose Use Default, Allow or Block for JavaScript, images, sound or cookies. Site changes reload the page. **Settings → Websites** sets regular browsing defaults. Unsolicited pop-ups are blocked. You can also block requested pop-up windows.
- **Settings → Pages** controls default and minimum text sizes, remote fonts, localStorage, WebGL and Tab navigation for new and reawakened pages. The link preview shows HTTP(S) destinations while hovering and can be turned off immediately.
- **Bookmarks** can be imported or exported in Orbit JSON format. Library entries open in another tab. History keeps up to 200 distinct regular addresses. The last 20 closed regular pages are available per open window in memory.
- **Downloads** open an AppKit save sheet suggesting your usual Downloads folder. Keep the tab open through completion. Reopen the Downloads menu to refresh progress or reveal a file in Finder. The list holds up to 30 regular transfers per window.
- **Private browsing** gives each private page its own in-memory website context. Every tab in a private window is private. Closing or sleeping a private page discards that context. Orbit excludes private tabs from bookmarks, history, session restore, recently closed pages and the transfer list. Tabs remain visible, saved files stay on disk and websites and networks still see traffic.
- **Session restore** saves regular windows, tab order, pins and selection on ⌘Q or when you close the last window. Only the selected page in each restored window loads. Other tabs wait until selected. Sleeping tabs stay asleep. Closing an individual tab removes it. Closing the last tab closes the window. Use ⌘N to open another. Disable restore in Settings → Tabs to clear the saved session.
- **Sleep** releases a live Chromium page after confirmation and keeps its title and address. Wake Tab reloads it. Sleep and session restore both discard unsaved changes, page state and back history.
- **Settings → Data** shows the size of the profile, lets you turn history off or clear it on quit, and provides separate actions for Orbit history, regular cookies and the HTTP cache. Clearing history also empties the recently closed list. Bookmarks, saved tabs and Chromium site data stay in place. Clearing cookies can sign you out. Other website storage can remain.

## Safe Storage and notifications

Orbit tells Chromium to use the macOS Keychain service **Orbit Safe Storage**, account **Orbit**, for encrypted website data. Orbit leaves the shared **Chromium Safe Storage** entry alone. If an older build asks to use that shared item, you can deny the request and quit it. A locally rebuilt app may still trigger a macOS access check for its own Orbit key because ad hoc signatures can change. Check the requesting app and item name.

To find the key, open **Orbit → Settings → Data → Show Keychain Details…** or launch Keychain Access from Spotlight. Select the login keychain and search for `Orbit Safe Storage` for normal launches or `Orbit Development Safe Storage` for Xcode. Check that the account is `Orbit`. The entry may appear only after Chromium needs it.

To retire the key, quit Orbit and remove the profile first. Only when you no longer need that profile or any backups, delete the matching **Orbit Safe Storage** entry in Keychain Access. Losing the key can make previously encrypted cookies unreadable. A normal profile reset leaves the key intact so you can restore a backup. **Leave Chromium Safe Storage in place.** Other apps may rely on it.

Web notifications and Chromium's system notification integration are disabled at startup. No website notification opt-in is needed. Existing macOS notification settings remain under System Settings → Notifications.

## Reset Orbit or remove it completely

**A normal launch keeps the profile in `~/Library/com.numtag.orbit/`.** Xcode uses [the separate development profile](#open-in-xcode). Reset affects only the active profile. The confirmation shows its full path. The Keychain item and downloads stay separate. Chromium on macOS normally mirrors profiles under Application Support into a second folder under Caches. Putting the profile directly under your user Library keeps Chromium’s profile and caches together.

For a one-step reset, choose **Settings → Data → Move Profile to Trash and Quit…** and confirm. Orbit closes Chromium before moving the folder. If you prefer to inspect the contents first, use Finder.

1. Choose **Orbit → Quit and Show Data Folder in Finder**. Orbit closes its tabs, shuts down Chromium and selects the folder in Finder. If Orbit is already closed, press **⇧⌘G** in Finder and enter `~/Library/`, then select `com.numtag.orbit`.
2. Check the folder name and press **⌘⌫** to move that one folder to the Trash. This resets all bookmarks, history, restored tabs, site logins, cookies, website storage, appearance, keyboard shortcuts and toolbar layout. Keep a copy first if you want to preserve anything.
3. Reopen Orbit for a fresh profile. To undo the reset, quit Orbit, move the new folder aside and put the original back from the Trash. To uninstall, also trash any copies of `Orbit.app` and the build files you no longer need.

Ordinary **⌘Q** keeps your data. The Finder command never deletes anything on its own. A file you deliberately saved inside the profile goes with it. Moving files to the Trash is reversible until you empty it and does not erase backups.

### Inside the data folder

| Relative path | Contents |
| --- | --- |
| `State/bookmarks.json` | Regular bookmarks with titles and addresses |
| `State/history.json` | Up to 200 recent regular addresses and titles. Clear History empties just this list. |
| `State/session.json` | Regular window groups, tabs, titles, pinned state, selection and sleep state on quit |
| `State/preferences.json` | Search, layout, sidebar width, toolbar order, shortcuts, browsing and data settings |
| `State/appearance.json` | System, Light or Dark selection |
| `WebData/Default/` | Regular Chromium profile. May include cookies, permissions, preferences, site databases, local and session storage, IndexedDB, service workers, network state, history, HTTP cache, code cache and GPU cache. |
| `Chromium/` | Previous versions’ site data, retained on upgrades. Quit Orbit before moving it aside. |
| Other files under `WebData/` | Engine state such as `Local State`, component data, shared caches, database journals, locks and socket links. The exact filenames vary by CEF version and sites visited. CEF file logging is disabled and its configured log path is `WebData/debug.log`. |

The JSON files are plain text and appear as you use the features. Treat the whole folder as private. If a state file is damaged, quit Orbit and move just that file aside before relaunching. Avoid editing a live Chromium profile.

### Upgrading from a previous build

A normal 0.5 launch reuses your 0.4.1 or 0.4.2 library, website storage and Keychain item. For a reversible trial, use Xcode’s separate profile or back up the regular profile with Orbit closed before upgrading Chromium.

For older versions, Orbit 0.5 reuses the `State/` directory from consolidated 0.3 and 0.4 profiles, including bookmarks, history, saved tabs and preferences. It opens a new `WebData/` store. The old `Chromium/` folder stays untouched because its encrypted content used a different key. Site sign-ins, permissions and local website data start fresh. Back up the whole folder with Orbit closed before upgrading if you need a rollback.

Older builds kept data in several locations. Orbit never scans those on startup. To import an older split profile, quit all copies of Orbit and run `python3 Scripts/import_legacy.py` in the source folder **before the first normal launch**. Running `./Scripts/verify.sh` first is fine. The importer converts Orbit’s preference keys and leaves older website storage in its original location. It refuses to overwrite an existing destination or copy a locked profile. If interrupted, move the incomplete destination aside before retrying.

Once you have checked your imported data, or if you prefer a clean start, review these previous locations with Orbit closed. The importer leaves them untouched.

| Previous location | What may remain |
| --- | --- |
| `~/Library/Application Support/com.numtag.orbit/` | Original Chromium profile, including site data and any test visits from older builds |
| `~/Library/Caches/com.numtag.orbit/` | Older Chromium caches and possible macOS framework caches |
| `~/Library/Preferences/com.numtag.orbit.plist` | Older bookmarks, history, session and `OrbitAppearance`. After any import, `defaults delete com.numtag.orbit` removes this whole preference domain, including any AppKit settings. |
| `~/Library/Logs/Orbit_debug.log` | CEF debug output from older builds, if generated |

### What stays outside the folder

- **Orbit Safe Storage** and **Orbit Development Safe Storage** live in the login keychain. Retire the development key only when you have finished with every development profile and backup. See [Safe Storage and notifications](#safe-storage-and-notifications) for removal. Isolated tests use unique `Orbit UI Test <UUID>` services and remove their own item after shutdown. A crash may leave a test item behind.
- **Downloads and exports** remain in your usual Downloads folder or wherever you saved them, including files saved in private tabs. Interrupted transfers can leave partial files such as `.crdownload` beside the destination. Orbit’s own transfer list lives in memory.
- **Source and build files** stay in the extracted project or checkout. `.vendor/` holds CEF. `.orbit-development/` holds Xcode browsing data and `.signing-identity` holds your optional signing preference. `build/` holds the Xcode project, app, helpers, compiler caches, tests and optional `screenshots/`. Tests use disposable profiles inside `build/` and clean them up on exit. A hard interruption can leave a test directory behind. Developer tools may leave `.orbit-practice-*` or `.orbit-clean-*` temporary folders in the checkout after a hard stop. Use `./Scripts/clean.sh` to preview generated folders before cleanup. The downloaded source ZIP and any app copies you made are separate. Keep any source edits you need.
- **macOS and shared services** may retain AppKit preferences, window state, temporary files, caches, Finder and recent-item metadata, Keychain items, diagnostic reports and unified logs. Examples include `~/Library/Preferences/com.numtag.orbit.plist`, `~/Library/Saved Application State/com.numtag.orbit.savedState/`, `~/Library/Caches/com.numtag.orbit/`, `~/Library/HTTPStorages/com.numtag.orbit/`, `~/Library/Logs/DiagnosticReports/Orbit*.ips` and the system temporary directory. Xcode may keep DerivedData and shared build caches. These locations vary by system and may never appear. Leave shared folders, Keychain entries and system logs alone.

## On an 8 GB MacBook Neo

Only arm64 builds are supported. Compilation defaults to two parallel jobs. Use `JOBS=1 ./Scripts/verify.sh` to lower peak build pressure. Blank, sleeping and deferred tabs have no Chromium browser or page host view. Compact mode only draws tabs that fit. The sidebar and command results reuse native table cells. Suggestions reuse a snapshot of the tabs. Switching tabs and opening background links reuse the other tabs’ snapshots. Leaving Settings → Data cancels the profile size scan.

Live pages keep Chromium’s process isolation and GPU acceleration. Background pages you have already visited stay live until you close them or explicitly put them to sleep. Memory use depends on the sites you open. Compare Activity Monitor’s memory pressure and Orbit Helper processes before and after sleeping a heavy tab.

## Checks

```sh
# Fast Swift and AppKit compiler check, no Chromium download.
./Scripts/test.sh --typecheck
# Include the library, version, signing and control tests.
./Scripts/test.sh --appkit
# After building, quit any running Orbit instance first.
python3 Scripts/smoke.py
```

The tests cover URL and command parsing, search, shortcut conflicts, suggestions, profile persistence and cleanup, download preservation and legacy import. The AppKit checks type-check the browser and test native glass and symbols. The smoke test uses real Chromium against a temporary loopback server. It exercises navigation, JavaScript, keyboard commands, multiple windows, deferred tabs, the three layouts, Find, zoom and site controls, sleep and wake, bookmarks, private isolation, website dialogs, download cancellation and shutdown.

[Orbit macOS CI](https://github.com/numtag/orbit/actions/workflows/macos.yml) builds and runs both the normal Release app and the Xcode Debug configuration on an Apple Silicon Mac. The checks verify signatures, the generated Run scheme, the icon, embedded version information and licenses, the arm64 architecture and the macOS 27.0 target for Orbit and its five helpers. The CEF framework and its libraries must run on the same minimum OS. [`.macos-version`](.macos-version) sets the deployment target. CI also type-checks the Swift code with the other installed Xcode 27.0 through 27.3 toolchains. Runtime tests exercise the macOS version installed on the runner.

The About tests compare versions numerically, reject malformed manifests and use a loopback server to exercise a real update sheet. Signing tests simulate the certificate picker without using a personal identity. On disposable GitHub-hosted Macs, each test suite creates a temporary keychain, verifies the expected Chromium service for each launch, restores the runner’s default and deletes the temporary keychain. Local verification keeps your default keychain unchanged and removes only its own randomly named test item.

CI keeps the **Orbit-screenshots** artifact for 14 days. It contains eight PNGs of real windows, one light and one dark for each view.

- Sidebar with the Command Bar open
- Compact top bar with the Command Bar closed
- About Orbit
- Settings → General

The reading page uses local sample text. To capture the same views on your Mac, run `ORBIT_SCREENSHOTS=ON ./Scripts/verify.sh` and look in `build/screenshots/`. Normal builds exclude the capture code.

## Scope and safety

This is an early development build. The app uses CEF's sandbox initialization and local signing. Installed copies have no automatic security updates, notarization, extension support or extension marketplace. Avoid sensitive browsing. User-initiated HTTP(S) popups open in tabs without an opener connection. Other popups are blocked.

The bundle includes the CEF license and Chromium credits.
