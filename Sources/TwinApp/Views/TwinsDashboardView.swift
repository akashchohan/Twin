import SwiftUI
import TwinCore

struct TwinsDashboardView: View {
    let viewModel: TwinViewModel
    let title: String

    private let gridColumns = [
        GridItem(.adaptive(minimum: 255, maximum: 330), spacing: 16)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Summary Strip
                if !viewModel.twins.isEmpty {
                    HStack(spacing: 12) {
                        statCard(label: "Twins", value: "\(viewModel.twins.count)", icon: "square.on.square", color: .indigo)
                        statCard(label: "Running", value: "\(viewModel.runningTwinIDs.count)", icon: "bolt.circle.fill", color: .green)
                        statCard(label: "Storage", value: TwinStore.formattedBytes(viewModel.totalDiskBytes), icon: "internaldrive", color: .secondary)
                        statCard(label: "Originals Safe", value: "Isolated", icon: "checkmark.shield.fill", color: .teal)
                    }
                }

                if viewModel.filteredTwins.isEmpty {
                    emptyState
                } else if viewModel.useGridView {
                    LazyVGrid(columns: gridColumns, spacing: 16) {
                        ForEach(viewModel.filteredTwins) { twin in
                            TwinCardView(
                                viewModel: viewModel,
                                twin: twin,
                                isRunning: viewModel.runningTwinIDs.contains(twin.id)
                            )
                        }
                    }
                } else {
                    LazyVStack(spacing: 10) {
                        ForEach(viewModel.filteredTwins) { twin in
                            TwinListRowView(
                                viewModel: viewModel,
                                twin: twin,
                                isRunning: viewModel.runningTwinIDs.contains(twin.id)
                            )
                        }
                    }
                }
            }
            .padding(24)
        }
        .navigationTitle(title)
        .task {
            await viewModel.refreshDiskSizes()
        }
    }

    private func statCard(label: String, value: String, icon: String, color: Color) -> some View {
        HStack(spacing: 11) {
            ZStack {
                RoundedRectangle(cornerRadius: 9)
                    .fill(color.opacity(0.14))
                    .frame(width: 34, height: 34)
                Image(systemName: icon)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(color)
            }
            VStack(alignment: .leading, spacing: 1) {
                Text(value)
                    .font(.system(size: 15, weight: .bold))
                Text(label)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))
    }

    private var emptyState: some View {
        VStack(spacing: 22) {
            VStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 20)
                        .fill(Color.primary.opacity(0.06))
                        .frame(width: 72, height: 72)
                    Image(systemName: "square.on.square.dashed")
                        .font(.system(size: 30, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                Text(viewModel.twins.isEmpty ? "Run Two Accounts Side by Side" : "No Matching Twins")
                    .font(.system(size: 20, weight: .bold))
                Text(viewModel.twins.isEmpty
                     ? "Create an isolated twin copy of Claude, WhatsApp, or any Mac app — each with its own login, storage, and custom Black & White or Twin icon."
                     : "Try adjusting your search query or filter.")
                    .font(.system(size: 13))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 460)
            }

            if viewModel.twins.isEmpty {
                HStack(spacing: 10) {
                    Button {
                        viewModel.selection = .browseApps
                    } label: {
                        Label("Browse Mac Apps", systemImage: "square.grid.2x2")
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)

                    Button {
                        viewModel.pickAppFromFinder()
                    } label: {
                        Label("Pick Any .app…", systemImage: "folder")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)

                    Button {
                        viewModel.openCreateCustomWebTwin()
                    } label: {
                        Label("New Web Twin", systemImage: "globe")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }

                if !viewModel.popularApps.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Quick Twin From Your Mac")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)

                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 160, maximum: 220), spacing: 12)], spacing: 12) {
                            ForEach(viewModel.popularApps) { app in
                                Button {
                                    viewModel.openCreateTwin(for: app)
                                } label: {
                                    HStack(spacing: 10) {
                                        Image(nsImage: viewModel.icon(for: app))
                                            .resizable()
                                            .interpolation(.high)
                                            .scaledToFit()
                                            .frame(width: 34, height: 34)
                                        VStack(alignment: .leading, spacing: 1) {
                                            Text(app.name)
                                                .font(.system(size: 12.5, weight: .semibold))
                                                .lineLimit(1)
                                            Text(app.recommendedMode.displayName)
                                                .font(.system(size: 10.5))
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        Image(systemName: "plus.circle.fill")
                                            .foregroundStyle(Color.accentColor)
                                    }
                                    .padding(10)
                                    .background(RoundedRectangle(cornerRadius: 11).fill(Color(nsColor: .controlBackgroundColor)))
                                    .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    .frame(maxWidth: 680)
                    .padding(.top, 10)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 52)
    }
}
