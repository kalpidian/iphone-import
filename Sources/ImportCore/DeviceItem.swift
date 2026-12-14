import Foundation
import UniformTypeIdentifiers

/// One file as the phone reports it.
public struct RawFile: Sendable, Hashable {
    /// Unique per file on the phone. Names repeat on real phones (14 repeated names in run R1).
    public let id: String
    public let name: String
    public let uti: String
    public let size: Int64
    public let created: Date
    public let duration: Double?
    public let sidecars: [RawFile]

    public init(id: String? = nil, name: String, uti: String, size: Int64, created: Date, duration: Double?, sidecars: [RawFile]) {
        self.id = id ?? name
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

    /// Everything that travels with this item: the photo, its Live Photo clip, its other sidecars (AAE, DAT).
    public var files: [RawFile] {
        [primary] + (liveClip.map { [$0] } ?? []) + primary.sidecars.filter { $0.id != liveClip?.id }
    }
    public var totalBytes: Int64 { files.reduce(0) { $0.addingProgressBytes($1.size) } }

    public init(primary: RawFile, liveClip: RawFile?) {
        self.id = primary.id
        self.kind = primary.isMovie ? .video : .photo
        self.primary = primary
        self.liveClip = liveClip
    }
}

extension Int64 {
    /// Progress sum of sizes the phone reports. A negative size counts as 0; an overflow stops at Int64.max.
    public func addingProgressBytes(_ other: Int64) -> Int64 {
        let (sum, overflow) = Swift.max(self, 0).addingReportingOverflow(Swift.max(other, 0))
        return overflow ? Int64.max : sum
    }

    /// Bytes done for a fraction of a size the phone reports. Never traps: bad fraction or size gives 0 or Int64.max.
    static func progressBytes(fraction: Double, of size: Int64) -> Int64 {
        guard fraction > 0, size > 0 else { return 0 }
        let v = Swift.min(fraction, 1) * Double(size)
        return v >= 9.2e18 ? Int64.max : Int64(v)
    }
}
