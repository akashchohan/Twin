import Foundation
import CoreGraphics

// MARK: - Twin Isolation Modes

public enum TwinMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case nativeClone
    case webTwin
    case directProfile

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .nativeClone: return "Native Clone"
        case .webTwin: return "Web Twin"
        case .directProfile: return "Isolated Profile"
        }
    }

    public var shortLabel: String {
        switch self {
        case .nativeClone: return "Clone"
        case .webTwin: return "Web"
        case .directProfile: return "Profile"
        }
    }

    public var summary: String {
        switch self {
        case .nativeClone:
            return "Full APFS copy with its own Bundle ID, isolated Home & data, and custom icon in the Dock."
        case .webTwin:
            return "Dedicated native window with an isolated WebKit session (cookies, storage, mic/cam) and custom icon."
        case .directProfile:
            return "Tiny wrapper that launches the original signed binary with a separate profile folder. Zero re-signing."
        }
    }
}

public enum AppEngineKind: String, Codable, Sendable {
    case electron
    case chromium
    case firefox
    case appStoreNative
    case native
    case unknown

    public var label: String {
        switch self {
        case .electron: return "Electron"
        case .chromium: return "Chromium"
        case .firefox: return "Firefox"
        case .appStoreNative: return "App Store"
        case .native: return "Native"
        case .unknown: return "App"
        }
    }
}

// MARK: - Icon Studio Models

public enum IconStyleKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case blackAndWhite
    case twinSplit
    case twinDouble
    case tinted
    case inverted
    case original
    case customImage

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .blackAndWhite: return "B&W"
        case .twinSplit: return "Split"
        case .twinDouble: return "Double"
        case .tinted: return "Tinted"
        case .inverted: return "Inverted"
        case .original: return "Original"
        case .customImage: return "Custom"
        }
    }

    public var subtitle: String {
        switch self {
        case .blackAndWhite: return "Crisp monochrome grayscale"
        case .twinSplit: return "Half color, half black & white"
        case .twinDouble: return "Layered twin silhouette"
        case .tinted: return "Duotone color wash"
        case .inverted: return "Inverted color polarity"
        case .original: return "Original icon with badge"
        case .customImage: return "Use your own image"
        }
    }
}

public enum BadgePosition: String, Codable, CaseIterable, Identifiable, Sendable {
    case bottomRight
    case bottomLeft
    case topRight

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .bottomRight: return "Bottom Right"
        case .bottomLeft: return "Bottom Left"
        case .topRight: return "Top Right"
        }
    }
}

public struct CodableColor: Codable, Equatable, Hashable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double

    public init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    public init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var rgb: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&rgb)
        if cleaned.count == 6 {
            self.red = Double((rgb >> 16) & 0xFF) / 255.0
            self.green = Double((rgb >> 8) & 0xFF) / 255.0
            self.blue = Double(rgb & 0xFF) / 255.0
            self.alpha = 1.0
        } else {
            self.red = 0.08
            self.green = 0.08
            self.blue = 0.09
            self.alpha = 1.0
        }
    }

    public var cgColor: CGColor {
        CGColor(red: red, green: green, blue: blue, alpha: alpha)
    }

    public static let noir = CodableColor(hex: "18181B")
    public static let indigo = CodableColor(hex: "4F46E5")
    public static let emerald = CodableColor(hex: "059669")
    public static let amber = CodableColor(hex: "D97706")
    public static let rose = CodableColor(hex: "E11D48")
    public static let teal = CodableColor(hex: "0D9488")
    public static let violet = CodableColor(hex: "7C3AED")
    public static let sky = CodableColor(hex: "0284C7")
    public static let white = CodableColor(hex: "FFFFFF")
}

public struct TwinIconConfig: Codable, Equatable, Sendable {
    public var style: IconStyleKind
    public var tintColor: CodableColor
    public var badgeText: String
    public var badgeColor: CodableColor
    public var badgePosition: BadgePosition
    public var showRing: Bool
    public var ringColor: CodableColor
    public var contrast: Double
    public var customImagePath: String?

    public init(
        style: IconStyleKind = .blackAndWhite,
        tintColor: CodableColor = .indigo,
        badgeText: String = "TWIN",
        badgeColor: CodableColor = .noir,
        badgePosition: BadgePosition = .bottomRight,
        showRing: Bool = false,
        ringColor: CodableColor = .noir,
        contrast: Double = 1.15,
        customImagePath: String? = nil
    ) {
        self.style = style
        self.tintColor = tintColor
        self.badgeText = badgeText
        self.badgeColor = badgeColor
        self.badgePosition = badgePosition
        self.showRing = showRing
        self.ringColor = ringColor
        self.contrast = contrast
        self.customImagePath = customImagePath
    }

