import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let outputPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "Resources/TwinIcon.icns"
let size: CGFloat = 1024

func makeSquircle(in rect: CGRect, fraction: CGFloat = 0.225) -> CGPath {
    let r = min(rect.width, rect.height) * fraction
    return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
}

func renderIcon(pixels: Int) -> CGImage {
    let s = CGFloat(pixels)
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    let ctx = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.interpolationQuality = .high

    // Outer sleek macOS squircle base (deep obsidian gradient)
    let baseRect = CGRect(x: s * 0.098, y: s * 0.098, width: s * 0.804, height: s * 0.804)
    let basePath = makeSquircle(in: baseRect)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -s * 0.018), blur: s * 0.036, color: CGColor(gray: 0, alpha: 0.34))
    ctx.addPath(basePath)
    ctx.setFillColor(CGColor(red: 0.07, green: 0.07, blue: 0.09, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(basePath)
    ctx.clip()
    let bgColors = [
        CGColor(red: 0.14, green: 0.14, blue: 0.17, alpha: 1),
        CGColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 1)
    ]
    let bgGrad = CGGradient(colorsSpace: cs, colors: bgColors as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(bgGrad, start: CGPoint(x: s * 0.5, y: baseRect.maxY), end: CGPoint(x: s * 0.5, y: baseRect.minY), options: [])

    // Subtle top specular rim
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.16))
    ctx.setLineWidth(s * 0.012)
    ctx.addPath(basePath)
    ctx.strokePath()

    // Back Twin card (crisp monochrome silver-white, offset upper-right)
    let backRect = CGRect(x: s * 0.37, y: s * 0.36, width: s * 0.38, height: s * 0.38)
    let backPath = makeSquircle(in: backRect, fraction: 0.25)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: s * 0.01, height: -s * 0.01), blur: s * 0.025, color: CGColor(gray: 0, alpha: 0.45))
    ctx.addPath(backPath)
    ctx.setFillColor(CGColor(red: 0.88, green: 0.89, blue: 0.91, alpha: 0.94))
    ctx.fillPath()
    ctx.restoreGState()

    // Crisp monochrome back rim (drawn underneath the front card!)
    ctx.saveGState()
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.72))
    ctx.setLineWidth(s * 0.010)
    ctx.addPath(backPath)
    ctx.strokePath()
    ctx.restoreGState()

    // Front Twin card (vibrant indigo-cyan gradient, offset lower-left)
    let frontRect = CGRect(x: s * 0.24, y: s * 0.24, width: s * 0.41, height: s * 0.41)
    let frontPath = makeSquircle(in: frontRect, fraction: 0.25)
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: -s * 0.01, height: -s * 0.02), blur: s * 0.036, color: CGColor(gray: 0, alpha: 0.55))
    ctx.addPath(frontPath)
    ctx.setFillColor(CGColor(red: 0.35, green: 0.32, blue: 0.96, alpha: 1))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(frontPath)
    ctx.clip()
    let cardColors = [
        CGColor(red: 0.42, green: 0.45, blue: 1.0, alpha: 1),
        CGColor(red: 0.08, green: 0.65, blue: 0.78, alpha: 1)
    ]
    let cardGrad = CGGradient(colorsSpace: cs, colors: cardColors as CFArray, locations: [0, 1])!
    ctx.drawLinearGradient(cardGrad, start: CGPoint(x: frontRect.minX, y: frontRect.maxY), end: CGPoint(x: frontRect.maxX, y: frontRect.minY), options: [])
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.42))
    ctx.setLineWidth(s * 0.014)
    ctx.addPath(frontPath)
    ctx.strokePath()
    ctx.restoreGState()

    ctx.restoreGState()
    return ctx.makeImage()!
}

let fm = FileManager.default
let outURL = URL(fileURLWithPath: outputPath)
try? fm.createDirectory(at: outURL.deletingLastPathComponent(), withIntermediateDirectories: true)
if fm.fileExists(atPath: outURL.path) { try? fm.removeItem(at: outURL) }

let sizes = [16, 32, 64, 128, 256, 512, 1024]
guard let dest = CGImageDestinationCreateWithURL(outURL as CFURL, UTType.icns.identifier as CFString, sizes.count, nil) else {
    fputs("Failed to create ICNS destination\n", stderr)
    exit(1)
}
for px in sizes {
    let img = renderIcon(pixels: px)
    CGImageDestinationAddImage(dest, img, nil)
}
if !CGImageDestinationFinalize(dest) {
    fputs("Failed to finalize ICNS\n", stderr)
    exit(1)
}
print("Generated \(outURL.path)")
