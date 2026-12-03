import AppKit

/// One open file. Saving is explicit (⌘S); nothing is written behind your back.
@objc(MarkdownDocument)
final class MarkdownDocument: NSDocument {
    // AppKit declares reading and writing nonisolated, but calls them on the main thread here
    // (this class does not opt into concurrent reading or asynchronous writing).
    nonisolated(unsafe) var file = TextFile(data: Data())
    private var watcher: Timer?

    nonisolated override class var autosavesInPlace: Bool { false }

    override func makeWindowControllers() {
        (NSApp.delegate as? AppDelegate)?.closeWelcome()
        addWindowController(DocumentWindowController(document: self))
        startWatching()
    }

    nonisolated override func read(from data: Data, ofType typeName: String) throws {
        file = TextFile(data: data)
        MainActor.assumeIsolated {
            windowControllers.forEach { ($0 as? DocumentWindowController)?.documentWasReread() }
        }
    }

    nonisolated override func data(ofType typeName: String) throws -> Data {
        file.data
    }

    override func close() {
        watcher?.invalidate()
        watcher = nil
        super.close()
    }

    // MARK: - Following changes made elsewhere

    private func startWatching() {
        watcher?.invalidate()
        // Polling survives the delete-and-rename that many editors use to save.
        let timer = Timer(timeInterval: 0.7, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.reloadIfChanged() }
        }
        timer.tolerance = 0.2
        RunLoop.main.add(timer, forMode: .common)
        watcher = timer
    }

    private func reloadIfChanged() {
        // With unsaved edits, leave them alone: AppKit asks what to do on save.
        guard !isDocumentEdited, let url = fileURL, let type = fileType,
              let onDisk = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date,
              let known = fileModificationDate, onDisk != known else { return }
        try? revert(toContentsOf: url, ofType: type)
    }
}
