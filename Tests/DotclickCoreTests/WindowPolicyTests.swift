import AppKit
import XCTest
@testable import DotclickCore

final class WindowPolicyTests: XCTestCase {
    func testPanelAndDotsStayOffFullScreenByDefault() {
        let off = WindowPolicy.floating(overFullScreen: false)
        XCTAssertFalse(WindowPolicy.showsOverFullScreen(off))
        XCTAssertTrue(off.contains(.canJoinAllSpaces))     // still follows you across normal desktops
        XCTAssertTrue(off.contains(.fullScreenNone))
    }

    func testOptInShowsOverFullScreen() {
        let on = WindowPolicy.floating(overFullScreen: true)
        XCTAssertTrue(WindowPolicy.showsOverFullScreen(on))
        XCTAssertTrue(on.contains(.canJoinAllSpaces))
    }

    func testHideOnlyWhenAnotherAppIsFullScreenAndOptInIsOff() {
        XCTAssertTrue(WindowPolicy.shouldHide(overFullScreen: false, frontAppIsFullScreen: true, frontAppIsUs: false))
        XCTAssertFalse(WindowPolicy.shouldHide(overFullScreen: true, frontAppIsFullScreen: true, frontAppIsUs: false))
        XCTAssertFalse(WindowPolicy.shouldHide(overFullScreen: false, frontAppIsFullScreen: false, frontAppIsUs: false))
        XCTAssertFalse(WindowPolicy.shouldHide(overFullScreen: false, frontAppIsFullScreen: true, frontAppIsUs: true))
    }

    func testSettingsWindowsNeverOverFullScreenOrAllSpaces() {
        let s = WindowPolicy.settings
        XCTAssertFalse(WindowPolicy.showsOverFullScreen(s))
        XCTAssertFalse(s.contains(.canJoinAllSpaces))
        XCTAssertFalse(s.contains(.moveToActiveSpace))
    }
}

/// Guards on the app's source: these rules are about AppKit wiring that unit tests can't drive
/// without opening windows, so they are checked in the code itself.
class AppSourceRuleTests: XCTestCase {
    func source(_ name: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("Sources/Dotclick/\(name)"), encoding: .utf8)
    }

    /// The body of `func name(` up to the next func at the same indentation.
    func body(of name: String, in src: String) -> String {
        guard let r = src.range(of: "func \(name)(") else { return "" }
        let rest = src[r.upperBound...]
        let ends = ["\n    func ", "\n    @objc func ", "\n    // MARK"].compactMap { rest.range(of: $0)?.lowerBound }
        return String(rest[..<(ends.min() ?? rest.endIndex)])
    }

    func testAutomaticCheckNeverOpensAWindow() throws {
        let src = try source("Updates.swift")
        let main = try source("main.swift")
        for (fn, file) in [("start", src), ("maybeCheck", src), ("check", src), ("refresh", src), ("updateUpdateUI", main)] {
            let b = body(of: fn, in: file)
            XCTAssertFalse(b.isEmpty, fn)
            for banned in ["showWindow", "makeKeyAndOrderFront", "orderFront", "runModal", "NSAlert", "activate("] {
                XCTAssertFalse(b.contains(banned), "\(fn) must not \(banned)")
            }
        }
    }

    func testNoHardCodedFullScreenBehaviour() throws {
        for f in ["main.swift", "Updates.swift"] {
            let src = try source(f)
            for banned in ["fullScreenAuxiliary", "canJoinAllSpaces", "collectionBehavior = [", "collectionBehavior.insert",
                           "collectionBehavior.formUnion", "collectionBehavior = ."] {
                XCTAssertFalse(src.contains(banned), "\(f): \(banned)")
            }
        }
        let main = try source("main.swift"), upd = try source("Updates.swift")
        // Panel and dots follow the setting; Updates window, About and the alert use the settings policy.
        XCTAssertTrue(main.contains("w.collectionBehavior = WindowPolicy.floating(overFullScreen: UserDefaults.standard.bool(forKey: WindowPolicy.overFullScreenKey))"))
        XCTAssertTrue(main.contains("panel.collectionBehavior = WindowPolicy.floating(overFullScreen: UserDefaults.standard.bool(forKey: WindowPolicy.overFullScreenKey))"))
        XCTAssertTrue(main.contains("w.collectionBehavior = WindowPolicy.settings"))
        XCTAssertTrue(upd.contains("w.collectionBehavior = WindowPolicy.settings"))
        XCTAssertFalse(upd.contains("runModal"))   // the after-update notice is an in-panel line now
    }
}

/// Full-screen hiding with injected display layouts (no windows are opened).
final class FullScreenHideTests: XCTestCase {
    // Main 2560x1440 at the origin; a second 1920x1080 display to its right.
    let main = CGRect(x: 0, y: 0, width: 2560, height: 1440)
    let side = CGRect(x: 2560, y: 0, width: 1920, height: 1080)
    let panelOnMain = CGRect(x: 100, y: 900, width: 297, height: 356)
    let dotOnSide = CGRect(x: 3000, y: 500, width: 34, height: 34)

