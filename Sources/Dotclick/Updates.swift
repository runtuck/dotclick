// Update check and one-click update UI, matching Desk Deck: an Updates window with the version,
// Check Now, "Update to X…" with What's new, and "Check for updates automatically (once a day)".
// The automatic check only tells you; nothing installs until you click Update.
import AppKit
import DotclickCore

final class UpdatesController: NSObject {
    static let day: TimeInterval = 86400
    static let retry: TimeInterval = 3600

    let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    let engine = UpdateEngine()
    /// Called when "update available" changes, so the menu and the panel can show it.
    var onChange: (() -> Void)?
    /// Called before installing, so a run can be stopped first.
    var willInstall: (() -> Void)?

    private var window: NSWindow?
    private let titleLabel = NSTextField(labelWithString: "")
    private let line = NSTextField(wrappingLabelWithString: "")
    private let spinner = NSProgressIndicator()
    private let checkButton = NSButton(title: "Check Now", target: nil, action: nil)
    private let updateButton = NSButton(title: "Update", target: nil, action: nil)
    private let notesButton = NSButton(title: "What's new", target: nil, action: nil)
    private let pageButton = NSButton(title: "Open Release Page", target: nil, action: nil)
    private let autoBox = NSButton(checkboxWithTitle: "Check for updates automatically (once a day)", target: nil, action: nil)
    private var timer: Timer?
    private(set) var checking = false
    private(set) var installing = false
    private var note = "" // result of the last install attempt

    private let d = UserDefaults.standard
    var auto: Bool { d.object(forKey: "updates.auto") as? Bool ?? true }
    var latest: String { d.string(forKey: "updates.latest") ?? "" }
    var lastError: String { d.string(forKey: "updates.error") ?? "" }
    var checked: Double { d.double(forKey: "updates.checked") }
    /// Only a real, installed Dotclick.app offers updates (not `swift run` or a loose binary).
    var updatable: Bool {
        Bundle.main.bundleIdentifier == UpdateConfig.bundleID && Bundle.main.bundleURL.pathExtension == "app"
    }
    var available: Bool { updatable && Version.isNewer(latest, than: current) }
    var pageURL: URL {
        if let s = d.string(forKey: "updates.url"), let u = URL(string: s), URLRules.isAllowedPage(u) { return u }
        return UpdateConfig.releasesPage
    }

    // MARK: Automatic checks

