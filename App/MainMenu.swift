import AppKit

enum MainMenu {
    static func build() -> NSMenu {
        let main = NSMenu()
        func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenu {
            let menu = NSMenu(title: title)
            items.forEach(menu.addItem)
            let holder = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            holder.submenu = menu
            main.addItem(holder)
            return menu
        }
        func item(_ title: String, _ action: Selector?, _ key: String = "",
                  _ modifiers: NSEvent.ModifierFlags = .command, tag: Int = 0) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.tag = tag
            return item
        }
        func line() -> NSMenuItem { .separator() }

        _ = submenu(appName, [
            item("About \(appName)", #selector(NSApplication.orderFrontStandardAboutPanel(_:))),
            line(),
            item("Settings…", #selector(AppDelegate.showSettings(_:)), ","),
            line(),
            item("Hide \(appName)", #selector(NSApplication.hide(_:)), "h"),
            item("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]),
            item("Show All", #selector(NSApplication.unhideAllApplications(_:))),
            line(),
            item("Quit \(appName)", #selector(NSApplication.terminate(_:)), "q"),
        ])

        let recent = NSMenuItem(title: "Open Recent", action: nil, keyEquivalent: "")
        recent.submenu = NSMenu(title: "Open Recent")
        recent.submenu?.delegate = RecentMenu.shared
        _ = submenu("File", [
            item("New", #selector(NSDocumentController.newDocument(_:)), "n"),
            item("Open…", #selector(NSDocumentController.openDocument(_:)), "o"),
            recent,
            line(),
            item("Close", #selector(NSWindow.performClose(_:)), "w"),
            item("Save", #selector(NSDocument.save(_:)), "s"),
            item("Save As…", #selector(NSDocument.saveAs(_:)), "s", [.command, .shift]),
            item("Revert to Saved", #selector(NSDocument.revertToSaved(_:))),
            line(),
            item("Export as PDF…", #selector(DocumentWindowController.exportPDF(_:)), "p", [.command, .shift]),
            item("Export as HTML…", #selector(DocumentWindowController.exportHTML(_:)), "e", [.command, .shift]),
            item("Print…", #selector(DocumentWindowController.printPreview(_:)), "p"),
            line(),
            item("Show in Finder", #selector(DocumentWindowController.revealInFinder(_:)), "r", [.command, .shift]),
            item("Copy File Path", #selector(DocumentWindowController.copyPath(_:)), "c", [.command, .option]),
        ])

        let undo = Selector(("undo:")), redo = Selector(("redo:"))
        let find = #selector(DocumentWindowController.findInDocument(_:))
        let show: Int = NSTextFinder.Action.showFindInterface.rawValue
        let next: Int = NSTextFinder.Action.nextMatch.rawValue
        let previous: Int = NSTextFinder.Action.previousMatch.rawValue
        let history: [NSMenuItem] = [item("Undo", undo, "z"), item("Redo", redo, "z", [.command, .shift]), line()]
        let clipboard: [NSMenuItem] = [
            item("Cut", #selector(NSText.cut(_:)), "x"),
            item("Copy", #selector(NSText.copy(_:)), "c"),
            item("Paste", #selector(NSText.paste(_:)), "v"),
            item("Select All", #selector(NSText.selectAll(_:)), "a"),
            line(),
        ]
        let finding: [NSMenuItem] = [
            item("Find…", find, "f", tag: show),
            item("Find Next", find, "g", tag: next),
            item("Find Previous", find, "g", [.command, .shift], tag: previous),
        ]
        _ = submenu("Edit", history + clipboard + finding)

        _ = submenu("View", [
            item("Edit Source", #selector(DocumentWindowController.toggleEditor(_:)), "e"),
            item("Outline", #selector(DocumentWindowController.toggleOutline(_:)), "o", [.command, .shift]),
            item("Raw Text", #selector(DocumentWindowController.toggleSource(_:)), "u", [.command, .option]),
            line(),
            item("Bigger Text", #selector(DocumentWindowController.biggerText(_:)), "+"),
            item("Smaller Text", #selector(DocumentWindowController.smallerText(_:)), "-"),
            item("Actual Size", #selector(DocumentWindowController.actualSize(_:)), "0"),
            line(),
            item("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control]),
        ])

        NSApp.windowsMenu = submenu("Window", [
            item("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"),
            item("Zoom", #selector(NSWindow.performZoom(_:))),
        ])
        NSApp.helpMenu = submenu("Help", [
            item("Welcome to \(appName)", #selector(AppDelegate.showWelcome(_:))),
        ])
        return main
    }
}

/// Fills "Open Recent", which AppKit only does by itself for storyboard apps.
final class RecentMenu: NSObject, NSMenuDelegate {
    static let shared = RecentMenu()

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        for url in NSDocumentController.shared.recentDocumentURLs {
            let item = NSMenuItem(title: url.lastPathComponent, action: #selector(open(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = url
            item.toolTip = url.path
            menu.addItem(item)
        }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        menu.addItem(NSMenuItem(title: "Clear Menu",
                                action: #selector(NSDocumentController.clearRecentDocuments(_:)), keyEquivalent: ""))
    }

    @objc private func open(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        openDocument(at: url)
    }
}

func openDocument(at url: URL) {
    NSDocumentController.shared.openDocument(withContentsOf: url, display: true) { _, _, error in
        if let error { NSApp.presentError(error) }
    }
}
