// THROWAWAY MEASUREMENT (plan Task 1). Not app code. No tests on purpose.
// Usage:
//   measure list                 list every file, write spikes/out/files.csv, print RESULT
//   measure copy <n> <folder>    copy the newest <n> files into <folder>, time it
//   measure delete <name>        delete ONE named file, then list again and check it is gone
import Foundation
import ImageCaptureCore

setvbuf(stdout, nil, _IOLBF, 0)
let args = CommandLine.arguments
guard args.count >= 2, ["list", "copy", "delete"].contains(args[1]) else {
    print("usage: measure list | copy <n> <folder> | delete <name>"); exit(64)
}
let mode = args[1]
let outDir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().appendingPathComponent("out")
try? FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func secs(_ t: Date) -> String { String(format: "%6.1fs", Date().timeIntervalSince(t)) }
func base(_ n: String) -> String { (n as NSString).deletingPathExtension }

final class Measure: NSObject, ICDeviceBrowserDelegate, ICCameraDeviceDelegate {
    let browser = ICDeviceBrowser()
    var cam: ICCameraDevice?
    var t0 = Date()
    var sessionOK = false, reopening = false, retries = 0
    var lastCount = -1, stableSince = Date(), done = false

    func start() {
        browser.delegate = self
        browser.browsedDeviceTypeMask = ICDeviceTypeMask(rawValue:
            ICDeviceTypeMask.camera.rawValue | ICDeviceLocationTypeMask.local.rawValue)!
        browser.start()
        Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
    }

    // Our own "complete" rule: count unchanged for 2 s after items arrived.
    func tick() {
        guard !done, let c = cam else { return }
        let n = c.mediaFiles?.count ?? 0
        if n != lastCount { lastCount = n; stableSince = Date(); return }
        if n > 0 && Date().timeIntervalSince(stableSince) >= 2 { done = true; listed(c) }
    }

    func listed(_ c: ICCameraDevice) {
        let files = (c.mediaFiles ?? []).compactMap { $0 as? ICCameraFile }
        print("[\(secs(t0))] list stable at \(files.count) files")
        switch mode {
        case "list": report(files)
        case "copy": copy(files)
        default: delete(files, c)
        }
    }

    func kind(_ f: ICCameraFile) -> String {
        let u = f.uti ?? ""
        if u.contains("movie") || u.contains("mpeg") || u.contains("video") { return "video" }
        if u.contains("image") || u.contains("heic") || u.contains("jpeg") || u.contains("png") || u.contains("heif") { return "photo" }
        return "other"
    }

    func report(_ files: [ICCameraFile]) {
        var csv = "name,uti,kind,bytes,created,duration,sidecars,paired_raw\n"
        var photos = 0, videos = 0, other = 0
        let photoBases = Set(files.filter { kind($0) == "photo" }.map { base($0.name ?? "") })
        var clipsSameName = 0, clipsShort = 0, clipsSidecar = 0
        let sidecarNames = Set(files.flatMap { ($0.sidecarFiles ?? []).compactMap { $0.name } })
        for f in files {
            let k = kind(f)
            switch k { case "photo": photos += 1; case "video": videos += 1; default: other += 1 }
            let name = f.name ?? ""
            if k == "video" && photoBases.contains(base(name)) {
                clipsSameName += 1
                if f.duration > 0 && f.duration < 4 { clipsShort += 1 }
                if sidecarNames.contains(name) { clipsSidecar += 1 }
            }
            let sc = (f.sidecarFiles ?? []).compactMap { $0.name }.joined(separator: "|")
            let created = f.creationDate.map { ISO8601DateFormatter().string(from: $0) } ?? ""
            csv += "\(name),\(f.uti ?? ""),\(k),\(f.fileSize),\(created),\(f.duration),\(sc),\(f.pairedRawImage != nil)\n"
        }
        try? csv.write(to: outDir.appendingPathComponent("files.csv"), atomically: true, encoding: .utf8)
        let videosWithDuration = files.filter { kind($0) == "video" && $0.duration > 0 }.count
        print("RESULT total=\(files.count) photos=\(photos) videos=\(videos) other=\(other)")
        print("PAIRING videos_with_photo_of_same_name=\(clipsSameName) of_those_under_4s=\(clipsShort) of_those_listed_as_sidecar=\(clipsSidecar) videos_reporting_duration=\(videosWithDuration) files_with_any_sidecar=\(files.filter { !($0.sidecarFiles ?? []).isEmpty }.count)")
        print("CSV \(outDir.appendingPathComponent("files.csv").path)")
        finish(0)
    }

