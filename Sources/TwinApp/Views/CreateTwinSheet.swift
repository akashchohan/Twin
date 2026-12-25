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

    private var baseIcon: NSImage {
        if let app = sourceApp {
            return viewModel.icon(for: app)
        }
        return IconRenderer.shared.defaultWebAppIcon(
            name: customWebName.isEmpty ? "Web" : customWebName,
            color: selectedTag.color
        )
    }

    private var availableModes: [TwinMode] {
        sourceApp == nil ? [.webTwin] : TwinMode.allCases
    }

    var body: some View {
        VStack(spacing: 0) {
            // Header
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(sourceApp != nil ? "Create Twin of \(sourceApp!.name)" : "New Web Twin")
                        .font(.system(size: 18, weight: .bold))
                    Text(sourceApp != nil ? "Choose its icon style, label, and isolation mode." : "Create an isolated standalone app for any website or account.")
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
                .disabled(isCreating)
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 14)

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Icon Studio right at start!
                    IconStudioView(
                        baseIcon: baseIcon,
                        config: $iconConfig,
                        originalLabel: sourceApp?.name ?? "Web",
                        twinLabel: displayName.isEmpty ? "Twin" : displayName
                    )

                    Divider()

                    // Identity Section
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Identity & Label")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(.secondary)

                        HStack(spacing: 14) {
                            VStack(alignment: .leading, spacing: 5) {
                                Text("Twin Name")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                TextField("e.g. Claude Work", text: $displayName)
                                    .textFieldStyle(.roundedBorder)
                            }
                            if sourceApp == nil {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text("App Label")
                                        .font(.system(size: 11.5, weight: .medium))
                                        .foregroundStyle(.secondary)
                                    TextField("e.g. WhatsApp", text: $customWebName)
                                        .textFieldStyle(.roundedBorder)
                                }
                                .frame(maxWidth: 160)
                            }
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("Account Tag")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(.secondary)
                            HStack(spacing: 7) {
                                ForEach(TwinTag.defaults) { tag in
                                    let active = selectedTag.name == tag.name && customTagName == tag.name
                                    Button {
                                        selectedTag = tag
                                        customTagName = tag.name
                                        if let app = sourceApp {
                                            displayName = "\(app.name) \(tag.name)"
                                        }
                                    } label: {
                                        HStack(spacing: 5) {
                                            Circle()
                                                .fill(tag.color.swiftUIColor)
                                                .frame(width: 8, height: 8)
                                            Text(tag.name)
                                                .font(.system(size: 11.5, weight: .medium))
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
                                        .background(
                                            Capsule()
                                                .fill(active ? tag.color.swiftUIColor.opacity(0.18) : Color.primary.opacity(0.06))
                                        )
                                        .overlay(
                                            Capsule()
                                                .strokeBorder(active ? tag.color.swiftUIColor : Color.clear, lineWidth: 1.5)
                                        )
                                    }
                                    .buttonStyle(.plain)
                                }
                                TextField("Custom", text: $customTagName)
                                    .textFieldStyle(.roundedBorder)
                                    .frame(width: 96)
                            }
                        }
                    }

                    Divider()

                    // Isolation Mode Selector
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Isolation Mode")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(.secondary)
                            Spacer()
                            if let app = sourceApp {
                                PillBadge(text: app.engine.label, color: app.isMacAppStore ? .orange : .secondary)
                            }
                        }

                        if let app = sourceApp, app.isMacAppStore {
                            HStack(alignment: .top, spacing: 10) {
                                Image(systemName: "info.circle.fill")
                                    .foregroundStyle(.orange)
                                    .font(.system(size: 14))
                                Text("Mac App Store app detected. App Store apps enforce receipts & sandbox containers that may break if re-signed. **Web Twin** is recommended for reliable separate logins (like a second WhatsApp account).")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            .padding(11)
                            .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.10)))
                        }

                        HStack(spacing: 10) {
                            ForEach(availableModes) { mode in
                                modeCard(mode)
                            }
                        }

                        if selectedMode == .webTwin {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Web URL")
                                    .font(.system(size: 11.5, weight: .medium))
                                    .foregroundStyle(.secondary)
                                TextField("https://web.whatsapp.com", text: $webURL)
                                    .textFieldStyle(.roundedBorder)

                                if sourceApp == nil {
                                    ScrollView(.horizontal, showsIndicators: false) {
                                        HStack(spacing: 6) {
                                            ForEach(WebAppPreset.builtIn.prefix(8)) { preset in
                                                Button {
                                                    webURL = preset.urlString
                                                    customWebName = preset.displayName
                                                    if displayName.isEmpty || displayName.hasSuffix("Twin") {
                                                        displayName = "\(preset.displayName) \(customTagName)"
                                                    }
                                                } label: {
                                                    Label(preset.displayName, systemImage: preset.sfSymbol)
                                                        .font(.system(size: 11, weight: .medium))
                                                        .padding(.horizontal, 8)
                                                        .padding(.vertical, 4)
                                                        .background(Capsule().fill(Color.primary.opacity(0.06)))
                                                }
                                                .buttonStyle(.plain)
                                            }
                                        }
                                    }
                                }
                            }
                            .padding(.top, 4)
                        }
                    }

                    // Collapsible Advanced Isolation Options
                    if selectedMode != .webTwin {
                        DisclosureGroup("Advanced Isolation Options", isExpanded: $showAdvanced) {
                            VStack(alignment: .leading, spacing: 10) {
                                Toggle("Isolate HOME & ~/Library (separate sessions, caches & prefs)", isOn: $isolation.isolateHomeDirectory)
                                Toggle("Share Desktop, Documents & Downloads via safe symlinks", isOn: $isolation.symlinkUserFolders)
                                Toggle("Strip URL schemes so links keep opening the original app", isOn: $isolation.stripURLSchemes)
                                Toggle("Disable Sparkle auto-updater on twin copy", isOn: $isolation.disableAutoUpdater)
                                Toggle("Use isolated mock Keychain for Electron/Chromium (prevents Keychain clash)", isOn: $isolation.useMockKeychain)
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("Extra launch arguments (optional)")
                                        .font(.system(size: 11.5))
                                        .foregroundStyle(.secondary)
                                    TextField("--disable-gpu", text: $customArgsText)
                                        .textFieldStyle(.roundedBorder)
                                }
                            }
                            .font(.system(size: 12))
                            .padding(.top, 8)
                        }
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)
                    }

                    if let localError {
                        HStack(spacing: 8) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .foregroundStyle(.red)
                            Text(localError)
                                .font(.system(size: 12))
                                .foregroundStyle(.red)
                        }
                        .padding(10)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(RoundedRectangle(cornerRadius: 10).fill(Color.red.opacity(0.10)))
                    }
                }
                .padding(24)
            }

            Divider()

            // Footer Bar
            HStack(spacing: 14) {
                if isCreating {
                    ProgressView(value: creationProgress)
                        .frame(width: 170)
                    Text(creationStatus)
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                } else {
                    Image(systemName: "checkmark.shield.fill")
                        .foregroundStyle(.green)
                    Text(sourceApp != nil ? "Original app will not be modified." : "Stored cleanly in ~/Applications/Twin Apps")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
                .disabled(isCreating)

                Button {
                    submit()
                } label: {
                    Text(isCreating ? "Creating…" : "Create Twin")
                        .frame(minWidth: 100)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .disabled(isCreating || !canSubmit)
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)
        }
        .frame(width: 680, height: 740)
        .onAppear {
            configureInitialState()
        }
    }

    private var canSubmit: Bool {
        if displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        if selectedMode == .webTwin && webURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return false }
        return true
    }

    private func modeCard(_ mode: TwinMode) -> some View {
        let isSelected = selectedMode == mode
        let isRecommended = sourceApp?.recommendedMode == mode
        return Button {
            selectedMode = mode
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text(mode.displayName)
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(isSelected ? TwinTheme.modeColor(mode) : .primary)
                    Spacer()
                    if isRecommended {
                        PillBadge(text: "Best", color: TwinTheme.modeColor(mode))
                    }
                }
                Text(mode.summary)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)
                Spacer(minLength: 0)
            }
            .padding(11)
            .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
            .background(
                RoundedRectangle(cornerRadius: 11)
                    .fill(isSelected ? TwinTheme.modeColor(mode).opacity(0.11) : Color.primary.opacity(0.04))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11)
                    .strokeBorder(isSelected ? TwinTheme.modeColor(mode) : Color.primary.opacity(0.09), lineWidth: isSelected ? 1.8 : 1)
            )
        }
        .buttonStyle(.plain)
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
