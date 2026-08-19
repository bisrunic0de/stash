//
//  Builds Stash's document icon from the app icon.
//
//  Archives handled by Stash showed Finder's blank generic document icon, because
//  the bundle declared no icon for its document types. Rather than hand-drawing a
//  second icon set, this composes the standard macOS page shape — white sheet,
//  folded top-right corner — with the app icon sitting on it, and writes the
//  result as `Stash/Resources/ArchiveDocument.icns`.
//
//  Run: swift scripts/make-document-icon.swift <proje-kökü>
//

import AppKit

let root = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
let source = root.appendingPathComponent("Stash/Assets.xcassets/AppIcon.appiconset/icon_512x512@2x.png")

guard let glyph = NSImage(contentsOf: source) else {
    FileHandle.standardError.write("uygulama ikonu okunamadı: \(source.path)\n".data(using: .utf8)!)
    exit(1)
}

/// One page, drawn fresh at each size rather than scaled, so 16pt stays legible.
func render(_ pixels: Int) -> Data {
    let s = CGFloat(pixels)
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil,
                                     pixelsWide: pixels, pixelsHigh: pixels,
                                     bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB,
                                     bytesPerRow: 0, bitsPerPixel: 0) else {
        fatalError("bitmap ayrılamadı")
    }
    rep.size = NSSize(width: s, height: s)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let margin = s * 0.135
    let left = margin, right = s - margin
    let bottom = s * 0.03, top = s - s * 0.03
    let fold = (right - left) * 0.30

    let page = NSBezierPath()
    page.move(to: NSPoint(x: left, y: bottom))
    page.line(to: NSPoint(x: right, y: bottom))
    page.line(to: NSPoint(x: right, y: top - fold))
    page.line(to: NSPoint(x: right - fold, y: top))
    page.line(to: NSPoint(x: left, y: top))
    page.close()

    NSColor(calibratedWhite: 0.99, alpha: 1).setFill()
    page.fill()
    NSColor(calibratedWhite: 0.72, alpha: 1).setStroke()
    page.lineWidth = max(1, s * 0.006)
    page.stroke()

    // The fold reads as a turned-back corner: a shaded triangle in the notch.
    let corner = NSBezierPath()
    corner.move(to: NSPoint(x: right - fold, y: top))
    corner.line(to: NSPoint(x: right, y: top - fold))
    corner.line(to: NSPoint(x: right - fold, y: top - fold))
    corner.close()
    NSColor(calibratedWhite: 0.85, alpha: 1).setFill()
    corner.fill()
    NSColor(calibratedWhite: 0.72, alpha: 1).setStroke()
    corner.lineWidth = max(1, s * 0.006)
    corner.stroke()

    // App icon, sitting low on the page the way Apple's own document icons do.
    let badge = (right - left) * 0.74
    let badgeRect = NSRect(x: left + ((right - left) - badge) / 2,
                           y: bottom + (top - bottom) * 0.10,
                           width: badge, height: badge)
    glyph.draw(in: badgeRect, from: .zero, operation: .sourceOver, fraction: 1)

    NSGraphicsContext.restoreGraphicsState()

    guard let png = rep.representation(using: .png, properties: [:]) else {
        fatalError("png üretilemedi")
    }
    return png
}

let manager = FileManager.default
let iconset = manager.temporaryDirectory.appendingPathComponent("ArchiveDocument.iconset")
try? manager.removeItem(at: iconset)
try manager.createDirectory(at: iconset, withIntermediateDirectories: true)

// iconutil expects exactly these names.
let variants: [(String, Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32),
    ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256),
    ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]
for (name, pixels) in variants {
    try render(pixels).write(to: iconset.appendingPathComponent("\(name).png"))
}

let destination = root.appendingPathComponent("Stash/Resources/ArchiveDocument.icns")
try manager.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)

let convert = Process()
convert.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
convert.arguments = ["-c", "icns", iconset.path, "-o", destination.path]
try convert.run()
convert.waitUntilExit()
try? manager.removeItem(at: iconset)

guard convert.terminationStatus == 0 else { exit(convert.terminationStatus) }
print("yazıldı: \(destination.path)")
