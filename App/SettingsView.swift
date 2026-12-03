import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @AppStorage(Preferences.Key.appearance, store: Preferences.store) private var appearance = "system"
    @AppStorage(Preferences.Key.font, store: Preferences.store) private var font = "sans"
    @AppStorage(Preferences.Key.width, store: Preferences.store) private var width = "normal"
    @AppStorage(Preferences.Key.textSize, store: Preferences.store) private var textSize = 16
    @AppStorage(Preferences.Key.hardBreaks, store: Preferences.store) private var hardBreaks = false
    @AppStorage(Preferences.Key.smartQuotes, store: Preferences.store) private var smartQuotes = false
    @AppStorage(Preferences.Key.remoteImages, store: Preferences.store) private var remoteImages = false

    var body: some View {
        Form {
            Section("Reading") {
                Picker("Appearance", selection: $appearance) {
                    Text("System").tag("system")
                    Text("Light").tag("light")
                    Text("Dark").tag("dark")
                }
                Picker("Font", selection: $font) {
                    Text("Sans").tag("sans")
                    Text("Serif").tag("serif")
                    Text("Mono").tag("mono")
                }
                Picker("Line width", selection: $width) {
                    Text("Narrow").tag("narrow")
                    Text("Normal").tag("normal")
                    Text("Full").tag("full")
                }
                Stepper("Text size: \(textSize)", value: $textSize, in: 11...28)
            }
            Section("Markdown") {
                Toggle("Keep single line breaks", isOn: $hardBreaks)
                Toggle("Curly quotes", isOn: $smartQuotes)
            }
            Section {
                Toggle("Load images from the internet", isOn: $remoteImages)
            } header: {
                Text("Privacy")
            } footer: {
                Text("\(appName) collects nothing. When this is off, previews make no network requests.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 440, height: 480)
    }
}

struct WelcomeView: View {
    @State private var defaultMessage = ""

    var body: some View {
        VStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 96, height: 96)
            Text(appName)
                .font(.largeTitle.weight(.semibold))
            Text("Select a Markdown file in Finder and press Space.\nOpen it here to search, edit or export it.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Open a File…") { NSDocumentController.shared.openDocument(nil) }
                    .keyboardShortcut(.defaultAction)
                Button("Make Default for .md") { makeDefault() }
            }
            .controlSize(.large)
            Text(defaultMessage.isEmpty ? "Keep this app in your Applications folder so Finder can find it." : defaultMessage)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .padding(32)
        .frame(width: 440)
    }

    private func makeDefault() {
        guard let type = UTType("net.daringfireball.markdown") else { return }
        NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: type) { error in
            Task { @MainActor in
                defaultMessage = error == nil ? "\(appName) now opens Markdown files." : "macOS did not make the change."
            }
        }
    }
}
