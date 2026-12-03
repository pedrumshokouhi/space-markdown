import AppKit
import UniformTypeIdentifiers
import WebKit

/// A document window: the preview, with the source beside it when editing.
final class DocumentWindowController: NSWindowController, NSWindowDelegate, NSTextViewDelegate, NSTextStorageDelegate,
                                      NSToolbarDelegate, NSSearchFieldDelegate, NSMenuItemValidation {
    private let preview = PreviewView(frame: NSRect(x: 0, y: 0, width: 900, height: 900))
    private let editor: NSTextView
    private let editorScroll: NSScrollView
    private let split = NSSplitView()
    private let findBar = NSStackView()
    private let findField = NSSearchField()
    private let findStatus = NSTextField(labelWithString: "")

    private var isEditing = false
    private var isTicking = false
    private var showOutline = Preferences.store.bool(forKey: Preferences.Key.showOutline)
    private var showSource = false
    private var pendingRender: Task<Void, Never>?
    private var renderedOnce = false
    private var settingsObserver: NSObjectProtocol?
    private var lastSettings = ""

    // Held directly: AppKit sets `document` only once the document adds this controller, which
    // is after init, and setting it ourselves would stop it being added. The cycle ends when
    // the document closes and drops its controllers.
    private let markdown: MarkdownDocument

    init(document: MarkdownDocument) {
        markdown = document
        editorScroll = NSTextView.scrollableTextView()
        editor = editorScroll.documentView as! NSTextView

        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 920, height: 900),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.minSize = NSSize(width: 420, height: 320)
        window.tabbingMode = .preferred
        super.init(window: window)
        window.delegate = self

        configureEditor()
        configureLayout(in: window)
        configurePreview()

        let toolbar = NSToolbar(identifier: "document")
        toolbar.delegate = self
        toolbar.displayMode = .iconOnly
        window.toolbar = toolbar

        window.center()
        windowFrameAutosaveName = "Document"
        shouldCascadeWindows = true

        lastSettings = settingsSignature
        settingsObserver = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.settingsMayHaveChanged() }
        }

        editor.string = document.file.text
        editor.setSelectedRange(NSRange(location: 0, length: 0))
        render(keepPosition: false)
        // A new, empty document is for writing.
        if document.fileURL == nil { setEditing(true) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: - Setup

    private func configureEditor() {
        editor.delegate = self
        editor.textStorage?.delegate = self
        editor.isRichText = false
        editor.allowsUndo = true
        editor.usesFindBar = true
        editor.isIncrementalSearchingEnabled = true
        // Markdown is source code: no substitutions behind the writer's back.
        editor.isAutomaticQuoteSubstitutionEnabled = false
        editor.isAutomaticDashSubstitutionEnabled = false
        editor.isAutomaticTextReplacementEnabled = false
        editor.isAutomaticSpellingCorrectionEnabled = false
        editor.isContinuousSpellCheckingEnabled = true
        editor.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        editor.textContainerInset = NSSize(width: 12, height: 14)
    }

    private func configureLayout(in window: NSWindow) {
        split.isVertical = true
        split.dividerStyle = .thin
        split.addArrangedSubview(editorScroll)
        split.addArrangedSubview(preview)
        editorScroll.isHidden = true

        findField.placeholderString = "Find"
        findField.delegate = self
        findField.sendsSearchStringImmediately = false
        findField.widthAnchor.constraint(equalToConstant: 220).isActive = true
        findStatus.textColor = .secondaryLabelColor
        findStatus.font = .systemFont(ofSize: 12)
        let previous = NSButton(image: NSImage(systemSymbolName: "chevron.up", accessibilityDescription: "Previous")!,
                                target: self, action: #selector(findPrevious))
        let next = NSButton(image: NSImage(systemSymbolName: "chevron.down", accessibilityDescription: "Next")!,
                            target: self, action: #selector(findNext))
        let done = NSButton(title: "Done", target: self, action: #selector(closeFind))
        for view in [findField, previous, next, findStatus, NSView(), done] { findBar.addArrangedSubview(view) }
        findBar.edgeInsets = NSEdgeInsets(top: 6, left: 10, bottom: 6, right: 10)
        findBar.isHidden = true

        let column = NSStackView(views: [findBar, split])
        column.orientation = .vertical
        column.spacing = 0
        column.alignment = .leading
        column.distribution = .fill
        findBar.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        split.widthAnchor.constraint(equalTo: column.widthAnchor).isActive = true
        split.setContentHuggingPriority(.defaultLow, for: .vertical)

        let content = NSView(frame: window.contentLayoutRect)
        column.translatesAutoresizingMaskIntoConstraints = false
        content.addSubview(column)
        NSLayoutConstraint.activate([
            column.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            column.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            column.topAnchor.constraint(equalTo: content.topAnchor),
            column.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        window.contentView = content
        window.setContentSize(NSSize(width: 920, height: 900))
    }

    private func configurePreview() {
        preview.onTask = { [weak self] line, checked in self?.toggleTask(line: line, checked: checked) }
        preview.onOpenFile = { url in
            // Open linked notes here; show anything else in Finder rather than running it.
            let type = UTType(filenameExtension: url.pathExtension)
            let isMarkdown = ["md", "markdown", "mdx", "mdown", "mkd", "rmd", "qmd", "mdc", "mdoc", "mmd", "txt"]
                .contains(url.pathExtension.lowercased()) || type?.conforms(to: .plainText) == true
                && type?.conforms(to: .sourceCode) != true
            if isMarkdown { openDocument(at: url) } else { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
        preview.onScroll = { [weak self] y in self?.rememberScroll(y) }
        // Following an outline link in a narrow window closes the outline from inside the page.
        preview.onOption = { [weak self] key, value in
            if key == Preferences.Key.showOutline { self?.showOutline = value as? Bool ?? false }
        }
    }

    // MARK: - Rendering

    private func request() -> RenderRequest {
        var source = markdown.file.text
        var notice: String?
        if source.utf8.count > TextFile.previewLimit {
            source = String(decoding: source.utf8.prefix(TextFile.previewLimit), as: UTF8.self)
            notice = TextFile.truncationNotice
        }
        var request = RenderRequest(source: source, fileURL: markdown.fileURL, notice: notice,
                                    kind: markdown.fileURL.map(TextFile.kind) ?? "markdown")
        // Ticking a box rewrites the source, so only offer it when the whole file is on screen.
        request.editable = notice == nil
        request.showOutline = showOutline
        request.showSource = showSource
        return request
    }

    private func render(keepPosition: Bool, delay: Duration = .zero) {
        pendingRender?.cancel()
        pendingRender = Task { [weak self] in
            if delay != .zero { try? await Task.sleep(for: delay) }
            guard let self, !Task.isCancelled else { return }
            var request = self.request()
            request.keepPosition = keepPosition
            do {
                let info = try await preview.show(request)
                updateSubtitle(info)
                if !renderedOnce {
                    renderedOnce = true
                    await restoreScroll()
                }
            } catch {
                window?.subtitle = "Preview failed"
                NSLog("render failed: %@", String(describing: error))
            }
        }
    }

    private func updateSubtitle(_ info: RenderInfo) {
        let minutes = max(1, Int((Double(info.words) / 230).rounded()))
        window?.subtitle = info.words == 0 ? "" : "\(info.words.formatted()) words · \(minutes) min read"
    }

    func documentWasReread() {
        guard editor.string != markdown.file.text else { return }
        let selection = editor.selectedRange()
        // Undo steps refer to positions in the old text.
        markdown.undoManager?.removeAllActions()
        editor.string = markdown.file.text
        editor.setSelectedRange(NSRange(location: min(selection.location, (editor.string as NSString).length), length: 0))
        render(keepPosition: true)
    }

    private var settingsSignature: String {
        let appearance = Preferences.store.string(forKey: Preferences.Key.appearance) ?? ""
        return appearance + Preferences.pageOptions.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined()
    }

    private func settingsMayHaveChanged() {
        let signature = settingsSignature
        guard signature != lastSettings else { return }
        lastSettings = signature
        render(keepPosition: true)
    }

    // MARK: - Editing

    // Watching the storage, not textDidChange: undoing a ticked box changes the text without one.
    func textStorage(_ storage: NSTextStorage, didProcessEditing mask: NSTextStorageEditActions,
                     range: NSRange, changeInLength delta: Int) {
        guard mask.contains(.editedCharacters), storage.string != markdown.file.text else { return }
        // Copied now: the storage's own string keeps changing under us.
        markdown.file.text = String(storage.string)
        render(keepPosition: true, delay: .milliseconds(150))
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        // Only when the writer moves the cursor. Text replaced by a tick, an undo from the menu
        // or a reload also shifts the selection, and must not drag the preview with it.
        let userEvents: [NSEvent.EventType] = [.keyDown, .leftMouseDown, .leftMouseUp, .leftMouseDragged]
        guard isEditing, !isTicking, window?.firstResponder === editor,
              let event = NSApp.currentEvent?.type, userEvents.contains(event) else { return }
        let text = editor.string as NSString
        let head = text.substring(to: min(editor.selectedRange().location, text.length))
        let line = head.reduce(into: 0) { if $1 == "\n" || $1 == "\r\n" { $0 += 1 } }
        Task { _ = try? await preview.call("Peek.revealLine(line)", ["line": line]) }
    }

    private func toggleTask(line: Int, checked: Bool) {
        Task {
            let old = editor.string
            let result = try? await preview.call("return MD.toggleTask(source, line, checked)",
                                                 ["source": old, "line": line, "checked": checked])
            guard let new = result as? String, old == editor.string else {
                render(keepPosition: true)
                return
            }
            // Replace just the characters that changed, so undo is tidy.
            let a = Array(old.utf16), b = Array(new.utf16)
            guard a.count == b.count, let at = a.indices.first(where: { a[$0] != b[$0] }) else { return }
            let range = NSRange(location: at, length: 1)
            let replacement = (new as NSString).substring(with: range)
            isTicking = true
            defer { isTicking = false }
            if editor.shouldChangeText(in: range, replacementString: replacement) {
                editor.textStorage?.replaceCharacters(in: range, with: replacement)
                editor.didChangeText()
                editor.undoManager?.setActionName(checked ? "Check Task" : "Uncheck Task")
                nudgeEventLoop()
            }
        }
    }

    /// A change that arrives from the page is not part of an input event, so its undo step (and
    /// the "edited" mark that depends on it) would stay open until the next one. Send one.
    func nudgeEventLoop() {
        guard let event = NSEvent.otherEvent(with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0,
                                             windowNumber: 0, context: nil, subtype: 0, data1: 0, data2: 0) else { return }
        NSApp.postEvent(event, atStart: false)
    }

    private func setEditing(_ editing: Bool) {
        guard editing != isEditing, let window else { return }
        isEditing = editing
        var frame = window.frame
        let screen = window.screen?.visibleFrame ?? frame
        // Widen the window to make room for the editor, and give the room back afterwards.
        if editing, frame.width < 1100 {
            frame.size.width = min(1280, screen.width)
            frame.origin.x = max(screen.minX, min(frame.origin.x, screen.maxX - frame.width))
            window.setFrame(frame, display: true)
        }
        editorScroll.isHidden = !editing
        split.adjustSubviews()
        if editing {
            split.layoutSubtreeIfNeeded()
            split.setPosition(split.bounds.width * 0.47, ofDividerAt: 0)
            window.makeFirstResponder(editor)
        } else {
            window.makeFirstResponder(preview.webView)
        }
        window.toolbar?.validateVisibleItems()
    }

    // MARK: - Actions

    @objc func toggleEditor(_ sender: Any?) { setEditing(!isEditing) }

    @objc func toggleOutline(_ sender: Any?) {
        showOutline.toggle()
        Preferences.store.set(showOutline, forKey: Preferences.Key.showOutline)
        render(keepPosition: true)
    }

    @objc func toggleSource(_ sender: Any?) {
        showSource.toggle()
        render(keepPosition: true)
    }

    @objc func biggerText(_ sender: Any?) { Preferences.textSize += 1 }
    @objc func smallerText(_ sender: Any?) { Preferences.textSize -= 1 }
    @objc func actualSize(_ sender: Any?) { Preferences.textSize = 16 }

    @objc func revealInFinder(_ sender: Any?) {
        if let url = markdown.fileURL { NSWorkspace.shared.activateFileViewerSelecting([url]) }
    }

    @objc func copyPath(_ sender: Any?) {
        guard let url = markdown.fileURL else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.path, forType: .string)
    }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(toggleEditor(_:)): item.state = isEditing ? .on : .off
        case #selector(toggleOutline(_:)): item.state = showOutline ? .on : .off
        case #selector(toggleSource(_:)): item.state = showSource ? .on : .off
        case #selector(revealInFinder(_:)), #selector(copyPath(_:)): return markdown.fileURL != nil
        default: break
        }
        return true
    }

    // MARK: - Export and print

    private var baseName: String {
        markdown.fileURL?.deletingPathExtension().lastPathComponent ?? "Untitled"
    }

    private func askWhereToSave(_ type: UTType, then save: @escaping (URL) -> Void) {
        guard let window else { return }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [type]
        panel.nameFieldStringValue = baseName
        panel.directoryURL = markdown.fileURL?.deletingLastPathComponent()
        panel.beginSheetModal(for: window) { response in
            if response == .OK, let url = panel.url { save(url) }
        }
    }

    @objc func exportHTML(_ sender: Any?) {
        askWhereToSave(.html) { [self] url in
            Task {
                do {
                    try await Exporter.html(request(), title: baseName).write(to: url, atomically: true, encoding: .utf8)
                } catch {
                    presentError(error)
                }
            }
        }
    }

    @objc func exportPDF(_ sender: Any?) {
        askWhereToSave(.pdf) { [self] url in
            Task {
                do { try await Exporter.pdf(request(), to: url) } catch { presentError(error) }
            }
        }
    }

    @objc func printPreview(_ sender: Any?) {
        guard let window else { return }
        Task {
            do { try await Exporter.print(request(), over: window) } catch { presentError(error) }
        }
    }

    // MARK: - Find

    @objc func findInDocument(_ sender: Any?) {
        let tag = (sender as? NSMenuItem)?.tag ?? NSTextFinder.Action.showFindInterface.rawValue
        // The editor has the system find bar; the preview gets its own.
        if isEditing, window?.firstResponder === editor {
            editor.performTextFinderAction(sender)
            return
        }
        switch NSTextFinder.Action(rawValue: tag) {
        case .nextMatch: findNext()
        case .previousMatch: findPrevious()
        default:
            findBar.isHidden = false
            window?.makeFirstResponder(findField)
        }
    }

    @objc private func findNext() { find(backwards: false) }
    @objc private func findPrevious() { find(backwards: true) }

    @objc private func closeFind() {
        findBar.isHidden = true
        findStatus.stringValue = ""
        window?.makeFirstResponder(preview.webView)
    }

    private func find(backwards: Bool) {
        let term = findField.stringValue
        guard !term.isEmpty else {
            findStatus.stringValue = ""
            return
        }
        let configuration = WKFindConfiguration()
        configuration.backwards = backwards
        configuration.wraps = true
        Task {
            let result = try? await preview.webView.find(term, configuration: configuration)
            findStatus.stringValue = result?.matchFound == true ? "" : "Not found"
        }
    }

    func controlTextDidChange(_ notification: Notification) { find(backwards: false) }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        if selector == #selector(NSResponder.insertNewline(_:)) {
            find(backwards: NSApp.currentEvent?.modifierFlags.contains(.shift) == true)
            return true
        }
        if selector == #selector(NSResponder.cancelOperation(_:)) {
            closeFind()
            return true
        }
        return false
    }

    // MARK: - Reading position

    private static let positionsKey = "readingPositions"
    private var scrollKey: String? { markdown.fileURL?.path }

    private func rememberScroll(_ y: Double) {
        guard let key = scrollKey, renderedOnce else { return }
        var positions = UserDefaults.standard.dictionary(forKey: Self.positionsKey) as? [String: Double] ?? [:]
        positions[key] = y > 4 ? y : nil
        if positions.count > 300 { positions.removeValue(forKey: positions.keys.first!) }
        UserDefaults.standard.set(positions, forKey: Self.positionsKey)
    }

    private func restoreScroll() async {
        guard let key = scrollKey,
              let y = (UserDefaults.standard.dictionary(forKey: Self.positionsKey) as? [String: Double])?[key] else { return }
        _ = try? await preview.call("Peek.setScroll(y)", ["y": y])
    }

    // MARK: - Window and toolbar

    // Typing and ticking go through the document's undo stack, which is also how AppKit
    // knows there are unsaved changes.
    func windowWillReturnUndoManager(_ window: NSWindow) -> UndoManager? { markdown.undoManager }

    func windowWillClose(_ notification: Notification) {
        pendingRender?.cancel()
        if let settingsObserver { NotificationCenter.default.removeObserver(settingsObserver) }
        settingsObserver = nil
    }

    private static let items: [(id: String, label: String, symbol: String, action: Selector)] = [
        ("outline", "Outline", "list.bullet.indent", #selector(toggleOutline(_:))),
        ("source", "Raw Text", "chevron.left.forwardslash.chevron.right", #selector(toggleSource(_:))),
        ("edit", "Edit", "square.and.pencil", #selector(toggleEditor(_:))),
        ("export", "Export PDF", "square.and.arrow.up", #selector(exportPDF(_:))),
    ]

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [.init("outline"), .flexibleSpace, .init("source"), .init("edit"), .init("export")]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(_ toolbar: NSToolbar, itemForItemIdentifier id: NSToolbarItem.Identifier,
                 willBeInsertedIntoToolbar flag: Bool) -> NSToolbarItem? {
        guard let spec = Self.items.first(where: { $0.id == id.rawValue }) else { return nil }
        let item = NSToolbarItem(itemIdentifier: id)
        item.label = spec.label
        item.toolTip = spec.label
        item.image = NSImage(systemSymbolName: spec.symbol, accessibilityDescription: spec.label)
        item.target = self
        item.action = spec.action
        item.isBordered = true
        return item
    }
}

#if DEBUG
/// What the self-test needs to reach.
extension DocumentWindowController {
    var testPreview: PreviewView { preview }
    var testEditor: NSTextView { editor }
    var testEditing: Bool { isEditing }
    var testFindStatus: String { findStatus.stringValue }
    func testFind(_ term: String) {
        findInDocument(nil)
        findField.stringValue = term
        controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: findField))
    }
}
#endif