    public static let `default` = TwinIconConfig()
}

// MARK: - Isolation Options

public struct TwinIsolationOptions: Codable, Equatable, Sendable {
    public var isolateHomeDirectory: Bool
    public var symlinkUserFolders: Bool
    /// Leaves links to the original for good. Browser sign-ins then cannot return to the twin.
    public var stripURLSchemes: Bool
    public var disableAutoUpdater: Bool
    public var useMockKeychain: Bool
    public var customArguments: [String]

    public init(
        isolateHomeDirectory: Bool = true,
        symlinkUserFolders: Bool = true,
        stripURLSchemes: Bool = false,
        disableAutoUpdater: Bool = true,
        useMockKeychain: Bool = true,
        customArguments: [String] = []
    ) {
        self.isolateHomeDirectory = isolateHomeDirectory
        self.symlinkUserFolders = symlinkUserFolders
        self.stripURLSchemes = stripURLSchemes
        self.disableAutoUpdater = disableAutoUpdater
        self.useMockKeychain = useMockKeychain
        self.customArguments = customArguments
    }
}

// MARK: - Installed App Info & Web Presets

public struct WebAppPreset: Codable, Equatable, Identifiable, Sendable {
    public var id: String
    public var displayName: String
    public var urlString: String
    public var bundleIdentifiers: [String]
    public var matchNames: [String]
    public var sfSymbol: String

    public init(id: String, displayName: String, urlString: String, bundleIdentifiers: [String], matchNames: [String], sfSymbol: String) {
        self.id = id
        self.displayName = displayName
        self.urlString = urlString
        self.bundleIdentifiers = bundleIdentifiers
        self.matchNames = matchNames
        self.sfSymbol = sfSymbol
    }

    public static let builtIn: [WebAppPreset] = [
        WebAppPreset(id: "whatsapp", displayName: "WhatsApp", urlString: "https://web.whatsapp.com", bundleIdentifiers: ["net.whatsapp.WhatsApp"], matchNames: ["whatsapp"], sfSymbol: "message.fill"),
        WebAppPreset(id: "claude", displayName: "Claude", urlString: "https://claude.ai", bundleIdentifiers: ["com.anthropic.claudefordesktop"], matchNames: ["claude"], sfSymbol: "sparkles"),
        WebAppPreset(id: "chatgpt", displayName: "ChatGPT", urlString: "https://chatgpt.com", bundleIdentifiers: ["com.openai.chat", "com.openai.codex"], matchNames: ["chatgpt"], sfSymbol: "bubble.left.and.text.bubble.right.fill"),
        WebAppPreset(id: "telegram", displayName: "Telegram", urlString: "https://web.telegram.org/a/", bundleIdentifiers: ["ru.keepcoder.Telegram", "org.telegram.desktop"], matchNames: ["telegram"], sfSymbol: "paperplane.fill"),
        WebAppPreset(id: "discord", displayName: "Discord", urlString: "https://discord.com/app", bundleIdentifiers: ["com.hnc.Discord"], matchNames: ["discord"], sfSymbol: "headphones"),
        WebAppPreset(id: "slack", displayName: "Slack", urlString: "https://app.slack.com", bundleIdentifiers: ["com.tinyspeck.slackmacgap"], matchNames: ["slack"], sfSymbol: "number"),
        WebAppPreset(id: "notion", displayName: "Notion", urlString: "https://www.notion.so", bundleIdentifiers: ["notion.id"], matchNames: ["notion"], sfSymbol: "doc.text.fill"),
        WebAppPreset(id: "linear", displayName: "Linear", urlString: "https://linear.app", bundleIdentifiers: ["com.linear"], matchNames: ["linear"], sfSymbol: "checklist"),
        WebAppPreset(id: "spotify", displayName: "Spotify", urlString: "https://open.spotify.com", bundleIdentifiers: ["com.spotify.client"], matchNames: ["spotify"], sfSymbol: "music.note"),
        WebAppPreset(id: "teams", displayName: "Microsoft Teams", urlString: "https://teams.microsoft.com", bundleIdentifiers: ["com.microsoft.teams2", "com.microsoft.teams"], matchNames: ["microsoft teams", "teams"], sfSymbol: "video.fill"),
        WebAppPreset(id: "outlook", displayName: "Outlook", urlString: "https://outlook.office.com", bundleIdentifiers: ["com.microsoft.Outlook"], matchNames: ["microsoft outlook", "outlook"], sfSymbol: "envelope.fill"),
        WebAppPreset(id: "gmail", displayName: "Gmail", urlString: "https://mail.google.com", bundleIdentifiers: ["com.google.Gmail"], matchNames: ["gmail"], sfSymbol: "envelope.badge.fill"),
        WebAppPreset(id: "perplexity", displayName: "Perplexity", urlString: "https://www.perplexity.ai", bundleIdentifiers: ["ai.perplexity.mac"], matchNames: ["perplexity"], sfSymbol: "magnifyingglass.circle.fill"),
        WebAppPreset(id: "gemini", displayName: "Gemini", urlString: "https://gemini.google.com", bundleIdentifiers: ["com.google.Gemini"], matchNames: ["gemini"], sfSymbol: "sparkle"),
        WebAppPreset(id: "instagram", displayName: "Instagram", urlString: "https://www.instagram.com", bundleIdentifiers: [], matchNames: ["instagram"], sfSymbol: "camera.fill"),
        WebAppPreset(id: "messenger", displayName: "Messenger", urlString: "https://www.messenger.com", bundleIdentifiers: ["com.facebook.archon"], matchNames: ["messenger"], sfSymbol: "bolt.horizontal.circle.fill"),
        WebAppPreset(id: "x", displayName: "X", urlString: "https://x.com", bundleIdentifiers: [], matchNames: ["twitter", "x"], sfSymbol: "at"),
        WebAppPreset(id: "youtube", displayName: "YouTube", urlString: "https://www.youtube.com", bundleIdentifiers: [], matchNames: ["youtube"], sfSymbol: "play.rectangle.fill"),
        WebAppPreset(id: "drive", displayName: "Google Drive", urlString: "https://drive.google.com", bundleIdentifiers: ["com.google.drivefs"], matchNames: ["google drive"], sfSymbol: "externaldrive.fill"),
        WebAppPreset(id: "github", displayName: "GitHub", urlString: "https://github.com", bundleIdentifiers: ["com.github.GitHubClient"], matchNames: ["github desktop", "github"], sfSymbol: "chevron.left.forwardslash.chevron.right")
    ]

