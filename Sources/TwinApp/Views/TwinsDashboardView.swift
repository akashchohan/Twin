import SwiftUI
import TwinCore

struct TwinsDashboardView: View {
    let viewModel: TwinViewModel
    let title: String

    private let columns = [GridItem(.adaptive(minimum: 190, maximum: 250), spacing: 18)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if viewModel.twins.isEmpty {
                    welcome
                } else {
                    summary
                    if viewModel.filteredTwins.isEmpty {
                        ContentUnavailableView("No twins here", systemImage: "square.on.square.dashed", description: Text("Try another search."))
                            .padding(.top, 60)
                    } else {
                        GlassGroup(spacing: 18) {
                            LazyVGrid(columns: columns, spacing: 18) {
                                ForEach(viewModel.filteredTwins) { twin in
                                    TwinCardView(viewModel: viewModel, twin: twin)
                                        .transition(.scale(scale: 0.85).combined(with: .opacity))
                                }
                            }
                        }
                        .animation(.spring(duration: 0.4, bounce: 0.25), value: viewModel.filteredTwins.map(\.id))
                    }
                    if viewModel.selection == .allTwins && viewModel.searchText.isEmpty {
                        frequentApps.padding(.top, 8)
                    }
                }
            }
            .padding(24)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle(title)
        .task {
            while !Task.isCancelled {
                await viewModel.refreshFrequentApps()
                try? await Task.sleep(for: .seconds(10 * 60))
            }
        }
        .task { await viewModel.refreshDiskSizes() }
    }

    private var summary: some View {
        HStack(spacing: 10) {
            Text(summaryText)
                .font(.system(size: 13))
                .foregroundStyle(.secondary)
                .contentTransition(.numericText())
                .animation(.default, value: summaryText)
            Spacer()
            if !viewModel.runningTwinIDs.isEmpty {
                Button("Quit All") { viewModel.quitAll() }
                    .glassButton()
                    .controlSize(.small)
            }
        }
        .frame(minHeight: 26)
    }

    private var summaryText: String {
        let running = viewModel.runningTwinIDs.count
        guard running > 0 else { return "Nothing running" }
        let memory = viewModel.totalMemoryBytes
        return "\(running) running" + (memory > 0 ? " · \(TwinStore.formattedBytes(memory)) of memory" : "")
    }

    private var welcome: some View {
        VStack(spacing: 28) {
            VStack(spacing: 14) {
                TwinMark(size: 104)
                Text("Two accounts, side by side")
                    .font(.system(size: 26, weight: .bold))
                Text("Make a second copy of an app with its own sign-in, its own data and its own icon.")
                    .font(.system(size: 14))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 400)
            }
            HStack(spacing: 10) {
                Button {
                    viewModel.selection = .browseApps
                } label: {
                    Label("Choose an App", systemImage: "square.grid.2x2")
                }
                .glassButton(prominent: true)
                Button {
                    viewModel.openCreateCustomWebTwin()
                } label: {
                    Label("Use a Website", systemImage: "globe")
                }
                .glassButton()
            }
            .controlSize(.large)

            frequentApps.frame(maxWidth: 760)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
    }

    @ViewBuilder
    private var frequentApps: some View {
        if !viewModel.frequentApps.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                Text("Apps you use most")
                    .font(.system(size: 13, weight: .semibold))
                    .padding(.leading, 4)
                HStack(spacing: 4) {
                    ForEach(viewModel.frequentApps) { FrequentAppButton(viewModel: viewModel, app: $0) }
                }
                .padding(8)
                .glassSurface(radius: 24)
            }
            .transition(.opacity)
        }
    }
}

/// One of the user's own apps. Clicking it starts a twin of it.
private struct FrequentAppButton: View {
    let viewModel: TwinViewModel
    let app: InstalledAppInfo
    @Environment(\.twinTheme) private var theme
    @State private var isHovering = false

    var body: some View {
        let count = viewModel.twinCount(for: app)
        Button {
            viewModel.openCreateTwin(for: app)
        } label: {
            VStack(spacing: 6) {
                AppIcon(image: viewModel.icon(for: app), size: 46)
                    .shadow(color: theme.glowA.opacity(isHovering ? 0.7 : 0), radius: 14)
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 17))
                            .foregroundStyle(.white, theme.accent)
                            .opacity(isHovering ? 1 : 0)
                    }
                Text(app.name)
                    .font(.system(size: 11.5, weight: .medium))
                    .lineLimit(1)
                Text(count > 0 ? "\(count) twin\(count == 1 ? "" : "s")" : "Make a twin")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(LiftButtonStyle())
        .animation(.smooth(duration: 0.25), value: isHovering)
        .onHover { isHovering = $0 }
        .help("Make a twin of \(app.name)")
    }
}

/// Rises slightly under the pointer and dips when pressed.
struct LiftButtonStyle: ButtonStyle {
    @State private var isHovering = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : (isHovering ? 1.06 : 1))
            .animation(.spring(duration: 0.25, bounce: 0.4), value: isHovering)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
            .onHover { isHovering = $0 }
    }
}
