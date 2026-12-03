import AppKit

MainActor.assumeIsolated {
    #if DEBUG
    // Otherwise AppKit tries to open the debug commands' paths as documents.
    if CommandLine.arguments.dropFirst().first?.hasPrefix("--") == true {
        UserDefaults.standard.register(defaults: ["NSTreatUnknownArgumentsAsOpen": "NO"])
    }
    #endif
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.regular)
    withExtendedLifetime(delegate) { app.run() }
}
