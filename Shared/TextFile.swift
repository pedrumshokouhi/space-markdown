import Foundation

/// Reading text without losing it: remembers the encoding so saving writes the same one back.
nonisolated struct TextFile {
    var text: String
    var encoding: String.Encoding
    var hasBOM: Bool

    /// The most the preview will draw. Larger files are cut with a notice.
    static let previewLimit = 1_500_000

    init(data: Data) {
        if data.starts(with: [0xEF, 0xBB, 0xBF]), let s = String(data: data.dropFirst(3), encoding: .utf8) {
            (text, encoding, hasBOM) = (s, .utf8, true)
        } else if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]),
                  let s = String(data: data, encoding: .utf16) {
            (text, encoding, hasBOM) = (s, .utf16, false)
        } else if let s = String(data: data, encoding: .utf8) {
            (text, encoding, hasBOM) = (s, .utf8, false)
        } else {
            let s = String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1) ?? ""
            (text, encoding, hasBOM) = (s, s.isEmpty ? .utf8 : .windowsCP1252, false)
        }
    }

    var data: Data {
        // Characters the old encoding cannot hold force UTF-8 rather than being dropped.
        guard var out = text.data(using: encoding) else { return Data(text.utf8) }
        if hasBOM { out.insert(contentsOf: [0xEF, 0xBB, 0xBF], at: 0) }
        return out
    }

    /// Reads only as much as the preview needs, so a huge file cannot stall Quick Look.
    static func preview(of url: URL) throws -> (text: String, notice: String?) {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var data = try handle.read(upToCount: previewLimit + 1) ?? Data()
        guard data.count > previewLimit else { return (TextFile(data: data).text, nil) }
        data = data.prefix(previewLimit)
        // Cut at a line end so a multi-byte character is never split.
        if let newline = data.lastIndex(of: 0x0A) { data = data.prefix(through: newline) }
        return (TextFile(data: data).text, truncationNotice)
    }

    static var truncationNotice: String { "This file is large. Only the first 1.5 MB is shown." }

    static func kind(of url: URL) -> String {
        ["mmd", "mermaid"].contains(url.pathExtension.lowercased()) ? "mermaid" : "markdown"
    }
}