    func testFindsTheFullScreenDisplay() {
        let screens = [main, side]
        XCTAssertEqual(WindowPolicy.screen(forAXTopLeft: .zero, primaryHeight: 1440, screens: screens), main)
        // Side display's top-left in AX coordinates: x 2560, y = 1440 - 1080 = 360.
        XCTAssertEqual(WindowPolicy.screen(forAXTopLeft: CGPoint(x: 2560, y: 360), primaryHeight: 1440, screens: screens), side)
        XCTAssertNil(WindowPolicy.screen(forAXTopLeft: CGPoint(x: -5000, y: 0), primaryHeight: 1440, screens: screens))
    }

    func testHidesOnlyWindowsOnTheFullScreenDisplay() {
        let hide = WindowPolicy.hidden(windows: [panelOnMain, dotOnSide], fullScreenScreen: side,
                                       overFullScreen: false, frontAppIsUs: false)
        XCTAssertEqual(hide, [false, true])
        let hideMain = WindowPolicy.hidden(windows: [panelOnMain, dotOnSide], fullScreenScreen: main,
                                           overFullScreen: false, frontAppIsUs: false)
        XCTAssertEqual(hideMain, [true, false])
    }

    func testNothingHiddenWithOptInNoFullScreenOrWhenWeAreFront() {
        let w = [panelOnMain, dotOnSide]
        XCTAssertEqual(WindowPolicy.hidden(windows: w, fullScreenScreen: main, overFullScreen: true, frontAppIsUs: false), [false, false])
        XCTAssertEqual(WindowPolicy.hidden(windows: w, fullScreenScreen: nil, overFullScreen: false, frontAppIsUs: false), [false, false])
        XCTAssertEqual(WindowPolicy.hidden(windows: w, fullScreenScreen: main, overFullScreen: false, frontAppIsUs: true), [false, false])
    }
}

/// First launch never asks for Accessibility; asking happens in context, the system prompt once.
final class AccessPolicyTests: XCTestCase {
    func testNeverAtLaunch() {
        XCTAssertFalse(AccessPolicy.shouldAsk(at: .launch, trusted: false))
        XCTAssertFalse(AccessPolicy.shouldShowSystemPrompt(at: .launch, trusted: false, askedBefore: false))
    }

    func testInContextOnceThenOnlyThePanelLine() {
        XCTAssertTrue(AccessPolicy.shouldAsk(at: .start, trusted: false))
        XCTAssertTrue(AccessPolicy.shouldShowSystemPrompt(at: .start, trusted: false, askedBefore: false))
        XCTAssertFalse(AccessPolicy.shouldShowSystemPrompt(at: .start, trusted: false, askedBefore: true))
        XCTAssertTrue(AccessPolicy.shouldAsk(at: .addFirstBackgroundDot, trusted: false))
        XCTAssertFalse(AccessPolicy.shouldAsk(at: .launch, trusted: false))
        XCTAssertFalse(AccessPolicy.shouldAsk(at: .start, trusted: true))
    }

    func testReasonIsOneLine() {
        XCTAssertFalse(Brand.accessibilityReason.contains("\n"))
        XCTAssertEqual(Brand.accessibilityReason, "Dotclick needs Accessibility to click for you.")
    }
}

final class LaunchSourceRuleTests: XCTestCase {
    let rules = AppSourceRuleTests()
    func source(_ n: String) throws -> String { try rules.source(n) }
    func body(of n: String, in s: String) -> String { rules.body(of: n, in: s) }
    func testLaunchDoesNotPromptForAccessibility() throws {
        let main = try source("main.swift")
        let launch = body(of: "applicationDidFinishLaunching", in: main)
        XCTAssertFalse(launch.isEmpty)
        for banned in ["AXIsProcessTrustedWithOptions", "needAccessibility", "kAXTrustedCheckOptionPrompt", "openAccessibilitySettings"] {
            XCTAssertFalse(launch.contains(banned), banned)
        }
        // Launch adds its first dot through the .launch moment, which never asks.
        XCTAssertTrue(launch.contains("addFirstDot(moment: .launch)"))
        XCTAssertFalse(launch.contains("addDot()"))
        XCTAssertTrue(body(of: "addFirstDot", in: main).contains("AccessPolicy.shouldAsk(at: moment"))
        // The only system prompt sits behind AccessPolicy.shouldShowSystemPrompt.
        XCTAssertEqual(main.components(separatedBy: "[key: true]").count - 1, 1)
        XCTAssertTrue(main.contains("AccessPolicy.shouldShowSystemPrompt"))
    }

