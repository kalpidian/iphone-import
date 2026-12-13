import Foundation
import UniformTypeIdentifiers

/// One file as the phone reports it.
public struct RawFile: Sendable, Hashable {
    public let name: String
    public let uti: String
    public let size: Int64
    public let created: Date
    public let duration: Double?
    public let sidecars: [RawFile]

    public init(name: String, uti: String, size: Int64, created: Date, duration: Double?, sidecars: [RawFile]) {
        self.name = name; self.uti = uti; self.size = size
        self.created = created; self.duration = duration; self.sidecars = sidecars
    }

    var baseName: String { (name as NSString).deletingPathExtension }
    var isMovie: Bool { UTType(uti)?.conforms(to: .movie) ?? false }
}

public enum ItemKind: Sendable { case photo, video }

/// One tile in the grid. A Live Photo is one photo item that carries its clip.
public struct DeviceItem: Sendable, Identifiable, Hashable {
    public let id: String
    public let kind: ItemKind
    public let primary: RawFile
    public let liveClip: RawFile?

    public var files: [RawFile] { [primary] + (liveClip.map { [$0] } ?? []) }
    public var totalBytes: Int64 { files.reduce(0) { $0 + $1.size } }

    public init(primary: RawFile, liveClip: RawFile?) {
        self.id = primary.name
        self.kind = primary.isMovie ? .video : .photo
        self.primary = primary
        self.liveClip = liveClip
    }
}
