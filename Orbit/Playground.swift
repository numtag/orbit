import AppKit
import Symbols

// The generated Run scheme supplies the checkout. Nothing here edits source,
// runs a terminal command or changes the daily browser's preferences.
@MainActor
final class Playground: NSView, NSTextFieldDelegate {
    private let checkout: URL
    private let pages = NSSegmentedControl(labels: ["Design", "Source", "Tools", "Release"],
                                            trackingMode: .selectOne, target: nil, action: nil)
    private let content = NSStackView()
    private let feedback = Design.label("", 12, color: .secondaryLabelColor)
    private let topic = NSPopUpButton()
    private let detail = NSTextField(wrappingLabelWithString: "")
    private let code = NSTextField(labelWithString: "")
    private let primary = NSButton(title: "", target: nil, action: nil)

    private let slots = [
        ("Reload", "reload", OrbitIcons.reload), ("Switch to sidebar", "toSidebar", OrbitIcons.toSidebar),
        ("Switch to top bar", "toCompact", OrbitIcons.toCompact), ("New tab", "newTab", OrbitIcons.newTab),
        ("Site settings", "siteSettings", OrbitIcons.siteSettings), ("Library", "library", OrbitIcons.library),
        ("Downloads", "downloads", OrbitIcons.downloads), ("All tabs", "allTabs", OrbitIcons.allTabs)
    ]
    private let weights: [(String, NSFont.Weight)] = [
        ("ultraLight", .ultraLight), ("thin", .thin), ("light", .light), ("regular", .regular),
        ("medium", .medium), ("semibold", .semibold), ("bold", .bold), ("heavy", .heavy), ("black", .black)
    ]
    private let slot = NSPopUpButton()
    private let weight = NSPopUpButton()
    private let symbol = NSTextField()
    private let speed = NSSlider(value: Design.Motion.reloadSpeed, minValue: 0.25, maxValue: 5, target: nil, action: nil)
    private let speedText = Design.label("", 13, .medium)
    private let preview = NSImageView()
    private let sample = NSView()
    private let copyIcon = NSButton(title: "Copy Symbol", target: nil, action: nil)
    private let play = NSButton(title: "Replay", target: nil, action: nil)

