import AppKit

/// Which Spaces Dotclick's windows may appear on.
///
/// Rule: nothing of Dotclick's appears over another app's full-screen Space unless the user
/// turns on "Show panel and dots over full-screen apps", and even then only the control panel
/// and the dots do. Settings-type windows (Updates, About, alerts) never do.
public enum WindowPolicy {
    public static let overFullScreenKey = "overFullScreen"

    /// Control panel and dots. They follow you across normal desktops either way.
    /// Only with the opt-in do they join full-screen Spaces too. macOS can still place a window
    /// on a full-screen Space when it is ordered in there, so the app also hides the panel and
    /// dots while the frontmost app is full screen (see `shouldHide`).
    public static func floating(overFullScreen: Bool) -> NSWindow.CollectionBehavior {
        overFullScreen ? [.canJoinAllSpaces, .fullScreenAuxiliary] : [.canJoinAllSpaces, .fullScreenNone]
    }

    /// Updates window and other settings-type windows: an ordinary window on the user's current
    /// desktop. Never on all Spaces, never over a full-screen app.
    public static let settings: NSWindow.CollectionBehavior = [.managed, .fullScreenNone]

    /// Hide the panel and dots now? Only when the option is off and another app is full screen.
    public static func shouldHide(overFullScreen: Bool, frontAppIsFullScreen: Bool, frontAppIsUs: Bool) -> Bool {
        !overFullScreen && frontAppIsFullScreen && !frontAppIsUs
    }

    /// True when a behavior would let a window show over another app's full-screen Space.
    public static func showsOverFullScreen(_ b: NSWindow.CollectionBehavior) -> Bool {
        b.contains(.fullScreenAuxiliary)
    }

    /// The screen (AppKit frame) that holds a full-screen window, given the window's top-left
    /// corner in Accessibility's top-left-origin coordinates. Nil when no screen contains it.
    public static func screen(forAXTopLeft p: CGPoint, primaryHeight: CGFloat, screens: [CGRect]) -> CGRect? {
        let q = ScreenMath.cgToAppKit(CGPoint(x: p.x + 1, y: p.y + 1), primaryHeight: primaryHeight)
        return screens.first { $0.contains(q) }
    }

    /// For each of our windows (by AppKit frame): hide it? Only windows on the display where
    /// another app is full screen, and only when the opt-in is off.
    public static func hidden(windows: [CGRect], fullScreenScreen: CGRect?, overFullScreen: Bool,
                              frontAppIsUs: Bool) -> [Bool] {
        guard let fs = fullScreenScreen,
              shouldHide(overFullScreen: overFullScreen, frontAppIsFullScreen: true, frontAppIsUs: frontAppIsUs)
        else { return windows.map { _ in false } }
        return windows.map { fs.contains(CGPoint(x: $0.midX, y: $0.midY)) }
    }
}

/// When Dotclick asks for Accessibility: never at launch, only when an action needs it.
public enum AccessPolicy {
    public enum Moment { case launch, start, addFirstBackgroundDot }

    /// Show the in-panel reason and settings button at this moment?
    public static func shouldAsk(at moment: Moment, trusted: Bool) -> Bool {
        !trusted && moment != .launch
    }

    /// Show the system prompt? Only the first time we ask, so it never nags.
    public static func shouldShowSystemPrompt(at moment: Moment, trusted: Bool, askedBefore: Bool) -> Bool {
        shouldAsk(at: moment, trusted: trusted) && !askedBefore
    }
}

/// Rules that keep an update from ever installing by accident.
public enum UpdateSafety {
    /// Buttons that install stay disabled this long after their window or sheet appears, so
    /// keys or clicks meant for another app can't land on them.
    public static let armDelay: TimeInterval = 1.0

    /// Times are `ProcessInfo.systemUptime`, which never jumps when the wall clock changes.
    public static func isArmed(shownAt: TimeInterval?, now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> Bool {
        guard let shownAt else { return false }
        return now - shownAt >= armDelay
    }

    public static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// After an update, explain Accessibility only if it is still off after a second look:
    /// right after a relaunch macOS can briefly report it off even when it is on.
    public static func shouldShowAccessibilityNotice(firstCheck: Bool, secondCheck: Bool) -> Bool {
        !firstCheck && !secondCheck
    }
}
