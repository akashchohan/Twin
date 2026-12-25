import SwiftUI
import TwinCore

struct MainView: View {
    @Bindable var viewModel: TwinViewModel

    var body: some View {
        NavigationSplitView {
            sidebar
                .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 250)
        } detail: {
            detailContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .safeAreaInset(edge: .top, spacing: 0) {
                    if !viewModel.twinsToReopen.isEmpty { reopenOffer }
                }
                .overlay(alignment: .bottom) { toast }
                .animation(.spring(duration: 0.35, bounce: 0.2), value: viewModel.statusToast)
        }
        .searchable(text: $viewModel.searchText, placement: .toolbar, prompt: viewModel.selection == .browseApps ? "Search apps" : "Search twins")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button("From an App on This Mac", systemImage: "square.grid.2x2") { viewModel.selection = .browseApps }
                    Button("From a Website…", systemImage: "globe") { viewModel.openCreateCustomWebTwin() }
                    Button("Choose an App File…", systemImage: "folder") { viewModel.pickAppFromFinder() }
                } label: {
                    Label("New Twin", systemImage: "plus")
                }
                .help("Create a twin")
            }
        }
        .sheet(isPresented: $viewModel.isShowingCreateSheet) {
            CreateTwinSheet(
                viewModel: viewModel,
                sourceApp: viewModel.createSheetApp,
                startsInCustomWebMode: viewModel.isCustomWebModeForCreate
            )
            .themed(viewModel)
        }
        .sheet(item: $viewModel.editingTwin) { twin in
            EditAppearanceSheet(viewModel: viewModel, twin: twin).themed(viewModel)
        }
        .sheet(item: $viewModel.uninstallPlan) { plan in
            UninstallSheet(viewModel: viewModel, plan: plan).themed(viewModel)
        }
        .sheet(item: $viewModel.inspectingTwin) { twin in
            TwinDetailSheet(viewModel: viewModel, twin: twin).themed(viewModel)
        }
        .sheet(isPresented: $viewModel.isShowingWelcome) {
            WelcomeView(viewModel: viewModel).themed(viewModel)
        }
        .sheet(isPresented: $viewModel.isShowingAbout) {
            AboutView().themed(viewModel)
        }
        .confirmationDialog(
            "Erase everything in “\(viewModel.resettingTwin?.displayName ?? "")”?",
            isPresented: Binding(get: { viewModel.resettingTwin != nil }, set: { if !$0 { viewModel.resettingTwin = nil } }),
            presenting: viewModel.resettingTwin
        ) { twin in
            Button("Erase and Start Fresh", role: .destructive) { viewModel.resetData(twin) }
        } message: { twin in
            Text("This signs you out and permanently deletes the twin’s data. The original \(twin.originalAppName) is not affected.")
        }
        .alert("Something went wrong", isPresented: Binding(
            get: { viewModel.errorMessage != nil },
            set: { if !$0 { viewModel.errorMessage = nil } }
        )) {
            Button("OK", role: .cancel) { viewModel.errorMessage = nil }
        } message: {
            Text(viewModel.errorMessage ?? "")
        }
        .windowBackdrop(ThemeBackdrop(phase: backdropPhase).environment(\.twinTheme, viewModel.theme))
        .themed(viewModel)
        .task { await viewModel.pollMemory() }
    }

    private var backdropPhase: Int {
        switch viewModel.selection ?? .allTwins {
        case .allTwins, .tag: return 0
        case .browseApps: return 1
        case .storage: return 2
        case .settings: return 3
        }
    }

    @ViewBuilder
    private var toast: some View {
        if let message = viewModel.statusToast {
            Label(message, systemImage: "checkmark.circle.fill")
                .font(.system(size: 12.5, weight: .medium))
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .glassSurface(radius: 20)
                .padding(.bottom, 22)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private var reopenOffer: some View {
        let closed = viewModel.twinsToReopen
        return HStack(spacing: 12) {
            HStack(spacing: -10) {
                ForEach(closed.prefix(4)) { AppIcon(image: viewModel.icon(for: $0), size: 34) }
            }
            VStack(alignment: .leading, spacing: 1) {
                Text("Pick up where you left off")
                    .font(.system(size: 13, weight: .semibold))
                Text(closed.count == 1 ? "\(closed[0].displayName) was open last time." : "\(closed.count) twins were open last time.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(closed.count == 1 ? "Reopen" : "Reopen All") { withAnimation { viewModel.reopenTwins() } }
                .glassButton(prominent: true)
            Button("Not Now") { withAnimation { viewModel.twinsToReopen = [] } }
                .glassButton()
        }
        .padding(14)
        .glassSurface(radius: 22)
        .padding(.horizontal, 24)
        .padding(.top, 16)
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    private var sidebar: some View {
        List(selection: $viewModel.selection) {
            Label("My Twins", systemImage: "square.on.square")
                .badge(viewModel.twins.count)
                .tag(SidebarDestination.allTwins)
            Label("Apps", systemImage: "square.grid.2x2")
                .tag(SidebarDestination.browseApps)
            Label("Memory & Storage", systemImage: "gauge.with.dots.needle.50percent")
                .tag(SidebarDestination.storage)
            Label("Settings", systemImage: "gearshape")
                .tag(SidebarDestination.settings)

            if !viewModel.availableTags.isEmpty {
                Section("Tags") {
                    ForEach(viewModel.availableTags, id: \.self) { tag in
                        let tagged = viewModel.twins.filter { $0.label == tag }
                        Label {
                            Text(tag)
                        } icon: {
                            Image(systemName: "circle.fill")
                                .font(.system(size: 9))
                                .foregroundStyle(tagged.first?.tagColor.swiftUIColor ?? .secondary)
                        }
                        .badge(tagged.count)
                        .tag(SidebarDestination.tag(tag))
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
        .safeAreaInset(edge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                if !viewModel.keychainHealth.isHealthy {
                    Button {
                        viewModel.isShowingWelcome = true
                    } label: {
                        Label("Keychain needs a fix", systemImage: "exclamationmark.triangle.fill")
                            .font(.system(size: 11.5, weight: .medium))
                            .frame(maxWidth: .infinity)
                    }
                    .glassButton()
                    .tint(.orange)
                }
                Button {
                    viewModel.isShowingAbout = true
                } label: {
                    HStack(spacing: 7) {
                        TwinMark(size: 20, separation: 1)
                        Text("Twin by Cauta").font(.system(size: 11.5, weight: .medium))
                    }
                    .foregroundStyle(.secondary)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 6)
                .help("About Twin")
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        switch viewModel.selection ?? .allTwins {
        case .allTwins:
            TwinsDashboardView(viewModel: viewModel, title: "My Twins")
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

extension View {
    /// Applies the chosen theme. Sheets are separate windows and do not inherit it.
    func themed(_ viewModel: TwinViewModel) -> some View {
        let scheme: ColorScheme? = switch viewModel.settings.appearance {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
        return environment(\.twinTheme, viewModel.theme)
            .tint(viewModel.theme.accent)
            .preferredColorScheme(scheme)
    }
}

extension UninstallPlan: Identifiable {
    public var id: UUID { twin.id }
}
