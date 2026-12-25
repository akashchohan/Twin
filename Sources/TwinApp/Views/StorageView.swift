import SwiftUI
import TwinCore

struct StorageView: View {
    let viewModel: TwinViewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack(spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Total Twin Storage")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Text(TwinStore.formattedBytes(viewModel.totalDiskBytes))
                            .font(.system(size: 28, weight: .bold, design: .rounded))
                        Text("Native Clones use APFS copy-on-write so shared app binaries consume minimal extra space.")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        Task { await viewModel.refreshDiskSizes() }
                    } label: {
                        Label("Recalculate", systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                }
                .padding(18)
                .background(RoundedRectangle(cornerRadius: 14).fill(Color(nsColor: .controlBackgroundColor)))
                .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.08), lineWidth: 1))

                // Per-twin storage breakdown
                VStack(alignment: .leading, spacing: 10) {
                    Text("Installed Twins")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.secondary)

                    if viewModel.twins.isEmpty {
                        Text("No twins created yet.")
                            .font(.system(size: 12.5))
                            .foregroundStyle(.tertiary)
                            .padding(.vertical, 12)
                    } else {
                        ForEach(viewModel.twins.sorted { ($0.cachedDiskSizeBytes ?? 0) > ($1.cachedDiskSizeBytes ?? 0) }) { twin in
                            HStack(spacing: 12) {
                                Image(nsImage: viewModel.icon(for: twin))
                                    .resizable()
                                    .interpolation(.high)
                                    .scaledToFit()
                                    .frame(width: 34, height: 34)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(twin.displayName)
                                        .font(.system(size: 13, weight: .semibold))
                                    Text(twin.dataDirectoryPath)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                Spacer()
                                Text(TwinStore.formattedBytes(twin.cachedDiskSizeBytes ?? 0))
                                    .font(.system(size: 12, design: .monospaced))
                                Button("Open Folder") {
                                    viewModel.openDataFolder(twin)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                Button(role: .destructive) {
                                    viewModel.requestUninstall(twin)
                                } label: {
                                    Text("Uninstall")
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                .tint(.red)
                            }
                            .padding(11)
                            .background(RoundedRectangle(cornerRadius: 11).fill(Color(nsColor: .controlBackgroundColor)))
                            .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color.primary.opacity(0.07), lineWidth: 1))
                        }
                    }
                }

                Divider()

                // Orphan scanner
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Leftover & Orphan Scanner")
                                .font(.system(size: 13, weight: .semibold))
                            Text("Finds stray twin app bundles or data folders that are no longer registered in Twin.")
                                .font(.system(size: 11.5))
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            viewModel.scanOrphans()
                        } label: {
                            Label("Scan Now", systemImage: "magnifyingglass")
                        }
                        .buttonStyle(.bordered)

                        if !viewModel.orphanItems.isEmpty {
                            Button(role: .destructive) {
                                viewModel.cleanupOrphans()
                            } label: {
                                Label("Remove All (\(viewModel.orphanItems.count))", systemImage: "trash")
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(.red)
                        }
                    }

                    if viewModel.orphanItems.isEmpty {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(.green)
                            Text("No orphaned twin files detected.")
                                .font(.system(size: 12))
                                .foregroundStyle(.secondary)
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.green.opacity(0.07)))
                    } else {
                        ForEach(viewModel.orphanItems) { item in
                            HStack {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(item.label).font(.system(size: 12, weight: .medium))
                                    Text(item.path)
                                        .font(.system(size: 10.5, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                Spacer()
                                Text(TwinStore.formattedBytes(item.sizeBytes))
                                    .font(.system(size: 11, design: .monospaced))
                            }
                            .padding(10)
                            .background(RoundedRectangle(cornerRadius: 9).fill(Color.orange.opacity(0.09)))
                        }
                    }
                }
            }
            .padding(24)
        }
        .navigationTitle("Storage & Cleanup")
        .onAppear {
            viewModel.scanOrphans()
        }
    }
}
