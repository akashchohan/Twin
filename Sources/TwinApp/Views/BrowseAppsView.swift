import SwiftUI
import TwinCore

struct BrowseAppsView: View {
    let viewModel: TwinViewModel

    private let columns = [
        GridItem(.adaptive(minimum: 270, maximum: 350), spacing: 14)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 10) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 6) {
                            ForEach(AppsFilter.allCases) { filter in
                                let active = viewModel.appsFilter == filter
                                Button {
                                    viewModel.appsFilter = filter
                                } label: {
                                    Text(filter.rawValue)
                                        .font(.system(size: 12, weight: active ? .semibold : .medium))
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(Capsule().fill(active ? Color.accentColor : Color.primary.opacity(0.07)))
                                        .foregroundStyle(active ? Color.white : Color.primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    Spacer()
                    Button {
                        viewModel.pickAppFromFinder()
                    } label: {
                        Label("Pick .app…", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        viewModel.openCreateCustomWebTwin()
                    } label: {
                        Label("Custom Web Twin", systemImage: "globe")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }

                if viewModel.isScanningApps {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Scanning installed applications…")
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 40)
                    .frame(maxWidth: .infinity)
                } else {
                    Text("\(viewModel.filteredApps.count) app\(viewModel.filteredApps.count == 1 ? "" : "s") found")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    LazyVGrid(columns: columns, spacing: 14) {
                        ForEach(viewModel.filteredApps) { app in
                            appRowCard(app)
                        }
                    }
                }
            }
            .padding(24)
        }
        .navigationTitle("Browse Mac Apps")
    }

    private func appRowCard(_ app: InstalledAppInfo) -> some View {
        let count = viewModel.twinCount(for: app)
        return HStack(spacing: 12) {
            Image(nsImage: viewModel.icon(for: app))
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 46, height: 46)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(app.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                    if count > 0 {
                        PillBadge(text: "\(count) Twin\(count == 1 ? "" : "s")", color: .indigo, filled: true)
                    }
                }
                Text(app.version)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                HStack(spacing: 5) {
                    PillBadge(text: app.engine.label, color: app.isMacAppStore ? .orange : .secondary)
                    if app.isMacAppStore && app.suggestedWebURL != nil {
                        PillBadge(text: "Web Best", color: .teal)
                    }
                }
            }

            Spacer(minLength: 4)

            Button {
                viewModel.openCreateTwin(for: app)
            } label: {
                Text("Twin")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 13).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 13).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
    }
}
