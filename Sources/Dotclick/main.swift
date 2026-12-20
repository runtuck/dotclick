// Dotclick: a floating auto clicker panel for macOS.
//
// Target "Cursor" clicks wherever the mouse is. Target "Dots" clicks numbered, draggable dots in
// order (1, 2, 3, ... then repeat), or each dot on its own timer with "Interval per dot".
// With "Keep cursor free" on, the cursor never moves: the element under a dot is pressed through
// Accessibility, or the click is sent straight to the app that owns the window. Off, the cursor
// jumps to the dot, clicks, and jumps back.
//
// Stop: the Stop button, Control+Option+S from any app, closing the panel, or moving the mouse
// into the top-left corner of a screen (failsafe).
//
// Privacy: the only network use is the update check (Updates.swift). Settings live in UserDefaults only.

import AppKit
import ApplicationServices
import Carbon.HIToolbox
import DotclickCore

let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Dotclick"

// MARK: - Target dot

final class DotView: NSView {
    var number: Int
    init(number: Int, size: CGFloat) {
        self.number = number
        super.init(frame: NSRect(x: 0, y: 0, width: size, height: size))
        setAccessibilityElement(true)
        setAccessibilityRole(.image)
        setAccessibilityLabel("Click target dot \(number)")
    }
    required init?(coder: NSCoder) { fatalError() }

    override var mouseDownCanMoveWindow: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let r = bounds.insetBy(dx: 2, dy: 2)
        let circle = NSBezierPath(ovalIn: r)
        Brand.accent.withAlphaComponent(0.85).setFill()
        circle.fill()
        NSColor.white.setStroke()
        circle.lineWidth = 2
        circle.stroke()
        // Centre crosshair so it is obvious exactly where the click lands.
        let c = NSPoint(x: bounds.midX, y: bounds.midY)
        let cross = NSBezierPath()
        cross.move(to: NSPoint(x: c.x - 3, y: c.y)); cross.line(to: NSPoint(x: c.x + 3, y: c.y))
        cross.move(to: NSPoint(x: c.x, y: c.y - 3)); cross.line(to: NSPoint(x: c.x, y: c.y + 3))
        cross.lineWidth = 1
        cross.stroke()
        let label = "\(number)" as NSString
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.boldSystemFont(ofSize: 10), .foregroundColor: NSColor.white,
        ]
        let s = label.size(withAttributes: attrs)
        label.draw(at: NSPoint(x: bounds.midX - s.width / 2, y: bounds.maxY - s.height - 3), withAttributes: attrs)
    }
}

let dotSize: CGFloat = 34

