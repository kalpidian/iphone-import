import Foundation

/// Longest clip treated as a Live Photo clip when paired by name only.
let liveClipMaxSeconds = 4.0

/// Turns the phone's file list into grid items, newest first.
/// A Live Photo clip comes as a `.MOV` sidecar of its photo (measured, docs/evidence R1).
/// Fallback: a short movie with the same base name as a photo is that photo's clip.
public func pairLivePhotos(_ files: [RawFile]) -> [DeviceItem] {
    let photoBases = Set(files.filter { !$0.isMovie }.map(\.baseName))
    var clipByBase: [String: RawFile] = [:]
    var mainFiles: [RawFile] = []
    for f in files {
        if f.isMovie, photoBases.contains(f.baseName), let d = f.duration, d < liveClipMaxSeconds {
            clipByBase[f.baseName] = f
        } else {
            mainFiles.append(f)
        }
    }
    return mainFiles
        .map { f in
            let sidecarClip = f.isMovie ? nil : f.sidecars.first { $0.isMovie }
            return DeviceItem(primary: f, liveClip: sidecarClip ?? (f.isMovie ? nil : clipByBase[f.baseName]))
        }
        .sorted { $0.primary.created > $1.primary.created }
}