    func start() {
        // First automatic check a few seconds after launch, then the timer looks every hour.
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in self?.maybeCheck() }
        let t = Timer(timeInterval: 3600, repeats: true) { [weak self] _ in self?.maybeCheck() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    func maybeCheck() {
        guard auto, !checking, Date().timeIntervalSince1970 - checked >= Self.day else { return }
        check()
    }

    /// Asks GitHub now. A failure keeps the last good answer and says what went wrong; the daily
    /// check then tries again in an hour.
    func check() {
        guard !checking, !installing, updatable else { refresh(); return }
        checking = true
        refresh()
        Task { [engine] in
            let result: Result<Release, UpdateError>
            do { result = .success(try await engine.latest()) } catch {
                result = .failure(error as? UpdateError ?? .offline)
            }
            await MainActor.run {
                self.checking = false
                switch result {
                case .success(let r):
                    self.d.set(r.version, forKey: "updates.latest")
                    self.d.set(r.page.absoluteString, forKey: "updates.url")
                    self.d.removeObject(forKey: "updates.error")
                    self.d.set(Date().timeIntervalSince1970, forKey: "updates.checked")
                case .failure(let e):
                    self.d.set(e.message, forKey: "updates.error")
                    self.d.set(Date().timeIntervalSince1970 - Self.day + Self.retry, forKey: "updates.checked")
                }
                self.refresh()
                self.onChange?()
            }
        }
    }

    // MARK: Window

    @objc func showWindow() {
        if window == nil { buildWindow() }
        refresh()
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// Menu item and panel button: opens the Updates window and checks right away.
    @objc func checkNow() {
        showWindow()
        check()
    }

    private func buildWindow() {
        let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 420, height: 200),
                         styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "\(appName) Updates"
        w.isReleasedWhenClosed = false
        // An ordinary window on the current desktop: never over a full-screen app.
        w.collectionBehavior = WindowPolicy.settings
        titleLabel.font = .boldSystemFont(ofSize: 13)
        line.font = .systemFont(ofSize: 11)
        line.preferredMaxLayoutWidth = 380
        line.setAccessibilityRole(.staticText)
        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false
        for (b, sel) in [(checkButton, #selector(checkNow)), (updateButton, #selector(confirmUpdate)),
                         (notesButton, #selector(openPage)), (pageButton, #selector(openPage))] {
            b.target = self
            b.action = sel
            b.bezelStyle = .rounded
        }
        notesButton.bezelStyle = .inline
        updateButton.bezelColor = Brand.accent
        updateButton.keyEquivalent = "\r"
        updateButton.image = NSImage(systemSymbolName: "arrow.down.circle.fill", accessibilityDescription: nil)
        updateButton.imagePosition = .imageLeading
        checkButton.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: nil)
        checkButton.imagePosition = .imageLeading
        autoBox.target = self
        autoBox.action = #selector(autoChanged)
        autoBox.setAccessibilityLabel("Check for updates automatically, once a day")
        let privacy = NSTextField(wrappingLabelWithString: "Asks GitHub for the latest release. Nothing about you or this Mac is sent.")
        privacy.font = .systemFont(ofSize: 11)
        privacy.textColor = .secondaryLabelColor
        privacy.preferredMaxLayoutWidth = 380

        let top = NSStackView(views: [NSStackView(views: [titleLabel, line]), NSView(), spinner, checkButton])
        (top.views[0] as! NSStackView).orientation = .vertical
        (top.views[0] as! NSStackView).alignment = .leading
        (top.views[0] as! NSStackView).spacing = 2
        top.alignment = .firstBaseline
        let updateRow = NSStackView(views: [updateButton, notesButton, pageButton])
        let stack = NSStackView(views: [top, updateRow, autoBox, privacy])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 18, left: 20, bottom: 18, right: 20)
        top.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -40).isActive = true
        w.contentView = stack
        w.center()
        window = w
    }

    func refresh() {
        guard let window else { return }
        titleLabel.stringValue = "\(appName) \(current)"
        var text: String
        var color = NSColor.secondaryLabelColor
        if installing {
            text = "Updating\u{2026} \(appName) restarts when it's done."
        } else if !note.isEmpty {
            text = note
            color = .systemRed
        } else if available {
            text = "Version \(latest) is available."
            color = Brand.accentText
        } else if !lastError.isEmpty {
            text = lastError
        } else if checked <= 0 {
            text = auto ? "Not checked yet." : "Automatic checks are off."
        } else {
            text = "Up to date (checked \(Self.ago(checked)))."
        }
        if checking { text = "Checking\u{2026}" }
        line.stringValue = text
        line.textColor = color
        checking || installing ? spinner.startAnimation(nil) : spinner.stopAnimation(nil)
        checkButton.isEnabled = !checking && !installing
        updateButton.title = "Update to \(latest)\u{2026}"
        updateButton.isHidden = !available
        updateButton.isEnabled = !installing && !checking
        notesButton.isHidden = !available
        pageButton.isHidden = note.isEmpty
        autoBox.state = auto ? .on : .off
        window.setContentSize(window.contentView?.fittingSize ?? window.frame.size)
    }

    static func ago(_ t: Double) -> String {
        let s = max(0, Date().timeIntervalSince1970 - t)
        if s < 90 { return "just now" }
        if s < 5400 { return "\(Int(s / 60)) minutes ago" }
        if s < 2 * 86400 { return "\(Int(s / 3600)) hours ago" }
        return "\(Int(s / 86400)) days ago"
    }

