// Renders workflow/icon.png (512x512): video doorbell on a deep blue squircle.
// Run: swift tools/make-icon.swift icon.png
import AppKit
let size: CGFloat = 512
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 512, pixelsHigh: 512, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
let bg = CGRect(x: 24, y: 24, width: size - 48, height: size - 48)
let path = CGPath(roundedRect: bg, cornerWidth: 104, cornerHeight: 104, transform: nil)
ctx.addPath(path); ctx.clip()
let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                      colors: [NSColor(srgbRed: 0.27, green: 0.56, blue: 0.98, alpha: 1).cgColor,
                               NSColor(srgbRed: 0.07, green: 0.16, blue: 0.42, alpha: 1).cgColor] as CFArray,
                      locations: [0, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: 0, y: size), end: CGPoint(x: size, y: 0), options: [])
let cfg = NSImage.SymbolConfiguration(pointSize: 250, weight: .semibold)
if let sym = NSImage(systemSymbolName: "video.doorbell.fill", accessibilityDescription: nil)?.withSymbolConfiguration(cfg) {
    let tinted = NSImage(size: sym.size, flipped: false) { r in
        sym.draw(in: r); NSColor.white.set(); r.fill(using: .sourceAtop); return true }
    let s = tinted.size
    tinted.draw(in: CGRect(x: (size - s.width) / 2, y: (size - s.height) / 2, width: s.width, height: s.height))
}
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
