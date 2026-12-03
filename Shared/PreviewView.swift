import AppKit
import WebKit

struct RenderRequest {
    var source: String
    var fileURL: URL?
    var notice: String?
    var kind = "markdown"
    var editable = false
    var quickLook = false
    var keepPosition = false
    var waitForDiagrams = false
    var showOutline = false
    var showSource = false

    var payload: [String: Any] {
        var options = Preferences.pageOptions
        options["quickLook"] = quickLook
        options["showOutline"] = showOutline
        options["showSource"] = showSource
        var payload: [String: Any] = [
            "source": source,
            "kind": kind,
            "editable": editable,
            "keepPosition": keepPosition,
            "waitForDiagrams": waitForDiagrams,
            "baseDir": fileURL?.deletingLastPathComponent().path(percentEncoded: false) ?? "/",
            "options": options,
        ]
        if let notice { payload["notice"] = notice }
        return payload
    }
}

struct RenderInfo {
    var words = 0
    var headings = 0
}

enum PreviewError: LocalizedError {
    case rendererDidNotStart
    var errorDescription: String? { "The preview could not start." }
}

/// The rendered document: one web view, locked to the bundled renderer.
final class PreviewView: NSView, WKNavigationDelegate, WKScriptMessageHandler {
    var onOpenURL: (URL) -> Void = { NSWorkspace.shared.open($0) }
    var onOpenFile: (URL) -> Void = { NSWorkspace.shared.activateFileViewerSelecting([$0]) }
    var onTask: (Int, Bool) -> Void = { _, _ in }
    var onOption: (String, Any) -> Void = { _, _ in }
    var onScroll: (Double) -> Void = { _ in }

    let webView: WKWebView
    private let handler = PageSchemeHandler()
    private var isReady = false
    private var waiting: [CheckedContinuation<Bool, Never>] = []
    private var lastRequest: RenderRequest?
    /// Set when the page was emptied from outside ("Reload", or its process ending).
    private var needsRestore = false

    override init(frame: NSRect) {
        let configuration = WKWebViewConfiguration()
        configuration.setURLSchemeHandler(handler, forURLScheme: PageSchemeHandler.scheme)
        configuration.websiteDataStore = .nonPersistent()
        webView = WKWebView(frame: frame, configuration: configuration)
        super.init(frame: frame)

        configuration.userContentController.add(WeakHandler(self), name: "peek")
        webView.navigationDelegate = self
        webView.autoresizingMask = [.width, .height]
        webView.frame = bounds
        // Without this the web view paints white before the page does, which flashes in dark mode.
        webView.setValue(false, forKey: "drawsBackground")
        addSubview(webView)
        applyAppearance()
        load()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        layer?.backgroundColor = dark ? CGColor(srgbRed: 0.11, green: 0.11, blue: 0.118, alpha: 1) : .white
    }

    func applyAppearance() {
        appearance = Preferences.appearance
        needsDisplay = true
    }

    private func load() {
        isReady = false
        handler.allowRemoteImages = Preferences.remoteImages
        webView.load(URLRequest(url: PageSchemeHandler.pageURL))
    }

    // MARK: - Calls into the page

    @discardableResult
    func show(_ request: RenderRequest) async throws -> RenderInfo {
        lastRequest = request
        applyAppearance()
        // The content security policy is fixed at load time, so changing it means loading again.
        if handler.allowRemoteImages != Preferences.remoteImages { load() }
        try await ready()
        let result = try await webView.callAsyncJavaScript(
            "return await Peek.render(payload)", arguments: ["payload": request.payload], contentWorld: .page)
        let values = result as? [String: Any]
        return RenderInfo(words: values?["words"] as? Int ?? 0, headings: values?["headings"] as? Int ?? 0)
    }

    func call(_ script: String, _ arguments: [String: Any] = [:]) async throws -> Any? {
        try await ready()
        return try await webView.callAsyncJavaScript(script, arguments: arguments, contentWorld: .page)
    }

    private func ready() async throws {
        if isReady { return }
        let ok = await withCheckedContinuation { continuation in
            waiting.append(continuation)
            Task { @MainActor [weak self] in
                try? await Task.sleep(for: .seconds(8))
                self?.resume(false)
            }
        }
        if !ok { throw PreviewError.rendererDidNotStart }
    }

    private func resume(_ ok: Bool) {
        let continuations = waiting
        waiting = []
        continuations.forEach { $0.resume(returning: ok) }
    }

    // MARK: - Messages from the page

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any],
              let type = body["type"] as? String else { return }
        switch type {
        case "ready":
            isReady = true
            resume(true)
            if needsRestore, let request = lastRequest {
                needsRestore = false
                Task { try? await show(request) }
            }
        case "copy":
            guard let text = body["text"] as? String else { return }
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        case "open":
            guard let string = body["url"] as? String, let url = URL(string: string),
                  ["http", "https", "mailto"].contains(url.scheme?.lowercased() ?? "") else { return }
            onOpenURL(url)
        case "openFile":
            guard let path = body["path"] as? String, FileManager.default.fileExists(atPath: path) else {
                NSSound.beep()
                return
            }
            onOpenFile(URL(fileURLWithPath: path))
        case "task":
            if let line = body["line"] as? Int, let checked = body["checked"] as? Bool { onTask(line, checked) }
        case "option":
            if let key = body["key"] as? String, let value = body["value"] { onOption(key, value) }
        case "scroll":
            if let y = body["y"] as? Double { onScroll(y) }
        case "log":
            NSLog("page: %@", body["text"] as? String ?? "")
        default:
            break
        }
    }

    // MARK: - Navigation

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
        // The page never navigates anywhere. Links come through the message handler instead.
        let url = action.request.url
        let isPage = url?.scheme == PageSchemeHandler.scheme && url?.host == "app" && url?.path == "/index.html"
        if isPage, action.navigationType == .reload {
            isReady = false
            needsRestore = true
        }
        decisionHandler(isPage ? .allow : .cancel)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        needsRestore = true
        load()
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: any Error) {
        NSLog("preview failed to load: %@", error.localizedDescription)
        resume(false)
    }

    private final class WeakHandler: NSObject, WKScriptMessageHandler {
        weak var target: PreviewView?
        init(_ target: PreviewView) { self.target = target }
        func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage) {
            target?.userContentController(controller, didReceive: message)
        }
    }
}