func makeDotWindow(number: Int, origin: NSPoint) -> NSPanel {
    let w = NSPanel(contentRect: NSRect(origin: origin, size: NSSize(width: dotSize, height: dotSize)),
                    styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    w.contentView = DotView(number: number, size: dotSize)
    w.level = .statusBar
    w.isOpaque = false
    w.backgroundColor = .clear
    w.hasShadow = true
    w.isMovableByWindowBackground = true
    w.hidesOnDeactivate = false
    w.isReleasedWhenClosed = false
    w.collectionBehavior = WindowPolicy.floating(overFullScreen: UserDefaults.standard.bool(forKey: WindowPolicy.overFullScreenKey))
    return w
}

// MARK: - Control panel

// Esc would close a normal panel; ignore it so a stray keypress cannot hide the app.
final class ControlPanel: NSPanel {
    override func cancelOperation(_ sender: Any?) {}
}

// MARK: - Duration input (H / M / S / ms boxes)

final class DurationInput {
    let fields: [NSTextField]
    let view: NSStackView
    let key: String
    let name: String

    init(key: String, name: String, defaults: [String]) {
        self.key = key
        self.name = name
        let saved = UserDefaults.standard.stringArray(forKey: key)
        let values = saved?.count == 4 ? saved! : defaults
        fields = values.map { NSTextField(string: String($0.prefix(32))) }
        var views: [NSView] = []
        let spoken = ["hours", "minutes", "seconds", "milliseconds"]
        for (i, (label, f)) in zip(Duration.unitNames, fields).enumerated() {
            f.widthAnchor.constraint(equalToConstant: label == "ms" ? 44 : 34).isActive = true
            f.alignment = .right
            f.setAccessibilityLabel("\(name) \(spoken[i])")
            f.placeholderString = "0"
            let l = NSTextField(labelWithString: label)
            l.textColor = .secondaryLabelColor
            l.setAccessibilityElement(false)
            views += [l, f]
        }
        view = NSStackView(views: views)
        view.spacing = 4
    }

    func parse() -> Result<Double, InputError> { Duration.parse(fields.map(\.stringValue), name: name) }
    func save() { UserDefaults.standard.set(fields.map(\.stringValue), forKey: key) }
    func setEnabled(_ on: Bool) { fields.forEach { $0.isEnabled = on } }
}

// MARK: - Controller

final class Controller: NSObject, NSApplicationDelegate, NSWindowDelegate, NSTextFieldDelegate {
    var panel: NSPanel!
    let interval = DurationInput(key: "intervalHMS", name: "Interval", defaults: ["0", "0", "0", "100"])
    let delay = DurationInput(key: "delayHMS", name: "Delay", defaults: ["0", "0", "3", "0"])
    let countField = NSTextField(string: "0")
    let typePopup = NSPopUpButton()
    let targetPopup = NSPopUpButton()
    let addDotButton = NSButton(title: "Add Dot", target: nil, action: nil)
    let removeDotButton = NSButton(title: "Remove Dot", target: nil, action: nil)
    let toggleButton = NSButton(title: "Start", target: nil, action: nil)
    let status = NSTextField(wrappingLabelWithString: "Ready")
    // Shown only after the user tries to click without Accessibility: reason + settings button.
    let accessNote = NSTextField(wrappingLabelWithString: Brand.accessibilityReason)
    let accessButton = NSButton(title: "Open Accessibility Settings\u{2026}", target: nil, action: nil)
    var accessRow: NSView!
    let freeCursorBox = NSButton(checkboxWithTitle: "Keep cursor free", target: nil, action: nil)
    let fullScreenBox = NSButton(checkboxWithTitle: "Show panel and dots over full-screen apps", target: nil, action: nil)
    let perDotBox = NSButton(checkboxWithTitle: "Interval per dot", target: nil, action: nil)
    let chromeBox = NSButton(checkboxWithTitle: "Chrome page clicks (advanced)", target: nil, action: nil)
    let chromeWarning = NSTextField(wrappingLabelWithString:
        "Needs Chrome's \u{201C}Allow JavaScript from Apple Events\u{201D}, which lets apps you allow run code in all your tabs. See README.")
    let dotIntervalStack = NSStackView()
    var intervalRow: NSStackView!
    var dotButtonsRow: NSStackView!
    var freeCursorRow: NSStackView!
    var perDotRow: NSStackView!
    var chromeRow: NSStackView!
    var mainStack: NSStackView!

    var dots: [NSPanel] = []
    var dotIntervals: [DurationInput] = [] // one per dot, used when "Interval per dot" is on
    var nextDot = 0
    var timers: [Timer] = []
    var runID = 0 // bumped on every start/stop so a finished run cannot schedule more timers
    var countdown: Timer?
    var failsafe: Timer?
    var trustPoll: Timer?
    var clicks = 0
    var chromeScripts: [Int: NSAppleScript] = [:] // dot index -> compiled page click, for this run
    var manualAXSet: Set<pid_t> = []
    var hotKeyOK = true
    let updates = UpdatesController()
    let updateMenuItem = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    let updateLink = NSButton(title: "", target: nil, action: nil)

    var dotsMode: Bool { targetPopup.indexOfSelectedItem == 1 }
    var perDot: Bool { dotsMode && perDotBox.state == .on }
    var freeCursor: Bool { freeCursorBox.state == .on }
    var starting = false // true while Chrome page clicks are being prepared
    var running: Bool { !timers.isEmpty || countdown != nil || starting }

    func applicationDidFinishLaunching(_ n: Notification) {
        buildMenu()
        buildPanel()
        loadDots()
        if dotsMode && dots.isEmpty { addFirstDot(moment: .launch) }
        updateTargetUI()
        #if DEBUG
        if Snapshot.requested { Snapshot.runIfRequested(self); return }
        #endif
        registerHotKey()
        updates.onChange = { [weak self] in self?.updateUpdateUI() }
        updates.willInstall = { [weak self] in
            guard let self, self.running else { return }
            self.stop("Stopped: updating")
        }
        // No permission prompt at launch: the panel opens ready to use, and Accessibility is
        // asked for in context, the first time the user presses Start.
        updates.onAccessibilityOff = { [weak self] message in
            guard let self, !AXIsProcessTrusted() else { return }
            self.accessRow.isHidden = false
            self.setStatus(message, .warning)
            self.watchAccessibility()
        }
        _ = updates.afterUpdateNotice()
        if !AXIsProcessTrusted() && accessRow.isHidden {
            setStatus("Ready. Press Start to begin clicking.", .info)
        }
        updates.start()
        updateUpdateUI()
        watchFullScreen()
        updateFullScreenVisibility()
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged),
                                               name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    // Hiding the app (Cmd+H) would leave clicking running with no visible UI.
    func applicationWillHide(_ n: Notification) {
        if running { stop("Stopped: app hidden") }
    }

    func applicationWillTerminate(_ n: Notification) {
        if running { stop("Stopped") }
        saveDots()
    }

    // Clicking the Dock icon brings the panel (and dots) back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showPanel()
        return false
    }

    @objc func showPanel() {
        panel.orderFrontRegardless()
        updateTargetUI()
    }

    // MARK: Menus

    func buildMenu() {
        let main = NSMenu()

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "About \(appName)", action: #selector(showAbout), keyEquivalent: "").target = self
        appMenu.addItem(withTitle: "Check for Updates\u{2026}", action: #selector(UpdatesController.checkNow), keyEquivalent: "").target = updates
        updateMenuItem.target = updates
        updateMenuItem.action = #selector(UpdatesController.showWindow)
        updateMenuItem.isHidden = true
        appMenu.addItem(updateMenuItem)
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Hide \(appName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let others = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        others.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit \(appName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(submenuItem(appName, appMenu))

        // Without an Edit menu, Cut/Copy/Paste/Select All do not work in the text boxes.
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        main.addItem(submenuItem("Edit", edit))

        let clicking = NSMenu(title: "Clicking")
        clicking.addItem(withTitle: "Start or Stop", action: #selector(toggle), keyEquivalent: "").target = self
        clicking.addItem(.separator())
        clicking.addItem(withTitle: "Add Dot", action: #selector(addDot), keyEquivalent: "").target = self
        clicking.addItem(withTitle: "Remove Dot", action: #selector(removeDot), keyEquivalent: "").target = self
        main.addItem(submenuItem("Clicking", clicking))

        let window = NSMenu(title: "Window")
        window.addItem(withTitle: "Show Panel", action: #selector(showPanel), keyEquivalent: "0").target = self
        window.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        main.addItem(submenuItem("Window", window))
        NSApp.windowsMenu = window

        NSApp.mainMenu = main
    }

    func submenuItem(_ title: String, _ menu: NSMenu) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        menu.title = title
        item.submenu = menu
        return item
    }

    @objc func showAbout() {
        let credits = NSAttributedString(
            string: "A free, open source auto clicker for Mac.\nNo accounts, no tracking. Its only network use is the update check.\nMIT License.",
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
        let before = Set(NSApp.windows.map(ObjectIdentifier.init))
        NSApp.orderFrontStandardAboutPanel(options: [.credits: credits])
        // Keep About on the normal desktop, never over a full-screen app.
        for w in NSApp.windows where !before.contains(ObjectIdentifier(w)) || String(describing: type(of: w)).contains("About") {
            w.collectionBehavior = WindowPolicy.settings
        }
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(addDot): return dotsMode && !running
        case #selector(removeDot): return dotsMode && !running && !dots.isEmpty
        default: return true
        }
    }

    // Shows "Update Available" in the app menu and a small button in the panel.
    func updateUpdateUI() {
        let on = updates.available
        updateMenuItem.isHidden = !on
        updateLink.title = on ? "Update available: \(updates.latest)" : "Check for Updates\u{2026}"
        updateLink.contentTintColor = on ? Brand.accentText : nil
        updateLink.image = NSImage(systemSymbolName: on ? "arrow.down.circle.fill" : "arrow.triangle.2.circlepath",
                                   accessibilityDescription: nil)
        if !on { updateLink.setAccessibilityLabel("Check for updates. Opens the Updates window") }
        if on {
            updateMenuItem.attributedTitle = NSAttributedString(string: "Update Available: \(updates.latest)\u{2026}",
                attributes: [.font: NSFontManager.shared.convert(NSFont.menuFont(ofSize: 0), toHaveTrait: .boldFontMask)])
            updateLink.title = "Update available: \(updates.latest)"
            updateLink.setAccessibilityLabel("Update available, version \(updates.latest). Opens the Updates window")
        }
        fitPanel()
    }

    // MARK: Hotkey and permission

    // System-wide hotkey via Carbon: works in any app and needs no extra permission.
    func registerHotKey() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let me = Unmanaged.passUnretained(self).toOpaque()
        let installed = InstallEventHandler(GetApplicationEventTarget(), { _, _, data in
            guard let data else { return noErr }
            let c = Unmanaged<Controller>.fromOpaque(data).takeUnretainedValue()
            DispatchQueue.main.async { c.toggle() }
            return noErr
        }, 1, &spec, me, nil)
        var ref: EventHotKeyRef?
        let id = EventHotKeyID(signature: OSType(0x44434C4B), id: 1) // 'DCLK'
        let registered = RegisterEventHotKey(UInt32(kVK_ANSI_S), UInt32(controlKey | optionKey), id,
                                             GetApplicationEventTarget(), 0, &ref)
        hotKeyOK = installed == noErr && registered == noErr
        toggleButton.title = startTitle(running: false)
        if !hotKeyOK {
            setStatus("\u{2303}\u{2325}S is taken by another app. Use the Start button.", .warning)
        }
    }

    func startTitle(running: Bool) -> String {
        let word = running ? "Stop" : "Start"
        return hotKeyOK ? "\(word)  \u{2303}\u{2325}S" : word
    }

    /// Called when an action needs Accessibility and it isn't on: explains why in the panel,
    /// shows the system prompt once (which also lists Dotclick in Settings), then watches for the
    /// switch so no relaunch is needed. Returns true when Accessibility is already on.
    @discardableResult
    func needAccessibility(_ moment: AccessPolicy.Moment = .start) -> Bool {
        let trusted = AXIsProcessTrusted()
        guard AccessPolicy.shouldAsk(at: moment, trusted: trusted) else { accessRow.isHidden = true; return trusted }
        accessRow.isHidden = false
        setStatus("Turn on Dotclick in Privacy & Security \u{203A} Accessibility, then press Start again.", .warning)
        if AccessPolicy.shouldShowSystemPrompt(at: moment, trusted: trusted,
                                               askedBefore: UserDefaults.standard.bool(forKey: "askedAccessibility")) {
            UserDefaults.standard.set(true, forKey: "askedAccessibility")
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        }
        watchAccessibility()
        return false
    }

    @objc func openAccessibilitySettings() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: false] as CFDictionary)
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        watchAccessibility()
    }

    func watchAccessibility() {
        trustPoll?.invalidate()
        let until = Date().addingTimeInterval(600) // stop looking after 10 minutes; asking again restarts it
        trustPoll = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] t in
            guard let self else { t.invalidate(); return }
            if Date() > until { t.invalidate(); self.trustPoll = nil; return }
            guard AXIsProcessTrusted() else { return }
            t.invalidate()
            self.trustPoll = nil
            self.accessRow.isHidden = true
            if !self.running { self.setStatus("Accessibility is on. Ready.", .info) }
        }
    }

    // MARK: Status line

    enum StatusKind { case info, warning, error }

    func setStatus(_ text: String, _ kind: StatusKind) {
        status.stringValue = text
        switch kind {
        case .info: status.textColor = .secondaryLabelColor
        case .warning: status.textColor = .systemOrange
        case .error: status.textColor = .systemRed
        }
        status.setAccessibilityLabel(text)
        if kind != .info {
            NSAccessibility.post(element: status, notification: .announcementRequested,
                                 userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.high.rawValue])
        }
        fitPanel()
    }

    // MARK: Panel layout

    func row(_ label: String, _ views: NSView...) -> NSStackView {
        let l = NSTextField(labelWithString: label)
        l.widthAnchor.constraint(equalToConstant: 56).isActive = true
        l.setAccessibilityElement(false)
        let r = NSStackView(views: [l] + views)
        r.spacing = 6
        return r
    }

    func buildPanel() {
        panel = ControlPanel(
            contentRect: NSRect(x: 0, y: 0, width: 270, height: 240),
            styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel, .hudWindow],
            backing: .buffered, defer: false)
        panel.title = appName
        panel.isReleasedWhenClosed = false
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.collectionBehavior = WindowPolicy.floating(overFullScreen: UserDefaults.standard.bool(forKey: WindowPolicy.overFullScreenKey))
        panel.isMovableByWindowBackground = true
        panel.delegate = self
        panel.setFrameAutosaveName("ControlPanel")

        let d = UserDefaults.standard
        countField.stringValue = String((d.string(forKey: "count") ?? "0").prefix(32))
        countField.widthAnchor.constraint(equalToConstant: 80).isActive = true
        countField.alignment = .right
        countField.placeholderString = "0"
        countField.setAccessibilityLabel("Number of clicks, 0 for unlimited")
        typePopup.addItems(withTitles: ["Left", "Right", "Double"])
        typePopup.selectItem(at: min(max(d.integer(forKey: "clickType"), 0), 2))
        typePopup.setAccessibilityLabel("Click type")
        typePopup.target = self
        typePopup.action = #selector(typeChanged)
        targetPopup.addItems(withTitles: ["Cursor", "Dots"])
        targetPopup.selectItem(at: min(max(d.integer(forKey: "target"), 0), 1))
        targetPopup.setAccessibilityLabel("Click target")
        targetPopup.target = self
        targetPopup.action = #selector(targetChanged)

        fullScreenBox.state = d.bool(forKey: WindowPolicy.overFullScreenKey) ? .on : .off
        fullScreenBox.target = self
        fullScreenBox.action = #selector(fullScreenChanged)
        fullScreenBox.controlSize = .small
        fullScreenBox.font = .systemFont(ofSize: 11)
        fullScreenBox.setAccessibilityLabel("Show panel and dots over full-screen apps")
        fullScreenBox.toolTip = "Off: nothing of Dotclick's covers a full-screen app; clicking still works there. On: for clicking inside full-screen games."
        freeCursorBox.state = (d.object(forKey: "freeCursor") as? Bool ?? true) ? .on : .off
        freeCursorBox.target = self
        freeCursorBox.action = #selector(freeCursorChanged)
        perDotBox.state = d.bool(forKey: "perDot") ? .on : .off
        perDotBox.target = self
        perDotBox.action = #selector(perDotChanged)
        chromeBox.state = d.bool(forKey: "chromePageClicks") ? .on : .off
        chromeBox.target = self
        chromeBox.action = #selector(chromeChanged)
        chromeWarning.font = .systemFont(ofSize: 10)
        chromeWarning.textColor = .systemOrange
        chromeWarning.preferredMaxLayoutWidth = 220
        dotIntervalStack.orientation = .vertical
        dotIntervalStack.alignment = .leading
        dotIntervalStack.spacing = 6

        for (b, sel) in [(addDotButton, #selector(addDot)), (removeDotButton, #selector(removeDot))] {
            b.target = self
            b.action = sel
            b.bezelStyle = .rounded
            b.controlSize = .small
            b.imagePosition = .imageLeading
        }
        addDotButton.image = NSImage(systemSymbolName: "plus.circle", accessibilityDescription: nil)
        removeDotButton.image = NSImage(systemSymbolName: "minus.circle", accessibilityDescription: nil)

        toggleButton.target = self
        toggleButton.action = #selector(toggle)
        toggleButton.bezelStyle = .rounded
        toggleButton.keyEquivalent = "\r"
        toggleButton.bezelColor = Brand.accent
        toggleButton.imagePosition = .imageLeading
        toggleButton.image = NSImage(systemSymbolName: "play.fill", accessibilityDescription: nil)
        toggleButton.setAccessibilityLabel("Start or stop clicking. Shortcut Control Option S")

        status.font = .systemFont(ofSize: 11)
        status.textColor = .secondaryLabelColor
        status.preferredMaxLayoutWidth = 240
        status.setAccessibilityRole(.staticText)

        for f in interval.fields + delay.fields + [countField] { f.delegate = self }

        updateLink.bezelStyle = .inline
        updateLink.controlSize = .small
        updateLink.target = updates
        updateLink.action = #selector(UpdatesController.checkNow)
        updateLink.title = "Check for Updates\u{2026}"
        updateLink.imagePosition = .imageLeading
        updateLink.image = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: nil)
        updateLink.setAccessibilityLabel("Check for updates. Opens the Updates window")

        accessNote.font = .systemFont(ofSize: 11)
        accessNote.textColor = .labelColor
        accessNote.preferredMaxLayoutWidth = 240
        accessButton.bezelStyle = .rounded
        accessButton.controlSize = .small
        accessButton.image = NSImage(systemSymbolName: "lock.open", accessibilityDescription: nil)
        accessButton.imagePosition = .imageLeading
        accessButton.target = self
        accessButton.action = #selector(openAccessibilitySettings)
        let accessStack = NSStackView(views: [accessNote, accessButton])
        accessStack.orientation = .vertical
        accessStack.alignment = .leading
        accessStack.spacing = 4
        accessRow = accessStack
        accessRow.isHidden = true

        let clicksHint = NSTextField(labelWithString: "0 = until stopped")
        clicksHint.textColor = .secondaryLabelColor
        clicksHint.font = .systemFont(ofSize: 11)
        clicksHint.setAccessibilityElement(false)

        intervalRow = row("Interval", interval.view)
        dotButtonsRow = row("", addDotButton, removeDotButton)
        freeCursorRow = row("", freeCursorBox)
        perDotRow = row("", perDotBox)
        let chromeStack = NSStackView(views: [chromeBox, chromeWarning])
        chromeStack.orientation = .vertical
        chromeStack.alignment = .leading
        chromeStack.spacing = 2
        chromeRow = row("", chromeStack)
        let stack = NSStackView(views: [
            intervalRow,
            row("Delay", delay.view),
            row("Clicks", countField, clicksHint),
            row("Type", typePopup),
            row("Target", targetPopup),
            dotButtonsRow,
            freeCursorRow,
            chromeRow,
            perDotRow,
            dotIntervalStack,
            toggleButton,
            status,
            accessRow,
            fullScreenBox,
            updateLink,
        ])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 8
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 12, bottom: 12, right: 12)
        stack.setCustomSpacing(12, after: dotIntervalStack)
        panel.contentView = stack
        mainStack = stack
        // Start spans the panel so it is easy to hit.
        toggleButton.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -24).isActive = true
        toggleButton.controlSize = .large
        panel.setContentSize(stack.fittingSize)

        if !panel.setFrameUsingName("ControlPanel"), let screen = NSScreen.main?.visibleFrame {
            panel.setFrameTopLeftPoint(NSPoint(x: screen.maxX - panel.frame.width - 20, y: screen.maxY - 20))
        }
        keepPanelOnScreen()
        panel.orderFrontRegardless()
    }

    // Resizes the panel to its content, keeping the top-left corner where it is.
    func fitPanel() {
        guard let stack = mainStack, let panel else { return }
        let top = panel.frame.maxY
        panel.setContentSize(stack.fittingSize)
        panel.setFrameTopLeftPoint(NSPoint(x: panel.frame.minX, y: top))
    }

    func keepPanelOnScreen() {
        let origin = ScreenMath.clamp(origin: panel.frame.origin, size: panel.frame.size,
                                      screens: NSScreen.screens.map(\.visibleFrame))
        panel.setFrameOrigin(origin)
    }

    // MARK: Settings changes

    // MARK: Full-screen apps

    /// True while the panel is hidden because another app is full screen on its display.
    var hiddenForFullScreen = false
    var lastFullScreenScreen: CGRect?

    /// The AppKit frame of the screen showing the frontmost app's full-screen window, or nil.
    /// Asks Accessibility (which Dotclick already needs to click); without it, nothing is hidden.
    func fullScreenScreenFrame() -> CGRect? {
        guard AXIsProcessTrusted(), let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != getpid() else { return nil }
        let app = AXUIElementCreateApplication(front.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.25)
        var ref: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedWindowAttribute as CFString, &ref) == .success, let ref,
              CFGetTypeID(ref) == AXUIElementGetTypeID() else { return nil }
        let win = ref as! AXUIElement
        AXUIElementSetMessagingTimeout(win, 0.25)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(win, "AXFullScreen" as CFString, &value) == .success,
              (value as? Bool) == true else { return nil }
        // Which display: the window's top-left corner (AX uses top-left origin coordinates).
        var posRef: CFTypeRef?
        var pos = CGPoint.zero
        guard AXUIElementCopyAttributeValue(win, kAXPositionAttribute as CFString, &posRef) == .success, let posRef,
              CFGetTypeID(posRef) == AXValueGetTypeID(), AXValueGetValue(posRef as! AXValue, .cgPoint, &pos)
        else { return nil } // unknown display: hide nothing rather than the wrong windows
        return WindowPolicy.screen(forAXTopLeft: pos, primaryHeight: NSScreen.screens.first?.frame.height ?? 0,
                                   screens: NSScreen.screens.map(\.frame))
    }

    /// Hides the panel and dots that sit on a display where another app is full screen (unless
    /// the user opted in), and shows them again afterwards. Clicking keeps running either way.
    @objc func updateFullScreenVisibility() {
        guard let panel else { return }
        let front = NSWorkspace.shared.frontmostApplication
        let windows: [NSWindow] = [panel] + dots
        lastFullScreenScreen = fullScreenScreenFrame()
        let hide = WindowPolicy.hidden(windows: windows.map(\.frame), fullScreenScreen: lastFullScreenScreen,
                                       overFullScreen: fullScreenBox.state == .on,
                                       frontAppIsUs: front?.processIdentifier == getpid())
        for (w, h) in zip(windows, hide) { applyHidden(h, to: w) }
        hiddenForFullScreen = panel.alphaValue == 0
    }

    func applyHidden(_ hide: Bool, to w: NSWindow) {
        let isDot = dots.contains(where: { $0 === w })
        w.alphaValue = hide ? 0 : 1
        w.ignoresMouseEvents = hide || (isDot && running)
    }

    func watchFullScreen() {
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didActivateApplicationNotification, NSWorkspace.activeSpaceDidChangeNotification] {
            nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                self?.updateFullScreenVisibility()
                // The full-screen animation finishes a moment later; look again.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self?.updateFullScreenVisibility() }
            }
        }
    }

    // Applies the full-screen choice to the panel and every dot right away.
    @objc func fullScreenChanged() {
        let on = fullScreenBox.state == .on
        UserDefaults.standard.set(on, forKey: WindowPolicy.overFullScreenKey)
        guard let panel else { return }
        let behavior = WindowPolicy.floating(overFullScreen: on)
        let wasKey = panel.isKeyWindow
        for w in [panel] + dots {
            w.collectionBehavior = behavior
            if w.isVisible { w.orderOut(nil); w.orderFrontRegardless() }
        }
        if wasKey { panel.makeKey() }
        updateFullScreenVisibility()
        fitPanel()
    }

    @objc func typeChanged() { UserDefaults.standard.set(typePopup.indexOfSelectedItem, forKey: "clickType") }

    @objc func targetChanged() {
        UserDefaults.standard.set(targetPopup.indexOfSelectedItem, forKey: "target")
        if dotsMode && dots.isEmpty { addFirstDot(moment: .addFirstBackgroundDot) }
        updateTargetUI()
    }

    @objc func freeCursorChanged() {
        UserDefaults.standard.set(freeCursor, forKey: "freeCursor")
        updateTargetUI()
    }

    @objc func perDotChanged() {
        UserDefaults.standard.set(perDotBox.state == .on, forKey: "perDot")
        updateTargetUI()
    }

    @objc func chromeChanged() {
        UserDefaults.standard.set(chromeBox.state == .on, forKey: "chromePageClicks")
        updateTargetUI()
    }

    // Editing a box clears its error highlight.
    func controlTextDidChange(_ n: Notification) {
        (n.object as? NSTextField)?.textColor = .controlTextColor
    }

    // Shows one H/M/S/ms row per dot (or the single Interval row) and resizes the panel to fit.
    func refreshIntervalRows() {
        dotIntervalStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if perDot {
            for (i, input) in dotIntervals.enumerated() { dotIntervalStack.addArrangedSubview(row("Dot \(i + 1)", input.view)) }
        }
        dotIntervalStack.isHidden = !perDot
        intervalRow.isHidden = perDot
        fitPanel()
    }

    func updateTargetUI() {
        let editable = !running
        dotButtonsRow.isHidden = !dotsMode
        freeCursorRow.isHidden = !dotsMode
        perDotRow.isHidden = !dotsMode
        chromeRow.isHidden = !(dotsMode && freeCursor)
        chromeWarning.isHidden = chromeBox.state != .on
        freeCursorBox.isEnabled = editable
        perDotBox.isEnabled = editable
        chromeBox.isEnabled = editable
        dotIntervals.forEach { $0.setEnabled(editable) }
        addDotButton.isEnabled = dotsMode && editable
        removeDotButton.isEnabled = dotsMode && editable && !dots.isEmpty
        let visible = dotsMode && panel.isVisible
        // Only order in dots that are not shown yet: re-ordering would pull them onto the
        // current Space (a full-screen app's) when the full-screen option is off.
        dots.forEach { visible ? ($0.isVisible ? () : $0.orderFrontRegardless()) : $0.orderOut(nil) }
        refreshIntervalRows()
    }

    // MARK: Dots

    /// The first dot. Asks for Accessibility only when the user did this (never at launch).
    func addFirstDot(moment: AccessPolicy.Moment) {
        placeNewDot()
        if freeCursor && !AXIsProcessTrusted() && AccessPolicy.shouldAsk(at: moment, trusted: false) {
            needAccessibility(moment)
        }
    }

    /// Add Dot button and menu item: a user action, so it may ask for Accessibility.
    @objc func addDot() {
        guard dotsMode, !running else { return }
        if dots.isEmpty { addFirstDot(moment: .addFirstBackgroundDot) } else { placeNewDot() }
    }

    func placeNewDot() {
        guard dotsMode, !running else { return }
        // New dots appear near the centre of the screen, staggered so they do not stack.
        let screen = NSScreen.main?.visibleFrame ?? .zero
        let offset = CGFloat(dots.count % 8) * 40
        placeDot(at: NSPoint(x: screen.midX - dotSize / 2 + offset, y: screen.midY - dotSize / 2 - offset))
        saveDots()
        updateTargetUI()
    }

    func placeDot(at origin: NSPoint) {
        let safe = ScreenMath.clamp(origin: origin, size: CGSize(width: dotSize, height: dotSize),
                                    screens: NSScreen.screens.map(\.visibleFrame))
        let w = makeDotWindow(number: dots.count + 1, origin: safe)
        w.delegate = self
        dots.append(w)
        // New dots start from the shared interval unless they have a saved one.
        dotIntervals.append(DurationInput(key: "dotIntervalHMS.\(dots.count - 1)", name: "Dot \(dots.count)",
                                          defaults: interval.fields.map(\.stringValue)))
        dotIntervals.last?.fields.forEach { $0.delegate = self }
        // Added while another app is full screen on this dot's display: hide it there too.
        let hide = WindowPolicy.hidden(windows: [w.frame], fullScreenScreen: lastFullScreenScreen,
                                       overFullScreen: fullScreenBox.state == .on, frontAppIsUs: false)
        if hide.first == true { applyHidden(true, to: w) }
        if dotsMode && panel.isVisible { w.orderFrontRegardless() }
    }

    @objc func removeDot() {
        guard !running, let dot = dots.popLast() else { return }
        dot.orderOut(nil)
        dot.delegate = nil
        if let last = dotIntervals.popLast() { UserDefaults.standard.removeObject(forKey: last.key) }
        saveDots()
        updateTargetUI()
    }

    func saveDots() {
        let list = dots.map { [Double($0.frame.origin.x), Double($0.frame.origin.y)] }
        UserDefaults.standard.set(list, forKey: "dots")
    }

    func loadDots() {
        let list = UserDefaults.standard.array(forKey: "dots") as? [[Double]] ?? []
        for p in list.prefix(50) where p.count == 2 && p.allSatisfy({ $0.isFinite && abs($0) < 1_000_000 }) {
            placeDot(at: NSPoint(x: p[0], y: p[1]))
        }
    }

    // A display was unplugged or rearranged: pull dots and the panel back onto a screen.
    @objc func screensChanged() {
        let screens = NSScreen.screens.map(\.visibleFrame)
        for dot in dots {
            dot.setFrameOrigin(ScreenMath.clamp(origin: dot.frame.origin, size: dot.frame.size, screens: screens))
        }
        keepPanelOnScreen()
        saveDots()
        if running && dotsMode { stop("Stopped: displays changed") }
    }

    var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    // Dot centre in CoreGraphics global coordinates.
    func clickPoint(of dot: NSWindow) -> CGPoint {
        ScreenMath.appKitToCG(CGPoint(x: dot.frame.midX, y: dot.frame.midY), primaryHeight: primaryHeight)
    }

    func windowDidMove(_ n: Notification) {
        if let w = n.object as? NSPanel, dots.contains(w) { saveDots() }
    }

    // MARK: Run

    @objc func toggle() {
        running ? stop("Stopped") : start()
    }

    // Reads every box. Highlights the first bad one and returns nil if anything is wrong.
    struct Plan { var interval: Double; var dotIntervals: [Double]; var delay: Double; var limit: Int }

    func readInputs() -> Plan? {
        func fail(_ e: InputError, _ fields: [NSTextField]) -> Plan? {
            let bad = e.index.map { [fields[$0]] } ?? fields
            bad.forEach { $0.textColor = .systemRed }
            setStatus(e.message, .error)
            panel.makeFirstResponder(bad.first)
            return nil
        }
        var intervalSeconds = 0.0, perDotSeconds: [Double] = []
        if perDot {
            for input in dotIntervals {
                switch input.parse() {
                case .success(let s): perDotSeconds.append(s)
                case .failure(let e): return fail(e, input.fields)
                }
            }
        } else {
            switch interval.parse() {
            case .success(let s): intervalSeconds = s
            case .failure(let e): return fail(e, interval.fields)
            }
        }
        let delaySeconds: Double
        switch delay.parse() {
        case .success(let s): delaySeconds = s
        case .failure(let e): return fail(e, delay.fields)
        }
        let limit: Int
        switch Count.parse(countField.stringValue) {
        case .success(let n): limit = n
        case .failure(let e): return fail(e, [countField])
        }
        return Plan(interval: intervalSeconds, dotIntervals: perDotSeconds, delay: delaySeconds, limit: limit)
    }

    func start() {
        guard !running else { return }
        // Starting (e.g. from the hotkey) always brings the panel back. Inside a full-screen app
        // with the full-screen option off it stays on the normal desktop; ⌃⌥S and the top-left
        // corner still stop the run there.
        if NSApp.isHidden { NSApp.unhide(nil) }
        if !panel.isVisible { showPanel() }
        guard let plan = readInputs() else { return }
        // Without Accessibility, macOS silently drops synthetic clicks.
        guard needAccessibility() else { return }
        if dotsMode && dots.isEmpty {
            setStatus("Add a dot first", .error)
            return
        }
        if ScreenMath.isInFailsafeCorner(NSEvent.mouseLocation, screens: NSScreen.screens.map(\.frame)) {
            setStatus("Move the mouse out of the top-left corner first", .error)
            return
        }
        clicks = 0
        nextDot = 0
        interval.save()
        delay.save()
        dotIntervals.forEach { $0.save() }
        UserDefaults.standard.set(countField.stringValue, forKey: "count")
        startFailsafe()
        if plan.delay == 0 {
            beginClicking(plan)
            setRunningUI(running)
            return
        }
        // Count down against a fixed end time so long delays stay accurate.
        let end = Date().addingTimeInterval(plan.delay)
        setStatus("Starting in \(Duration.formatRemaining(plan.delay))", .info)
        let t = Timer(timeInterval: 0.25, repeats: true) { [weak self] t in
            guard let self else { return }
            let remaining = end.timeIntervalSinceNow
            if remaining > 0 {
                self.status.stringValue = "Starting in \(Duration.formatRemaining(remaining))"
            } else {
                t.invalidate()
                self.countdown = nil
                self.beginClicking(plan)
                self.setRunningUI(self.running)
            }
        }
        RunLoop.main.add(t, forMode: .common)
        countdown = t
        setRunningUI(true)
    }

    // Stops everything when the mouse reaches the top-left corner of any screen.
    func startFailsafe() {
        failsafe?.invalidate()
        let t = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            guard let self, self.running else { return }
            if ScreenMath.isInFailsafeCorner(NSEvent.mouseLocation, screens: NSScreen.screens.map(\.frame)) {
                self.stop("Stopped: mouse in top-left corner")
            }
        }
        RunLoop.main.add(t, forMode: .common)
        failsafe = t
    }

    func beginClicking(_ plan: Plan) {
        let limit = plan.limit
        let type = typePopup.indexOfSelectedItem
        let useDots = dotsMode
        let free = freeCursor
        // Let clicks pass through the dots to whatever is underneath.
        dots.forEach { $0.ignoresMouseEvents = true }
        setStatus("Clicking\u{2026}", .info)
        chromeScripts = [:]
        manualAXSet = []
        if useDots && free && chromeBox.state == .on {
            let before = runID
            starting = true
            for (i, dot) in dots.enumerated() {
                if let script = prepareChromeClick(at: clickPoint(of: dot), type: type) { chromeScripts[i] = script }
            }
            // Preparing talks to Chrome and may show a permission prompt; if the run was
            // stopped meanwhile, do not start clicking.
            guard runID == before, starting else { chromeScripts = [:]; return }
            starting = false
        }

        let counted: (String) -> Void = { [weak self] method in
            guard let self, self.running else { return }
            self.clicks += 1
            let label = method.isEmpty ? "" : " (\(method))"
            self.status.stringValue = "Clicks: \(Count.format(self.clicks))\(label)"
            if limit > 0 && self.clicks >= limit { self.stop("Done: \(Count.format(self.clicks)) clicks") }
        }
        // Each schedule clicks once right away, then once per its interval.
        runID += 1
        let run = runID
        let schedule: (Double, @escaping () -> Void) -> Void = { [weak self] seconds, action in
            guard let self, self.runID == run else { return }
            let t = Timer(timeInterval: max(Duration.minInterval, seconds), repeats: true) { _ in action() }
            RunLoop.main.add(t, forMode: .common)
            self.timers.append(t)
            action()
        }

        if !useDots {
            schedule(plan.interval) { [weak self] in
                guard let self, self.running else { return }
                // Never click our own panel, so Stop stays reachable.
                let mouse = NSEvent.mouseLocation
                if self.panel.isVisible && !self.hiddenForFullScreen && self.panel.isOnActiveSpace && self.panel.frame.contains(mouse) { return }
                if ScreenMath.isInFailsafeCorner(mouse, screens: NSScreen.screens.map(\.frame)) {
                    self.stop("Stopped: mouse in top-left corner")
                    return
                }
                guard let p = CGEvent(source: nil)?.location else { return }
                self.click(at: p, right: type == 1, state: 1)
                if type == 2 { self.click(at: p, right: false, state: 2) }
                counted("")
            }
        } else if perDot {
            // Every dot on its own timer, all running at once.
            // Keep the combined rate at or below 100 clicks per second.
            let floor = Duration.minInterval * Double(max(1, plan.dotIntervals.count))
            for (i, seconds) in plan.dotIntervals.enumerated() where i < dots.count {
                schedule(max(floor, seconds)) { [weak self] in
                    guard let self, self.running else { return }
                    if let method = self.timedClickDot(i, type: type, freeCursor: free) { counted(method) }
                }
            }
        } else {
            // One shared timer stepping through the dots in order.
            schedule(plan.interval) { [weak self] in
                guard let self, self.running, !self.dots.isEmpty else { return }
                let index = self.nextDot % self.dots.count
                self.nextDot = (index + 1) % self.dots.count
                if let method = self.timedClickDot(index, type: type, freeCursor: free) { counted(method) }
            }
        }
    }

    // A click that takes more than a second means the target app is not responding: stop
    // rather than keep the main thread (and the Stop button) busy.
    func timedClickDot(_ index: Int, type: Int, freeCursor: Bool) -> String? {
        let started = Date()
        let method = clickDot(index, type: type, freeCursor: freeCursor)
        if running, Date().timeIntervalSince(started) > 1 {
            stop("Stopped: the app under dot \(index + 1) is not responding", .warning)
            return nil
        }
        return method
    }

    // Clicks one dot. Returns the method label for the status line ("" for a plain click),
    // or nil if nothing was clicked.
    func clickDot(_ index: Int, type: Int, freeCursor: Bool) -> String? {
        guard index < dots.count else { return nil }
        let p = clickPoint(of: dots[index])
        guard freeCursor else {
            jumpClick(at: p, type: type)
            return ""
        }
        // Cursor stays put. Optional: have Chrome's page click the element under the dot.
        if let script = chromeScripts[index] {
            var error: NSDictionary?
            script.executeAndReturnError(&error)
            if let error { stop(chromeErrorMessage(error), .error); return nil }
            return "chrome"
        }
        // Press the element under the dot via Accessibility, else send the click straight to
        // the app that owns that window. A double click is never an Accessibility press: pressing
        // twice toggles a checkbox back instead of double-clicking.
        guard let target = windowUnder(p) else {
            status.stringValue = "No app window under dot \(index + 1)"
            return nil
        }
        if type != 2, axPress(at: p, pid: target.pid, right: type == 1) { return "press" }
        click(at: p, right: type == 1, state: 1, to: target)
        if type == 2 { click(at: p, right: false, state: 2, to: target) }
        return "background"
    }

    // Real click at p, then put the cursor straight back where it was.
    func jumpClick(at p: CGPoint, type: Int) {
        guard let mouse = CGEvent(source: nil)?.location else { return }
        click(at: p, right: type == 1, state: 1)
        if type == 2 { click(at: p, right: false, state: 2) }
        CGWarpMouseCursorPosition(mouse)
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    func stop(_ msg: String, _ kind: StatusKind = .info) {
        countdown?.invalidate(); countdown = nil
        failsafe?.invalidate(); failsafe = nil
        starting = false
        timers.forEach { $0.invalidate() }
        timers = []
        chromeScripts = [:]
        runID += 1
        dots.forEach { $0.ignoresMouseEvents = $0.alphaValue == 0 }
        setRunningUI(false)
        setStatus(msg, kind)
    }

    func setRunningUI(_ on: Bool) {
        toggleButton.title = startTitle(running: on)
        toggleButton.image = NSImage(systemSymbolName: on ? "stop.fill" : "play.fill", accessibilityDescription: nil)
        [countField, typePopup, targetPopup].forEach { ($0 as NSControl).isEnabled = !on }
        interval.setEnabled(!on)
        delay.setEnabled(!on)
        updateTargetUI()
    }

    // MARK: Chrome page clicks (opt-in)

    // Builds the per-dot script that makes Chrome click the page element under p, or nil if
    // p is not over a Chrome page. Positions are resolved once per run (dots cannot move mid-run).
    func prepareChromeClick(at p: CGPoint, type: Int) -> NSAppleScript? {
        guard let target = windowUnder(p),
              let bundle = NSRunningApplication(processIdentifier: target.pid)?.bundleIdentifier,
              ChromeScript.browsers.contains(bundle),
              let page = webAreaFrame(pid: target.pid, at: p),
              let (windowID, tabID) = chromeWindowAndTab(bundle: bundle, at: p) else { return nil }
        // Screen points -> page CSS pixels happens in JS, which knows the page zoom.
        let appKitPoint = ScreenMath.cgToAppKit(p, primaryHeight: primaryHeight)
        let scale = NSScreen.screens.first { $0.frame.contains(appKitPoint) }?.backingScaleFactor ?? 2
        guard let source = ChromeScript.pageClick(bundle: bundle, windowID: windowID, tabID: tabID,
                                                  x: p.x - page.minX, y: p.y - page.minY,
                                                  backingScale: scale, button: type == 1 ? 2 : 0,
                                                  times: type == 2 ? 2 : 1),
              let script = NSAppleScript(source: source) else { return nil }
        var error: NSDictionary?
        guard script.compileAndReturnError(&error) else { return nil }
        return script
    }

    // Outermost web page area under p (skips iframes), in screen coordinates.
    func webAreaFrame(pid: pid_t, at p: CGPoint) -> CGRect? {
        let app = axApp(pid)
        enableWebAccessibility(app, pid: pid)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(p.x), Float(p.y), &hit) == .success,
              var el = hit else { return nil }
        var found: CGRect?
        for _ in 0..<40 {
            var role: CFTypeRef?
            AXUIElementCopyAttributeValue(el, kAXRoleAttribute as CFString, &role)
            if (role as? String) == "AXWebArea" {
                var pos: CFTypeRef?, size: CFTypeRef?
                var origin = CGPoint.zero, extent = CGSize.zero
                if AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &pos) == .success,
                   AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &size) == .success,
                   let pos, let size,
                   CFGetTypeID(pos) == AXValueGetTypeID(), CFGetTypeID(size) == AXValueGetTypeID() {
                    AXValueGetValue(pos as! AXValue, .cgPoint, &origin)
                    AXValueGetValue(size as! AXValue, .cgSize, &extent)
                    found = CGRect(origin: origin, size: extent)
                }
            }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, kAXParentAttribute as CFString, &parent) == .success,
                  let next = parent, CFGetTypeID(next) == AXUIElementGetTypeID() else { break }
            el = next as! AXUIElement
        }
        return found
    }

    // Chrome's own ids for the front-most window containing p and its active tab.
    func chromeWindowAndTab(bundle: String, at p: CGPoint) -> (Int, Int)? {
        guard let source = ChromeScript.windowLookup(bundle: bundle, x: p.x, y: p.y) else { return nil }
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        if let error { setStatus(chromeErrorMessage(error), .error); return nil }
        guard let result, result.numberOfItems == 2,
              let w = result.atIndex(1)?.int32Value, let t = result.atIndex(2)?.int32Value,
              w > 0, t > 0 else { return nil }
        return (Int(w), Int(t))
    }

    func chromeErrorMessage(_ error: NSDictionary) -> String {
        let number = error[NSAppleScript.errorNumber] as? Int ?? 0
        let message = error[NSAppleScript.errorMessage] as? String ?? ""
        if number == -1743 { return "Allow \(appName) in Privacy & Security \u{203A} Automation" }
        if message.contains("JavaScript") { return "Chrome: View \u{203A} Developer \u{203A} Allow JavaScript from Apple Events" }
        return "Chrome: " + String(message.prefix(120))
    }

    // MARK: Accessibility press and background clicks

    // An Accessibility handle with a short timeout, so a hung app cannot freeze Dotclick
    // (and with it the Stop button, the hotkey and the failsafe).
    func axApp(_ pid: pid_t) -> AXUIElement {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, 0.25)
        return app
    }

    // Chrome-family browsers and Electron apps only expose web page elements to Accessibility
    // once AXManualAccessibility is set. It is set only on those apps, once per run.
    func enableWebAccessibility(_ app: AXUIElement, pid: pid_t) {
        guard !manualAXSet.contains(pid) else { return }
        manualAXSet.insert(pid)
        guard let running = NSRunningApplication(processIdentifier: pid) else { return }
        let isBrowser = running.bundleIdentifier.map { ChromeScript.browsers.contains($0) } ?? false
        let isElectron = running.bundleURL.map {
            FileManager.default.fileExists(atPath: $0.appendingPathComponent("Contents/Frameworks/Electron Framework.framework").path)
        } ?? false
        if isBrowser || isElectron {
            AXUIElementSetAttributeValue(app, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
    }

    // Press the element under p in app pid via Accessibility (no mouse involved).
    // Walks up a few parents to find something pressable, e.g. text inside a button.
    func axPress(at p: CGPoint, pid: pid_t, right: Bool) -> Bool {
        let app = axApp(pid)
        enableWebAccessibility(app, pid: pid)
        var hit: AXUIElement?
        guard AXUIElementCopyElementAtPosition(app, Float(p.x), Float(p.y), &hit) == .success,
              var el = hit else { return false }
        let action = (right ? kAXShowMenuAction : kAXPressAction) as String
        for _ in 0..<6 {
            var names: CFArray?
            if AXUIElementCopyActionNames(el, &names) == .success,
               let list = names as? [String], list.contains(action) {
                return AXUIElementPerformAction(el, action as CFString) == .success
            }
            var parent: CFTypeRef?
            guard AXUIElementCopyAttributeValue(el, kAXParentAttribute as CFString, &parent) == .success,
                  let next = parent, CFGetTypeID(next) == AXUIElementGetTypeID() else { return false }
            el = next as! AXUIElement
        }
        return false
    }

    // Top-most normal app window under a point (skipping our own dots and panel).
    func windowUnder(_ p: CGPoint) -> (pid: pid_t, window: Int64)? {
        let me = ProcessInfo.processInfo.processIdentifier
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        for w in list {
            guard (w[kCGWindowLayer as String] as? Int) == 0,
                  let pid = w[kCGWindowOwnerPID as String] as? pid_t, pid != me,
                  let num = w[kCGWindowNumber as String] as? Int64,
                  let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: b), rect.contains(p) else { continue }
            return (pid, num)
        }
        return nil
    }

    // to == nil: real click through the system (moves the cursor).
    // to != nil: posted directly to that app and window, so the cursor stays put.
    func click(at p: CGPoint, right: Bool, state: Int64, to target: (pid: pid_t, window: Int64)? = nil) {
        let button: CGMouseButton = right ? .right : .left
        let types: [CGEventType] = right ? [.rightMouseDown, .rightMouseUp] : [.leftMouseDown, .leftMouseUp]
        for t in types {
            let e = CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: button)
            e?.setIntegerValueField(.mouseEventClickState, value: state)
            if let target {
                e?.setIntegerValueField(.mouseEventWindowUnderMousePointer, value: target.window)
                e?.setIntegerValueField(.mouseEventWindowUnderMousePointerThatCanHandleThisEvent, value: target.window)
                e?.postToPid(target.pid)
            } else {
                e?.post(tap: .cghidEventTap)
            }
        }
    }

    // Closing the panel stops any run and hides the dots. The Dock icon or Window > Show Panel
    // brings it back; Cmd+Q quits.
    func windowWillClose(_ n: Notification) {
        guard (n.object as? NSPanel) === panel else { return }
        if running { stop("Stopped: panel closed") }
        dots.forEach { $0.orderOut(nil) }
    }
}

