// Draws the iPhone Import app icon and writes it as an .icns file.
// Usage: swift scripts/make-icon.swift Resources/AppIcon.icns
// Concept A (docs/superpowers/specs/2026-12-14-install-dmg-design.md): a phone outline with an arrow leaving its
// bottom, on the macOS rounded square. Colours are the app's Ocean tokens (Sources/IPhoneImport/Theme.swift).
import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let accent = CGColor(srgbRed: 0.000, green: 0.393, blue: 0.659, alpha: 1)
let accentDeep = CGColor(srgbRed: 0.000, green: 0.312, blue: 0.544, alpha: 1)
let accentInk = CGColor(srgbRed: 0.952, green: 0.978, blue: 0.999, alpha: 1)
let accentSoft = CGColor(srgbRed: 0.682, green: 0.872, blue: 1.000, alpha: 1)

/// Draws the icon at `px` pixels. Geometry is in 1024-unit space (Apple's macOS icon template: an 824-unit
/// rounded square inset 100 units). Lines get a floor in pixels so they survive at 16 px.
func render(px: Int) -> CGImage {
    let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let k = CGFloat(px) / 1024
    ctx.scaleBy(x: k, y: k)
    ctx.translateBy(x: 0, y: 1024); ctx.scaleBy(x: 1, y: -1)   // y grows downwards, like the design
    let floorUnits = { (minPx: CGFloat) in minPx / k }           // a length in units that is at least minPx pixels

    // Background: the rounded square with a top-to-bottom accent -> accentDeep shift.
    let tile = CGRect(x: 100, y: 100, width: 824, height: 824)
    ctx.saveGState()
    ctx.addPath(CGPath(roundedRect: tile, cornerWidth: 185, cornerHeight: 185, transform: nil))
    ctx.clip()
    let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: [accent, accentDeep] as CFArray,
                              locations: [0, 1])!
    ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: 100), end: CGPoint(x: 512, y: 924), options: [])
    ctx.restoreGState()

    // Phone outline.
    let stroke = max(38, floorUnits(1.4))
    let phone = CGRect(x: 512 - 150, y: 205, width: 300, height: 470)
    ctx.setStrokeColor(accentInk)
    ctx.setLineWidth(stroke)
    ctx.addPath(CGPath(roundedRect: phone.insetBy(dx: stroke / 2, dy: stroke / 2), cornerWidth: 58, cornerHeight: 58,
                       transform: nil))
    ctx.strokePath()
    // Speaker slot, dropped at the smallest sizes where it would only add noise.
    if px >= 64 {
        ctx.setFillColor(accentInk)
        ctx.addPath(CGPath(roundedRect: CGRect(x: 512 - 45, y: 252, width: 90, height: 18), cornerWidth: 9, cornerHeight: 9,
                           transform: nil))
        ctx.fillPath()
    }

    // Arrow: shaft from inside the phone, head below its bottom edge. A background-coloured halo keeps it apart
    // from the phone's bottom line.
    let shaft = max(70, floorUnits(1.6))
    let arrow = CGMutablePath()
    arrow.addRect(CGRect(x: 512 - shaft / 2, y: 430, width: shaft, height: 300))
    arrow.move(to: CGPoint(x: 512 - 125, y: 700))
    arrow.addLine(to: CGPoint(x: 512 + 125, y: 700))
    arrow.addLine(to: CGPoint(x: 512, y: 850))
    arrow.closeSubpath()
    ctx.saveGState()
    ctx.clip(to: CGRect(x: 0, y: phone.maxY - stroke - 20, width: 1024, height: stroke + 40))   // only across the phone's bottom edge
    ctx.setStrokeColor(accentDeep)
    ctx.setLineWidth(max(36, floorUnits(1)))
    ctx.setLineJoin(.round)
    ctx.addPath(arrow); ctx.strokePath()
    ctx.restoreGState()
    ctx.setFillColor(accentSoft)
    ctx.addPath(arrow); ctx.fillPath()

    return ctx.makeImage()!
}

func writePNG(_ image: CGImage, to url: URL) {
    let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else { fatalError("could not write \(url.path)") }
}

let args = CommandLine.arguments
guard args.count == 2 else { print("usage: swift scripts/make-icon.swift <out.icns>"); exit(64) }
let out = URL(fileURLWithPath: args[1])
let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("AppIcon-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }
for base in [16, 32, 128, 256, 512] {
    writePNG(render(px: base), to: iconset.appendingPathComponent("icon_\(base)x\(base).png"))
    writePNG(render(px: base * 2), to: iconset.appendingPathComponent("icon_\(base)x\(base)@2x.png"))
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", iconset.path, "-o", out.path]
try p.run(); p.waitUntilExit()
guard p.terminationStatus == 0 else { print("iconutil failed"); exit(1) }
print("Wrote \(out.path)")
