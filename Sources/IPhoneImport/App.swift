import SwiftUI
import AppKit

/// A bare executable (swift run) starts as a background process with no Dock icon or window.
/// This makes it a normal app and brings its window to the front.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ app: NSApplication) -> Bool { true }
}

@main
struct IPhoneImportApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var model = AppModel()
    @AppStorage("appearance") private var appearance = "system"

    var body: some Scene {
        WindowGroup("iPhone Import") {
            MainWindow()
                .environment(model)
                .onChange(of: appearance, initial: true) { applyAppearance(appearance) }
                .frame(minWidth: 760, minHeight: 520)
                .onAppear { model.start() }
        }
        Settings { SettingsView() }
    }
}

/// Sets the whole app's appearance. nil = follow the Mac's own setting.
/// (SwiftUI's preferredColorScheme(nil) does not undo an earlier Light or Dark.)
@MainActor func applyAppearance(_ choice: String) {
    NSApp.appearance = switch choice {
    case "light": NSAppearance(named: .aqua)
    case "dark": NSAppearance(named: .darkAqua)
    default: nil
    }
}

struct SettingsView: View {
    @AppStorage("appearance") private var appearance = "system"
    var body: some View {
        Form {
            Picker("Appearance", selection: $appearance) {
                Text("System").tag("system")
                Text("Light").tag("light")
                Text("Dark").tag("dark")
            }
            .pickerStyle(.segmented)
        }
        .font(Type.ui(13))
        .padding(20)
        .frame(width: 360)
    }
}
