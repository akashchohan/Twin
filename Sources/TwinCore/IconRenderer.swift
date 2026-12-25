import AppKit
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum IconRendererError: LocalizedError {
    case failedToRender
    case failedToCreateICNS(String)

    public var errorDescription: String? {
        switch self {
        case .failedToRender:
            return "Could not render the twin icon bitmap."
        case .failedToCreateICNS(let detail):
            return "Could not package the .icns icon file: \(detail)"
        }
    }
}

public final class IconRenderer: @unchecked Sendable {
    public static let shared = IconRenderer()

    private init() {}

    public func sourceIcon(forAppPath appPath: String) -> NSImage {
        let appURL = URL(fileURLWithPath: appPath)
        let contentsURL = appURL.appendingPathComponent("Contents", isDirectory: true)
        let resourcesURL = contentsURL.appendingPathComponent("Resources", isDirectory: true)
        let infoPlistURL = contentsURL.appendingPathComponent("Info.plist")

        // 1. Prefer reading the native .icns directly from Contents/Resources for crisp 1024x1024 output.
        if let plistData = try? Data(contentsOf: infoPlistURL),
           let plist = (try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil)) as? [String: Any],
           let rawIconFile = plist["CFBundleIconFile"] as? String,
           !rawIconFile.isEmpty {
            let fileName = rawIconFile.hasSuffix(".icns") ? rawIconFile : "\(rawIconFile).icns"
            let icnsURL = resourcesURL.appendingPathComponent(fileName)
            if let img = loadHighestResIcon(from: icnsURL) {
                return img
            }
        }

        // 2. Fallback: look for standard icon filenames inside Resources/.
        for candidate in ["AppIcon.icns", "electron.icns", "icon.icns", "TwinIcon.icns"] {
            let icnsURL = resourcesURL.appendingPathComponent(candidate)
            if let img = loadHighestResIcon(from: icnsURL) {
                return img
            }
        }

