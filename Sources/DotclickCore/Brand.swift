import AppKit

/// Dotclick's one accent color: the red of the click-target dots. Used for the panel's key
/// action, update notices and the review page (keep `accentHex` in step with the page's CSS).
/// Warnings and errors keep the system's orange and red.
public enum Brand {
    public static let accentHex = "#C02F35"
    public static let accentTextDarkHex = "#FF6369"

    /// Fill red (Start, Update buttons, the dots). White button text on it is above 4.5:1.
    public static let accent = NSColor(srgbRed: 0.753, green: 0.184, blue: 0.208, alpha: 1)

    /// Red for text and symbols: the fill red in light mode, a lighter red in dark mode, so
    /// both stay above 4.5:1 against their background.
    public static let accentText = NSColor(name: "DotclickAccentText") { appearance in
        isDark(appearance) ? darkText : accent
    }
    static let darkText = NSColor(srgbRed: 1.0, green: 0.388, blue: 0.412, alpha: 1)

    public static func isDark(_ appearance: NSAppearance) -> Bool {
        let m = appearance.bestMatch(from: [.aqua, .darkAqua, .vibrantLight, .vibrantDark])
        return m == .darkAqua || m == .vibrantDark
    }

    /// The one-line reason shown wherever Dotclick asks for Accessibility.
    public static let accessibilityReason = "Dotclick needs Accessibility to click for you."
}
