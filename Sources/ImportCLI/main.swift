// Check tool for the real phone (plan Task 7). Not shipped. Never deletes.
//   import-cli list
//   import-cli copy <n> <folder>
import Foundation
import ImportCore

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
guard args.count >= 2, args[1] == "list" || (args[1] == "copy" && args.count == 4 && Int(args[2]) != nil) else {
    print("usage: import-cli list | copy <n> <folder>"); exit(64)
}

@MainActor func main() async {
    let source = ImageCaptureSource()
    let session = PhoneSession(source: source)
    session.start()
    source.start()
    let t0 = Date()
    var last: ConnectionState = .noPhone
    while true {
        if session.state != last {
            last = session.state
            print(String(format: "[%5.1fs] ", Date().timeIntervalSince(t0)) + "\(last)")
        }
        if case .locked = last { print("RESULT locked"); exit(3) }
        if case .ready(let n) = last {
            let items = pairLivePhotos(session.files)
            let photos = items.filter { $0.kind == .photo }.count
            print("RESULT state=ready files=\(n) items=\(items.count) photos=\(photos) videos=\(items.count - photos) live=\(items.filter { $0.liveClip != nil }.count)")
            if args[1] == "copy" {
                let dest = URL(fileURLWithPath: args[3])
                try? FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
                let unfinished = (try? Ledger.unfinished(in: Ledger.defaultFolder)) ?? []
                let importer = Importer(source: source, destination: dest, ledger: Ledger(folder: Ledger.defaultFolder))
                let pick = Array(items.prefix(Int(args[2])!))
                let started = Date()
                let report: ImportReport
                if let resume = unfinished.last {
                    print("Resuming \(resume.lastPathComponent)")
                    report = await importer.resume(from: resume, items: pick, allowDelete: false)
                } else {
                    report = await importer.run(pick, deleteAfter: false)
                }
                print(String(format: "COPY copied=%d skipped=%d failed=%d seconds=%.1f", report.copied, report.skipped, report.failed.count, Date().timeIntervalSince(started)))
                for (f, r) in report.failed { print("  failed \(f): \(r)") }
            }
            exit(0)
        }
        try? await Task.sleep(for: .milliseconds(200))
        if Date().timeIntervalSince(t0) > 900 { print("TIMEOUT"); exit(2) }
    }
}

Task { @MainActor in await main() }
RunLoop.main.run()
