// Draws the BetterTabMac app icon (1024×1024 PNG). Used by scripts/make-icon.sh.
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"
let size = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: size, height: size)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

func rounded(_ r: NSRect, _ radius: CGFloat) -> NSBezierPath { NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius) }
func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xff) / 255, green: CGFloat((hex >> 8) & 0xff) / 255,
            blue: CGFloat(hex & 0xff) / 255, alpha: alpha)
}

// Icon body on Apple's grid: 824×824 rounded square centered in the 1024 canvas.
let body = NSRect(x: 100, y: 100, width: 824, height: 824)
let bodyPath = rounded(body, 185)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24, color: NSColor.black.withAlphaComponent(0.28).cgColor)
color(0x3346D9).setFill()
bodyPath.fill()
ctx.restoreGState()

ctx.saveGState()
bodyPath.addClip()
NSGradient(starting: color(0x6A9BFF), ending: color(0x3340D6))!.draw(in: body, angle: -90)
// soft highlight at the top
NSGradient(starting: NSColor.white.withAlphaComponent(0.18), ending: NSColor.white.withAlphaComponent(0))!
    .draw(in: NSRect(x: 100, y: 600, width: 824, height: 324), angle: -90)

// Back window
let back = NSRect(x: 318, y: 418, width: 470, height: 340)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 18, color: NSColor.black.withAlphaComponent(0.18).cgColor)
NSColor.white.withAlphaComponent(0.55).setFill()
rounded(back, 38).fill()
ctx.restoreGState()

// Front window
let front = NSRect(x: 226, y: 272, width: 520, height: 380)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 34, color: NSColor.black.withAlphaComponent(0.32).cgColor)
NSColor.white.setFill()
rounded(front, 40).fill()
ctx.restoreGState()

// Title bar with traffic lights
ctx.saveGState()
rounded(front, 40).addClip()
color(0xECEEF4).setFill()
NSRect(x: front.minX, y: front.maxY - 74, width: front.width, height: 74).fill()
ctx.restoreGState()
for (i, c) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() {
    color(UInt32(c)).setFill()
    NSBezierPath(ovalIn: NSRect(x: front.minX + 38 + CGFloat(i) * 44, y: front.maxY - 51, width: 28, height: 28)).fill()
}

// Tab glyph (⇥) in the content area
if let symbol = NSImage(systemSymbolName: "arrow.right.to.line", accessibilityDescription: nil)?
    .withSymbolConfiguration(.init(pointSize: 170, weight: .bold)) {
    let tint = color(0x3E5BEA)
    let tinted = NSImage(size: symbol.size, flipped: false) { r in
        symbol.draw(in: r)
        tint.set()
        r.fill(using: .sourceAtop)
        return true
    }
    let content = NSRect(x: front.minX, y: front.minY, width: front.width, height: front.height - 74)
    let s = tinted.size
    tinted.draw(in: NSRect(x: content.midX - s.width / 2, y: content.midY - s.height / 2, width: s.width, height: s.height))
}
ctx.restoreGState()

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("✓ \(out)")
