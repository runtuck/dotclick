import CoreGraphics

/// Screen geometry that does not need AppKit, so it can be unit tested.
///
/// Two coordinate systems are in play:
/// - AppKit: origin at the bottom-left of the primary display, y grows upward.
/// - CoreGraphics (events, window lists, Accessibility): origin at the top-left of the
///   primary display, y grows downward.
/// Both span all displays; only the y axis flips, around the primary display's height.
public enum ScreenMath {
    public static func appKitToCG(_ p: CGPoint, primaryHeight: CGFloat) -> CGPoint {
        CGPoint(x: p.x, y: primaryHeight - p.y)
    }

    public static func cgToAppKit(_ p: CGPoint, primaryHeight: CGFloat) -> CGPoint {
        CGPoint(x: p.x, y: primaryHeight - p.y)
    }

    /// Where a dot window of `size` should go so it is fully on a screen.
    /// A dot whose centre is on a screen is nudged fully onto that screen; a dot whose centre
    /// is on no screen (a display was unplugged) moves onto the nearest one.
    /// `screens` are visible frames in AppKit coordinates. With no screens, nothing changes.
    public static func clamp(origin: CGPoint, size: CGSize, screens: [CGRect]) -> CGPoint {
        guard let first = screens.first else { return origin }
        guard origin.x.isFinite, origin.y.isFinite else {
            return CGPoint(x: first.midX - size.width / 2, y: first.midY - size.height / 2)
        }
        let center = CGPoint(x: origin.x + size.width / 2, y: origin.y + size.height / 2)
        let home = screens.first { $0.contains(center) }
            ?? screens.min { distance(center, $0) < distance(center, $1) }!
        return CGPoint(x: fit(origin.x, size.width, home.minX, home.maxX),
                       y: fit(origin.y, size.height, home.minY, home.maxY))
    }

    /// True when the mouse is in the top-left corner of any display: the failsafe that stops
    /// clicking. `mouse` and `screens` (full frames) are in AppKit coordinates.
    public static func isInFailsafeCorner(_ mouse: CGPoint, screens: [CGRect], tolerance: CGFloat = 3) -> Bool {
        screens.contains { s in
            mouse.x >= s.minX - 1 && mouse.x <= s.minX + tolerance
                && mouse.y <= s.maxY + 1 && mouse.y >= s.maxY - tolerance
        }
    }

    private static func fit(_ v: CGFloat, _ length: CGFloat, _ lo: CGFloat, _ hi: CGFloat) -> CGFloat {
        if length >= hi - lo { return lo }
        return min(max(v, lo), hi - length)
    }

    private static func distance(_ p: CGPoint, _ r: CGRect) -> CGFloat {
        let dx = max(r.minX - p.x, 0, p.x - r.maxX)
        let dy = max(r.minY - p.y, 0, p.y - r.maxY)
        return (dx * dx + dy * dy).squareRoot()
    }
}