    // Each entry gives the developer a reason to open the file or run the command.
    private typealias Entry = (name: String, value: String, note: String)
    private let sources: [Entry] = [
        ("SF Symbols & commands", "Orbit/Commands.swift", "Find enum OrbitIcons. Replace an existing value. A second declaration of OrbitIcons prevents the app from compiling."),
        ("Weight, glass & timing", "Orbit/Design.swift", "Find symbolWeight, Motion.reloadSpeed and Metrics. Change one value and press ⌘R in Xcode."),
        ("Address & reload", "Orbit/CommandBar.swift", "Find reloadIcon.addSymbolEffect. The image rotates independently of the button. Check Reduce Motion before debugging."),
        ("Toolbar & start page", "Orbit/Chrome.swift", "Find applyLayout() and buildStage(). Try ⌃⌘S and both window widths after an edit."),
        ("Tabs & sidebar", "Orbit/Tabs.swift", "Find TabStrip.layout() and Sidebar. The sizing math lives in StripPlan in Commands.swift."),
        ("Tab lifecycle", "Orbit/Browser.swift", "Follow createTab, select and navigate. A background tab waits for selection before creating a renderer."),
        ("Menus & shortcuts", "Orbit/Menus.swift", "Follow perform(_:) from an Action to the function it calls. The default shortcuts live in Commands.swift."),
        ("Settings", "Orbit/Settings.swift", "Find sections and build(_:). The Playground tab is added only for the development profile."),
        ("This Playground", "Orbit/Playground.swift", "Add an entry to sources, then rebuild. Use the existing file paths relative to the repository."),
        ("About & diagnostics", "Orbit/About.swift", "Find makeContent() and diagnostics. Keep URLs, personal paths and credentials out of copied reports."),
        ("Build version", "CMakeLists.txt", "Find project(Orbit VERSION, ORBIT_BUILD and ORBIT_CHANNEL. Regenerate the Xcode project after a change."),
        ("Your first release", "RELEASING.md", "Rehearse the Git steps offline, then follow the source-only release checklist when ready.")
    ]
    private let tools: [Entry] = [
        ("Check my setup", "./Scripts/doctor.sh", "Check macOS, Xcode, CMake, the pinned engine and signing. Start here if a build fails."),
        ("Quick compiler check", "./Scripts/test.sh --typecheck", "Checks the Swift and AppKit code without downloading Chromium. Fix the first error before the later ones."),
        ("Run component tests", "./Scripts/test.sh --appkit", "Tests commands, profiles, scripts and native controls. Run this after a small change."),
        ("Build and test", "JOBS=1 ./Scripts/verify.sh", "Quit Orbit first. Builds Release with one job for an 8 GB Mac, then opens and closes a disposable browser."),
        ("Regenerate Xcode", "JOBS=1 ./Scripts/build.sh && open build/Orbit.xcodeproj", "Close Xcode first. Run this after adding a source file to CMake or moving the checkout."),
        ("Remember signing", "./Scripts/sign.sh --configure", "Choose an Apple Development identity once per checkout. Only its fingerprint is stored. Keychain can still ask for access."),
        ("Check engine version", "./Scripts/update.sh --check", "Compare the local pin with the tested version on GitHub. Reads the public manifest without changing files."),
        ("Update and verify", "./Scripts/update.sh", "Quit Orbit and close Xcode. Test the engine from main here. Review the manifest diff afterwards. No Git push."),
        ("Preview cleanup", "./Scripts/clean.sh", "Lists generated build files. Use --apply in Terminal only after reviewing the paths. Your profile and signing preference stay separate."),
        ("Inspect my work", "git status -sb && git diff --stat && git diff --cached --stat", "Read the branch name, unstaged edits and staged changes. Review new files before adding them.")
    ]
    private let release: [Entry] = [
        ("1   Practice offline", "./Scripts/release.sh --rehearse", "Practice a branch, commit, push and tag in a temporary local repository. No GitHub access or changes to this checkout."),
        ("2   Review changes", "git status -sb && git diff --check && git diff --cached --check", "Confirm the branch, review each changed file in Xcode and stage only what belongs in your release."),
        ("3   Verify the build", "JOBS=1 ./Scripts/verify.sh", "Quit Orbit first. Wait for ORBIT_SMOKE_OK and a successful exit. Test the app on your Mac too."),
        ("4   Check the candidate", "./Scripts/release.sh", "After committing, check the build number, clean tree and tag locally. See RELEASING.md for the push, CI and publication steps."),
        ("5   Match GitHub CI", "git rev-parse HEAD", "Compare this commit with the successful macOS run. Tag only the revision you tested. Publishing stays in your hands.")
    ]

