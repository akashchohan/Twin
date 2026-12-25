import SwiftUI
import TwinCore

struct UninstallSheet: View {
    @Environment(\.dismiss) private var dismiss
    let viewModel: TwinViewModel
    let plan: UninstallPlan

    @State private var includeHostRemnants: Bool = true
    @State private var isDeleting: Bool = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 14) {
                Image(nsImage: viewModel.icon(for: plan.twin))
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Uninstall “\(plan.twin.displayName)”?")
                        .font(.system(size: 17, weight: .bold))
                    Text("This removes the twin app bundle and all isolated sessions, logins, and caches.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(22)

            Divider()

            VStack(alignment: .leading, spacing: 14) {
                // Reassurance Banner for Original App
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: "checkmark.shield.fill")
                        .font(.system(size: 16))
                        .foregroundStyle(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Original app is completely protected")
                            .font(.system(size: 12.5, weight: .semibold))
                        Text("\(plan.twin.originalAppName) (\(plan.twin.originalAppPath)) and all of its accounts & files will NOT be touched.")
                            .font(.system(size: 11.5))
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.green.opacity(0.10)))

                // Exact file list
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Files to permanently delete")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)
                        Spacer()
                        Text(TwinStore.formattedBytes(plan.totalSizeBytes))
                            .font(.system(size: 12, weight: .semibold, design: .monospaced))
                            .foregroundStyle(.primary)
                    }

                    ScrollView {
                        VStack(spacing: 6) {
                            ForEach(plan.items) { item in
                                HStack(alignment: .top, spacing: 10) {
                                    Image(systemName: item.exists ? "trash" : "minus.circle")
                                        .font(.system(size: 11))
                                        .foregroundStyle(item.exists ? .red : .secondary)
                                        .padding(.top, 2)
                                    VStack(alignment: .leading, spacing: 1) {
                                        Text(item.label)
                                            .font(.system(size: 12, weight: .medium))
                                        Text(item.path)
                                            .font(.system(size: 10.5, design: .monospaced))
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }
                                    Spacer()
                                    Text(item.exists ? TwinStore.formattedBytes(item.sizeBytes) : "Missing")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
                            }

                            if plan.removesWebKitDataStore {
                                HStack(spacing: 10) {
                                    Image(systemName: "globe")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.teal)
                                    Text("Isolated WebKit cookies, localStorage & IndexedDB store will be cleared.")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(RoundedRectangle(cornerRadius: 8).fill(Color.teal.opacity(0.08)))
                            }
                        }
                    }
                    .frame(maxHeight: 190)
                }

                Toggle("Also delete twin-specific ~/Library caches, preferences & saved state", isOn: $includeHostRemnants)
                    .font(.system(size: 12))

                Text("Symlinked folders (Desktop, Documents, Downloads, Pictures) are safely unlinked first — your personal files inside them are never deleted.")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            .padding(22)

            Divider()

            HStack {
                if isDeleting {
                    ProgressView().controlSize(.small)
                    Text("Removing twin and all isolated files…")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .disabled(isDeleting)

                Button(role: .destructive) {
                    isDeleting = true
                    Task {
                        await viewModel.confirmUninstall(plan: plan, includeHostRemnants: includeHostRemnants)
                        isDeleting = false
                    }
                } label: {
                    Text(isDeleting ? "Deleting…" : "Uninstall & Delete All Files")
                }
                .buttonStyle(.borderedProminent)
                .tint(.red)
                .disabled(isDeleting)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
        }
        .frame(width: 560)
    }
}