    public static func match(bundleId: String, name: String) -> WebAppPreset? {
        let lowerName = name.lowercased().trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(.controlCharacters))
        let lowerBid = bundleId.lowercased()
        if let exact = builtIn.first(where: { $0.bundleIdentifiers.contains(where: { $0.lowercased() == lowerBid }) }) {
            return exact
        }
        return builtIn.first(where: { preset in
            preset.matchNames.contains(where: { lowerName == $0 || (lowerName.contains($0) && $0.count >= 4) })
        })
    }
}

public struct InstalledAppInfo: Identifiable, Hashable, Sendable {
    public var id: String { appPath }
    public var name: String
    public var appPath: String
    public var bundleIdentifier: String
    public var version: String
    public var executableName: String
    public var engine: AppEngineKind
    public var isMacAppStore: Bool
    public var hasProvisioningProfile: Bool
    public var urlSchemes: [String]
    public var suggestedWebURL: String?
    public var recommendedMode: TwinMode

    public init(
        name: String,
        appPath: String,
        bundleIdentifier: String,
        version: String,
        executableName: String,
        engine: AppEngineKind,
        isMacAppStore: Bool,
        hasProvisioningProfile: Bool,
        urlSchemes: [String],
        suggestedWebURL: String?,
        recommendedMode: TwinMode
    ) {
        self.name = name
        self.appPath = appPath
        self.bundleIdentifier = bundleIdentifier
        self.version = version
        self.executableName = executableName
        self.engine = engine
        self.isMacAppStore = isMacAppStore
        self.hasProvisioningProfile = hasProvisioningProfile
        self.urlSchemes = urlSchemes
        self.suggestedWebURL = suggestedWebURL
        self.recommendedMode = recommendedMode
    }

    public var appURL: URL { URL(fileURLWithPath: appPath) }
}

// MARK: - Persisted Twin Record

public struct TwinTag: Codable, Equatable, Hashable, Identifiable, Sendable {
    public var id: String { name }
    public var name: String
    public var color: CodableColor

    public init(name: String, color: CodableColor) {
        self.name = name
        self.color = color
    }

    public static let defaults: [TwinTag] = [
        TwinTag(name: "Work", color: .indigo),
        TwinTag(name: "Personal", color: .emerald),
        TwinTag(name: "Client", color: .amber),
        TwinTag(name: "Testing", color: .violet),
        TwinTag(name: "Secondary", color: .noir)
    ]
}

