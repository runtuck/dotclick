#if DEBUG
// Debug builds only (never in release builds): renders the real panel in a few states to PNG
// files for the README and the release video, without needing Screen Recording permission.
//
//   swift build && .build/debug/Dotclick --snapshot docs/screens
//
// Run the bare binary (not a .app) so it uses its own throwaway settings domain.
import AppKit
import DotclickCore

enum Snapshot {
    static var requested: Bool { CommandLine.arguments.contains("--snapshot") }

    static func runIfRequested(_ c: Controller) {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return }
        let dir = URL(fileURLWithPath: args[i + 1])
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        c.panel.appearance = NSAppearance(named: .darkAqua)

        func reset() {
            c.setRunningUI(false)
            c.chromeBox.state = .off
            c.perDotBox.state = .off
            c.freeCursorBox.state = .on
            c.typePopup.selectItem(at: 0)
            set(c.interval, ["0", "0", "0", "100"])
            set(c.delay, ["0", "0", "3", "0"])
            c.countField.stringValue = "0"
            (c.interval.fields + c.delay.fields + [c.countField]).forEach { $0.textColor = .controlTextColor }
            c.panel.makeFirstResponder(nil)
        }
        func set(_ d: DurationInput, _ v: [String]) { zip(d.fields, v).forEach { $0.stringValue = $1 } }
        func mode(_ dots: Bool, count: Int = 3) {
            c.targetPopup.selectItem(at: dots ? 1 : 0)
            while dots && c.dots.count < count { c.addDot() }
            while c.dots.count > count { c.removeDot() }
            c.updateTargetUI()
        }
        func shoot(_ name: String) {
            c.fitPanel()
            c.panel.displayIfNeeded()
            guard let view = c.panel.contentView?.superview,
                  let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(view.bounds.width * 2),
                                             pixelsHigh: Int(view.bounds.height * 2), bitsPerSample: 8,
                                             samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                             colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
            rep.size = view.bounds.size
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent(name + ".png"))
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            reset(); mode(false); c.setStatus("Ready", .info); shoot("cursor")
            reset(); mode(false); c.setRunningUI(true); c.setStatus("Clicks: 1,284", .info); shoot("cursor-running")
            reset(); mode(false); c.setRunningUI(true); c.setStatus("Starting in 3s", .info); shoot("countdown")
            reset(); mode(false); set(c.interval, ["0", "0", "inf", "100"]); _ = c.readInputs(); shoot("error-duration")
            reset(); mode(false); c.countField.stringValue = "1,0x0"; _ = c.readInputs(); shoot("error-count")
            reset(); mode(true); c.setStatus("Ready", .info); shoot("dots")
            reset(); mode(true); c.perDotBox.state = .on
            set(c.dotIntervals[0], ["0", "0", "1", "0"]); set(c.dotIntervals[1], ["0", "0", "0", "250"])
            set(c.dotIntervals[2], ["0", "0", "5", "0"])
            c.updateTargetUI(); c.setStatus("Ready", .info); shoot("per-dot")
            reset(); mode(true); c.setRunningUI(true); c.setStatus("Clicks: 342 (press)", .info); shoot("dots-running")
            reset(); mode(true); c.chromeBox.state = .on; c.updateTargetUI(); c.setStatus("Ready", .info); shoot("chrome-option")
            reset(); mode(false); c.setStatus("Stopped: mouse in top-left corner", .info); shoot("failsafe")
            reset(); mode(false)
            c.setStatus("Needs Accessibility: System Settings \u{203A} Privacy & Security \u{203A} Accessibility", .warning)
            shoot("needs-access")

            // One dot on its own, larger, for artwork.
            let dot = DotView(number: 1, size: dotSize)
            let host = NSView(frame: NSRect(x: 0, y: 0, width: dotSize, height: dotSize))
            host.addSubview(dot)
            if let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(dotSize * 4), pixelsHigh: Int(dotSize * 4),
                                          bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                          colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) {
                rep.size = NSSize(width: dotSize, height: dotSize)
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
                dot.draw(dot.bounds)
                NSGraphicsContext.restoreGraphicsState()
                try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("dot.png"))
            }
            NSApp.terminate(nil)
        }
    }
}
#endif
