import SwiftUI

@main
struct IPhoneImportApp: App {
    @State private var model = AppModel()
    @AppStorage("appearance") private var appearance = "system"

    var body: some Scene {
        WindowGroup("iPhone Import") {
            MainWindow()
                .environment(model)
                .preferredColorScheme(appearance == "light" ? .light : appearance == "dark" ? .dark : nil)
                .frame(minWidth: 760, minHeight: 520)
                .onAppear { model.start() }
        }
        Settings { SettingsView() }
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
