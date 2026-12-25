import SwiftUI
import TwinCore

struct MainView: View {
    @Bindable var viewModel: TwinViewModel

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 205, ideal: 225, max: 260)
        } detail: {
            detailContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(nsColor: .windowBackgroundColor))
                .overlay(alignment: .bottom) {
                    if let toast = viewModel.statusToast {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Text(toast)
                                .font(.system(size: 12.5, weight: .medium))
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.12), lineWidth: 1))
                        .shadow(color: .black.opacity(0.18), radius: 14, y: 6)
                        .padding(.bottom, 22)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.spring(response: 0.3, dampingFraction: 0.85), value: viewModel.statusToast)
        }
        .searchable(text: $viewModel.searchText, placement: .toolbar, prompt: viewModel.selection == .browseApps ? "Search Mac apps…" : "Search twins…")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if viewModel.selection == .allTwins || viewModel.selection == .running || isTagSelection {
                    Picker("View", selection: $viewModel.useGridView) {
                        Image(systemName: "square.grid.2x2").tag(true)
                        Image(systemName: "list.bullet").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .help("Toggle Grid or List view")
                }

                Button {
                    viewModel.openCreateCustomWebTwin()
                } label: {
                    Label("Web Twin", systemImage: "globe")
                }
                .help("Create a standalone Web Twin for any URL")

                Button {
                    viewModel.selection = .browseApps
                } label: {
                    Label("New Twin", systemImage: "plus")
                }
                .buttonStyle(.borderedProminent)
                .help("Browse installed Mac apps to create a Twin")
            }
        }
        .sheet(isPresented: $viewModel.isShowingCreateSheet) {
            CreateTwinSheet(
                viewModel: viewModel,
                sourceApp: viewModel.createSheetApp,
                startsInCustomWebMode: viewModel.isCustomWebModeForCreate
            )
        }
        .sheet(item: $viewModel.editingTwin) { twin in
            EditAppearanceSheet(viewModel: viewModel, twin: twin)
        }
        .sheet(item: $viewModel.uninstallPlan) { plan in
            UninstallSheet(viewModel: viewModel, plan: plan)
        }
        .sheet(item: $viewModel.inspectingTwin) { twin in
            TwinDetailSheet(viewModel: viewModel, twin: twin)
        }
        .alert("Action Failed", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
    }

    private var isTagSelection: Bool {
        if case .tag = viewModel.selection { return true }
        return false
    }

    private var sidebar: some View {
        List(selection: $viewModel.selection) {
            Section("Library") {
                sidebarRow(title: "My Twins", icon: "square.on.square.fill", badge: viewModel.twins.count > 0 ? "\(viewModel.twins.count)" : nil)
                    .tag(SidebarDestination.allTwins)
                sidebarRow(title: "Running Now", icon: "bolt.circle.fill", iconColor: .green, badge: viewModel.runningTwinIDs.count > 0 ? "\(viewModel.runningTwinIDs.count)" : nil)
                    .tag(SidebarDestination.running)
                sidebarRow(title: "Browse Mac Apps", icon: "plus.app.fill", iconColor: .indigo, badge: viewModel.installedApps.count > 0 ? "\(viewModel.installedApps.count)" : nil)
                    .tag(SidebarDestination.browseApps)
            }

            if !viewModel.availableTags.isEmpty {
                Section("Tags") {
                    ForEach(viewModel.availableTags, id: \.self) { tag in
                        let count = viewModel.twins.filter { $0.label == tag }.count
                        let color = viewModel.twins.first(where: { $0.label == tag })?.tagColor.swiftUIColor ?? .secondary
                        sidebarRow(title: tag, icon: "tag.fill", iconColor: color, badge: "\(count)")
                            .tag(SidebarDestination.tag(tag))
                    }
                }
            }

            Section("System") {
                sidebarRow(title: "Storage & Cleanup", icon: "internaldrive.fill", iconColor: .secondary, badge: nil)
                    .tag(SidebarDestination.storage)
                sidebarRow(title: "Settings", icon: "gearshape.fill", iconColor: .secondary, badge: nil)
                    .tag(SidebarDestination.settings)
            }
        }
        .listStyle(.sidebar)
        .safeAreaInset(edge: .bottom) {
            VStack(spacing: 8) {
                Divider()
                HStack(spacing: 8) {
                    Button {
                        viewModel.pickAppFromFinder()
                    } label: {
                        Label("Pick .app…", systemImage: "folder.badge.plus")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
            }
        }
    }

    private func sidebarRow(title: String, icon: String, iconColor: Color = .accentColor, badge: String?) -> some View {
        HStack {
            Label {
                Text(title)
            } icon: {
                Image(systemName: icon)
                    .foregroundStyle(iconColor)
            }
            Spacer()
            if let badge {
                Text(badge)
                    .font(.system(size: 10.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch viewModel.selection ?? .allTwins {
        case .allTwins:
            TwinsDashboardView(viewModel: viewModel, title: "My Twins")
        case .running:
            TwinsDashboardView(viewModel: viewModel, title: "Running Now")
        case .tag(let tag):
            TwinsDashboardView(viewModel: viewModel, title: tag)
        case .browseApps:
            BrowseAppsView(viewModel: viewModel)
        case .storage:
            StorageView(viewModel: viewModel)
        case .settings:
            SettingsView(viewModel: viewModel)
        }
    }
}

extension UninstallPlan: Identifiable {
    public var id: UUID { twin.id }
}
