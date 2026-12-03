import WebKit

/// Serves the renderer (peek://app/…) and the images a document points at (peek://file/…).
/// Only image files can be read through the second one.
final class PageSchemeHandler: NSObject, WKURLSchemeHandler {
    static let scheme = "peek"
    static let pageURL = URL(string: "peek://app/index.html")!

    var allowRemoteImages = false

    /// Image requests still wanted; answering one WebKit has stopped raises an exception.
    private var pending = Set<ObjectIdentifier>()

    private static let root = Bundle(for: PageSchemeHandler.self).resourceURL!.appendingPathComponent("Web", isDirectory: true)
    private static let imageTypes = [
        "png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "gif": "image/gif", "webp": "image/webp",
        "svg": "image/svg+xml", "avif": "image/avif", "heic": "image/heic", "bmp": "image/bmp",
        "tif": "image/tiff", "tiff": "image/tiff", "ico": "image/x-icon",
    ]
    private static let assetTypes = [
        "html": "text/html; charset=utf-8", "js": "text/javascript; charset=utf-8",
        "css": "text/css; charset=utf-8", "woff2": "font/woff2",
    ]
    private static let imageLimit = 50_000_000

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        guard let url = task.request.url else { return fail(task) }
        switch url.host {
        case "app": serveAsset(url, task)
        case "file": serveImage(url, task)
        default: fail(task)
        }
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {
        pending.remove(ObjectIdentifier(task))
    }

    private func serveAsset(_ url: URL, _ task: any WKURLSchemeTask) {
        let file = Self.root.appendingPathComponent(String(url.path.dropFirst())).standardizedFileURL
        guard file.path.hasPrefix(Self.root.standardizedFileURL.path + "/"),
              let type = Self.assetTypes[file.pathExtension],
              var data = try? Data(contentsOf: file) else { return fail(task) }
        if file.lastPathComponent == "index.html" {
            // Nothing loads from the network unless remote images are switched on, and then only images.
            let remote = allowRemoteImages ? " https:" : ""
            let policy = "default-src 'none'; script-src 'self'; style-src 'self' 'unsafe-inline'; "
                + "font-src 'self' data:; img-src 'self' peek: data:\(remote); connect-src 'self' peek:; "
                + "base-uri 'none'; form-action 'none'"
            let html = String(decoding: data, as: UTF8.self).replacingOccurrences(
                of: "<meta charset=\"utf-8\">",
                with: "<meta charset=\"utf-8\">\n<meta http-equiv=\"Content-Security-Policy\" content=\"\(policy)\">")
            data = Data(html.utf8)
        }
        send(data, type: type, url: url, task)
    }

    // Read in the background: for a file in Downloads, Documents or Desktop, macOS holds the
    // read until you answer its permission question, and the text must not wait for that.
    private func serveImage(_ url: URL, _ task: any WKURLSchemeTask) {
        let file = URL(fileURLWithPath: url.path(percentEncoded: false))
        guard let type = Self.imageTypes[file.pathExtension.lowercased()] else { return fail(task) }
        let id = ObjectIdentifier(task)
        pending.insert(id)
        Task {
            let data = await Self.read(file, limit: Self.imageLimit)
            guard pending.remove(id) != nil else { return }
            if let data { send(data, type: type, url: url, task) } else { fail(task) }
        }
    }

    @concurrent
    nonisolated private static func read(_ file: URL, limit: Int) async -> Data? {
        guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, (values.fileSize ?? 0) <= limit else { return nil }
        return try? Data(contentsOf: file)
    }

    private func send(_ data: Data, type: String, url: URL, _ task: any WKURLSchemeTask) {
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: [
            "Content-Type": type,
            "Content-Length": String(data.count),
            "Cache-Control": "no-store",
            // Lets "Export as HTML" read local images back to embed them.
            "Access-Control-Allow-Origin": "peek://app",
        ])!
        task.didReceive(response)
        task.didReceive(data)
        task.didFinish()
    }

    private func fail(_ task: any WKURLSchemeTask) {
        task.didFailWithError(URLError(.fileDoesNotExist))
    }
}
