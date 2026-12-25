import AppKit
import Foundation
import UniformTypeIdentifiers
import UserNotifications
import WebKit

private struct WebTwinConfig: Decodable {
    let twinId: String
    let displayName: String
    let webURL: String?
    let dataDir: String
    let originalBundleId: String
    let twinBundleId: String
}

private final class PopupWindowController: NSWindowController, NSWindowDelegate {
    let webView: WKWebView

    init(webView: WKWebView, title: String, parentFrame: NSRect) {
        self.webView = webView
        let width: CGFloat = 560
        let height: CGFloat = 700
        let origin = NSPoint(
            x: parentFrame.midX - width / 2,
            y: parentFrame.midY - height / 2
        )
        let window = NSWindow(
            contentRect: NSRect(origin: origin, size: NSSize(width: width, height: height)),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.contentView = webView
        window.isReleasedWhenClosed = false
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func windowWillClose(_ notification: Notification) {
        webView.stopLoading()
    }
}

final class WebTwinAppDelegate: NSObject, NSApplicationDelegate, WKNavigationDelegate, WKUIDelegate, WKDownloadDelegate, NSWindowDelegate {
    private var config: WebTwinConfig!
    private var mainWindow: NSWindow!
    private var webView: WKWebView!
    private var popupControllers: [PopupWindowController] = []
    private var downloadDestinations: [ObjectIdentifier: URL] = [:]
    private var baseHost: String?
    private var statusBarField: NSTextField?
    private var progressIndicator: NSProgressIndicator?
    private var progressObservation: NSKeyValueObservation?
    private var titleObservation: NSKeyValueObservation?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let loaded = loadConfig() else {
            let alert = NSAlert()
            alert.messageText = "Twin configuration missing"
            alert.informativeText = "Could not load twin-config.json from this Web Twin app."
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        self.config = loaded
        if let urlStr = loaded.webURL, let url = URL(string: urlStr) {
            self.baseHost = url.host?.lowercased()
        }

        buildMenuBar()
        buildMainWindowAndWebView()

        if let urlStr = loaded.webURL, let url = URL(string: urlStr) {
            webView.load(URLRequest(url: url))
        }
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            mainWindow.makeKeyAndOrderFront(nil)
        }
        return true
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    private func loadConfig() -> WebTwinConfig? {
        guard let url = Bundle.main.url(forResource: "twin-config", withExtension: "json"),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return try? JSONDecoder().decode(WebTwinConfig.self, from: data)
    }

    private func detectedSafariUserAgent() -> String {
        let candidates = [
            "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app/Contents/Info.plist",
            "/Applications/Safari.app/Contents/Info.plist"
        ]
        var safariVersion = "18.6"
        for path in candidates {
            if let data = try? Data(contentsOf: URL(fileURLWithPath: path)),
               let plist = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any],
               let version = plist["CFBundleShortVersionString"] as? String,
               !version.isEmpty {
                safariVersion = version
                break
            }
        }
        return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(safariVersion) Safari/605.1.15"
    }

    private func buildMainWindowAndWebView() {
        let wkConfig = WKWebViewConfiguration()
        if let uuid = UUID(uuidString: config.twinId) {
            wkConfig.websiteDataStore = WKWebsiteDataStore(forIdentifier: uuid)
        } else {
            wkConfig.websiteDataStore = .nonPersistent()
        }
        wkConfig.preferences.javaScriptCanOpenWindowsAutomatically = true
        wkConfig.preferences.isElementFullscreenEnabled = true
        wkConfig.mediaTypesRequiringUserActionForPlayback = []

        let view = WKWebView(frame: .zero, configuration: wkConfig)
        view.navigationDelegate = self
        view.uiDelegate = self
        view.allowsBackForwardNavigationGestures = true
        view.allowsMagnification = true
        view.customUserAgent = detectedSafariUserAgent()
        view.translatesAutoresizingMaskIntoConstraints = false
        self.webView = view

        let win = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1180, height: 800),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        win.title = config.displayName
        win.titlebarAppearsTransparent = false
        win.minSize = NSSize(width: 520, height: 420)
        win.center()
        win.setFrameAutosaveName("TwinWebWindow-\(config.twinId)")
        win.delegate = self

        let container = NSView(frame: win.contentRect(forFrameRect: win.frame))
        container.translatesAutoresizingMaskIntoConstraints = false

        let prog = NSProgressIndicator()
        prog.style = .bar
        prog.isIndeterminate = false
        prog.minValue = 0
        prog.maxValue = 1
        prog.isHidden = true
        prog.translatesAutoresizingMaskIntoConstraints = false
        self.progressIndicator = prog

        container.addSubview(view)
        container.addSubview(prog)
        win.contentView = container

        NSLayoutConstraint.activate([
            prog.topAnchor.constraint(equalTo: container.safeAreaLayoutGuide.topAnchor),
            prog.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            prog.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            prog.heightAnchor.constraint(equalToConstant: 2),
            view.topAnchor.constraint(equalTo: container.safeAreaLayoutGuide.topAnchor),
            view.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            view.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            view.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        buildToolbar(on: win)

        progressObservation = view.observe(\.estimatedProgress, options: [.new]) { [weak self] wv, _ in
            DispatchQueue.main.async {
                guard let prog = self?.progressIndicator else { return }
                prog.doubleValue = wv.estimatedProgress
                prog.isHidden = wv.estimatedProgress >= 1.0 || wv.estimatedProgress <= 0.0
            }
        }
        titleObservation = view.observe(\.title, options: [.new]) { [weak self] wv, _ in
            DispatchQueue.main.async {
                guard let self else { return }
                let pageTitle = wv.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if pageTitle.isEmpty {
                    self.mainWindow.title = self.config.displayName
                } else {
                    self.mainWindow.title = "\(self.config.displayName) — \(pageTitle)"
                }
            }
        }

        self.mainWindow = win
        win.makeKeyAndOrderFront(nil)
    }

    private func buildToolbar(on window: NSWindow) {
        let tb = NSToolbar(identifier: "TwinWebToolbar")
        tb.displayMode = .iconOnly
        tb.delegate = self
        tb.allowsUserCustomization = false
        window.toolbar = tb
        window.toolbarStyle = .unifiedCompact
    }

    private func buildMenuBar() {
        let mainMenu = NSMenu()

        // App menu
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: config.displayName)
        appMenu.addItem(withTitle: "About \(config.displayName)", action: #selector(NSApplication.orderFrontStandardAboutPanel(_:)), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Hide \(config.displayName)", action: #selector(NSApplication.hide(_:)), keyEquivalent: "h")
        let hideOthers = appMenu.addItem(withTitle: "Hide Others", action: #selector(NSApplication.hideOtherApplications(_:)), keyEquivalent: "h")
        hideOthers.keyEquivalentModifierMask = [.command, .option]
        appMenu.addItem(withTitle: "Show All", action: #selector(NSApplication.unhideAllApplications(_:)), keyEquivalent: "")
        appMenu.addItem(NSMenuItem.separator())
        appMenu.addItem(withTitle: "Quit \(config.displayName)", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        // Edit menu
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        editMenu.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        editMenu.addItem(NSMenuItem.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        // View menu
        let viewItem = NSMenuItem()
        let viewMenu = NSMenu(title: "View")
        viewMenu.addItem(withTitle: "Back", action: #selector(goBack), keyEquivalent: "[")
        viewMenu.addItem(withTitle: "Forward", action: #selector(goForward), keyEquivalent: "]")
        viewMenu.addItem(withTitle: "Reload", action: #selector(reloadPage), keyEquivalent: "r")
        viewMenu.addItem(withTitle: "Home", action: #selector(goHome), keyEquivalent: "H")
        viewMenu.addItem(NSMenuItem.separator())
        viewMenu.addItem(withTitle: "Zoom In", action: #selector(zoomIn), keyEquivalent: "+")
        viewMenu.addItem(withTitle: "Zoom Out", action: #selector(zoomOut), keyEquivalent: "-")
        viewMenu.addItem(withTitle: "Actual Size", action: #selector(resetZoom), keyEquivalent: "0")
        viewMenu.addItem(NSMenuItem.separator())
        viewMenu.addItem(withTitle: "Open in Default Browser", action: #selector(openInBrowser), keyEquivalent: "O")
        viewItem.submenu = viewMenu
        mainMenu.addItem(viewItem)

        // Window menu
        let winItem = NSMenuItem()
        let winMenu = NSMenu(title: "Window")
        winMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        winMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        winItem.submenu = winMenu
        mainMenu.addItem(winItem)
        NSApp.windowsMenu = winMenu

        NSApp.mainMenu = mainMenu
    }

    @objc private func goBack() { webView.goBack() }
    @objc private func goForward() { webView.goForward() }
    @objc private func reloadPage() { webView.reload() }
    @objc private func goHome() {
        if let str = config.webURL, let url = URL(string: str) {
            webView.load(URLRequest(url: url))
        }
    }
    @objc private func zoomIn() { webView.pageZoom = min(2.5, webView.pageZoom + 0.1) }
    @objc private func zoomOut() { webView.pageZoom = max(0.5, webView.pageZoom - 0.1) }
    @objc private func resetZoom() { webView.pageZoom = 1.0 }
    @objc private func openInBrowser() {
        if let url = webView.url {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Web encryption key

    /// WebKit encrypts keys that sites such as WhatsApp store with a master key, which it normally
    /// keeps in the user's login keychain. That entry is tied to the app's signature, so renaming a
    /// twin or changing its icon would bring up a keychain password prompt. Supplying a key from the
    /// twin's own folder keeps web twins out of the login keychain altogether.
    @objc(_webCryptoMasterKeyForWebView:)
    func webCryptoMasterKey(for webView: WKWebView) -> Data? {
        let url = URL(fileURLWithPath: config.dataDir, isDirectory: true).appendingPathComponent("webcrypto.key")
        if let existing = try? Data(contentsOf: url), existing.count == 16 { return existing }
        let key = Data((0..<16).map { _ in UInt8.random(in: .min ... .max) })
        guard FileManager.default.createFile(atPath: url.path, contents: key, attributes: [.posixPermissions: 0o600]) else { return nil }
        return key
    }

    // MARK: - WKNavigationDelegate

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.allow)
            return
        }
        let scheme = url.scheme?.lowercased() ?? ""
        if scheme != "http" && scheme != "https" && scheme != "about" && scheme != "blob" && scheme != "data" {
            NSWorkspace.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        if navigationAction.shouldPerformDownload {
            decisionHandler(.download)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationResponse: WKNavigationResponse, decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if !navigationResponse.canShowMIMEType {
            decisionHandler(.download)
        } else {
            decisionHandler(.allow)
        }
    }

    func webView(_ webView: WKWebView, navigationAction: WKNavigationAction, didBecome download: WKDownload) {
        download.delegate = self
    }

    func webView(_ webView: WKWebView, navigationResponse: WKNavigationResponse, didBecome download: WKDownload) {
        download.delegate = self
    }

    // MARK: - WKUIDelegate

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = navigationAction.request.url {
            let host = url.host?.lowercased() ?? ""
            let isAuthOrSameSite = host.isEmpty
                || (baseHost != nil && (host == baseHost || host.hasSuffix(".\(baseHost!)")))
                || host.contains("accounts.google.")
                || host.contains("appleid.apple.")
                || host.contains("login.microsoftonline.")
                || host.contains("login.live.")
                || host.contains("auth")
                || host.contains("oauth")
                || host.contains("sso")
                || host.contains("github.com")
                || host.contains("facebook.com")
                || host.contains("anthropic.")
                || host.contains("openai.")
            if !isAuthOrSameSite && navigationAction.targetFrame == nil {
                NSWorkspace.shared.open(url)
                return nil
            }
        }

        let popupView = WKWebView(frame: .zero, configuration: configuration)
        popupView.uiDelegate = self
        popupView.navigationDelegate = self
        popupView.customUserAgent = detectedSafariUserAgent()
        let controller = PopupWindowController(webView: popupView, title: config.displayName, parentFrame: mainWindow.frame)
        popupControllers.append(controller)
        controller.showWindow(nil)
        return popupView
    }

    func webViewDidClose(_ webView: WKWebView) {
        if let idx = popupControllers.firstIndex(where: { $0.webView === webView }) {
            let ctrl = popupControllers.remove(at: idx)
            ctrl.close()
        }
    }

    func webView(_ webView: WKWebView, runOpenPanelWith parameters: WKOpenPanelParameters, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping ([URL]?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = parameters.allowsMultipleSelection
        panel.canChooseDirectories = parameters.allowsDirectories
        panel.canChooseFiles = true
        panel.beginSheetModal(for: mainWindow) { response in
            completionHandler(response == .OK ? panel.urls : nil)
        }
    }

    func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping () -> Void) {
        let alert = NSAlert()
        alert.messageText = config.displayName
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.beginSheetModal(for: mainWindow) { _ in completionHandler() }
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        let alert = NSAlert()
        alert.messageText = config.displayName
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: mainWindow) { response in completionHandler(response == .alertFirstButtonReturn) }
    }

    func webView(_ webView: WKWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (String?) -> Void) {
        let alert = NSAlert()
        alert.messageText = config.displayName
        alert.informativeText = prompt
        let input = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        input.stringValue = defaultText ?? ""
        alert.accessoryView = input
        alert.addButton(withTitle: "OK")
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: mainWindow) { response in
            completionHandler(response == .alertFirstButtonReturn ? input.stringValue : nil)
        }
    }

    func webView(_ webView: WKWebView, requestMediaCapturePermissionFor origin: WKSecurityOrigin, initiatedByFrame frame: WKFrameInfo, type: WKMediaCaptureType, decisionHandler: @escaping (WKPermissionDecision) -> Void) {
        let deviceName: String
        switch type {
        case .camera: deviceName = "camera"
        case .microphone: deviceName = "microphone"
        case .cameraAndMicrophone: deviceName = "camera and microphone"
        @unknown default: deviceName = "media device"
        }
        let alert = NSAlert()
        alert.messageText = "Allow \(origin.host) to use your \(deviceName)?"
        alert.informativeText = "\(config.displayName) is requesting \(deviceName) access."
        alert.addButton(withTitle: "Allow")
        alert.addButton(withTitle: "Deny")
        alert.beginSheetModal(for: mainWindow) { response in
            decisionHandler(response == .alertFirstButtonReturn ? .grant : .deny)
        }
    }

    // MARK: - WKDownloadDelegate

    func download(_ download: WKDownload, decideDestinationUsing response: URLResponse, suggestedFilename: String, completionHandler: @escaping (URL?) -> Void) {
        let downloadsDir = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
        let dest = uniqueFileURL(in: downloadsDir, filename: suggestedFilename)
        downloadDestinations[ObjectIdentifier(download)] = dest
        completionHandler(dest)
    }

    func downloadDidFinish(_ download: WKDownload) {
        let key = ObjectIdentifier(download)
        if let dest = downloadDestinations.removeValue(forKey: key) {
            NSWorkspace.shared.activateFileViewerSelecting([dest])
        }
    }

    func download(_ download: WKDownload, didFailWithError error: Error, resumeData: Data?) {
        downloadDestinations.removeValue(forKey: ObjectIdentifier(download))
    }

    private func uniqueFileURL(in directory: URL, filename: String) -> URL {
        let fm = FileManager.default
        let baseURL = directory.appendingPathComponent(filename)
        if !fm.fileExists(atPath: baseURL.path) { return baseURL }
        let stem = baseURL.deletingPathExtension().lastPathComponent
        let ext = baseURL.pathExtension
        var idx = 2
        while true {
            let name = ext.isEmpty ? "\(stem) \(idx)" : "\(stem) \(idx).\(ext)"
            let candidate = directory.appendingPathComponent(name)
            if !fm.fileExists(atPath: candidate.path) { return candidate }
            idx += 1
        }
    }
}

extension WebTwinAppDelegate: NSToolbarDelegate {
    private static let backID = NSToolbarItem.Identifier("back")
    private static let forwardID = NSToolbarItem.Identifier("forward")
    private static let reloadID = NSToolbarItem.Identifier("reload")
    private static let browserID = NSToolbarItem.Identifier("browser")

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.backID, Self.forwardID, Self.reloadID, .flexibleSpace, Self.browserID]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.backID, Self.forwardID, Self.reloadID, .flexibleSpace, Self.browserID]
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier, willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        switch itemIdentifier {
        case Self.backID:
            item.label = "Back"
            item.image = NSImage(systemSymbolName: "chevron.left", accessibilityDescription: "Back")
            item.target = self
            item.action = #selector(goBack)
        case Self.forwardID:
            item.label = "Forward"
            item.image = NSImage(systemSymbolName: "chevron.right", accessibilityDescription: "Forward")
            item.target = self
            item.action = #selector(goForward)
        case Self.reloadID:
            item.label = "Reload"
            item.image = NSImage(systemSymbolName: "arrow.clockwise", accessibilityDescription: "Reload")
            item.target = self
            item.action = #selector(reloadPage)
        case Self.browserID:
            item.label = "Open in Browser"
            item.toolTip = "Open current page in default browser"
            item.image = NSImage(systemSymbolName: "safari", accessibilityDescription: "Open in Browser")
            item.target = self
            item.action = #selector(openInBrowser)
        default:
            return nil
        }
        return item
    }
}

let app = NSApplication.shared
app.setActivationPolicy(.regular)
let delegate = WebTwinAppDelegate()
app.delegate = delegate
app.run()
