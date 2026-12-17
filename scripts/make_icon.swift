// Draws the Dotclick app icon (1024px PNG): red target dot with crosshair on a dark tile.
import AppKit

let size: CGFloat = 1024
let img = NSImage(size: NSSize(width: size, height: size))
img.lockFocus()
let tile = NSRect(x: 100, y: 100, width: 824, height: 824)
NSColor(calibratedRed: 0.12, green: 0.13, blue: 0.17, alpha: 1).setFill()
NSBezierPath(roundedRect: tile, xRadius: 185, yRadius: 185).fill()

let c = NSPoint(x: size / 2, y: size / 2)
NSColor.white.withAlphaComponent(0.25).setStroke()
let ring = NSBezierPath(ovalIn: NSRect(x: c.x - 300, y: c.y - 300, width: 600, height: 600))
ring.lineWidth = 18
ring.stroke()

NSColor.systemRed.setFill()
let dot = NSBezierPath(ovalIn: NSRect(x: c.x - 190, y: c.y - 190, width: 380, height: 380))
dot.fill()
NSColor.white.setStroke()
dot.lineWidth = 28
dot.stroke()

let cross = NSBezierPath()
cross.move(to: NSPoint(x: c.x - 70, y: c.y)); cross.line(to: NSPoint(x: c.x + 70, y: c.y))
cross.move(to: NSPoint(x: c.x, y: c.y - 70)); cross.line(to: NSPoint(x: c.x, y: c.y + 70))
cross.lineWidth = 22
cross.lineCapStyle = .round
cross.stroke()
img.unlockFocus()

let rep = NSBitmapImageRep(data: img.tiffRepresentation!)!
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
