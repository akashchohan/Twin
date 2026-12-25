import SwiftUI
import TwinCore

struct TwinCardView: View {
    let viewModel: TwinViewModel
    let twin: TwinRecord
    @Environment(\.twinTheme) private var theme
    @State private var isHovering = false

    private var isRunning: Bool { viewModel.runningTwinIDs.contains(twin.id) }
    private var isLaunching: Bool { viewModel.launchingTwinIDs.contains(twin.id) }

    var body: some View {
        VStack(spacing: 12) {
            Button {
                viewModel.launch(twin)
            } label: {
                VStack(spacing: 10) {
                    AppIcon(image: viewModel.icon(for: twin), size: 76)
                        .shadow(color: .black.opacity(0.22), radius: isHovering ? 12 : 7, y: isHovering ? 8 : 4)
                        .scaleEffect(isHovering ? 1.06 : 1)
                        .offset(y: isLaunching ? -8 : 0)
                        .animation(isLaunching ? .easeOut(duration: 0.32).repeatForever(autoreverses: true) : .spring(duration: 0.3), value: isLaunching)
                    VStack(spacing: 4) {
                        Text(twin.displayName)
                            .font(.system(size: 14, weight: .semibold))
                            .lineLimit(1)
                        HStack(spacing: 5) {
                            Circle()
                                .fill(isRunning ? Color.green : twin.tagColor.swiftUIColor)
                                .frame(width: 7, height: 7)
                            Text(status)
                                .contentTransition(.numericText())
                        }
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .animation(.default, value: status)
                    }
                }
                .frame(maxWidth: .infinity)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(isRunning ? "Show" : "Open") \(twin.displayName), \(status)")

            HStack(spacing: 6) {
                if isRunning {
                    action("stop.fill", "Quit") { viewModel.quit(twin) }
                } else {
                    action("play.fill", "Open") { viewModel.launch(twin) }
                }
                action("paintbrush", "Change name and icon") { viewModel.editingTwin = twin }
                action("trash", "Delete") { viewModel.requestUninstall(twin) }
                Menu {
                    menuItems
                } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 26, height: 22)
                }
                .menuStyle(.button)
                .buttonStyle(.borderless)
                .menuIndicator(.hidden)
                .tint(.secondary)
                .fixedSize()
                .help("More")
                .accessibilityLabel("More actions")
            }
            .foregroundStyle(.secondary)
            .opacity(isHovering ? 1 : 0.55)
        }
        .padding(.horizontal, 14)
        .padding(.top, 20)
        .padding(.bottom, 12)
        .glassSurface(radius: 24, tint: isRunning ? theme.accent.opacity(0.14) : nil)
        .shadow(color: theme.glowA.opacity(isHovering ? 0.38 : (isRunning ? 0.22 : 0)), radius: 18)
        .animation(.spring(duration: 0.3, bounce: 0.3), value: isHovering)
        .onHover { isHovering = $0 }
        .contextMenu { menuItems }
    }

    private var status: String {
        if isLaunching { return "Opening…" }
        guard isRunning else { return twin.label }
        guard let memory = viewModel.memoryByTwin[twin.id], memory > 0 else { return "Running" }
        return "Running · \(TwinStore.formattedBytes(memory))"
    }

    private func action(_ symbol: String, _ title: String, perform: @escaping () -> Void) -> some View {
        Button(action: perform) {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .frame(width: 26, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .help(title)
        .accessibilityLabel("\(title) \(twin.displayName)")
    }

    @ViewBuilder
    private var menuItems: some View {
        Button(isRunning ? "Show" : "Open", systemImage: "play.fill") { viewModel.launch(twin) }
        if isRunning {
            Button("Quit", systemImage: "stop.circle") { viewModel.quit(twin) }
            Button("Force Quit", systemImage: "xmark.octagon") { viewModel.quit(twin, force: true) }
        }
        Divider()
        Button("Change Name & Icon…", systemImage: "paintbrush") { viewModel.editingTwin = twin }
        Button("Details…", systemImage: "info.circle") { viewModel.inspectingTwin = twin }
        Button("Show in Finder", systemImage: "folder") { viewModel.revealAppInFinder(twin) }
        Divider()
        Button("Erase Data…", systemImage: "arrow.counterclockwise") { viewModel.resettingTwin = twin }
        Button("Delete…", systemImage: "trash", role: .destructive) { viewModel.requestUninstall(twin) }
    }
}
