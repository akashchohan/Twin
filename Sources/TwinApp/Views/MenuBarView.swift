import SwiftUI
import TwinCore

struct MenuBarView: View {
    let viewModel: TwinViewModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Twin by Cauta").font(.system(size: 13, weight: .bold))
                Spacer()
                if viewModel.totalMemoryBytes > 0 {
                    Text(TwinStore.formattedBytes(viewModel.totalMemoryBytes))
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 4)

            if viewModel.twins.isEmpty {
                Text("No twins yet")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(8)
            }
            ScrollView {
                VStack(spacing: 2) {
                    ForEach(viewModel.twins) { MenuBarRow(viewModel: viewModel, twin: $0) }
                }
            }
            .frame(height: min(CGFloat(viewModel.twins.count) * 42, 336))

            Divider().padding(.vertical, 2)

            HStack(spacing: 6) {
                Button("Open Twin") { showMainWindow() }
                Button("New…") {
                    viewModel.selection = .browseApps
                    showMainWindow()
                }
                Spacer()
                Menu {
                    Button("Quit All Twins") { viewModel.quitAll() }
                        .disabled(viewModel.runningTwinIDs.isEmpty)
                    Button("Quit Twin") { NSApp.terminate(nil) }
                } label: {
                    Image(systemName: "power")
                }
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("Quit")
            }
            .glassButton()
            .controlSize(.small)
            .padding(4)
        }
        .padding(8)
        .frame(width: 270)
        .themed(viewModel)
        .task {
            while !Task.isCancelled {
                await viewModel.refreshMemory()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    private func showMainWindow() {
        NSApp.activate(ignoringOtherApps: true)
        openWindow(id: "main")
    }
}

private struct MenuBarRow: View {
    let viewModel: TwinViewModel
    let twin: TwinRecord
    @State private var isHovering = false

    var body: some View {
        let isRunning = viewModel.runningTwinIDs.contains(twin.id)
        HStack(spacing: 9) {
            AppIcon(image: viewModel.icon(for: twin), size: 26)
            VStack(alignment: .leading, spacing: 0) {
                Text(twin.displayName).font(.system(size: 12.5, weight: .medium)).lineLimit(1)
                Text(detail(isRunning)).font(.system(size: 10.5)).foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            if isRunning {
                Button {
                    viewModel.quit(twin)
                } label: {
                    Image(systemName: isHovering ? "xmark.circle.fill" : "circle.fill")
                        .font(.system(size: isHovering ? 14 : 7))
                        .foregroundStyle(isHovering ? AnyShapeStyle(.secondary) : AnyShapeStyle(Color.green))
                        .frame(width: 18, height: 18)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Quit")
                .accessibilityLabel("Quit \(twin.displayName)")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 40)
        .insetSurface(radius: 10, opacity: isHovering ? 0.08 : 0)
        .contentShape(Rectangle())
        .onTapGesture { viewModel.launch(twin) }
        .onHover { isHovering = $0 }
        .accessibilityAddTraits(.isButton)
    }

    private func detail(_ isRunning: Bool) -> String {
        guard isRunning else { return twin.label }
        guard let memory = viewModel.memoryByTwin[twin.id], memory > 0 else { return "Running" }
        return TwinStore.formattedBytes(memory)
    }
}
