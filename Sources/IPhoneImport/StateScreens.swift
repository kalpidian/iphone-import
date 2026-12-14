import SwiftUI
import ImportCore

/// Copy from spec 7.2.
struct StateScreen: View {
    @Environment(AppModel.self) private var model
    let state: ConnectionState

    var body: some View {
        VStack(spacing: 12) {
            switch state {
            case .noPhone:
                Message(title: "Connect your iPhone with a cable.", body: nil)
            case .connecting, .listing:
                ProgressView().controlSize(.small)
                Message(title: "Loading your iPhone", body: "Items appear here as soon as they arrive.")
            case .locked:
                Message(title: "Your iPhone is locked",
                        body: "Open your iPhone with Face ID or the passcode, then tap Trust.")
            case .reconnecting:
                Message(title: "Reconnecting.",
                        body: "Your import picks up where it stopped. Tip: turn on Airplane mode while importing to stop drops.")
            case .ready:
                Message(title: "No photos or videos on this iPhone.", body: nil)
            }
        }
        .frame(maxWidth: 440)
    }
}

struct ResumeBanner: View {
    @Environment(AppModel.self) private var model
    @AppStorage("deleteAfterImport") private var deleteAfter = false
    let ledger: URL
    var body: some View {
        let count = try? Ledger.copiedCount(ledger)
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 20))
                .foregroundStyle(Ocean.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("Your last import did not finish").font(Type.ui(14, .bold))
                if let count {
                    Text("\(count.copied) of \(count.total) files were copied. Resume to copy the rest.")
                        .foregroundStyle(Ocean.muted)
                }
            }
            Spacer()
            Button("Dismiss") { model.dismissUnfinished() }
            Button("Resume") { model.startImport(deleteAfter: deleteAfter, resume: ledger) }
                .buttonStyle(OceanProminentButtonStyle())
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16).fill(Ocean.accentSoft))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Ocean.accent, lineWidth: 1.5))
    }
}

struct ImportingScreen: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        VStack(spacing: 14) {
            Text(model.session.state == .reconnecting ? "Reconnecting. Your import picks up where it stopped." : "Importing")
                .font(Type.ui(17, .bold))
            let p = model.progress
            ProgressView(value: Double(p.bytesDone), total: Double(max(p.bytesTotal, 1)))
                .tint(Ocean.accent)
                .frame(width: 320)
            Text("\(p.filesDone.formatted()) of \(p.filesTotal.formatted()) files. \(mb(p.bytesDone)) of \(mb(p.bytesTotal)).")
                .font(Type.ui(13).monospacedDigit()).foregroundStyle(Ocean.muted)
            if let f = p.currentFile {
                Text("Copying \(f)").font(Type.ui(12)).foregroundStyle(Ocean.muted)
            }
            Button("Cancel") { model.cancelImport() }
        }
    }
}

private func mb(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

struct FinishedScreen: View {
    @Environment(AppModel.self) private var model
    let report: ImportReport
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(report.failed.isEmpty ? (report.cancelled ? "Import cancelled." : "Import finished.") : "Import stopped.")
                .font(Type.ui(17, .bold))
            Text(summary).font(Type.ui(13).monospacedDigit())
            if !report.failed.isEmpty {
                Text("Not copied:").font(Type.ui(13, .medium))
                ForEach(report.failed.sorted(by: { $0.key < $1.key }), id: \.key) { Text("\($0.key): \($0.value)").foregroundStyle(Ocean.muted) }
                Text("Nothing was deleted from your iPhone. Choose Resume to continue.").foregroundStyle(Ocean.muted)
            }
            if !report.alsoRemoved.isEmpty {
                Text("The iPhone also removed \(report.alsoRemoved.count) file(s) that were not in this import:").font(Type.ui(13, .medium))
                Text(report.alsoRemoved.joined(separator: ", ")).foregroundStyle(Ocean.muted)
            }
            if !report.notDeleted.isEmpty {
                Text("\(report.notDeleted.count) not deleted from iPhone:").font(Type.ui(13, .medium))
                ForEach(report.notDeleted.sorted(by: { $0.key < $1.key }), id: \.key) { Text("\($0.key): \($0.value)").foregroundStyle(Ocean.muted) }
            }
            HStack {
                Button("Show in Finder") {
                    let urls = report.saved.map { model.destination.appendingPathComponent($0) }
                    if urls.isEmpty { NSWorkspace.shared.open(model.destination) }
                    else { NSWorkspace.shared.activateFileViewerSelecting(urls) }
                }
                Button("Done") { model.report = nil; model.offerNextUnfinished() }
                    .buttonStyle(OceanProminentButtonStyle())
            }
            .padding(.top, 6)
        }
        .frame(maxWidth: 480, alignment: .leading)
    }

    private var summary: String {
        var parts = ["Copied \(report.copied.formatted())"]
        if report.skipped > 0 { parts.append("\(report.skipped.formatted()) already on this Mac") }
        if report.deleted > 0 { parts.append("Deleted \(report.deleted.formatted()) from iPhone") }
        return parts.joined(separator: ". ") + "."
    }
}

private struct Message: View {
    let title: String
    let detail: String?
    init(title: String, body: String?) { self.title = title; self.detail = body }
    var body: some View {
        VStack(spacing: 6) {
            Text(title).font(Type.ui(17, .bold)).multilineTextAlignment(.center)
            if let detail { Text(detail).foregroundStyle(Ocean.muted).multilineTextAlignment(.center) }
        }
    }
}
