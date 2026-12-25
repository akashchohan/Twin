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

    @State private var baseIcon = NSImage(size: NSSize(width: 1, height: 1))

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Change Name & Icon")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                SheetCloseButton { dismiss() }
                    .disabled(isSaving)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)

            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    IconStudioView(baseIcon: baseIcon, config: $iconConfig, originalLabel: twin.originalAppName, twinLabel: displayName)
                    HStack(spacing: 12) {
                        TextField("Name", text: $displayName)
                        TextField("Tag", text: $label).frame(width: 130)
                    }
                    .textFieldStyle(.roundedBorder)
                    HStack(spacing: 4) {
                        Text("Tag color")
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .padding(.trailing, 6)
                        ForEach(CodableColor.presets, id: \.name) { preset in
                            ColorDot(preset: preset, isSelected: tagColor == preset.color) { tagColor = preset.color }
                        }
                    }
                    Divider()
                    Text("Badge")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .padding(.bottom, -10)
                    BadgeEditor(config: $iconConfig)
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 20)
                .disabled(isSaving)
            }
            .scrollContentBackground(.hidden)

            HStack(spacing: 10) {
                if let localError {
                    Text(localError).font(.system(size: 12)).foregroundStyle(.red)
                } else if isSaving {
                    ProgressView().controlSize(.small)
                    Text("Saving…").font(.system(size: 12)).foregroundStyle(.secondary)
                } else if viewModel.runningTwinIDs.contains(twin.id) {
                    Text("The new icon appears the next time you open it.")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button { save() } label: { Text("Save").frame(minWidth: 80) }
                    .glassButton(prominent: true)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .disabled(isSaving || displayName.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 14)
        }
        .frame(width: 580, height: 600)
        .background(ThemeBackdrop(phase: 2))
        .interactiveDismissDisabled(isSaving)
        .onAppear {
            displayName = twin.displayName
            label = twin.label
            tagColor = twin.tagColor
            iconConfig = twin.iconConfig
            baseIcon = FileManager.default.fileExists(atPath: twin.originalAppPath)
                ? IconRenderer.shared.thumbnail(forAppPath: twin.originalAppPath, pixels: 512)
                : IconRenderer.shared.webIcon(name: twin.originalAppName, color: twin.tagColor)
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
