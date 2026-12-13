import Foundation
@testable import ImportCore

let day0 = Date(timeIntervalSince1970: 1_765_600_000)

func heic(_ base: String, size: Int64 = 2_000_000, created: Date = day0, sidecars: [RawFile] = [], id: String? = nil) -> RawFile {
    RawFile(id: id, name: "\(base).HEIC", uti: "public.heic", size: size, created: created, duration: nil, sidecars: sidecars)
}
func jpg(_ base: String, size: Int64 = 1_500_000, created: Date = day0, sidecars: [RawFile] = [], id: String? = nil) -> RawFile {
    RawFile(id: id, name: "\(base).JPG", uti: "public.jpeg", size: size, created: created, duration: nil, sidecars: sidecars)
}
func mov(_ base: String, seconds: Double, size: Int64 = 3_000_000, created: Date = day0) -> RawFile {
    RawFile(name: "\(base).MOV", uti: "com.apple.quicktime-movie", size: size, created: created, duration: seconds, sidecars: [])
}
func aae(_ base: String) -> RawFile {
    RawFile(name: "\(base).AAE", uti: "com.apple.photos.apple-adjustment-envelope", size: 900, created: day0, duration: nil, sidecars: [])
}
