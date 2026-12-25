import SwiftUI

struct AboutView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.twinTheme) private var theme
    @Environment(\.colorScheme) private var scheme

    private var linkColor: Color { scheme == .dark ? theme.glowA : theme.accent }

    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    var body: some View {
        VStack(spacing: 22) {
            VStack(spacing: 10) {
                TwinMark(size: 96)
                    .shadow(color: theme.glowA.opacity(0.45), radius: 26)
                Text("Twin by Cauta")
                    .font(.system(size: 24, weight: .bold))
                Text("Use two accounts of the same Mac app at the same time.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                if !version.isEmpty {
                    Text("Version \(version) · Public beta")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)
                }
            }

            VStack(spacing: 12) {
                card("Akash Chohan", role: "Founder",
                     detail: "Engineer working on intelligent sensing, embedded electronics and on-device AI. Built the first version of Twin in a day.") {
                    link("GitHub", "https://github.com/akashchohan")
                    link("LinkedIn", "https://www.linkedin.com/in/akashchohan/")
                    link("Website", "https://www.akashchohan.com/")
                }
                card("CautaLabs", role: "Independent research",
                     detail: "Akash’s independent research lab. It builds new human abilities and tests whether people can learn them. Twin is a small tool made along the way.") {
                    link("CautaLabs on GitHub", "https://github.com/akashchohan/cautalabs")
                }
            }

            HStack(spacing: 14) {
                link("Source code", "https://github.com/akashchohan/Twin")
                link("Report a problem", "https://github.com/akashchohan/Twin/issues")
            }
        }
        .padding(28)
        .frame(width: 460)
        .background(ThemeBackdrop())
        .overlay(alignment: .topTrailing) { SheetCloseButton { dismiss() }.padding(16) }
    }

    private func card<Links: View>(_ name: String, role: String, detail: String, @ViewBuilder links: () -> Links) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Text(name).font(.system(size: 14, weight: .semibold))
                PillBadge(text: role, color: linkColor)
            }
            Text(detail)
                .font(.system(size: 12.5))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) { links() }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface(radius: 20)
    }

    private func link(_ title: String, _ address: String) -> some View {
        Link(title, destination: URL(string: address)!)
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(linkColor)
            .help(address)
    }
}
