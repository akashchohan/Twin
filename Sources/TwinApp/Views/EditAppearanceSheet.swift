import AppKit
import SwiftUI
import TwinCore

struct EditAppearanceSheet: View {
    @Environment(\.dismiss) private var dismiss
    let viewModel: TwinViewModel
    let twin: TwinRecord

    @State private var displayName: String = ""
    @State private var label: String = ""
    @State private var tagColor: CodableColor = .indigo
    @State private var iconConfig: TwinIconConfig = .default
    @State private var isSaving: Bool = false
    @State private var localError: String?

    private var baseIcon: NSImage {
        if FileManager.default.fileExists(atPath: twin.originalAppPath) {
            return IconRenderer.shared.sourceIcon(forAppPath: twin.originalAppPath)
        }
        return IconRenderer.shared.defaultWebAppIcon(name: twin.originalAppName, color: tagColor)
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Edit Appearance")
                        .font(.system(size: 18, weight: .bold))
                    Text("Customize icon, badge, name, and tag for “\(twin.displayName)”.")
                        .font(.system(size: 12.5))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 19))
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .disabled(isSaving)
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 14)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    IconStudioView(
                        baseIcon: baseIcon,
                        config: $iconConfig,
                        originalLabel: twin.originalAppName,
                        twinLabel: displayName.isEmpty ? twin.displayName : displayName
                    )

                    Divider()

                    HStack(spacing: 14) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Display Name")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            TextField("Twin Name", text: $displayName)
                                .textFieldStyle(.roundedBorder)
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            Text("Tag")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            TextField("Work", text: $label)
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 140)
                        }
                    }

                    HStack(spacing: 8) {
                        Text("Tag Color")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(.secondary)
                        ForEach(CodableColor.presets, id: \.name) { preset in
                            Button {
                                tagColor = preset.color
                            } label: {
                                Circle()
                                    .fill(preset.color.swiftUIColor)
                                    .frame(width: 20, height: 20)
                                    .overlay(
                                        Circle()
                                            .strokeBorder(Color.white, lineWidth: tagColor == preset.color ? 2.5 : 0.75)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }

                    if let localError {
                        Text(localError)
                            .font(.system(size: 12))
                            .foregroundStyle(.red)
                    }
                }
                .padding(24)
            }

            Divider()

            HStack {
                if isSaving {
                    ProgressView().controlSize(.small)
                    Text("Updating icon & re-signing twin…")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(isSaving)
                Button("Save Changes") {
                    save()
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(isSaving || displayName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
        }
        .frame(width: 650, height: 680)
        .onAppear {
            displayName = twin.displayName
            label = twin.label
            tagColor = twin.tagColor
            iconConfig = twin.iconConfig
        }
    }

    private func save() {
        isSaving = true
        localError = nil
        Task {
            do {
                try await viewModel.updateAppearance(
                    twin: twin,
                    name: displayName,
                    label: label.trimmingCharacters(in: .whitespaces).isEmpty ? twin.label : label,
                    tagColor: tagColor,
                    iconConfig: iconConfig
                )
                dismiss()
            } catch {
                localError = error.localizedDescription
                isSaving = false
            }
        }
    }
}