    init(checkout: URL) {
        self.checkout = checkout
        super.init(frame: .zero)
        pages.selectedSegment = 0
        pages.target = self
        pages.action = #selector(changePage)
        pages.place(in: self)
        content.orientation = .vertical
        content.alignment = .centerX
        content.spacing = 14
        content.place(in: self)
        feedback.place(in: self)
        NSLayoutConstraint.activate([
            pages.centerXAnchor.constraint(equalTo: centerXAnchor),
            pages.topAnchor.constraint(equalTo: topAnchor, constant: 22),
            content.centerXAnchor.constraint(equalTo: centerXAnchor),
            content.centerYAnchor.constraint(equalTo: centerYAnchor, constant: 8),
            feedback.centerXAnchor.constraint(equalTo: centerXAnchor),
            feedback.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -18),
            feedback.widthAnchor.constraint(lessThanOrEqualToConstant: 650)
        ])
        setupDesign()
        detail.alignment = .center
        detail.textColor = .secondaryLabelColor
        detail.preferredMaxLayoutWidth = 490
        detail.widthAnchor.constraint(equalToConstant: 490).isActive = true
        code.isSelectable = true
        code.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        topic.target = self
        topic.action = #selector(updateTopic)
        primary.target = self
        primary.action = #selector(useTopic)
        changePage()
    }

    required init?(coder: NSCoder) { fatalError() }

    private var entries: [Entry] {
        switch pages.selectedSegment {
        case 1: sources
        case 2: tools
        case 3: release
        default: []
        }
    }

    private func button(_ title: String, _ action: Selector) -> NSButton {
        NSButton(title: title, target: self, action: action)
    }

    @objc private func changePage() {
        for row in content.arrangedSubviews { row.removeFromSuperview() }
        feedback.stringValue = ""
        if pages.selectedSegment == 0 {
            addDesignRows()
            return
        }
        let heading = ["", "Find the code", "Developer tools", "Your first release"][pages.selectedSegment]
        content.addArrangedSubview(Design.label(heading, 20, .semibold))
        topic.removeAllItems()
        topic.addItems(withTitles: entries.map { $0.name })
        // Reusing the same native controls preserves keyboard navigation.
        primary.title = pages.selectedSegment == 1 ? "Open File" : "Copy Command"
        for view: NSView in [topic, code, detail] { content.addArrangedSubview(view) }
        let secondary = pages.selectedSegment == 3 ? button("Release Guide", #selector(openGuide))
                                                   : button("Show Checkout", #selector(reveal))
        content.addArrangedSubview(Design.stack([primary, secondary]))
        updateTopic()
    }

    @objc private func updateTopic() {
        guard entries.indices.contains(topic.indexOfSelectedItem) else { return }
        let entry = entries[topic.indexOfSelectedItem]
        code.stringValue = entry.value
        detail.stringValue = entry.note
        feedback.stringValue = pages.selectedSegment == 1 ? "Use ⇧⌘O in Xcode to find a file by name."
            : "Copy includes the checkout folder. Review in Terminal before pressing Return."
    }

    static func terminalCommand(in checkout: URL, command: String) -> String {
        let escaped = checkout.path.replacingOccurrences(of: "'", with: "'\\''")
        return "cd '\(escaped)' && \(command)"
    }

    @objc private func useTopic() {
        guard entries.indices.contains(topic.indexOfSelectedItem) else { return }
        let value = entries[topic.indexOfSelectedItem].value
        if pages.selectedSegment == 1 { open(value) }
        else { copy(Self.terminalCommand(in: checkout, command: value), "Command copied. Nothing has run.") }
    }

    private func open(_ relative: String) {
        let file = checkout.appendingPathComponent(relative)
        guard FileManager.default.fileExists(atPath: file.path), NSWorkspace.shared.open(file) else {
            feedback.stringValue = "Couldn’t open \(relative). Check the checkout in Finder."
            return
        }
    }

    @objc private func reveal() { NSWorkspace.shared.open(checkout) }
    @objc private func openGuide() { open("RELEASING.md") }

    private func copy(_ text: String, _ message: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        feedback.stringValue = message
    }
private func setupDesign() {
        slot.addItems(withTitles: slots.map { $0.0 })
        weight.addItems(withTitles: weights.map { $0.0 })
        for control in [slot, weight, speed] as [NSControl] {
            control.target = self
            control.action = #selector(adjust(_:))
        }
        symbol.delegate = self
        symbol.placeholderString = "SF Symbol name"
        symbol.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        speed.isContinuous = true
        slot.setAccessibilityLabel("Symbol to edit")
        symbol.setAccessibilityLabel("SF Symbol name")
        weight.setAccessibilityLabel("Symbol weight")
        speed.setAccessibilityLabel("Reload animation speed")
        copyIcon.target = self
        copyIcon.action = #selector(copySymbol)
        play.target = self
        play.action = #selector(replay)
        let glass = Design.glass(preview, radius: 30)
        glass.fill(sample)
        NSLayoutConstraint.activate([
            sample.widthAnchor.constraint(equalToConstant: 60),
            sample.heightAnchor.constraint(equalToConstant: 60),
            symbol.widthAnchor.constraint(equalToConstant: 226),
            speed.widthAnchor.constraint(equalToConstant: 170),
            speedText.widthAnchor.constraint(equalToConstant: 56)
        ])
        resetDesign()
    }

    private func addDesignRows() {
        content.addArrangedSubview(sample)
        content.addArrangedSubview(Design.stack([slot, symbol]))
        content.addArrangedSubview(Design.stack([Design.label("Weight"), weight,
                                                 Design.label("Speed"), speed, speedText, play]))
        content.addArrangedSubview(Design.stack([copyIcon, button("Copy Weight", #selector(copyWeight)),
            button("Copy Speed", #selector(copySpeed)), button("Reset Preview", #selector(resetDesign))]))
        content.addArrangedSubview(Design.stack([button("Commands.swift", #selector(openSymbols)),
                                                button("Design.swift", #selector(openDesign))]))
        refreshPreview()
    }

    @objc private func resetDesign() {
        slot.selectItem(at: 0)
        symbol.stringValue = slots[0].2
        weight.selectItem(at: weights.firstIndex { $0.1 == Design.symbolWeight } ?? 2)
        speed.doubleValue = Design.Motion.reloadSpeed
        refreshPreview()
    }

    @objc private func adjust(_ sender: NSControl) {
        if sender === slot { symbol.stringValue = slots[slot.indexOfSelectedItem].2 }
        refreshPreview()
    }

    func controlTextDidChange(_ notification: Notification) { refreshPreview() }

    private var speedValue: String {
        String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), speed.doubleValue)
    }

    private func refreshPreview() {
        let name = symbol.stringValue
        let valid = name.wholeMatch(of: #/[A-Za-z0-9._-]{1,120}/#) != nil
        let image = valid ? NSImage(systemSymbolName: name, accessibilityDescription: name) : nil
        preview.image = image?.withSymbolConfiguration(.init(pointSize: 25, weight: weights[weight.indexOfSelectedItem].1))
        speedText.stringValue = speedValue + "×"
        copyIcon.isEnabled = image != nil
        play.isEnabled = image != nil && Design.allowsMotion
        feedback.stringValue = image == nil ? "Unknown SF Symbol. Try arrow.clockwise."
            : Design.allowsMotion ? "Preview only. Replace the matching declaration in Xcode, then press ⌘R."
            : "Reduce Motion is on. Animation preview is disabled."
    }

    @objc private func replay() {
        guard Design.allowsMotion, preview.image != nil else { return }
        preview.addSymbolEffect(.rotate.clockwise.byLayer, options: .nonRepeating.speed(speed.doubleValue))
    }

    @objc private func copySymbol() {
        guard preview.image != nil else { return }
        let key = slots[slot.indexOfSelectedItem].1
        copy("static let \(key) = \"\(symbol.stringValue)\"", "Replace \(key) inside OrbitIcons in Commands.swift.")
    }

    @objc private func copyWeight() {
        copy("static let symbolWeight: NSFont.Weight = .\(weights[weight.indexOfSelectedItem].0)",
             "Replace symbolWeight in Design.swift.")
    }

    @objc private func copySpeed() {
        copy("static let reloadSpeed = \(speedValue)", "Replace reloadSpeed inside Design.Motion in Design.swift.")
    }

    @objc private func openSymbols() { open("Orbit/Commands.swift") }
    @objc private func openDesign() { open("Orbit/Design.swift") }

    #if ORBIT_SCREENSHOTS
    func checkControls() -> Bool {
        for index in [1, 2, 3, 0] {
            pages.selectedSegment = index
            changePage()
            for i in entries.indices {
                topic.selectItem(at: i)
                updateTopic()
                guard code.stringValue == entries[i].value else { return false }
            }
            window?.contentView?.layoutSubtreeIfNeeded()
            guard bounds.contains(content.frame), content.frame.height > 0 else { return false }
        }
        symbol.stringValue = "invalid symbol"
        refreshPreview()
        guard !copyIcon.isEnabled && !play.isEnabled else { return false }
        for i in slots.indices {
            slot.selectItem(at: i)
            adjust(slot)
            guard copyIcon.isEnabled else { return false }
        }
        speed.doubleValue = 1.5
        adjust(speed)
        guard speedValue == "1.50" else { return false }
        resetDesign()
        replay()
        return copyIcon.isEnabled && speed.doubleValue == Design.Motion.reloadSpeed
    }
    #endif
}