public struct TwinRecord: Identifiable, Codable, Equatable, Sendable {
    public var id: UUID
    public var displayName: String
    public var label: String
    public var tagColor: CodableColor
    public var mode: TwinMode
    public var engine: AppEngineKind

    public var originalAppName: String
    public var originalAppPath: String
    public var originalBundleIdentifier: String
    public var originalVersion: String

    public var twinBundleIdentifier: String
    public var twinAppPath: String
    public var dataDirectoryPath: String
    public var webURL: String?

    public var iconConfig: TwinIconConfig
    public var isolationOptions: TwinIsolationOptions

    public var createdAt: Date
    public var lastLaunchedAt: Date?
    public var cachedDiskSizeBytes: Int64?

    public init(
        id: UUID = UUID(),
        displayName: String,
        label: String = "Work",
        tagColor: CodableColor = .indigo,
        mode: TwinMode,
        engine: AppEngineKind,
        originalAppName: String,
        originalAppPath: String,
        originalBundleIdentifier: String,
        originalVersion: String,
        twinBundleIdentifier: String,
        twinAppPath: String,
        dataDirectoryPath: String,
        webURL: String? = nil,
        iconConfig: TwinIconConfig = .default,
        isolationOptions: TwinIsolationOptions = TwinIsolationOptions(),
        createdAt: Date = Date(),
        lastLaunchedAt: Date? = nil,
        cachedDiskSizeBytes: Int64? = nil
    ) {
        self.id = id
        self.displayName = displayName
        self.label = label
        self.tagColor = tagColor
        self.mode = mode
        self.engine = engine
        self.originalAppName = originalAppName
        self.originalAppPath = originalAppPath
        self.originalBundleIdentifier = originalBundleIdentifier
        self.originalVersion = originalVersion
        self.twinBundleIdentifier = twinBundleIdentifier
        self.twinAppPath = twinAppPath
        self.dataDirectoryPath = dataDirectoryPath
        self.webURL = webURL
        self.iconConfig = iconConfig
        self.isolationOptions = isolationOptions
        self.createdAt = createdAt
        self.lastLaunchedAt = lastLaunchedAt
        self.cachedDiskSizeBytes = cachedDiskSizeBytes
    }

    public var twinAppURL: URL { URL(fileURLWithPath: twinAppPath) }
    public var originalAppURL: URL { URL(fileURLWithPath: originalAppPath) }
    public var dataDirectoryURL: URL { URL(fileURLWithPath: dataDirectoryPath) }
}

// MARK: - Launcher Config (written into Twin.app/Contents/Resources/twin-config.json)

public struct TwinLauncherConfig: Codable, Sendable {
    public var twinId: String
    public var displayName: String
    public var mode: String
    public var engine: String
    public var targetExecutablePath: String
    public var targetAppPath: String
    public var dataDir: String
    public var homeDir: String
    public var userDataDir: String
    public var cacheDir: String
    public var profileDir: String
    public var tmpDir: String
    /// Missing in twins made before 1.1.
    public var shortDir: String?
    public var webURL: String?
    public var isolateHome: Bool
    public var symlinkUserFolders: Bool
    public var useMockKeychain: Bool
    public var extraArgs: [String]
    public var originalBundleId: String
    public var twinBundleId: String

    public init(
        twinId: String,
        displayName: String,
        mode: String,
        engine: String,
        targetExecutablePath: String,
        targetAppPath: String,
        dataDir: String,
        homeDir: String,
        userDataDir: String,
        cacheDir: String,
        profileDir: String,
        tmpDir: String,
        shortDir: String?,
        webURL: String?,
        isolateHome: Bool,
        symlinkUserFolders: Bool,
        useMockKeychain: Bool,
        extraArgs: [String],
        originalBundleId: String,
        twinBundleId: String
    ) {
        self.twinId = twinId
        self.displayName = displayName
        self.mode = mode
        self.engine = engine
        self.targetExecutablePath = targetExecutablePath
        self.targetAppPath = targetAppPath
        self.dataDir = dataDir
        self.homeDir = homeDir
        self.userDataDir = userDataDir
        self.cacheDir = cacheDir
        self.profileDir = profileDir
        self.tmpDir = tmpDir
        self.shortDir = shortDir
        self.webURL = webURL
        self.isolateHome = isolateHome
        self.symlinkUserFolders = symlinkUserFolders
        self.useMockKeychain = useMockKeychain
        self.extraArgs = extraArgs
        self.originalBundleId = originalBundleId
        self.twinBundleId = twinBundleId
    }
}

// MARK: - Uninstall Preview & Safety Plan

public struct CleanupItem: Identifiable, Equatable, Sendable {
    public var id: String { path }
    public var label: String
    public var path: String
    public var sizeBytes: Int64
    public var exists: Bool
    public var isSymlinkContainer: Bool

