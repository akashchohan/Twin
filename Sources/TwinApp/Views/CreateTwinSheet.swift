import AppKit
import SwiftUI
import TwinCore

struct CreateTwinSheet: View {
    @Environment(\.dismiss) private var dismiss
    let viewModel: TwinViewModel
    let sourceApp: InstalledAppInfo?
    let startsInCustomWebMode: Bool

    @State private var displayName: String = ""
    @State private var selectedTag: TwinTag = TwinTag.defaults[0]
    @State private var customTagName: String = "Work"
    @State private var selectedMode: TwinMode = .nativeClone
    @State private var webURL: String = ""
    @State private var customWebName: String = ""
    @State private var iconConfig: TwinIconConfig = TwinIconConfig()
    @State private var isolation = TwinIsolationOptions()
    @State private var showAdvanced: Bool = false
    @State private var customArgsText: String = ""

    @State private var isCreating: Bool = false
    @State private var creationProgress: Double = 0
    @State private var creationStatus: String = ""
    @State private var localError: String?
    @State private var baseIcon = NSImage(size: NSSize(width: 1, height: 1))

    private var availableModes: [TwinMode] {
        sourceApp == nil ? [.webTwin] : TwinMode.allCases
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(sourceApp.map { "New Twin of \($0.name)" } ?? "New Web Twin")
                    .font(.system(size: 17, weight: .bold))
                Spacer()
                SheetCloseButton { dismiss() }
                    .disabled(isCreating)
            }
            .padding(.horizontal, 22)
            .padding(.vertical, 16)

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    IconStudioView(
                        baseIcon: baseIcon,
                        config: $iconConfig,
                        originalLabel: sourceApp?.name ?? (customWebName.isEmpty ? "Website" : customWebName),
                        twinLabel: displayName,
                        progress: isCreating ? creationProgress : nil
                    )
                    if sourceApp == nil { websiteFields }
                    identityFields
                    if sourceApp != nil {
                        DisclosureGroup(isExpanded: $showAdvanced) {
                            advancedFields.padding(.top, 12)
                        } label: {
                            Text("More options")
                                .font(.system(size: 13, weight: .medium))
                                .contentShape(Rectangle())
                                .onTapGesture { withAnimation(.smooth(duration: 0.25)) { showAdvanced.toggle() } }
                        }
                    } else {
                        labeled("Badge") { BadgeEditor(config: $iconConfig) }
                    }
                }
                .padding(.horizontal, 22)
                .padding(.bottom, 20)
                .disabled(isCreating)
            }
            .scrollContentBackground(.hidden)

            footer
        }
        .frame(width: 580, height: 620)
        .background(ThemeBackdrop(phase: 1))
        .interactiveDismissDisabled(isCreating)
        .onAppear { configureInitialState() }
        .onChange(of: customWebName) { updateBaseIcon() }
        .onChange(of: selectedTag) { if sourceApp == nil { updateBaseIcon() } }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            if let localError {
                Label(localError, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
                if needsPermission {
                    Button("Open Settings") { viewModel.openAppManagementSettings() }
                        .glassButton()
                }
            } else if isCreating {
                Text(creationStatus)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .contentTransition(.opacity)
                    .animation(.default, value: creationStatus)
            } else {
                Text(sourceApp.map { "\($0.name) itself is not changed." } ?? "Kept separate from your browser.")
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button { submit() } label: {
                Text(isCreating ? "Creating…" : "Create Twin").frame(minWidth: 96)
            }
            .glassButton(prominent: true)
            .controlSize(.large)
            .keyboardShortcut(.defaultAction)
            .disabled(isCreating || !canSubmit)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
    }

    private var identityFields: some View {
        VStack(alignment: .leading, spacing: 14) {
            labeled("Name") {
                TextField("Name", text: $displayName, prompt: Text("Claude Work"))
                    .textFieldStyle(.roundedBorder)
                    .labelsHidden()
            }
            labeled("Tag") {
                HStack(spacing: 6) {
                    ForEach(TwinTag.defaults) { tagButton($0) }
                    TextField("Tag", text: $customTagName, prompt: Text("Custom"))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                }
            }
        }
    }

    private var websiteFields: some View {
        VStack(alignment: .leading, spacing: 14) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(WebAppPreset.builtIn) { preset in
                        Button {
                            webURL = preset.urlString
                            customWebName = preset.displayName
                            displayName = "\(preset.displayName) \(customTagName)"
                        } label: {
                            Label(preset.displayName, systemImage: preset.sfSymbol)
                                .font(.system(size: 11.5, weight: .medium))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .insetSurface(radius: 14, tint: webURL == preset.urlString ? viewModel.theme.accent : .primary, opacity: webURL == preset.urlString ? 0.22 : 0.06)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            addressField
        }
    }

    private var addressField: some View {
        labeled("Address") {
            TextField("Address", text: $webURL, prompt: Text("https://example.com"))
                .textFieldStyle(.roundedBorder)
                .labelsHidden()
        }
    }

    private var advancedFields: some View {
        VStack(alignment: .leading, spacing: 18) {
            labeled("Type of twin") {
                VStack(spacing: 6) {
                    ForEach(availableModes) { modeRow($0) }
                }
            }
            if sourceApp?.isMacAppStore == true && selectedMode == .nativeClone {
                Label("This app is from the App Store. A copy may refuse to open, so the web version is safer.", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if selectedMode == .webTwin {
                addressField
            }
            labeled("Badge") { BadgeEditor(config: $iconConfig) }
            if selectedMode != .webTwin {
                labeled("Separation") {
                    VStack(alignment: .leading, spacing: 8) {
                        Toggle("Keep settings and sign-ins separate", isOn: $isolation.isolateHomeDirectory)
                        Toggle("Share Desktop, Documents and Downloads", isOn: $isolation.symlinkUserFolders)
                        if selectedMode == .nativeClone {
                            Toggle("Bring browser sign-ins back to this twin", isOn: Binding(
                                get: { !isolation.stripURLSchemes }, set: { isolation.stripURLSchemes = !$0 }
                            ))
                            Toggle("Turn off automatic updates in the twin", isOn: $isolation.disableAutoUpdater)
                        }
                        if sourceApp?.engine == .electron || sourceApp?.engine == .chromium {
                            Toggle("Avoid the keychain", isOn: $isolation.useMockKeychain)
                        }
                    }
                }
                labeled("Launch arguments") {
                    TextField("Launch arguments", text: $customArgsText, prompt: Text("Optional"))
                        .textFieldStyle(.roundedBorder)
                        .labelsHidden()
                }
            }
        }
        .font(.system(size: 12.5))
    }

    private func labeled<Content: View>(_ title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            content()
        }
    }

    private func tagButton(_ tag: TwinTag) -> some View {
        let isActive = customTagName == tag.name
        return Button {
            // Follow the tag only while the name is still the suggested one.
            if let app = sourceApp, displayName == "\(app.name) \(customTagName)" {
                displayName = "\(app.name) \(tag.name)"
            } else if sourceApp == nil, displayName == "\(customWebName) \(customTagName)" {
                displayName = "\(customWebName) \(tag.name)"
            }
            selectedTag = tag
            customTagName = tag.name
        } label: {
            HStack(spacing: 5) {
                Circle().fill(tag.color.swiftUIColor).frame(width: 8, height: 8)
                Text(tag.name)
            }
            .font(.system(size: 11.5, weight: .medium))
            .fixedSize()
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .insetSurface(radius: 14, tint: isActive ? tag.color.swiftUIColor : .primary, opacity: isActive ? 0.24 : 0.06)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    private var needsPermission: Bool {
        localError == TwinManagerError.needsAppManagement.localizedDescription
    }

    private func updateBaseIcon() {
        baseIcon = sourceApp.map { IconRenderer.shared.thumbnail(forAppPath: $0.appPath, pixels: 512) }
            ?? IconRenderer.shared.webIcon(name: customWebName.isEmpty ? "Web" : customWebName, color: selectedTag.color)
    }

    private var canSubmit: Bool {
        if displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        if selectedMode == .webTwin && webURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        return true
    }

    private func modeRow(_ mode: TwinMode) -> some View {
        let isSelected = selectedMode == mode
        return Button {
            withAnimation(.smooth(duration: 0.2)) { selectedMode = mode }
        } label: {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: isSelected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(isSelected ? AnyShapeStyle(.tint) : AnyShapeStyle(.secondary))
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(mode.plainName).font(.system(size: 13, weight: .medium))
                        if sourceApp?.recommendedMode == mode { PillBadge(text: "Recommended", color: viewModel.theme.accent) }
                    }
                    Text(mode.plainSummary)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(10)
            .insetSurface(radius: 12, opacity: isSelected ? 0.09 : 0.04)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func configureInitialState() {
        var initialIcon = TwinIconConfig()
        initialIcon.style = viewModel.settings.defaultIconStyle
        initialIcon.badgeText = viewModel.settings.defaultBadgeText
        iconConfig = initialIcon

        if let app = sourceApp {
            let count = viewModel.twinCount(for: app)
            let defaultTag: TwinTag = count == 0 ? TwinTag.defaults[0] : (count == 1 ? TwinTag.defaults[1] : TwinTag.defaults[2])
            selectedTag = defaultTag
            customTagName = defaultTag.name
            displayName = "\(app.name) \(defaultTag.name)"
            selectedMode = app.recommendedMode
            webURL = app.suggestedWebURL ?? ""
            isolation.useMockKeychain = (app.engine == .electron || app.engine == .chromium)
        } else {
            selectedMode = .webTwin
            selectedTag = TwinTag.defaults[0]
            customTagName = "Work"
            webURL = startsInCustomWebMode ? "https://web.whatsapp.com" : ""
            customWebName = startsInCustomWebMode ? "WhatsApp" : ""
            displayName = startsInCustomWebMode ? "WhatsApp Work" : "Web Twin"
        }
        updateBaseIcon()
    }

    private func submit() {
        localError = nil
        isCreating = true
        creationProgress = 0.05
        creationStatus = "Preparing isolated twin…"

        let parsedArgs = customArgsText
            .split(whereSeparator: { $0.isWhitespace })
            .map(String.init)
        var finalIsolation = isolation
        finalIsolation.customArguments = parsedArgs

        let request = CreateTwinRequest(
            sourceApp: sourceApp,
            customWebName: sourceApp == nil ? (customWebName.isEmpty ? displayName : customWebName) : nil,
            webURL: selectedMode == .webTwin ? webURL : nil,
            displayName: displayName,
            label: customTagName.trimmingCharacters(in: .whitespaces).isEmpty ? "Twin" : customTagName.trimmingCharacters(in: .whitespaces),
            tagColor: selectedTag.color,
            mode: selectedMode,
            iconConfig: iconConfig,
            isolationOptions: finalIsolation
        )

        Task {
            do {
                _ = try await viewModel.createTwin(request: request) { prog, msg in
                    Task { @MainActor in
                        creationProgress = prog
                        creationStatus = msg
                    }
                }
                dismiss()
            } catch {
                localError = error.localizedDescription
                isCreating = false
            }
        }
    }
}
