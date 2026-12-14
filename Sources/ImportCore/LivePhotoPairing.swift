import Foundation

/// Longest clip treated as a Live Photo clip when paired by name only.
let liveClipMaxSeconds = 4.0

/// Turns the phone's file list into grid items, newest first.
/// A Live Photo clip comes as a `.MOV` sidecar of its photo (measured, docs/evidence R1).
/// Fallback: a short movie with the same base name as a photo is that photo's clip.
public func pairLivePhotos(_ files: [RawFile]) -> [DeviceItem] {
    // A clip pairs by name only when exactly one photo and exactly one short clip share the
    // base name and the photo has no sidecar clip. Otherwise every file stays its own item,
    // so no phone file is dropped or placed in two items.
    var photoCount: [String: Int] = [:]
    var clipCount: [String: Int] = [:]
    for f in files {
        if !f.isMovie { photoCount[f.baseName, default: 0] += 1 }
        else if let d = f.duration, d < liveClipMaxSeconds { clipCount[f.baseName, default: 0] += 1 }
    }
    let soloPhotoBases = Set(files.filter { !$0.isMovie && !$0.sidecars.contains { $0.isMovie } }
        .map(\.baseName).filter { photoCount[$0] == 1 && clipCount[$0] == 1 })
    var clipByBase: [String: RawFile] = [:]
    var mainFiles: [RawFile] = []
    for f in files {
        if f.isMovie, soloPhotoBases.contains(f.baseName), let d = f.duration, d < liveClipMaxSeconds {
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