    public init(label: String, path: String, sizeBytes: Int64, exists: Bool, isSymlinkContainer: Bool = false) {
        self.label = label
        self.path = path
        self.sizeBytes = sizeBytes
        self.exists = exists
        self.isSymlinkContainer = isSymlinkContainer
    }
}

public struct UninstallPlan: Sendable {
    public var twin: TwinRecord
    public var items: [CleanupItem]
    public var totalSizeBytes: Int64
    public var removesWebKitDataStore: Bool

    public init(twin: TwinRecord, items: [CleanupItem], totalSizeBytes: Int64, removesWebKitDataStore: Bool) {
        self.twin = twin
        self.items = items
        self.totalSizeBytes = totalSizeBytes
        self.removesWebKitDataStore = removesWebKitDataStore
    }
}

// MARK: - Twin Creation Request

public struct CreateTwinRequest: Sendable {
    public var sourceApp: InstalledAppInfo?
    public var customWebName: String?
    public var webURL: String?
    public var displayName: String
    public var label: String
    public var tagColor: CodableColor
    public var mode: TwinMode
    public var iconConfig: TwinIconConfig
    public var isolationOptions: TwinIsolationOptions

    public init(
        sourceApp: InstalledAppInfo?,
        customWebName: String? = nil,
        webURL: String? = nil,
        displayName: String,
        label: String = "Work",
        tagColor: CodableColor = .indigo,
        mode: TwinMode,
        iconConfig: TwinIconConfig = .default,
        isolationOptions: TwinIsolationOptions = TwinIsolationOptions()
    ) {
        self.sourceApp = sourceApp
        self.customWebName = customWebName
        self.webURL = webURL
        self.displayName = displayName
        self.label = label
        self.tagColor = tagColor
        self.mode = mode
        self.iconConfig = iconConfig
        self.isolationOptions = isolationOptions
    }
}

// MARK: - Settings

public enum AppearancePreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case system, light, dark

    public var id: String { rawValue }
    public var displayName: String { rawValue.capitalized }
}

public struct TwinSettings: Codable, Equatable, Sendable {
    public var defaultIconStyle: IconStyleKind
    public var defaultBadgeText: String
    public var showMenuBarExtra: Bool
    public var customTwinsDirectory: String?
    public var themeID: String
    public var appearance: AppearancePreference
    /// Quit twins left in the background for this many minutes. Zero turns it off.
    public var sleepAfterMinutes: Int
    public var hasFinishedWelcome: Bool

    public init(
        defaultIconStyle: IconStyleKind = .blackAndWhite,
        defaultBadgeText: String = "TWIN",
        showMenuBarExtra: Bool = true,
        customTwinsDirectory: String? = nil,
        themeID: String = "aurora",
        appearance: AppearancePreference = .system,
        sleepAfterMinutes: Int = 0,
        hasFinishedWelcome: Bool = false
    ) {
        self.defaultIconStyle = defaultIconStyle
        self.defaultBadgeText = defaultBadgeText
        self.showMenuBarExtra = showMenuBarExtra
        self.customTwinsDirectory = customTwinsDirectory
        self.themeID = themeID
        self.appearance = appearance
        self.sleepAfterMinutes = sleepAfterMinutes
        self.hasFinishedWelcome = hasFinishedWelcome
    }

    /// Settings saved by an older version lack the newer keys; fill those in instead of resetting everything.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let fallback = TwinSettings()
        defaultIconStyle = try values.decodeIfPresent(IconStyleKind.self, forKey: .defaultIconStyle) ?? fallback.defaultIconStyle
        defaultBadgeText = try values.decodeIfPresent(String.self, forKey: .defaultBadgeText) ?? fallback.defaultBadgeText
        showMenuBarExtra = try values.decodeIfPresent(Bool.self, forKey: .showMenuBarExtra) ?? fallback.showMenuBarExtra
        customTwinsDirectory = try values.decodeIfPresent(String.self, forKey: .customTwinsDirectory)
        themeID = try values.decodeIfPresent(String.self, forKey: .themeID) ?? fallback.themeID
        appearance = try values.decodeIfPresent(AppearancePreference.self, forKey: .appearance) ?? fallback.appearance
        sleepAfterMinutes = try values.decodeIfPresent(Int.self, forKey: .sleepAfterMinutes) ?? fallback.sleepAfterMinutes
        hasFinishedWelcome = try values.decodeIfPresent(Bool.self, forKey: .hasFinishedWelcome) ?? fallback.hasFinishedWelcome
    }
}
