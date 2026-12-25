import AppKit
import Foundation
import XCTest
@testable import TwinCore

final class TwinCoreTests: XCTestCase {

    // MARK: - Helpers

    private func makeTempRoot() throws -> URL {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("TwinTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func findOrBuildLauncherBinary(in root: URL) throws -> URL {
        let projectLauncher = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("build/helpers/TwinLauncher")
        if FileManager.default.isExecutableFile(atPath: projectLauncher.path) {
            return projectLauncher
        }
        let dest = root.appendingPathComponent("TwinLauncher")
        let src = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("Sources/TwinLauncher/main.m")
        let res = ShellRunner.run(
            executable: "/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/clang",
            arguments: ["-isysroot", "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk", "-arch", "arm64", "-mmacosx-version-min=14.0", "-O2", "-fobjc-arc", "-framework", "Foundation", src.path, "-o", dest.path]
        )
        XCTAssertTrue(res.succeeded, "Failed to compile TwinLauncher: \(res.stderr)")
        return dest
    }

    private func createDummyNativeApp(in root: URL, name: String, bundleId: String) throws -> URL {
        let appURL = root.appendingPathComponent("\(name).app", isDirectory: true)
        let macOSURL = appURL.appendingPathComponent("Contents/MacOS", isDirectory: true)
        let resURL = appURL.appendingPathComponent("Contents/Resources", isDirectory: true)
        try FileManager.default.createDirectory(at: macOSURL, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: resURL, withIntermediateDirectories: true)

        // Write tiny C binary that dumps its env vars + args to a file path passed as argv[1]
        let cSrc = root.appendingPathComponent("dummy.c")
        let code = """
        #include <stdio.h>
        #include <stdlib.h>
        int main(int argc, char *argv[]) {
            if (argc > 1) {
                FILE *f = fopen(argv[1], "w");
                if (f) {
                    fprintf(f, "HOME=%s\\n", getenv("HOME") ? getenv("HOME") : "");
                    fprintf(f, "CFFIXED_USER_HOME=%s\\n", getenv("CFFIXED_USER_HOME") ? getenv("CFFIXED_USER_HOME") : "");
                    fprintf(f, "XDG_CONFIG_HOME=%s\\n", getenv("XDG_CONFIG_HOME") ? getenv("XDG_CONFIG_HOME") : "");
                    fprintf(f, "TMPDIR=%s\\n", getenv("TMPDIR") ? getenv("TMPDIR") : "");
                    fprintf(f, "TWIN_APP_ID=%s\\n", getenv("TWIN_APP_ID") ? getenv("TWIN_APP_ID") : "");
                    fclose(f);
                }
            }
            return 0;
        }
        """
        try code.write(to: cSrc, atomically: true, encoding: .utf8)
        let execURL = macOSURL.appendingPathComponent(name)
        let compile = ShellRunner.run(
            executable: "/Applications/Xcode.app/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/clang",
            arguments: ["-isysroot", "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk", "-arch", "arm64", "-mmacosx-version-min=14.0", cSrc.path, "-o", execURL.path]
        )
        XCTAssertTrue(compile.succeeded, "Dummy compile failed: \(compile.stderr)")

        // Include CFBundleIconName & CFBundleIcons to ensure TwinManager strips them!
        let plist: [String: Any] = [
            "CFBundleIdentifier": bundleId,
            "CFBundleName": name,
            "CFBundleDisplayName": name,
            "CFBundleExecutable": name,
            "CFBundleIconFile": "AppIcon",
            "CFBundleIconName": "AppIcon",
            "CFBundleIcons": ["CFBundlePrimaryIcon": ["CFBundleIconName": "AppIcon"]],
            "CFBundlePackageType": "APPL",
            "CFBundleShortVersionString": "2.1.0",
            "CFBundleURLTypes": [["CFBundleURLSchemes": ["dummyapp"]]],
            "SUFeedURL": "https://example.com/feed.xml"
        ]
        let plistData = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try plistData.write(to: appURL.appendingPathComponent("Contents/Info.plist"))
        return appURL
    }

    // MARK: - Tests

    func testScannerFindsClaudeAndLocalizedWhatsApp() {
        let scanner = AppScanner()
        let apps = scanner.scanInstalledApps()
        XCTAssertFalse(apps.isEmpty, "Scanner should find installed apps")

        if FileManager.default.fileExists(atPath: "/Applications/Claude.app") {
            let claude = apps.first(where: { $0.bundleIdentifier == "com.anthropic.claudefordesktop" })
            XCTAssertNotNil(claude, "Scanner should detect Claude.app")
            XCTAssertEqual(claude?.engine, .electron)
            XCTAssertEqual(claude?.recommendedMode, .nativeClone)
            XCTAssertEqual(claude?.suggestedWebURL, "https://claude.ai")
        }

        if FileManager.default.fileExists(atPath: "/Applications/WhatsApp.localized/WhatsApp.app") {
            let wa = apps.first(where: { $0.bundleIdentifier == "net.whatsapp.WhatsApp" })
            XCTAssertNotNil(wa, "Scanner should detect WhatsApp inside WhatsApp.localized/")
            XCTAssertTrue(wa?.isMacAppStore == true)
            XCTAssertEqual(wa?.recommendedMode, .webTwin)
            XCTAssertEqual(wa?.suggestedWebURL, "https://web.whatsapp.com")
            XCTAssertEqual(wa?.name, "WhatsApp", "Bidirectional control chars should be stripped from display name")
        }
    }

    func testEntitlementParsingAndStripping() {
        if FileManager.default.fileExists(atPath: "/Applications/Claude.app") {
            let raw = CodeSigner.extractEntitlements(from: URL(fileURLWithPath: "/Applications/Claude.app"))
            XCTAssertFalse(raw.isEmpty, "Should parse embedded entitlements XML from Claude.app")
            let stripped = CodeSigner.stripRestrictedEntitlements(from: raw, ensureJIT: true)
            XCTAssertNil(stripped["keychain-access-groups"])
            XCTAssertNil(stripped["com.apple.application-identifier"])
            XCTAssertNil(stripped["com.apple.developer.team-identifier"])
            XCTAssertNil(stripped["com.apple.developer.associated-domains"])
            XCTAssertEqual(stripped["com.apple.security.cs.allow-jit"] as? Bool, true)
            XCTAssertEqual(stripped["com.apple.security.cs.disable-library-validation"] as? Bool, true)
        } else {
            let sample: [String: Any] = [
                "keychain-access-groups": ["ABC.test"],
                "com.apple.security.app-sandbox": true,
                "com.apple.security.device.audio-input": true
            ]
            let stripped = CodeSigner.stripRestrictedEntitlements(from: sample, ensureJIT: true)
            XCTAssertNil(stripped["keychain-access-groups"])
            XCTAssertNil(stripped["com.apple.security.app-sandbox"])
            XCTAssertEqual(stripped["com.apple.security.device.audio-input"] as? Bool, true)
        }
    }

    func testIconRendererGeneratesAllStylesAndValidICNS() throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let base = IconRenderer.shared.defaultWebAppIcon(name: "Claude", color: .amber)
        for style in IconStyleKind.allCases where style != .customImage {
            let cfg = TwinIconConfig(style: style, tintColor: .emerald, badgeText: "TWIN", badgeColor: .noir, showRing: true, ringColor: .indigo)
            let rendered = IconRenderer.shared.render(baseIcon: base, config: cfg, size: 512)
            XCTAssertEqual(rendered.size.width, 512)
            XCTAssertEqual(rendered.size.height, 512)
        }

        // Verify grayscale really removes saturation on B&W style without badge
        let bwConfig = TwinIconConfig(style: .blackAndWhite, badgeText: "", showRing: false)
        let bwImage = IconRenderer.shared.render(baseIcon: base, config: bwConfig, size: 128)
        let tiff = try XCTUnwrap(bwImage.tiffRepresentation)
        let rep = try XCTUnwrap(NSBitmapImageRep(data: tiff))
        let centerColor = try XCTUnwrap(rep.colorAt(x: 64, y: 64)?.usingColorSpace(.sRGB))
        XCTAssertLessThan(abs(centerColor.redComponent - centerColor.greenComponent), 0.03, "B&W icon center pixel should be neutral gray")
        XCTAssertLessThan(abs(centerColor.greenComponent - centerColor.blueComponent), 0.03, "B&W icon center pixel should be neutral gray")

        let icnsURL = root.appendingPathComponent("TestIcon.icns")
        try IconRenderer.shared.writeICNS(image: bwImage, to: icnsURL)
        let size = (try FileManager.default.attributesOfItem(atPath: icnsURL.path)[.size] as? Int) ?? 0
        XCTAssertGreaterThan(size, 10_000, "Generated .icns should be a valid non-empty icon file")
    }

