import SwiftUI
import TwinCore

struct TwinCardView: View {
    let viewModel: TwinViewModel
    let twin: TwinRecord
    let isRunning: Bool
    @State private var isHovering: Bool = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .top, spacing: 12) {
                ZStack(alignment: .bottomTrailing) {
                    Image(nsImage: viewModel.icon(for: twin))
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: 58, height: 58)
                        .shadow(color: .black.opacity(0.16), radius: 6, y: 3)

                    if isRunning {
                        Circle()
                            .fill(Color.green)
                            .frame(width: 13, height: 13)
                            .overlay(Circle().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 2))
                            .offset(x: 2, y: 2)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(twin.displayName)
                        .font(.system(size: 14.5, weight: .semibold))
                        .lineLimit(1)

                    Text("Twin of \(twin.originalAppName)")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    HStack(spacing: 5) {
                        PillBadge(text: twin.label, color: twin.tagColor.swiftUIColor)
                        PillBadge(text: twin.mode.shortLabel, color: TwinTheme.modeColor(twin.mode))
                    }
                    .padding(.top, 2)
                }

                Spacer(minLength: 0)

                Menu {
                    actionMenuItems
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 16))
                        .foregroundStyle(.secondary)
                }
                .menuStyle(.borderlessButton)
                .frame(width: 24, height: 24)
            }

            Divider()

            HStack(spacing: 8) {
                if isRunning {
                    Button {
                        viewModel.launch(twin)
                    } label: {
                        Label("Focus", systemImage: "macwindow")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
                    .controlSize(.small)

                    Button {
                        viewModel.quit(twin)
                    } label: {
                        Image(systemName: "stop.fill")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Quit \(twin.displayName)")
                } else {
                    Button {
                        viewModel.launch(twin)
                    } label: {
                        Label("Launch", systemImage: "play.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                Button {
                    viewModel.editingTwin = twin
                } label: {
                    Image(systemName: "paintbrush")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Edit Icon & Label")

                Button(role: .destructive) {
                    viewModel.requestUninstall(twin)
                } label: {
                    Image(systemName: "trash")
                        .foregroundStyle(.red)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Uninstall & Delete All Files")
            }

            HStack {
                HStack(spacing: 5) {
                    Circle()
                        .fill(isRunning ? Color.green : Color.secondary.opacity(0.45))
                        .frame(width: 6, height: 6)
                    Text(isRunning ? "Running" : "Stopped")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(isRunning ? Color.green : Color.secondary)
                }
                Spacer()
                Text(TwinStore.formattedBytes(twin.cachedDiskSizeBytes ?? 0))
                    .font(.system(size: 10.5, design: .monospaced))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: TwinTheme.cardRadius)
                .fill(Color(nsColor: .controlBackgroundColor))
                .shadow(color: .black.opacity(isHovering ? 0.12 : 0.05), radius: isHovering ? 12 : 6, y: isHovering ? 5 : 2)
        )
        .overlay(
            RoundedRectangle(cornerRadius: TwinTheme.cardRadius)
                .strokeBorder(isRunning ? Color.green.opacity(0.45) : Color.primary.opacity(isHovering ? 0.16 : 0.08), lineWidth: isRunning ? 1.5 : 1)
        )
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.15)) {
                isHovering = hovering
            }
        }
        .onTapGesture(count: 2) {
            viewModel.launch(twin)
        }
        .contextMenu { actionMenuItems }
    }

    @ViewBuilder
    private var actionMenuItems: some View {
        Button {
            viewModel.launch(twin)
        } label: {
            Label(isRunning ? "Focus Window" : "Launch Twin", systemImage: "play.fill")
        }
        if isRunning {
            Button {
                viewModel.quit(twin)
            } label: {
                Label("Quit Twin", systemImage: "stop.circle")
            }
        }
        Divider()
        Button {
            viewModel.editingTwin = twin
        } label: {
            Label("Edit Icon & Name…", systemImage: "paintbrush")
        }
        Button {
            viewModel.inspectingTwin = twin
        } label: {
            Label("Inspect Isolation Info", systemImage: "info.circle")
        }
        Button {
            viewModel.revealAppInFinder(twin)
        } label: {
            Label("Reveal App in Finder", systemImage: "folder")
        }
        Button {
            viewModel.openDataFolder(twin)
        } label: {
            Label("Open Isolated Data Folder", systemImage: "externaldrive")
        }
        Divider()
        Button {
            viewModel.resetData(twin)
        } label: {
            Label("Reset Data (Fresh Sign-In)", systemImage: "arrow.counterclockwise")
        }
        Button(role: .destructive) {
            viewModel.requestUninstall(twin)
        } label: {
            Label("Uninstall & Delete All Files…", systemImage: "trash")
        }
    }
}

struct TwinListRowView: View {
    let viewModel: TwinViewModel
    let twin: TwinRecord
    let isRunning: Bool

    var body: some View {
        HStack(spacing: 14) {
            ZStack(alignment: .bottomTrailing) {
                Image(nsImage: viewModel.icon(for: twin))
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 40, height: 40)
                if isRunning {
                    Circle()
                        .fill(.green)
                        .frame(width: 10, height: 10)
                        .overlay(Circle().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
                }
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(twin.displayName)
                    .font(.system(size: 13.5, weight: .semibold))
                Text("\(twin.originalAppName) · \(twin.twinBundleIdentifier)")
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            PillBadge(text: twin.label, color: twin.tagColor.swiftUIColor)
            PillBadge(text: twin.mode.shortLabel, color: TwinTheme.modeColor(twin.mode))

            Text(TwinStore.formattedBytes(twin.cachedDiskSizeBytes ?? 0))
                .font(.system(size: 11.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 72, alignment: .trailing)

            Button(isRunning ? "Focus" : "Launch") {
                viewModel.launch(twin)
            }
            .buttonStyle(.borderedProminent)
            .tint(isRunning ? .green : .accentColor)
            .controlSize(.small)

            if isRunning {
                Button {
                    viewModel.quit(twin)
                } label: {
                    Image(systemName: "stop.fill")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }

            Button {
                viewModel.editingTwin = twin
            } label: {
                Image(systemName: "paintbrush")
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button(role: .destructive) {
                viewModel.requestUninstall(twin)
            } label: {
                Image(systemName: "trash")
                    .foregroundStyle(.red)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }
}
