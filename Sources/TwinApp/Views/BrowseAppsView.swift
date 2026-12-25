import SwiftUI
import TwinCore

struct BrowseAppsView: View {
    @Bindable var viewModel: TwinViewModel

    private let columns = [GridItem(.adaptive(minimum: 250, maximum: 360), spacing: 4)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Picker("Show", selection: $viewModel.appsFilter) {
                    ForEach(AppsFilter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()

                if viewModel.isScanningApps && viewModel.installedApps.isEmpty {
                    ProgressView("Looking for apps…")
                        .frame(maxWidth: .infinity)
                        .padding(.top, 80)
                } else if viewModel.filteredApps.isEmpty {
                    ContentUnavailableView.search(text: viewModel.searchText)
                        .padding(.top, 60)
                } else {
                    // No glass here: redrawing it behind a long list drops frames on every scroll.
                    LazyVGrid(columns: columns, spacing: 4) {
                        ForEach(viewModel.filteredApps) { app in
                            AppRow(viewModel: viewModel, app: app)
                        }
                    }
                    .padding(8)
                    .insetSurface(radius: 22)
                    .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(.primary.opacity(0.08)))
                }
            }
            .padding(24)
        }
        .scrollContentBackground(.hidden)
        .navigationTitle("Apps")
    }
}

private struct AppRow: View {
    let viewModel: TwinViewModel
    let app: InstalledAppInfo
    @State private var isHovering = false

    var body: some View {
        let count = viewModel.twinCount(for: app)
        Button {
            viewModel.openCreateTwin(for: app)
        } label: {
            HStack(spacing: 11) {
                AppIcon(image: viewModel.icon(for: app), size: 36)
                VStack(alignment: .leading, spacing: 1) {
                    Text(app.name)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    Text(count > 0 ? "\(count) twin\(count == 1 ? "" : "s")" : app.recommendedMode.plainName)
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                }
                Spacer(minLength: 4)
                Image(systemName: "plus.circle.fill")
                    .font(.system(size: 17))
                    .foregroundStyle(.tint)
                    .opacity(isHovering ? 1 : 0)
                    .scaleEffect(isHovering ? 1 : 0.6)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .insetSurface(radius: 14, opacity: isHovering ? 0.08 : 0)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.spring(duration: 0.22, bounce: 0.3), value: isHovering)
        .onHover { isHovering = $0 }
        .help("Make a twin of \(app.name)")
    }
}

extension TwinMode {
    var plainName: String {
        switch self {
        case .nativeClone: return "Separate copy"
        case .webTwin: return "Web version"
        case .directProfile: return "Separate profile"
        }
    }

    var plainSummary: String {
        switch self {
        case .nativeClone: return "A full second copy with its own sign-in and Dock icon. Uses almost no extra space at first."
        case .webTwin: return "The website in its own window, with its own cookies and sign-in."
        case .directProfile: return "Opens the original app with a separate profile. The app stays signed by its maker, but browser sign-ins go to the original."
        }
    }
}
