import AppKit
import OSLog
import QuickLookUI

/// What Finder shows when you press Space on a Markdown file.
final class PreviewViewController: NSViewController, QLPreviewingController {
    private var preview: PreviewView!

    override func loadView() {
        preview = PreviewView(frame: NSRect(x: 0, y: 0, width: 900, height: 1000))
        preview.onOption = { key, value in
            // Toolbar choices stick for the next preview.
            switch key {
            case Preferences.Key.textSize: if let size = value as? Int { Preferences.textSize = size }
            case Preferences.Key.showOutline, Preferences.Key.showSource:
                Preferences.store.set(value as? Bool ?? false, forKey: key)
            default: break
            }
        }
        view = preview
        preferredContentSize = NSSize(width: 900, height: 1000)
    }

    func preparePreviewOfFile(at url: URL) async throws {
        _ = view
        let file = try TextFile.preview(of: url)
        var request = RenderRequest(source: file.text, fileURL: url, notice: file.notice, kind: TextFile.kind(of: url))
        request.quickLook = true
        request.showOutline = Preferences.store.bool(forKey: Preferences.Key.showOutline)
        request.showSource = Preferences.store.bool(forKey: Preferences.Key.showSource)
        #if DEBUG
        let log = Logger(subsystem: "spacemarkdown", category: "preview")
        log.notice("preparing")
        #endif
        try await preview.show(request)
        #if DEBUG
        log.notice("shown")
        // Reports what actually loaded inside the sandbox: `log show --predicate 'process == "…Preview"'`.
        Task { [preview] in
            try? await Task.sleep(for: .seconds(3))
            let report = try? await preview?.call("""
                return JSON.stringify({
                  loaded: Array.from(document.images, i => i.naturalWidth),
                  missing: Array.from(document.querySelectorAll('.missing-image'), e => e.textContent),
                  diagrams: document.querySelectorAll('.mermaid-block svg').length,
                  math: document.querySelectorAll('.katex').length,
                  size: [innerWidth, innerHeight]
                })
                """)
            log.notice("report \(report as? String ?? "none", privacy: .public)")
        }
        #endif
    }
}