    func testNativeCloneIsolationExecutionAndSafeUninstall() async throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let fakeUserHome = root.appendingPathComponent("UserHome", isDirectory: true)
        let fakeDesktop = fakeUserHome.appendingPathComponent("Desktop", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeDesktop, withIntermediateDirectories: true)
        let preciousFile = fakeDesktop.appendingPathComponent("important.txt")
        try "DO NOT DELETE".write(to: preciousFile, atomically: true, encoding: .utf8)

        let dummyAppURL = try createDummyNativeApp(in: root, name: "SampleApp", bundleId: "com.example.sample")
        let launcherURL = try findOrBuildLauncherBinary(in: root)
        let fakeWebHost = root.appendingPathComponent("FakeWebHost")
        try FileManager.default.copyItem(at: launcherURL, to: fakeWebHost)

        let paths = TwinPaths(
            userHomeURL: fakeUserHome,
            twinAppsDirectory: root.appendingPathComponent("TwinApps", isDirectory: true),
            appSupportDirectory: root.appendingPathComponent("TwinSupport", isDirectory: true)
        )
        let manager = TwinManager(paths: paths, helpers: TwinHelperBinaries(launcherURL: launcherURL, webHostURL: fakeWebHost))
        let scanner = AppScanner(searchDirectories: [root])
        let sourceInfo = try XCTUnwrap(scanner.inspectApp(at: dummyAppURL))