    func copy(_ files: [ICCameraFile]) {
        guard args.count >= 4, let n = Int(args[2]) else { print("usage: measure copy <n> <folder>"); finish(64); return }
        let dest = URL(fileURLWithPath: args[3])
        try? FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
        let pick = Array(files.sorted { ($0.creationDate ?? .distantPast) > ($1.creationDate ?? .distantPast) }.prefix(n))
        let tc = Date(); var left = pick.count, bytes: Int64 = 0, failed = 0
        print("Copying \(pick.count) files to \(dest.path)")
        for f in pick {
            _ = f.requestDownload(options: [.downloadsDirectoryURL: dest, .overwrite: true]) { name, err in
                DispatchQueue.main.async {
                    if let err { failed += 1; print("  FAIL \(f.name ?? "?"): \(err.localizedDescription)") }
                    else { bytes += f.fileSize; print("  ok \(name ?? f.name ?? "?") \(f.fileSize) bytes") }
                    left -= 1
                    if left == 0 {
                        let s = Date().timeIntervalSince(tc)
                        print(String(format: "COPY files=%d failed=%d bytes=%lld seconds=%.1f per_file=%.2fs MB_per_s=%.1f",
                                     pick.count, failed, bytes, s, s / Double(pick.count), Double(bytes) / 1_000_000 / s))
                        self.finish(0)
                    }
                }
            }
        }
    }

    func delete(_ files: [ICCameraFile], _ c: ICCameraDevice) {
        guard args.count >= 3 else { print("usage: measure delete <name>"); finish(64); return }
        let target = args[2]
        guard let f = files.first(where: { $0.name == target }) else { print("NOT FOUND on phone: \(target). Nothing deleted."); finish(65); return }
        print("Deleting exactly one file: \(target)")
        _ = c.requestDeleteFiles([f], deleteFailed: { failures in
            print("  framework deleteFailed: \(failures.map { "\($0.key.rawValue): \($0.value.name ?? "?")" })")
        }, completion: { result, err in
            print("  framework completion: result=\(result) error=\(String(describing: err))")
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                let still = (c.mediaFiles ?? []).contains { ($0 as? ICCameraFile)?.name == target }
                print("DELETE target=\(target) framework_error=\(err == nil ? "none" : "yes") still_on_phone_after_relist=\(still)")
                self.finish(0)
            }
        })
    }

    func finish(_ code: Int32) { cam?.requestCloseSession(); DispatchQueue.main.asyncAfter(deadline: .now() + 1) { exit(code) } }

    // MARK: browser and device
    func deviceBrowser(_ b: ICDeviceBrowser, didAdd d: ICDevice, moreComing: Bool) {
        guard let c = d as? ICCameraDevice, cam == nil else { return }
        print("[\(secs(t0))] Found iPhone")
        cam = c; c.delegate = self; t0 = Date(); c.requestOpenSession()
    }
    func deviceBrowser(_ b: ICDeviceBrowser, didRemove d: ICDevice, moreGoing: Bool) { print("[\(secs(t0))] DEVICE REMOVED") }
    func device(_ d: ICDevice, didOpenSessionWithError error: Error?) {
        if let error {
            retries += 1
            print("[\(secs(t0))] session failed (\(error.localizedDescription)); retry \(retries) in 5 s")
            if retries > 12 { print("GAVE UP after 12 retries"); finish(3); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
                guard let self, !self.sessionOK, (self.cam?.mediaFiles?.count ?? 0) == 0 else { return }
                self.cam?.requestOpenSession()
            }
            return
        }
        sessionOK = true
        print("[\(secs(t0))] session opened")
    }
    func didRemove(_ d: ICDevice) {}
    func device(_ d: ICDevice, didCloseSessionWithError e: Error?) {}
    func device(_ d: ICDevice, didEncounterError e: Error?) {}
    func deviceDidBecomeReady(withCompleteContentCatalog d: ICCameraDevice) {}
    func cameraDevice(_ c: ICCameraDevice, didAdd items: [ICCameraItem]) {}
    func cameraDevice(_ c: ICCameraDevice, didRemove items: [ICCameraItem]) {}
    func cameraDevice(_ c: ICCameraDevice, didReceiveThumbnail t: CGImage?, for i: ICCameraItem, error: Error?) {}
    func cameraDevice(_ c: ICCameraDevice, didReceiveMetadata m: [AnyHashable: Any]?, for i: ICCameraItem, error: Error?) {}
    func cameraDevice(_ c: ICCameraDevice, didRenameItems items: [ICCameraItem]) {}
    func cameraDeviceDidChangeCapability(_ c: ICCameraDevice) {}
    func cameraDevice(_ c: ICCameraDevice, didReceivePTPEvent e: Data) {}
    func cameraDeviceDidRemoveAccessRestriction(_ d: ICDevice) {}
    func cameraDeviceDidEnableAccessRestriction(_ d: ICDevice) {}
}

let m = Measure()
m.start()
DispatchQueue.main.asyncAfter(deadline: .now() + 900) { print("TIMEOUT after 15 minutes"); exit(2) }
RunLoop.main.run()
