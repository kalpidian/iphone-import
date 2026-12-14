import SwiftUI
import AppKit
import ImportCore

struct ImportTray: View {
    @Environment(AppModel.self) private var model
    @AppStorage("deleteAfterImport") private var deleteAfter = false

    var body: some View {
        let n = model.library.selected.count
        HStack(spacing: 16) {
            Text("\(n.formatted()) selected").font(Type.ui(13, .medium).monospacedDigit())
            Button("Select all shown") { model.library.selectAllShown() }
                .buttonStyle(.plain).foregroundStyle(Ocean.accentDeep).font(Type.ui(13, .medium))
            Spacer()
            HStack(spacing: 6) {
                Text("Save to").foregroundStyle(Ocean.muted)
                Button(model.destination.lastPathComponent) { chooseFolder() }
                    .disabled(AppModel.isDemo)
                    .help(AppModel.isDemo ? "Demo mode saves to a temporary folder" : model.destination.path)
            }
            Toggle("Delete from iPhone after import", isOn: $deleteAfter)
                .toggleStyle(.checkbox)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Capsule().fill(Ocean.accentSoft))
            Button(n > 0 ? "Import \(n.formatted())" : "Import") {
                model.startImport(deleteAfter: deleteAfter)
            }
            .buttonStyle(OceanProminentButtonStyle(large: true))
            .disabled(n == 0 || model.importing)
        }
        .font(Type.ui(13))
        .padding(.horizontal, 16).padding(.vertical, 10)
        .background(Ocean.paper2)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true; panel.canChooseFiles = false; panel.canCreateDirectories = true
        panel.directoryURL = model.destination
        if panel.runModal() == .OK, let url = panel.url { model.destination = url }
    }
}
