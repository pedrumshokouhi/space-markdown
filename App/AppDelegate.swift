import AppKit
import SwiftUI

let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Markdown"

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var welcomeWindow: NSWindow?
    private var settingsWindow: NSWindow?

    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = MainMenu.build()
        NSWindow.allowsAutomaticWindowTabbing = true
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        #if DEBUG
        if DebugCommands.run(CommandLine.arguments) { return }
        #endif
        // Give a file opened from Finder the chance to arrive before offering the welcome window.
        Task {
            try? await Task.sleep(for: .milliseconds(400))
            if NSDocumentController.shared.documents.isEmpty { showWelcome(nil) }
        }
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { showWelcome(nil) }
        return false
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }

    func closeWelcome() {
        welcomeWindow?.close()
    }

    @objc func showWelcome(_ sender: Any?) {
        if welcomeWindow == nil {
            welcomeWindow = window(title: "Welcome to \(appName)", view: WelcomeView(), style: [.titled, .closable])
        }
        welcomeWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    @objc func showSettings(_ sender: Any?) {
        if settingsWindow == nil {
            settingsWindow = window(title: "Settings", view: SettingsView(), style: [.titled, .closable])
        }
        settingsWindow?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private func window(title: String, view: some View, style: NSWindow.StyleMask) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: view))
        window.title = title
        window.styleMask = style
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }
}
