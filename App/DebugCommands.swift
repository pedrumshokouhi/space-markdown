#if DEBUG
import AppKit
import WebKit

/// Headless checks used while developing:
///   --snapshot in.md out.png [light|dark] [width] [outline]
///   --export-html in.md out.html
///   --export-pdf in.md out.pdf
enum DebugCommands {
    static func run(_ arguments: [String]) -> Bool {
        if arguments.count >= 3, arguments[1] == "--selftest" {
            NSApp.setActivationPolicy(.accessory)
            Task {
                do { try await SelfTest.run(in: URL(fileURLWithPath: arguments[2], isDirectory: true)) } catch { print("failed: \(error) \((error as NSError).userInfo)") }
                exit(0)
            }
            return true
        }
        guard arguments.count >= 4, arguments[1].hasPrefix("--") else { return false }
        let command = arguments[1]
        let input = URL(fileURLWithPath: arguments[2])
        let output = URL(fileURLWithPath: arguments[3])
        guard ["--snapshot", "--export-html", "--export-pdf"].contains(command) else { return false }
        Task {
            do {
                let file = try TextFile.preview(of: input)
                var request = RenderRequest(source: file.text, fileURL: input, notice: file.notice,
                                            kind: TextFile.kind(of: input))
                switch command {
                case "--export-html":
                    try await Exporter.html(request, title: input.deletingPathExtension().lastPathComponent)
                        .write(to: output, atomically: true, encoding: .utf8)
                case "--export-pdf":
                    try await Exporter.pdf(request, to: output)
                default:
                    let dark = arguments.count > 4 && arguments[4] == "dark"
                    let width = arguments.count > 5 ? Double(arguments[5]) ?? 900 : 900
                    request.showOutline = arguments.contains("outline")
                    request.quickLook = true
                    request.waitForDiagrams = true
                    try await snapshot(request, dark: dark, width: width, to: output)
                }
                print("ok")
                exit(0)
            } catch {
                print("failed: \(error)")
                exit(1)
            }
        }
        return true
    }

    private static func snapshot(_ request: RenderRequest, dark: Bool, width: Double, to url: URL) async throws {
        let preview = PreviewView(frame: NSRect(x: 0, y: 0, width: width, height: 900))
        let window = NSWindow(contentRect: preview.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = preview
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let info = try await preview.show(request)
        let height = try await preview.call("return Math.ceil(document.documentElement.scrollHeight)") as? Double ?? 900
        window.setContentSize(NSSize(width: width, height: min(height, 6000)))
        try await Task.sleep(for: .seconds(1))
        let image = try await preview.webView.takeSnapshot(configuration: nil)
        guard let tiff = image.tiffRepresentation, let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
        try png.write(to: url)
        let report = try await preview.call("""
            return JSON.stringify({
              mermaid: document.querySelectorAll('.mermaid-block svg').length,
              math: document.querySelectorAll('.katex').length,
              images: Array.from(document.images, i => [(i.getAttribute('src') || '').slice(-40), i.naturalWidth]),
              missing: Array.from(document.querySelectorAll('.missing-image'), e => e.textContent),
              errors: Array.from(document.querySelectorAll('.render-error'), e => e.textContent || e.title),
              scripts: document.querySelectorAll('#doc script, #doc iframe, #doc [onerror], #doc [onclick]').length,
              pwned: window.pwned === true
            })
            """) as? String ?? ""
        print("words=\(info.words) headings=\(info.headings) \(report)")
    }
}
#endif
