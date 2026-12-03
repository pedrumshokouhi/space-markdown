import AppKit
import WebKit

/// Export and print work from a second, off-screen copy of the page so they are always
/// light, complete (diagrams drawn, images loaded) and unaffected by the window.
enum Exporter {
    private static func page(for request: RenderRequest, width: CGFloat) async throws -> (PreviewView, NSWindow) {
        let preview = PreviewView(frame: NSRect(x: 0, y: 0, width: width, height: 1000))
        let window = NSWindow(contentRect: preview.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = preview

        var request = request
        request.waitForDiagrams = true
        request.editable = false
        request.keepPosition = false
        request.showOutline = false
        request.showSource = false
        request.quickLook = false
        // Load first, then force light: show() applies the user's appearance.
        try await preview.show(request)
        preview.appearance = NSAppearance(named: .aqua)
        try await Task.sleep(for: .milliseconds(150))
        _ = try await preview.call("await Peek.redraw()")
        return (preview, window)
    }

    static func html(_ request: RenderRequest, title: String) async throws -> String {
        let (preview, window) = try await page(for: request, width: 900)
        defer { window.close() }
        guard let html = try await preview.call("return await Peek.exportHTML(title)", ["title": title]) as? String else {
            throw CocoaError(.fileWriteUnknown)
        }
        return html
    }

    static func pdf(_ request: RenderRequest, to url: URL) async throws {
        let info = printInfo()
        info.jobDisposition = .save
        info.dictionary()[NSPrintInfo.AttributeKey.jobSavingURL] = url
        try await run(request, info: info, showsPanel: false, over: nil)
    }

    static func print(_ request: RenderRequest, over parent: NSWindow) async throws {
        try await run(request, info: printInfo(), showsPanel: true, over: parent)
    }

    private static func printInfo() -> NSPrintInfo {
        let info = NSPrintInfo(dictionary: NSPrintInfo.shared.dictionary() as! [NSPrintInfo.AttributeKey: Any])
        info.topMargin = 48
        info.bottomMargin = 48
        info.leftMargin = 44
        info.rightMargin = 44
        info.horizontalPagination = .fit
        info.verticalPagination = .automatic
        info.isHorizontallyCentered = true
        info.isVerticallyCentered = false
        return info
    }

    private static func run(_ request: RenderRequest, info: NSPrintInfo, showsPanel: Bool, over parent: NSWindow?) async throws {
        let (preview, window) = try await page(for: request, width: info.paperSize.width - info.leftMargin - info.rightMargin)
        defer { window.close() }
        let operation = preview.webView.printOperation(with: info)
        operation.showsPrintPanel = showsPanel
        operation.showsProgressPanel = showsPanel
        operation.view?.frame = preview.bounds
        let waiter = PrintWaiter()
        let succeeded = await withCheckedContinuation { continuation in
            waiter.continuation = continuation
            // WKWebView only prints correctly when the operation runs modally for a window.
            operation.runModal(for: parent ?? window, delegate: waiter,
                               didRun: #selector(PrintWaiter.printOperationDidRun(_:success:contextInfo:)),
                               contextInfo: nil)
        }
        // Cancelling the print panel is not an error.
        if !succeeded && !showsPanel { throw CocoaError(.fileWriteUnknown) }
    }

    /// AppKit reports the end of a print job on its printing thread, not the main one.
    nonisolated private final class PrintWaiter: NSObject, @unchecked Sendable {
        // Set once before the operation starts, then used once from the callback.
        var continuation: CheckedContinuation<Bool, Never>?
        @objc func printOperationDidRun(_ operation: NSPrintOperation, success: Bool, contextInfo: UnsafeMutableRawPointer?) {
            continuation?.resume(returning: success)
            continuation = nil
        }
    }
}