    @objc func autoChanged() {
        d.set(autoBox.state == .on, forKey: "updates.auto")
        refresh()
        if auto { maybeCheck() }
    }

    @objc func openPage() {
        NSWorkspace.shared.open(pageURL)
    }

    // MARK: Install

    @objc func confirmUpdate() {
        guard available, !installing else { return }
        let alert = NSAlert()
        alert.messageText = "Update \(appName) to \(latest)?"
        alert.informativeText = "\(appName) downloads the new version from GitHub, checks it, replaces itself and restarts. It takes a few seconds. Afterwards, macOS needs you to switch \(appName) on again under Accessibility; \(appName) shows you how."
        alert.addButton(withTitle: "Update")
        alert.addButton(withTitle: "Cancel")
        guard let window else { return }
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self, response == .alertFirstButtonReturn else { return }
            self.install(expected: self.latest)
        }
    }

    /// Installs exactly the version the user confirmed; a newer release that appears meanwhile
    /// is left for the next check.
    func install(expected: String) {
        willInstall?()
        installing = true
        note = ""
        refresh()
        let currentApp = Bundle.main.bundleURL
        let currentVersion = current
        Task { [engine] in
            var failure: UpdateError?
            do {
                let release = try await engine.latest()
                guard release.version == expected else {
                    throw UpdateError.badResponse("a different version was published meanwhile. Check again.")
                }
                let newApp = try await engine.prepare(release, currentVersion: currentVersion, currentApp: currentApp)
                try UpdateEngine.install(newApp, over: currentApp)
                try? FileManager.default.removeItem(at: newApp.deletingLastPathComponent().deletingLastPathComponent())
            } catch {
                failure = error as? UpdateError ?? .failed(error.localizedDescription)
            }
            let outcome = failure
            await MainActor.run {
                if let failure = outcome {
                    self.installing = false
                    self.note = failure.message
                    self.refresh()
                } else {
                    self.d.set(currentVersion, forKey: "updates.updatedFrom")
                    self.relaunch(currentApp)
                }
            }
        }
    }

    /// Waits for this copy to quit, then opens the new one. The path is passed as an argument,
    /// never pasted into the shell command.
    private func relaunch(_ app: URL) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; /usr/bin/open \"$2\"",
                       "sh", String(ProcessInfo.processInfo.processIdentifier), app.path]
        do {
            try p.run()
            NSApp.terminate(nil)
        } catch {
            installing = false
            note = "Updated. Quit and reopen \(appName) to finish."
            refresh()
        }
    }

    // MARK: After an update

    /// Ad-hoc signed apps lose their Accessibility permission with every new build, because
    /// macOS ties it to the exact build. Explains the fix once, right after an update.
    /// Returns true when it handled the launch (so the usual permission prompt is skipped).
    func afterUpdateNotice() -> Bool {
        guard let from = d.string(forKey: "updates.updatedFrom") else { return false }
        d.removeObject(forKey: "updates.updatedFrom")
        d.set(current, forKey: "updates.latest")
        guard !AXIsProcessTrusted() else { return true }
        let alert = NSAlert()
        alert.messageText = "\(appName) is updated to \(current). Switch Accessibility on again."
        alert.informativeText = """
        \(Brand.accessibilityReason) macOS ties the Accessibility permission to each build of a free app like \(appName), so updating from \(from) switched it off.

        In System Settings \u{203A} Privacy & Security \u{203A} Accessibility, turn \(appName) off and on again. If it still says it needs Accessibility, select \(appName), click the minus button to remove it, then quit and reopen \(appName) and allow it.
        """
        alert.addButton(withTitle: "Open Accessibility Settings")
        alert.addButton(withTitle: "Later")
        NSApp.activate(ignoringOtherApps: true)
        alert.window.collectionBehavior = WindowPolicy.settings
        if alert.runModal() == .alertFirstButtonReturn {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        }
        return true
    }
}