        let req = CreateTwinRequest(
            sourceApp: sourceInfo,
            displayName: "SampleApp Work",
            label: "Work",
            tagColor: .indigo,
            mode: .nativeClone,
            iconConfig: TwinIconConfig(style: .blackAndWhite, badgeText: "WORK", badgeColor: .indigo)
        )
        let record = try manager.createTwin(request: req)

        // Verify distinct bundle ID and stripped Asset Catalog icon keys + URL schemes + Sparkle
        XCTAssertNotEqual(record.twinBundleIdentifier, record.originalBundleIdentifier)
        XCTAssertTrue(record.twinBundleIdentifier.hasPrefix("com.twinapp.instance."))
        let plistData = try Data(contentsOf: record.twinAppURL.appendingPathComponent("Contents/Info.plist"))
        let plist = try XCTUnwrap(PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any])
        XCTAssertEqual(plist["CFBundleIdentifier"] as? String, record.twinBundleIdentifier)
        XCTAssertEqual(plist["CFBundleIconFile"] as? String, "TwinIcon")
        XCTAssertNil(plist["CFBundleIconName"])
        XCTAssertNil(plist["CFBundleIcons"])
        let linkType = try XCTUnwrap((plist["CFBundleURLTypes"] as? [[String: Any]])?.first)
        XCTAssertEqual(linkType["CFBundleURLSchemes"] as? [String], ["dummyapp"], "Sign-in links must be able to return to the twin")
        XCTAssertEqual(linkType["LSHandlerRank"] as? String, "Alternate", "The original stays the normal choice")
        XCTAssertNil(plist["SUFeedURL"])
        XCTAssertTrue(CodeSigner.verifySignature(at: record.twinAppURL), "Cloned app should pass codesign --verify --deep --strict")

        // Verify launcher executes with isolated HOME / CFFIXED_USER_HOME / XDG_CONFIG_HOME / TWIN_APP_ID
        let envDumpURL = root.appendingPathComponent("env-dump.txt")
        let twinExec = record.twinAppURL.appendingPathComponent("Contents/MacOS/TwinLauncher")
        let runRes = ShellRunner.run(executable: twinExec.path, arguments: [envDumpURL.path])
        XCTAssertTrue(runRes.succeeded, "TwinLauncher execution failed: \(runRes.stderr)")
        let envDump = try String(contentsOf: envDumpURL, encoding: .utf8)
        let expectedHome = record.dataDirectoryURL.appendingPathComponent("Home").path
        XCTAssertTrue(envDump.contains("HOME=\(expectedHome)"), "HOME not isolated: \(envDump)")
        XCTAssertTrue(envDump.contains("CFFIXED_USER_HOME=\(expectedHome)"), "CFFIXED_USER_HOME not isolated: \(envDump)")
        XCTAssertTrue(envDump.contains("TWIN_APP_ID=\(record.id.uuidString)"), "TWIN_APP_ID missing: \(envDump)")

        // Simulate host prefs for BOTH original and twin
        let prefsDir = fakeUserHome.appendingPathComponent("Library/Preferences", isDirectory: true)
        try FileManager.default.createDirectory(at: prefsDir, withIntermediateDirectories: true)
        let origPref = prefsDir.appendingPathComponent("\(record.originalBundleIdentifier).plist")
        let twinPref = prefsDir.appendingPathComponent("\(record.twinBundleIdentifier).plist")
        try "orig".write(to: origPref, atomically: true, encoding: .utf8)
        try "twin".write(to: twinPref, atomically: true, encoding: .utf8)

        // Update appearance works cleanly
        let updated = try manager.updateAppearance(
            for: record,
            newDisplayName: "SampleApp Personal",
            newLabel: "Personal",
            newTagColor: .emerald,
            newIconConfig: TwinIconConfig(style: .twinSplit, badgeText: "2", badgeColor: .emerald)
        )
        XCTAssertEqual(updated.displayName, "SampleApp Personal")
        XCTAssertTrue(CodeSigner.verifySignature(at: updated.twinAppURL))

        // Uninstall deletes ALL twin files while protecting original app, original prefs, and symlinked Desktop file!
        try await manager.uninstallTwin(updated)

        XCTAssertFalse(FileManager.default.fileExists(atPath: updated.twinAppPath))
        XCTAssertFalse(FileManager.default.fileExists(atPath: updated.dataDirectoryPath))
        XCTAssertFalse(FileManager.default.fileExists(atPath: twinPref.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: dummyAppURL.path), "Original app MUST survive uninstall!")
        XCTAssertTrue(FileManager.default.fileExists(atPath: origPref.path), "Original preferences MUST survive uninstall!")
        XCTAssertTrue(FileManager.default.fileExists(atPath: preciousFile.path), "Symlinked Desktop files MUST survive uninstall!")
        XCTAssertEqual(try String(contentsOf: preciousFile, encoding: .utf8), "DO NOT DELETE")
        XCTAssertTrue(manager.store.loadTwins().isEmpty)
    }

    func testWebTwinAndDirectProfileCreationAndSafetyGuard() async throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }

        let fakeHome = root.appendingPathComponent("UserHome", isDirectory: true)
        try FileManager.default.createDirectory(at: fakeHome, withIntermediateDirectories: true)
        let launcherURL = try findOrBuildLauncherBinary(in: root)
        let paths = TwinPaths(
            userHomeURL: fakeHome,
            twinAppsDirectory: root.appendingPathComponent("TwinApps", isDirectory: true),
            appSupportDirectory: root.appendingPathComponent("TwinSupport", isDirectory: true)
        )
        let manager = TwinManager(paths: paths, helpers: TwinHelperBinaries(launcherURL: launcherURL, webHostURL: launcherURL))

        // Web Twin
        let webReq = CreateTwinRequest(
            sourceApp: nil,
            customWebName: "WhatsApp",
            webURL: "https://web.whatsapp.com",
            displayName: "WhatsApp Work",
            label: "Work",
            tagColor: .emerald,
            mode: .webTwin,
            iconConfig: TwinIconConfig(style: .blackAndWhite, badgeText: "WA")
        )
        let webRecord = try manager.createTwin(request: webReq)
        XCTAssertTrue(FileManager.default.fileExists(atPath: webRecord.twinAppPath))
        XCTAssertEqual(webRecord.webURL, "https://web.whatsapp.com")

        // Erasing must reach the sign-in WebKit keeps under the twin's own bundle ID, and nobody else's.
        let webKit = fakeHome.appendingPathComponent("Library/WebKit", isDirectory: true)
        let twinStore = webKit.appendingPathComponent("\(webRecord.twinBundleIdentifier)/WebsiteDataStore", isDirectory: true)
        let otherStore = webKit.appendingPathComponent("com.example.other", isDirectory: true)
        for dir in [twinStore, otherStore] { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        try await manager.resetTwinData(webRecord)
        XCTAssertFalse(FileManager.default.fileExists(atPath: twinStore.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: otherStore.path))

        // Safety guard blocks unsafe record whose bundleId matches original
        var unsafe = webRecord
        unsafe.twinBundleIdentifier = unsafe.originalBundleIdentifier
        do {
            try await manager.uninstallTwin(unsafe)
            XCTFail("Expected safety guard to block deletion")
        } catch TwinManagerError.unsafeDeletionBlocked {
            // Expected!
        }

        try await manager.uninstallTwin(webRecord)
        XCTAssertFalse(FileManager.default.fileExists(atPath: webRecord.twinAppPath))
    }

    // MARK: - Keychain

    /// A keychain locks again on every restart. The launcher has to be able to unlock it by itself.
    func testLauncherCreatesKeychainItCanUnlockAgain() throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let fakeHome = root.appendingPathComponent("UserHome", isDirectory: true)
        let app = try createDummyNativeApp(in: root, name: "KeychainApp", bundleId: "com.example.keychain")
        let launcher = try findOrBuildLauncherBinary(in: root)
        let paths = TwinPaths(userHomeURL: fakeHome, twinAppsDirectory: root.appendingPathComponent("Apps"), appSupportDirectory: root.appendingPathComponent("Support"))
        let manager = TwinManager(paths: paths, helpers: TwinHelperBinaries(launcherURL: launcher, webHostURL: launcher))
        let source = try XCTUnwrap(AppScanner(searchDirectories: [root]).inspectApp(at: app))
        let twin = try manager.createTwin(request: CreateTwinRequest(sourceApp: source, displayName: "KeychainApp Work", mode: .nativeClone))

        let home = twin.dataDirectoryURL.appendingPathComponent("Home")
        let keychain = home.appendingPathComponent("Library/Keychains/twin.keychain-db").path
        let keyURL = twin.dataDirectoryURL.appendingPathComponent("keychain.key")
        let exec = twin.twinAppURL.appendingPathComponent("Contents/MacOS/TwinLauncher").path
        let env = ["HOME": home.path, "CFFIXED_USER_HOME": home.path]

        XCTAssertTrue(ShellRunner.run(executable: exec, arguments: []).succeeded)
        XCTAssertTrue(FileManager.default.fileExists(atPath: keychain))
        XCTAssertFalse(
            FileManager.default.fileExists(atPath: home.appendingPathComponent("Library/Keychains/login.keychain-db").path),
            "macOS gives login.keychain-db special treatment, so a twin must never use that name"
        )
        let mode = try FileManager.default.attributesOfItem(atPath: keyURL.path)[.posixPermissions] as? Int
        XCTAssertEqual(mode, 0o600)

        let password = try String(contentsOf: keyURL, encoding: .utf8)
        XCTAssertEqual(password.count, 48)
        XCTAssertTrue(ShellRunner.run(executable: "/usr/bin/security", arguments: ["lock-keychain", keychain], environment: env).succeeded)
        let unlock = ShellRunner.run(executable: "/usr/bin/security", arguments: ["unlock-keychain", "-p", password, keychain], environment: env)
        XCTAssertTrue(unlock.succeeded, unlock.stderr)

        // A second launch keeps the same keychain and key.
        XCTAssertTrue(ShellRunner.run(executable: exec, arguments: []).succeeded)
        XCTAssertEqual(try String(contentsOf: keyURL, encoding: .utf8), password)
    }

    /// Keychain items are tied to the app's signature, so renaming a twin must not change its main binary's.
    func testChangingAppearanceKeepsMainBinarySignature() throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let app = try createDummyNativeApp(in: root, name: "SignedApp", bundleId: "com.example.signed")
        let launcher = try findOrBuildLauncherBinary(in: root)
        let paths = TwinPaths(userHomeURL: root.appendingPathComponent("UserHome"), twinAppsDirectory: root.appendingPathComponent("Apps"), appSupportDirectory: root.appendingPathComponent("Support"))
        let manager = TwinManager(paths: paths, helpers: TwinHelperBinaries(launcherURL: launcher, webHostURL: launcher))
        let source = try XCTUnwrap(AppScanner(searchDirectories: [root]).inspectApp(at: app))
        let twin = try manager.createTwin(request: CreateTwinRequest(sourceApp: source, displayName: "Signed Work", mode: .nativeClone))

        func codeHash() -> String? {
            let path = twin.twinAppURL.appendingPathComponent("Contents/MacOS/SignedApp").path
            return ShellRunner.run(executable: "/usr/bin/codesign", arguments: ["-dvvv", path]).stderr
                .split(separator: "\n").first { $0.hasPrefix("CDHash=") }.map(String.init)
        }
        let before = try XCTUnwrap(codeHash())
        _ = try manager.updateAppearance(for: twin, newDisplayName: "Renamed", newLabel: "Home", newTagColor: .rose, newIconConfig: TwinIconConfig(style: .inverted))
        XCTAssertEqual(codeHash(), before)
    }

    func testKeychainHealthFlagsOnlyTwinKeychains() throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = TwinPaths(userHomeURL: root)
        let prefs = root.appendingPathComponent("Library/Preferences", isDirectory: true)
        try FileManager.default.createDirectory(at: prefs, withIntermediateDirectories: true)
        let leaked = paths.instancesDirectory.appendingPathComponent("A/Home/Library/Keychains/twin.keychain").path
        func write(_ names: [String]) throws {
            let plist = ["DLDBSearchList": names.map { ["DbName": $0] }]
            try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
                .write(to: prefs.appendingPathComponent("com.apple.security.plist"))
        }

        try write(["~/Library/Keychains/login.keychain", "/Volumes/Work/team.keychain"])
        XCTAssertTrue(KeychainHealth.check(paths: paths).isHealthy, "Unrelated keychains must be left alone, even missing ones")

        try write(["~/Library/Keychains/login.keychain", leaked, "/private/tmp/twin-gone/login.keychain"])
        let health = KeychainHealth.check(paths: paths)
        XCTAssertEqual(health.strayPaths.count, 2)
        XCTAssertEqual(health.keptPaths, [root.path + "/Library/Keychains/login.keychain-db"])
    }

    func testTwinNeverClaimsBrowserLinks() {
        let plist: [String: Any] = ["CFBundleURLTypes": [
            ["CFBundleURLSchemes": ["http", "HTTPS"]],
            ["CFBundleURLSchemes": ["google-chrome", "mailto"]]
        ]]
        XCTAssertEqual(LinkRouter.routableSchemes(in: plist), ["google-chrome"])
        XCTAssertEqual(LinkRouter.twinURLTypes(from: plist).count, 1)
    }

    // MARK: - Data safety and resources

    func testOlderSettingsLoadAndUnreadableRegistryIsKept() throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let store = TwinStore(paths: TwinPaths(userHomeURL: root))
        try store.paths.ensureBaseDirectories()

        try Data(#"{"defaultBadgeText":"MINE","defaultIconStyle":"tinted","showMenuBarExtra":false}"#.utf8).write(to: store.paths.settingsFileURL)
        let settings = store.loadSettings()
        XCTAssertEqual(settings.defaultBadgeText, "MINE")
        XCTAssertFalse(settings.showMenuBarExtra)
        XCTAssertEqual(settings.sleepAfterMinutes, 0)

        try Data("not json".utf8).write(to: store.paths.registryFileURL)
        XCTAssertTrue(store.loadTwins().isEmpty)
        let backup = store.paths.appSupportDirectory.appendingPathComponent("twins.unreadable.json")
        XCTAssertEqual(try String(contentsOf: backup, encoding: .utf8), "not json")

        // With the list unreadable, real twins must not be offered for deletion as leftovers.
        try FileManager.default.createDirectory(at: store.paths.instanceDirectory(for: UUID()), withIntermediateDirectories: true)
        XCTAssertTrue(store.findOrphans(knownTwins: []).isEmpty)
    }

    func testMemoryIncludesChildProcesses() throws {
        let child = Process()
        child.executableURL = URL(fileURLWithPath: "/bin/sleep")
        child.arguments = ["20"]
        try child.run()
        defer { child.terminate() }
        let me = getpid()
        let total = try XCTUnwrap(ProcessMemory.footprints(of: [me])[me])
        XCTAssertGreaterThan(ProcessMemory.footprint(of: child.processIdentifier), 0)
        XCTAssertGreaterThan(total, ProcessMemory.footprint(of: child.processIdentifier))
        XCTAssertTrue(ProcessMemory.footprints(of: []).isEmpty)
    }

    func testThumbnailIsSmall() throws {
        let root = try makeTempRoot()
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("Icon.icns")
        try IconRenderer.shared.writeICNS(image: IconRenderer.shared.defaultWebAppIcon(name: "Twin", color: .teal), to: url)
        let thumbnail = try XCTUnwrap(IconRenderer.shared.thumbnail(ofImageAt: url, pixels: 96))
        let rep = try XCTUnwrap(thumbnail.representations.first)
        XCTAssertLessThanOrEqual(rep.pixelsWide, 96)
        XCTAssertGreaterThan(rep.pixelsWide, 0)
    }

    func testMostUsedAppsAreRankedByRecentUse() {
        let now = Date()
        func daysAgo(_ days: Int) -> Date { now.addingTimeInterval(-Double(days) * 86_400) }
        func usage(_ days: [Int], openSince: Int? = nil, uses: Int) -> AppUsage {
            AppUsage(usedDates: days.map(daysAgo), openSince: openSince.map(daysAgo), totalUses: uses, now: now)
        }
        let apps = [
            "/daily": usage(Array(0..<25) + [80], uses: 40),
            "/reinstalledAndLeftOpen": usage([3], openSince: 3, uses: 3),
            "/weekly": usage([1, 8, 15, 22, 60], uses: 300),
            "/oldFavourite": usage([90, 91, 92], uses: 900)
        ]
        XCTAssertEqual(apps["/reinstalledAndLeftOpen"], AppUsage(recentDays: 4, recordedDays: 7, totalUses: 3))
        XCTAssertEqual(AppUsage.mostUsed(apps, limit: 6), ["/daily", "/reinstalledAndLeftOpen", "/weekly"])
        XCTAssertEqual(AppUsage.mostUsed(apps, limit: 1), ["/daily"])
        XCTAssertNil(AppUsage.read(at: URL(fileURLWithPath: "/nonexistent/Nothing.app")))
    }

    func testTimeInFrontDecidesMostUsedApps() throws {
        let now = Date()
        var log = FrontTimeLog()
        for _ in 0..<9 { log.addMinute(for: "/old", at: now.addingTimeInterval(-40 * 86_400)) }
        for _ in 0..<9 { log.addMinute(for: "/chat", at: now) }
        XCTAssertEqual(log.shares(at: now), [:], "Too little time to judge, and the old day is gone")
        log.addMinute(for: "/browser", at: now)
        XCTAssertEqual(log.shares(at: now), ["/chat": 0.9, "/browser": 0.1])

        let file = FileManager.default.temporaryDirectory.appendingPathComponent("twin-time-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        log.save(to: file)
        XCTAssertEqual(FrontTimeLog.load(from: file), log)

        var chat = AppUsage(recentDays: 1, recordedDays: 7, totalUses: 1)
        chat.frontShare = 0.9
        let leftOpen = AppUsage(recentDays: 30, recordedDays: 30, totalUses: 500)
        XCTAssertEqual(AppUsage.mostUsed(["/leftOpen": leftOpen, "/chat": chat], limit: 2), ["/chat", "/leftOpen"])
    }

    func testSessionIsRememberedAndADamagedFileIsIgnored() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("twin-session-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        XCTAssertEqual(SessionState.load(from: file), SessionState())
        let session = SessionState(screen: "tag:Work", openTwins: [UUID(), UUID()])
        session.save(to: file)
        XCTAssertEqual(SessionState.load(from: file), session)
        try Data("{".utf8).write(to: file)
        XCTAssertEqual(SessionState.load(from: file), SessionState())
    }
}
