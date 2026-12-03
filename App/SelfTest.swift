#if DEBUG
import AppKit

/// `--selftest scratch-folder`: drives a real document window, off screen, and checks what happens.
enum SelfTest {
    private static var failures = 0
    private static var count = 0

    private static func check(_ name: String, _ ok: Bool, _ detail: @autoclosure () -> String = "") {
        count += 1
        if !ok {
            failures += 1
            print("FAIL \(name) \(detail())")
        }
    }

    private static func settle(_ seconds: Double = 0.7) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    static func run(in folder: URL) async throws {
        let url = folder.appendingPathComponent("selftest.md")
        let original = "# Title\r\n\r\n- [ ] first\r\n- [x] second\r\n\r\none\r\ntwo\r\n\r\n[web](https://example.com/a) [local](other.md) needle\r\n"
        try Data([0xEF, 0xBB, 0xBF] + Array(original.utf8)).write(to: url)
        try Data("# Other\n".utf8).write(to: folder.appendingPathComponent("other.md"))

        let savedBreaks = Preferences.store.object(forKey: Preferences.Key.hardBreaks)
        let savedRemote = Preferences.store.object(forKey: Preferences.Key.remoteImages)
        defer {
            Preferences.store.set(savedBreaks, forKey: Preferences.Key.hardBreaks)
            Preferences.store.set(savedRemote, forKey: Preferences.Key.remoteImages)
        }
        Preferences.store.set(false, forKey: Preferences.Key.hardBreaks)
        Preferences.store.set(false, forKey: Preferences.Key.remoteImages)

        let (opened, _) = try await NSDocumentController.shared.openDocument(withContentsOf: url, display: true)
        // The window is made just after the document is handed back.
        for _ in 0..<50 where opened.windowControllers.isEmpty { await settle(0.1) }
        guard let document = opened as? MarkdownDocument,
              let controller = document.windowControllers.first as? DocumentWindowController,
              let window = controller.window else { throw CocoaError(.fileReadUnknown) }
        // Off screen, without that position being remembered for real windows.
        controller.windowFrameAutosaveName = ""
        window.isRestorable = false
        window.setFrameOrigin(NSPoint(x: -20000, y: -20000))
        let preview = controller.testPreview
        var openedURL: URL?
        var openedFile: URL?
        preview.onOpenURL = { openedURL = $0 }
        preview.onOpenFile = { openedFile = $0 }
        await settle(2)

        func page(_ script: String) async -> Any? { try? await preview.call(script) }
        func text() async -> String { await page("return document.getElementById('doc').innerText") as? String ?? "" }
        func disk() -> String { String(decoding: (try? Data(contentsOf: url)) ?? Data(), as: UTF8.self) }

        let first = await text()
        check("renders", first.contains("Title") && first.contains("first"), first)
        check("title bar counts words", window.subtitle.contains("words"), window.subtitle)

        _ = await page("document.querySelectorAll('input.task')[0].click()")
        await settle()
        check("ticking a task edits the source", document.file.text.contains("- [x] first\r\n"), document.file.text.debugDescription)
        check("ticking marks the document edited", document.isDocumentEdited)
        check("ticking does not write by itself", disk().contains("- [ ] first"))

        document.undoManager?.undo()
        controller.nudgeEventLoop()
        await settle()
        check("undo leaves the document clean", !document.isDocumentEdited)
        check("undo restores the task", document.file.text == original, document.file.text.debugDescription)
        let unticked = await page("return document.querySelectorAll('input.task')[0].checked") as? Bool
        check("undo updates the preview", unticked == false)

        _ = await page("document.querySelectorAll('input.task')[1].click()")
        await settle()
        try await document.save(to: url, ofType: document.fileType ?? "net.daringfireball.markdown", for: .saveOperation)
        let saved = try Data(contentsOf: url)
        check("save writes the change", disk().contains("- [ ] second"), disk().debugDescription)
        check("save keeps BOM and CRLF", saved.starts(with: [0xEF, 0xBB, 0xBF]) && disk().contains("first\r\n- [ ] second\r\n"))
        check("saved document is clean", !document.isDocumentEdited)

        await settle(1.2)
        try Data("# Changed elsewhere\n\nneedle and needle\n".utf8).write(to: url, options: .atomic)
        await settle(2.2)
        let reloaded = await text()
        check("follows changes on disk", reloaded.contains("Changed elsewhere"), reloaded)

        controller.toggleEditor(nil)
        await settle(0.3)
        check("editor opens", controller.testEditing && !(controller.testEditor.enclosingScrollView?.isHidden ?? true))
        check("editor has width", (controller.testEditor.enclosingScrollView?.frame.width ?? 0) > 200,
              "\(controller.testEditor.enclosingScrollView?.frame ?? .zero)")
        check("preview keeps width", preview.frame.width > 200, "\(preview.frame)")
        let editor = controller.testEditor
        editor.insertText("\nTyped **just now**\n", replacementRange: NSRange(location: (editor.string as NSString).length, length: 0))
        controller.nudgeEventLoop()   // real typing is an input event; this call is not
        await settle()
        let typed = await text()
        check("preview follows typing", typed.contains("Typed just now"), typed)

        // Unsaved work must survive a change on disk.
        try Data("# Someone else\n".utf8).write(to: url, options: .atomic)
        await settle(2)
        check("unsaved edits are not overwritten", editor.string.contains("Typed **just now**"))
        controller.toggleEditor(nil)
        await settle(0.3)
        check("editor closes", !controller.testEditing)

        // The preview must stay put while the source next to it changes.
        var long = "# Top\n\n![i](pic.png)\n\n- [ ] one\n- [ ] two\n\n```mermaid\nflowchart TD\n A-->B-->C\n```\n\n"
        for i in 1...60 { long += "Paragraph \(i) with enough words to take up a line of its own.\n\n" }
        let tall = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 400, bitsPerSample: 8, samplesPerPixel: 4,
                                    hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)
        try tall?.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("pic.png"))
        controller.toggleEditor(nil)
        editor.string = long
        await settle(2)
        func scroll() async -> Double { await page("return scrollY") as? Double ?? -1 }
        window.makeFirstResponder(editor)
        for target in [0.0, 120.0, 700.0] {
            _ = await page("window.scrollTo(0, \(target))")
            await settle(0.4)
            let before = await scroll()
            _ = await page("document.querySelectorAll('input.task')[0].click()")
            await settle(1)
            let ticked = await scroll()
            check("ticking at \(Int(target)) keeps the place", abs(ticked - before) < 3, "\(before) -> \(ticked)")
            document.undoManager?.undo()
            controller.nudgeEventLoop()
            await settle(1)
            let undone = await scroll()
            // Undo puts the cursor on the task, so the preview may move to show that line, not past it.
            let visible = await page("const r = document.querySelector('input.task').getBoundingClientRect(); return r.bottom > 0 && r.top < innerHeight") as? Bool
            check("undo at \(Int(target)) shows the change", visible == true || abs(undone - before) < 3, "\(before) -> \(undone)")
        }
        controller.toggleEditor(nil)

        editor.string = "needle and needle"
        await settle(1)
        controller.testFind("needle")
        await settle()
        check("find succeeds", controller.testFindStatus.isEmpty, controller.testFindStatus)
        controller.testFind("zzz-not-there")
        await settle()
        check("find reports a miss", controller.testFindStatus == "Not found", controller.testFindStatus)

        editor.string = original
        document.file.text = original
        controller.toggleOutline(nil)
        controller.toggleOutline(nil)
        await settle()
        _ = await page("Array.from(document.querySelectorAll('#doc a')).find(a => a.textContent === 'web').click()")
        await settle(0.3)
        check("web links go to the browser", openedURL?.absoluteString == "https://example.com/a", "\(String(describing: openedURL))")
        _ = await page("Array.from(document.querySelectorAll('#doc a')).find(a => a.textContent === 'local').click()")
        await settle(0.3)
        check("local links open the file", openedFile?.lastPathComponent == "other.md", "\(String(describing: openedFile))")

        let joined = await page("return document.querySelectorAll('#doc br').length") as? Int
        check("line breaks reflow by default", joined == 0, "\(String(describing: joined))")
        Preferences.store.set(true, forKey: Preferences.Key.hardBreaks)
        await settle(1)
        let broken = await page("return document.querySelectorAll('#doc br').length") as? Int
        check("settings apply to open windows", (broken ?? 0) > 0, "\(String(describing: broken))")

        let policy = "return document.querySelector('meta[http-equiv]').content"
        check("no remote images allowed", (await page(policy) as? String)?.contains("https:") == false)
        Preferences.store.set(true, forKey: Preferences.Key.remoteImages)
        await settle(2)
        check("allowing remote images reloads the policy", (await page(policy) as? String)?.contains("https:") == true)
        check("document survives that reload", await text().contains("first"))

        preview.webView.reload()
        await settle(2)
        let after = await text()
        check("document survives Reload", after.contains("first"), after.prefix(160).debugDescription)

        let blocked = await page("""
            try { await fetch('https://example.com/'); return 'reached' } catch (e) { return 'blocked' }
            """) as? String
        check("page cannot reach the network", blocked == "blocked", blocked ?? "nil")

        document.updateChangeCount(.changeCleared)
        document.close()
        print(failures == 0 ? "all \(count) checks passed" : "\(failures) of \(count) checks failed")
    }
}
#endif
