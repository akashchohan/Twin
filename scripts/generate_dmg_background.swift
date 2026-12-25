import AppKit
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

// Draws the picture behind the DMG window: where to drag the app, and how to open it the first time.
// usage: swift generate_dmg_background.swift <output.tiff> [preview.png]
// Colors are solid because ImageRenderer darkens see-through layers.

private func rgb(_ hex: UInt32) -> Color {
    Color(.sRGB, red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
}

private struct Background: View {
    private let ink = rgb(0x0B2A21), soft = rgb(0x3E6256), green = rgb(0x0B8F68)

    var body: some View {
        VStack(spacing: 0) {
            Text("1.  Drag Twin onto Applications")
                .font(.system(size: 19, weight: .bold))
                .padding(.top, 24)
            Image(systemName: "arrow.right")
                .font(.system(size: 38, weight: .semibold))
                .foregroundStyle(green)
                .frame(height: 176)
            VStack(alignment: .leading, spacing: 11) {
                Text("2.  Open it the first time")
                    .font(.system(size: 19, weight: .bold))
                step("a", "Open **Twin by Cauta** from Applications. macOS shows a warning: click **Done**, not Move to Trash.")
                step("b", "Open **System Settings**, then **Privacy & Security**, and scroll to the bottom.")
                step("c", "Next to Twin by Cauta, click **Open Anyway** and confirm.")
                Text("You do this only once. The warning appears because Twin is not notarized by Apple.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(soft)
                    .padding(.leading, 34)
            }
            .padding(20)
            .frame(width: 592, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.white))
            Spacer(minLength: 0)
        }
        .foregroundStyle(ink)
        .frame(width: 640, height: 460)
        // Larger than the window, so no empty strip shows if it opens bigger.
        .frame(width: 860, height: 640, alignment: .topLeading)
        .background(LinearGradient(colors: [rgb(0xE9FFF5), rgb(0xA9EFD0)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .environment(\.colorScheme, .light)
    }

    private func step(_ letter: String, _ text: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(letter)
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(green))
            Text(text).font(.system(size: 13.5)).fixedSize(horizontal: false, vertical: true)
        }
    }
}

@MainActor private func render(scale: CGFloat) -> CGImage {
    let renderer = ImageRenderer(content: Background())
    renderer.scale = scale
    return renderer.cgImage!
}

@MainActor private func write(_ images: [(CGImage, Double)], to path: String, type: UTType) {
    let destination = CGImageDestinationCreateWithURL(URL(fileURLWithPath: path) as CFURL, type.identifier as CFString, images.count, nil)!
    for (image, dpi) in images {
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi] as CFDictionary)
    }
    guard CGImageDestinationFinalize(destination) else { fputs("Cannot write \(path)\n", stderr); exit(1) }
}

MainActor.assumeIsolated {
    let arguments = CommandLine.arguments
    write([(render(scale: 1), 72), (render(scale: 2), 144)], to: arguments[1], type: .tiff)
    if arguments.count > 2 { write([(render(scale: 2), 144)], to: arguments[2], type: .png) }
}
