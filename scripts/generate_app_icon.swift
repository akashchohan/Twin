import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// Draws the Twin icon: one glass tile and its twin, lit in Cauta's green.
// usage: swift generate_app_icon.swift <output.icns> [preview.png]

private func rgb(_ hex: UInt32, _ opacity: Double = 1) -> Color {
    Color(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255, opacity: opacity)
}

private struct TwinIcon: View {
    let pixels: CGFloat

    // Small icons get larger tiles and no fine detail, so the shape still reads in a menu or list.
    private var isSmall: Bool { pixels <= 64 }

    // Colors are solid and mixed by hand: ImageRenderer darkens see-through layers.
    var body: some View {
        let s = pixels
        let plate = RoundedRectangle(cornerRadius: s * 0.185, style: .continuous)
        ZStack {
            RadialGradient(stops: [
                .init(color: rgb(0x1FA87C), location: 0),
                .init(color: rgb(0x147A5E), location: 0.34),
                .init(color: rgb(0x0B3B30), location: 0.68),
                .init(color: rgb(0x061C17), location: 1)
            ], center: .init(x: 0.42, y: 0.56), startRadius: 0, endRadius: s * 0.56)
            tiles
        }
        .frame(width: s * 0.804, height: s * 0.804)
        .clipShape(plate)
        .overlay(plate.strokeBorder(LinearGradient(colors: [rgb(0x5FBF9C), rgb(0x0E3A2F)], startPoint: .top, endPoint: .bottom), lineWidth: max(s * 0.005, 0.5)))
        .shadow(color: .black.opacity(0.32), radius: s * 0.016, y: s * 0.010)
        .frame(width: s, height: s)
    }

    private var tiles: some View {
        let side = pixels * (isSmall ? 0.44 : 0.40)
        let shift = pixels * (isSmall ? 0.086 : 0.080)
        let line = max(pixels * 0.006, 0.75)
        let shape = RoundedRectangle(cornerRadius: side * 0.26, style: .continuous)
        return ZStack {
            shape
                .fill(LinearGradient(colors: [rgb(0xB5F5D6), rgb(0x2F9E7C)], startPoint: .topTrailing, endPoint: .bottomLeading))
                .overlay(shape.strokeBorder(LinearGradient(colors: [rgb(0xF4FFF9), rgb(0x6FCFAE)], startPoint: .topTrailing, endPoint: .bottomLeading), lineWidth: line))
                .frame(width: side, height: side)
                .rotationEffect(.degrees(8))
                .offset(x: shift, y: -shift)
            shape
                .fill(LinearGradient(stops: [
                    .init(color: rgb(0xEAFFD2), location: 0),
                    .init(color: rgb(0x8CFFB4), location: 0.24),
                    .init(color: rgb(0x33F29E), location: 0.52),
                    .init(color: rgb(0x08A899), location: 1)
                ], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(shape.strokeBorder(LinearGradient(colors: [.white, rgb(0x3FD9B4)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: line))
                .frame(width: side, height: side)
                .shadow(color: rgb(0x5CFFB8), radius: pixels * 0.050)
                .shadow(color: rgb(0x04241C, 0.55), radius: pixels * 0.016, y: pixels * 0.012)
                .offset(x: -shift, y: shift)
        }
    }
}

@MainActor private func render(_ pixels: Int) -> CGImage {
    let renderer = ImageRenderer(content: TwinIcon(pixels: CGFloat(pixels)))
    renderer.scale = 1
    return renderer.cgImage!
}

@MainActor private func write(_ images: [CGImage], to path: String, type: UTType) {
    let url = URL(fileURLWithPath: path)
    guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, images.count, nil) else {
        fputs("Cannot write \(path)\n", stderr)
        exit(1)
    }
    images.forEach { CGImageDestinationAddImage(destination, $0, nil) }
    guard CGImageDestinationFinalize(destination) else {
        fputs("Cannot finish \(path)\n", stderr)
        exit(1)
    }
}

let arguments = CommandLine.arguments
let output = arguments.count > 1 ? arguments[1] : "Resources/TwinIcon.icns"
MainActor.assumeIsolated {
    write([16, 32, 64, 128, 256, 512, 1024].map { render($0) }, to: output, type: .icns)
    if arguments.count > 2 { write([render(1024)], to: arguments[2], type: .png) }
}
print("Generated \(output)")