#if DEBUG
// Debug builds only: run the real update check and download against GitHub without any UI,
// installing into a copy of the app you name. Never in release builds.
//   .build/debug/Dotclick --update-selftest 1.0.0 /tmp/copy/Dotclick.app
if let i = CommandLine.arguments.firstIndex(of: "--update-selftest"), i + 2 < CommandLine.arguments.count {
    let current = CommandLine.arguments[i + 1], target = URL(fileURLWithPath: CommandLine.arguments[i + 2])
    let done = DispatchSemaphore(value: 0)
    Task {
        do {
            let engine = UpdateEngine()
            let r = try await engine.latest()
            print("latest \(r.version) newer-than-\(current): \(Version.isNewer(r.version, than: current))")
            print("zip \(r.zip)\nsha \(r.checksum)\npage \(r.page)")
            let newApp = try await engine.prepare(r, currentVersion: current, currentApp: target)
            print("verified \(newApp.path)")
            try UpdateEngine.install(newApp, over: target)
            print("installed into \(target.path)")
        } catch {
            print("error: \((error as? UpdateError)?.message ?? "\(error)")")
        }
        done.signal()
    }
    done.wait()
    exit(0)
}
#endif

let app = NSApplication.shared
let controller = Controller()
app.delegate = controller
app.setActivationPolicy(.regular)
app.run()