    func testAccentIsTheOneBrandColor() throws {
        for f in ["main.swift", "Updates.swift"] {
            XCTAssertFalse(try source(f).contains("controlAccentColor"), f)
        }
        XCTAssertTrue(try source("main.swift").contains("toggleButton.bezelColor = Brand.accent"))
        XCTAssertTrue(try source("Updates.swift").contains("updateButton.bezelColor = Brand.accent"))
    }
}

final class BrandContrastTests: XCTestCase {
    func luminance(_ c: NSColor) -> Double {
        let c = c.usingColorSpace(.sRGB)!
        func lin(_ v: CGFloat) -> Double { let v = Double(v); return v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.redComponent) + 0.7152 * lin(c.greenComponent) + 0.0722 * lin(c.blueComponent)
    }
    func contrast(_ a: NSColor, _ b: NSColor) -> Double {
        let (x, y) = (luminance(a), luminance(b)); return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }
    func resolved(_ c: NSColor, _ name: NSAppearance.Name) -> NSColor {
        var out = c
        NSAppearance(named: name)!.performAsCurrentDrawingAppearance { out = c.usingColorSpace(.sRGB)! }
        return out
    }
    let lightWindow = NSColor(srgbRed: 0.93, green: 0.93, blue: 0.93, alpha: 1)
    let darkWindow = NSColor(srgbRed: 0.12, green: 0.12, blue: 0.12, alpha: 1)

    func testWhiteTextOnAccentButtonIsAA() {
        XCTAssertGreaterThanOrEqual(contrast(Brand.accent, .white), 4.5)
    }
    func testAccentTextIsAAInLightAndDark() {
        XCTAssertGreaterThanOrEqual(contrast(resolved(Brand.accentText, .aqua), lightWindow), 4.5)
        XCTAssertGreaterThanOrEqual(contrast(resolved(Brand.accentText, .darkAqua), darkWindow), 4.5)
        XCTAssertGreaterThanOrEqual(contrast(resolved(Brand.accentText, .vibrantDark), darkWindow), 4.5)
    }
}

/// An update must never install by accident (stray Return keys, a window grabbing focus).
final class UpdateSafetyTests: XCTestCase {
    func testArmDelay() {
        let t: TimeInterval = 1000
        XCTAssertFalse(UpdateSafety.isArmed(shownAt: nil, now: t))
        XCTAssertFalse(UpdateSafety.isArmed(shownAt: t, now: t + 0.5))
        XCTAssertTrue(UpdateSafety.isArmed(shownAt: t, now: t + 1.0))
    }

    func testAccessibilityNoticeOnlyWhenStillOff() {
        XCTAssertFalse(UpdateSafety.shouldShowAccessibilityNotice(firstCheck: true, secondCheck: true))
        XCTAssertFalse(UpdateSafety.shouldShowAccessibilityNotice(firstCheck: false, secondCheck: true))
        XCTAssertTrue(UpdateSafety.shouldShowAccessibilityNotice(firstCheck: false, secondCheck: false))
    }

    let rules = AppSourceRuleTests()

    func testNoFocusStealing() throws {
        for f in ["main.swift", "Updates.swift"] {
            XCTAssertFalse(try rules.source(f).contains("ignoringOtherApps"), f)
        }
        let show = rules.body(of: "showWindow", in: try rules.source("Updates.swift"))
        XCTAssertTrue(show.contains("if NSApp.isActive"))
    }

    func testReturnNeverInstalls() throws {
        let src = try rules.source("Updates.swift")
        XCTAssertTrue(src.contains("updateButton.keyEquivalent = \"\""))
        XCTAssertFalse(src.contains("updateButton.keyEquivalent = \"\\r\""))
        let confirm = rules.body(of: "confirmUpdate", in: src)
        // Cancel is added first (the Return default), Update second with no key equivalent.
        let cancelAt = try XCTUnwrap(confirm.range(of: "addButton(withTitle: \"Cancel\")")).lowerBound
        let updateAt = try XCTUnwrap(confirm.range(of: "addButton(withTitle: \"Update\")")).lowerBound
        XCTAssertLessThan(cancelAt, updateAt)
        XCTAssertTrue(confirm.contains("update.keyEquivalent = \"\""))
        XCTAssertTrue(confirm.contains("response == .alertSecondButtonReturn"))
        XCTAssertFalse(confirm.contains("alertFirstButtonReturn"))
        XCTAssertTrue(confirm.contains("UpdateSafety.isArmed(shownAt: sheetShown)"))
        XCTAssertTrue(confirm.contains("self.latest == target"))
        XCTAssertTrue(confirm.contains("install(expected: target)"))
    }

    func testAccessibilityNoticeLooksTwice() throws {
        let body = rules.body(of: "afterUpdateNotice", in: try rules.source("Updates.swift"))
        XCTAssertTrue(body.contains("guard !first else { return true }"))
        XCTAssertTrue(body.contains("UpdateSafety.shouldShowAccessibilityNotice"))
        // No blocking dialog after an update: the panel shows the notice.
        XCTAssertFalse(try rules.source("Updates.swift").contains("runModal"))
    }
}
