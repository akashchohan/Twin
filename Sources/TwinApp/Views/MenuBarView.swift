import SwiftUI
import TwinCore

struct MenuBarView: View {
    let viewModel: TwinViewModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Twin")
                    .font(.system(size: 13, weight: .bold))
                Spacer()
                Text("\(viewModel.runningTwinIDs.count) running")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 8)
            .padding(.top, 4)

            Divider()

            if viewModel.twins.isEmpty {
                Text("No twin apps yet.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .padding(8)
            } else {
                ForEach(viewModel.twins.prefix(12)) { twin in
                    let running = viewModel.runningTwinIDs.contains(twin.id)
                    HStack(spacing: 8) {
                        Image(nsImage: viewModel.icon(for: twin))
                            .resizable()
                            .interpolation(.high)
                            .scaledToFit()
                            .frame(width: 22, height: 22)
                        VStack(alignment: .leading, spacing: 0) {
                            Text(twin.displayName)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                            Text(twin.label)
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if running {
                            Circle().fill(.green).frame(width: 6, height: 6)
                            Button("Quit") {
                                viewModel.quit(twin)
                            }
                            .buttonStyle(.borderless)
                            .font(.system(size: 10.5))
                        }
                        Button(running ? "Open" : "Launch") {
                            viewModel.launch(twin)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.mini)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                }
            }

            Divider()

            Button {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
            } label: {
                Label("Open Twin Manager", systemImage: "macwindow")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)

            Button {
                NSApp.activate(ignoringOtherApps: true)
                openWindow(id: "main")
                viewModel.selection = .browseApps
            } label: {
                Label("New Twin…", systemImage: "plus.square.on.square")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)

            Divider()

            Button {
                NSApp.terminate(nil)
            } label: {
                Text("Quit Twin")
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
        }
        .padding(6)
        .frame(width: 280)
    }
}
