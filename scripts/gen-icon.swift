#!/usr/bin/env swift
// Generates AppIcon.icns from a programmatically drawn icon.
import AppKit

let canvas = 1024
let size = NSSize(width: canvas, height: canvas)
let image = NSImage(size: size)

image.lockFocus()
let ctx = NSGraphicsContext.current!.cgContext

// Background: rounded rect with blue gradient
let bgRect = CGRect(x: 0, y: 0, width: canvas, height: canvas)
let bgPath = CGPath(roundedRect: bgRect, cornerWidth: 220, cornerHeight: 220, transform: nil)
ctx.addPath(bgPath)
ctx.clip()

let gradient = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(),
    colors: [
        CGColor(red: 0.15, green: 0.45, blue: 0.85, alpha: 1.0),
        CGColor(red: 0.10, green: 0.30, blue: 0.65, alpha: 1.0),
    ] as CFArray,
    locations: [0.0, 1.0]
)!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: canvas), end: .zero, options: [])

// Draw sync arrows symbol in white, centered
let config = NSImage.SymbolConfiguration(pointSize: 420, weight: .medium)
    .applying(.init(paletteColors: [.white]))
if let symbol = NSImage(systemSymbolName: "arrow.triangle.2.circlepath", accessibilityDescription: nil)?
    .withSymbolConfiguration(config) {
    let s = symbol.size
    let x = (CGFloat(canvas) - s.width) / 2
    let y = (CGFloat(canvas) - s.height) / 2
    symbol.draw(in: NSRect(x: x, y: y, width: s.width, height: s.height))
}

image.unlockFocus()

// Save 1024x1024 base PNG
guard let tiff = image.tiffRepresentation,
      let bitmap = NSBitmapImageRep(data: tiff),
      let png = bitmap.representation(using: .png, properties: [:]) else {
    fprint("Failed to render icon")
    exit(1)
}

let baseDir = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let basePath = "\(baseDir)/icon_1024.png"
try! png.write(to: URL(fileURLWithPath: basePath))

// Generate iconset
let iconsetDir = "\(baseDir)/AppIcon.iconset"
try? FileManager.default.removeItem(atPath: iconsetDir)
try! FileManager.default.createDirectory(atPath: iconsetDir, withIntermediateDirectories: true)

let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024),
]

for (name, px) in sizes {
    let resized = NSImage(size: NSSize(width: px, height: px))
    resized.lockFocus()
    image.draw(in: NSRect(x: 0, y: 0, width: px, height: px))
    resized.unlockFocus()
    if let t = resized.tiffRepresentation,
       let b = NSBitmapImageRep(data: t),
       let p = b.representation(using: .png, properties: [:]) {
        try! p.write(to: URL(fileURLWithPath: "\(iconsetDir)/\(name)"))
    }
}

// Convert to icns
let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconsetDir, "-o", "\(baseDir)/AppIcon.icns"]
try! proc.run()
proc.waitUntilExit()

// Cleanup
try? FileManager.default.removeItem(atPath: basePath)
try? FileManager.default.removeItem(atPath: iconsetDir)

print("Generated \(baseDir)/AppIcon.icns")

func fprint(_ s: String) { FileHandle.standardError.write(Data((s + "\n").utf8)) }