        // 3. Final fallback for Assets.car-only apps: NSWorkspace.
        let icon = NSWorkspace.shared.icon(forFile: appPath)
        icon.size = NSSize(width: 1024, height: 1024)
        return icon
    }

    /// A small icon for lists. Drawing full-size icons for every installed app costs hundreds of megabytes.
    public func thumbnail(forAppPath appPath: String, pixels: Int = 128) -> NSImage {
        let resources = URL(fileURLWithPath: appPath).appendingPathComponent("Contents/Resources", isDirectory: true)
        let plistURL = URL(fileURLWithPath: appPath).appendingPathComponent("Contents/Info.plist")
        if let data = try? Data(contentsOf: plistURL),
           let plist = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any],
           let name = plist["CFBundleIconFile"] as? String, !name.isEmpty {
            let file = name.hasSuffix(".icns") ? name : "\(name).icns"
            if let image = thumbnail(ofImageAt: resources.appendingPathComponent(file), pixels: pixels) { return image }
        }
        let icon = NSWorkspace.shared.icon(forFile: appPath)
        guard let small = rasterize(image: icon, size: pixels) else { return icon }
        return NSImage(cgImage: small, size: NSSize(width: pixels / 2, height: pixels / 2))
    }

    public func thumbnail(ofImageAt url: URL, pixels: Int = 128) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        // Icon files hold several sizes; start from the smallest one that is big enough.
        var best: (index: Int, width: Int)?
        for index in 0..<CGImageSourceGetCount(source) {
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            guard let width = properties?[kCGImagePropertyPixelWidth] as? Int else { continue }
            guard let current = best else { best = (index, width); continue }
            let isBetter = current.width < pixels ? width > current.width : (width >= pixels && width < current.width)
            if isBetter { best = (index, width) }
        }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: pixels
        ]
        guard let best, let image = CGImageSourceCreateThumbnailAtIndex(source, best.index, options as CFDictionary) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: pixels / 2, height: pixels / 2))
    }

    private func loadHighestResIcon(from url: URL) -> NSImage? {
        guard FileManager.default.fileExists(atPath: url.path),
              let src = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return nil
        }
        let count = CGImageSourceGetCount(src)
        var bestCG: CGImage?
        var bestPixels = 0
        for i in 0..<count {
            guard let cg = CGImageSourceCreateImageAtIndex(src, i, nil) else { continue }
            let area = cg.width * cg.height
            if area > bestPixels {
                bestPixels = area
                bestCG = cg
            }
        }
        guard let finalCG = bestCG else { return nil }
        return NSImage(cgImage: finalCG, size: NSSize(width: 1024, height: 1024))
    }

    public func defaultWebAppIcon(name: String, color: CodableColor) -> NSImage {
        let size: CGFloat = 1024
        return NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let insetRect = rect.insetBy(dx: 100, dy: 100)
            let path = self.squirclePath(in: insetRect, cornerFraction: 0.225)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -18), blur: 34, color: CGColor(gray: 0, alpha: 0.28))
            ctx.addPath(path)
            ctx.setFillColor(color.cgColor)
            ctx.fillPath()
            ctx.restoreGState()

            ctx.saveGState()
            ctx.addPath(path)
            ctx.clip()
            let gradColors = [
                CGColor(red: 1, green: 1, blue: 1, alpha: 0.22),
                CGColor(red: 0, green: 0, blue: 0, alpha: 0.16)
            ]
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: gradColors as CFArray, locations: [0, 1]) {
                ctx.drawLinearGradient(gradient, start: CGPoint(x: insetRect.midX, y: insetRect.maxY), end: CGPoint(x: insetRect.midX, y: insetRect.minY), options: [])
            }
            ctx.restoreGState()

            let initials = self.makeInitials(from: name)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: initials.count == 1 ? 420 : 320, weight: .bold),
                .foregroundColor: NSColor.white
            ]
            let attrStr = NSAttributedString(string: initials, attributes: attrs)
            let textSize = attrStr.size()
            let textRect = CGRect(
                x: insetRect.midX - textSize.width / 2,
                y: insetRect.midY - textSize.height / 2 + 12,
                width: textSize.width,
                height: textSize.height
            )
            attrStr.draw(in: textRect)
            return true
        }
    }

    /// The default web icon as a bitmap. Its shadow draws a visible box when SwiftUI scales the live version.
    public func webIcon(name: String, color: CodableColor, pixels: Int = 512) -> NSImage {
        let icon = defaultWebAppIcon(name: name, color: color)
        guard let bitmap = rasterize(image: icon, size: pixels) else { return icon }
        return NSImage(cgImage: bitmap, size: NSSize(width: pixels / 2, height: pixels / 2))
    }

    public func render(baseIcon: NSImage, config: TwinIconConfig, size: CGFloat = 1024) -> NSImage {
        let baseCG = rasterize(image: baseIcon, size: Int(size))
        let canvasSize = Int(size)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: canvasSize,
                  height: canvasSize,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else {
            return baseIcon
        }

        let fullRect = CGRect(x: 0, y: 0, width: size, height: size)
        ctx.interpolationQuality = .high

        // Main stylized layer
        let effectiveBase: CGImage?
        if config.style == .customImage, let customPath = config.customImagePath,
           let customImg = NSImage(contentsOfFile: customPath) {
            effectiveBase = rasterizeCustomSquircle(image: customImg, size: canvasSize)
        } else {
            effectiveBase = baseCG
        }

        if let img = effectiveBase {
            switch config.style {
            case .original, .customImage:
                ctx.draw(img, in: fullRect)

            case .blackAndWhite:
                let bw = applyMonochrome(to: img, contrast: config.contrast) ?? img
                ctx.draw(bw, in: fullRect)

            case .tinted:
                let tinted = applyTint(to: img, color: config.tintColor, contrast: config.contrast) ?? img
                ctx.draw(tinted, in: fullRect)

            case .inverted:
                let inverted = applyInvert(to: img) ?? img
                ctx.draw(inverted, in: fullRect)

            case .twinSplit:
                let bw = applyMonochrome(to: img, contrast: config.contrast) ?? img
                // Left half original color
                ctx.saveGState()
                let leftPath = CGMutablePath()
                leftPath.move(to: CGPoint(x: 0, y: 0))
                leftPath.addLine(to: CGPoint(x: size * 0.42, y: 0))
                leftPath.addLine(to: CGPoint(x: size * 0.58, y: size))
                leftPath.addLine(to: CGPoint(x: 0, y: size))
                leftPath.closeSubpath()
                ctx.addPath(leftPath)
                ctx.clip()
                ctx.draw(img, in: fullRect)
                ctx.restoreGState()

                // Right half crisp B&W
                ctx.saveGState()
                let rightPath = CGMutablePath()
                rightPath.move(to: CGPoint(x: size * 0.42, y: 0))
                rightPath.addLine(to: CGPoint(x: size, y: 0))
                rightPath.addLine(to: CGPoint(x: size, y: size))
                rightPath.addLine(to: CGPoint(x: size * 0.58, y: size))
                rightPath.closeSubpath()
                ctx.addPath(rightPath)
                ctx.clip()
                ctx.draw(bw, in: fullRect)
                ctx.restoreGState()

                // Clean diagonal divider line clipped to alpha mask of icon
                ctx.saveGState()
                ctx.clip(to: fullRect, mask: img)
                ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.92))
                ctx.setLineWidth(size * 0.018)
                ctx.setLineCap(.round)
                ctx.move(to: CGPoint(x: size * 0.42, y: size * 0.08))
                ctx.addLine(to: CGPoint(x: size * 0.58, y: size * 0.92))
                ctx.strokePath()
                ctx.restoreGState()

            case .twinDouble:
                let bw = applyMonochrome(to: img, contrast: config.contrast * 0.95) ?? img
                let backRect = CGRect(x: size * 0.14, y: size * 0.13, width: size * 0.78, height: size * 0.78)
                let frontRect = CGRect(x: size * 0.03, y: size * 0.05, width: size * 0.80, height: size * 0.80)

                // Back monochrome twin ghost
                ctx.saveGState()
                ctx.setAlpha(0.72)
                ctx.setShadow(offset: CGSize(width: 0, height: -size * 0.01), blur: size * 0.025, color: CGColor(gray: 0, alpha: 0.35))
                ctx.draw(bw, in: backRect)
                ctx.restoreGState()

                // Front primary card with drop shadow
                ctx.saveGState()
                ctx.setShadow(offset: CGSize(width: -size * 0.012, height: -size * 0.018), blur: size * 0.035, color: CGColor(gray: 0, alpha: 0.45))
                ctx.draw(img, in: frontRect)
                ctx.restoreGState()
            }
        }

        // Optional outer squircle frame ring
        if config.showRing {
            let ringInset = size * 0.095
            let ringRect = fullRect.insetBy(dx: ringInset, dy: ringInset)
            let ringPath = squirclePath(in: ringRect, cornerFraction: 0.225)
            ctx.saveGState()
            ctx.setStrokeColor(config.ringColor.cgColor)
            ctx.setLineWidth(size * 0.038)
            ctx.addPath(ringPath)
            ctx.strokePath()

            ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.45))
            ctx.setLineWidth(size * 0.008)
            ctx.addPath(ringPath)
            ctx.strokePath()
            ctx.restoreGState()
        }

        // Optional pill badge stamp
        let trimmedBadge = config.badgeText.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedBadge.isEmpty {
            let displayBadge = String(trimmedBadge.prefix(6)).uppercased()
            drawBadge(displayBadge, in: ctx, canvasSize: size, color: config.badgeColor, position: config.badgePosition)
        }

        guard let outCG = ctx.makeImage() else {
            return baseIcon
        }
        let result = NSImage(cgImage: outCG, size: NSSize(width: size, height: size))
        return result
    }

    public func writeICNS(image: NSImage, to destinationURL: URL) throws {
        let fm = FileManager.default
        let parent = destinationURL.deletingLastPathComponent()
        if !fm.fileExists(atPath: parent.path) {
            try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        if fm.fileExists(atPath: destinationURL.path) {
            try fm.removeItem(at: destinationURL)
        }

        // Include standard macOS ICNS representations (16..1024 px).
        let sizes = [16, 32, 64, 128, 256, 512, 1024]
        guard let dest = CGImageDestinationCreateWithURL(
            destinationURL as CFURL,
            UTType.icns.identifier as CFString,
            sizes.count,
            nil
        ) else {
            throw IconRendererError.failedToCreateICNS("CGImageDestinationCreateWithURL returned nil")
        }

        for pixels in sizes {
            guard let cg = rasterize(image: image, size: pixels) else {
                throw IconRendererError.failedToRender
            }
            CGImageDestinationAddImage(dest, cg, nil)
        }

        if !CGImageDestinationFinalize(dest) {
            throw IconRendererError.failedToCreateICNS("CGImageDestinationFinalize failed")
        }
    }

    public func savePNGPreview(image: NSImage, to destinationURL: URL, size: Int = 512) throws {
        guard let cg = rasterize(image: image, size: size) else {
            throw IconRendererError.failedToRender
        }
        let parent = destinationURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: parent.path) {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        }
        try writePNG(cgImage: cg, to: destinationURL)
    }

    public func applyFinderIcon(image: NSImage, to appURL: URL) {
        NSWorkspace.shared.setIcon(image, forFile: appURL.path, options: [])
    }

    // MARK: - Filters & Drawing Helpers

    private func rasterize(image: NSImage, size: Int) -> CGImage? {
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: size,
                  height: size,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        ctx.interpolationQuality = .high
        let rect = CGRect(x: 0, y: 0, width: size, height: size)
        var proposed = NSRect(origin: .zero, size: NSSize(width: size, height: size))
        if let cg = image.cgImage(forProposedRect: &proposed, context: nil, hints: nil) {
            ctx.draw(cg, in: rect)
            return ctx.makeImage()
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        image.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1.0)
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()
    }

    private func rasterizeCustomSquircle(image: NSImage, size: Int) -> CGImage? {
        let fSize = CGFloat(size)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: nil,
                  width: size,
                  height: size,
                  bitsPerComponent: 8,
                  bytesPerRow: 0,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ),
              let sourceCG = rasterize(image: image, size: size)
        else { return nil }

        let insetRect = CGRect(x: fSize * 0.098, y: fSize * 0.098, width: fSize * 0.804, height: fSize * 0.804)
        let path = squirclePath(in: insetRect, cornerFraction: 0.225)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -fSize * 0.015), blur: fSize * 0.032, color: CGColor(gray: 0, alpha: 0.30))
        ctx.addPath(path)
        ctx.setFillColor(CGColor(gray: 1, alpha: 1))
        ctx.fillPath()
        ctx.restoreGState()

        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        // Aspect-fill crop
        let srcW = CGFloat(sourceCG.width)
        let srcH = CGFloat(sourceCG.height)
        let scale = max(insetRect.width / max(srcW, 1), insetRect.height / max(srcH, 1))
        let drawW = srcW * scale
        let drawH = srcH * scale
        let drawRect = CGRect(
            x: insetRect.midX - drawW / 2,
            y: insetRect.midY - drawH / 2,
            width: drawW,
            height: drawH
        )
        ctx.draw(sourceCG, in: drawRect)
        ctx.restoreGState()
        return ctx.makeImage()
    }

    private func applyMonochrome(to image: CGImage, contrast: Double) -> CGImage? {
        let clampedContrast = max(0.75, min(1.75, contrast))
        return transformPixels(of: image) { r, g, b, _ in
            let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
            let adjusted = clamp01((lum - 0.5) * clampedContrast + 0.5 + 0.015)
            return (adjusted, adjusted, adjusted)
        }
    }

    private func applyTint(to image: CGImage, color: CodableColor, contrast: Double) -> CGImage? {
        let clampedContrast = max(0.75, min(1.6, contrast))
        return transformPixels(of: image) { r, g, b, _ in
            let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
            let cLum = clamp01((lum - 0.5) * clampedContrast + 0.5)
            // Rich duotone blend: shadows lean into tint color, highlights glow softly toward tinted white.
            let nr: Double
            let ng: Double
            let nb: Double
            if cLum < 0.55 {
                let t = cLum / 0.55
                nr = color.red * (0.28 + 0.72 * t)
                ng = color.green * (0.28 + 0.72 * t)
                nb = color.blue * (0.28 + 0.72 * t)
            } else {
                let t = (cLum - 0.55) / 0.45
                nr = color.red + (1.0 - color.red) * (t * 0.88)
                ng = color.green + (1.0 - color.green) * (t * 0.88)
                nb = color.blue + (1.0 - color.blue) * (t * 0.88)
            }
            return (clamp01(nr), clamp01(ng), clamp01(nb))
        }
    }

    private func applyInvert(to image: CGImage) -> CGImage? {
        return transformPixels(of: image) { r, g, b, _ in
            (1.0 - r, 1.0 - g, 1.0 - b)
        }
    }

    private func clamp01(_ v: Double) -> Double {
        max(0.0, min(1.0, v))
    }

    private func transformPixels(
        of image: CGImage,
        transform: (Double, Double, Double, Double) -> (Double, Double, Double)
    ) -> CGImage? {
        let width = image.width
        let height = image.height
        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var buffer = [UInt8](repeating: 0, count: bytesPerRow * height)
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                  data: &buffer,
                  width: width,
                  height: height,
                  bitsPerComponent: 8,
                  bytesPerRow: bytesPerRow,
                  space: colorSpace,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }

        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        let pixelCount = width * height
        for i in 0..<pixelCount {
            let offset = i * 4
            let aByte = buffer[offset + 3]
            if aByte == 0 { continue }
            let a = Double(aByte) / 255.0
            // Un-premultiply before color transform, then re-premultiply!
            let r = clamp01((Double(buffer[offset]) / 255.0) / a)
            let g = clamp01((Double(buffer[offset + 1]) / 255.0) / a)
            let b = clamp01((Double(buffer[offset + 2]) / 255.0) / a)
            let (nr, ng, nb) = transform(r, g, b, a)
            buffer[offset] = UInt8(clamp01(nr * a) * 255.0 + 0.5)
            buffer[offset + 1] = UInt8(clamp01(ng * a) * 255.0 + 0.5)
            buffer[offset + 2] = UInt8(clamp01(nb * a) * 255.0 + 0.5)
        }

        return ctx.makeImage()
    }

    private func drawBadge(_ text: String, in ctx: CGContext, canvasSize: CGFloat, color: CodableColor, position: BadgePosition) {
        let isShort = text.count <= 2
        let fontSize = canvasSize * (isShort ? 0.165 : (text.count <= 4 ? 0.118 : 0.098))
        let font = NSFont.systemFont(ofSize: fontSize, weight: .black)

        let textColor: NSColor = isLightColor(color) ? NSColor(white: 0.08, alpha: 1) : .white
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textColor,
            .kern: isShort ? 0 : canvasSize * 0.008
        ]
        let attrStr = NSAttributedString(string: text, attributes: attrs)
        let textSize = attrStr.size()

        let hPad = canvasSize * (isShort ? 0.055 : 0.068)
        let vPad = canvasSize * 0.036
        let pillH = max(canvasSize * 0.21, textSize.height + vPad * 1.4)
        let pillW = isShort ? max(pillH, textSize.width + hPad * 1.5) : max(canvasSize * 0.34, textSize.width + hPad * 1.8)
        let margin = canvasSize * 0.055

        let pillOrigin: CGPoint
        switch position {
        case .bottomRight:
            pillOrigin = CGPoint(x: canvasSize - pillW - margin, y: margin)
        case .bottomLeft:
            pillOrigin = CGPoint(x: margin, y: margin)
        case .topRight:
            pillOrigin = CGPoint(x: canvasSize - pillW - margin, y: canvasSize - pillH - margin)
        }

        let pillRect = CGRect(origin: pillOrigin, size: CGSize(width: pillW, height: pillH))
        let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillH / 2, cornerHeight: pillH / 2, transform: nil)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -canvasSize * 0.014), blur: canvasSize * 0.032, color: CGColor(gray: 0, alpha: 0.42))
        ctx.addPath(pillPath)
        ctx.setFillColor(color.cgColor)
        ctx.fillPath()
        ctx.restoreGState()

        // Crisp white rim for contrast on any Dock background
        ctx.saveGState()
        ctx.addPath(pillPath)
        ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.92))
        ctx.setLineWidth(canvasSize * 0.018)
        ctx.strokePath()
        ctx.restoreGState()

        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let drawPoint = CGPoint(
            x: pillRect.midX - textSize.width / 2,
            y: pillRect.midY - textSize.height / 2 + canvasSize * 0.004
        )
        attrStr.draw(at: drawPoint)
        NSGraphicsContext.restoreGraphicsState()
    }

    private func isLightColor(_ color: CodableColor) -> Bool {
        let luminance = 0.299 * color.red + 0.587 * color.green + 0.114 * color.blue
        return luminance > 0.65
    }

    public func squirclePath(in rect: CGRect, cornerFraction: CGFloat) -> CGPath {
        let r = min(rect.width, rect.height) * cornerFraction
        return CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil)
    }

    private func makeInitials(from name: String) -> String {
        let words = name.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        if words.count >= 2 {
            return String(words[0].prefix(1) + words[1].prefix(1)).uppercased()
        }
        return String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(2)).uppercased()
    }

    private func writePNG(cgImage: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw IconRendererError.failedToRender
        }
        CGImageDestinationAddImage(dest, cgImage, nil)
        if !CGImageDestinationFinalize(dest) {
            throw IconRendererError.failedToRender
        }
    }
}
