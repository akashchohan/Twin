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
                }
            }
            .padding(24)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle(title)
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

            if !viewModel.popularApps.isEmpty {
                HStack(spacing: 8) {
                    ForEach(viewModel.popularApps) { app in
                        Button {
                            viewModel.openCreateTwin(for: app)
                        } label: {
                            VStack(spacing: 6) {
                                AppIcon(image: viewModel.icon(for: app), size: 44)
                                Text(app.name)
                                    .font(.system(size: 11, weight: .medium))
                                    .lineLimit(1)
                            }
                            .frame(width: 84)
                            .padding(.vertical, 10)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(LiftButtonStyle())
                        .help("Make a twin of \(app.name)")
                    }
                }
                .padding(8)
                .glassSurface(radius: 24)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 56)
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
