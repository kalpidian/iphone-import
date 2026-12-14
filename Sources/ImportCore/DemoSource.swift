import Foundation
import CoreGraphics

/// A made-up phone for screenshots and for trying the app without an iPhone (`--demo`).
/// 48 items over 4 days: abstract generated pictures, 6 videos, one Live Photo.
public final class DemoSource: DeviceSource, @unchecked Sendable {
    public let events: AsyncStream<DeviceEvent>
    private let continuation: AsyncStream<DeviceEvent>.Continuation
    private let files: [RawFile]

    public init(now: Date = Date()) {
        (events, continuation) = AsyncStream.makeStream(of: DeviceEvent.self)
        var out: [RawFile] = []
        for i in 0..<48 {
            let created = now.addingTimeInterval(-Double(i / 12) * 86400 - Double(i % 12) * 1700)
            let n = 7600 - i
            if i % 8 == 3 {
                out.append(RawFile(name: "IMG_\(n).MOV", uti: "com.apple.quicktime-movie", size: Int64(40_000 + i * 997),
                                   created: created, duration: Double(8 + i), sidecars: []))
            } else {
                let clip = i == 1 ? [RawFile(name: "IMG_\(n).MOV", uti: "com.apple.quicktime-movie", size: 9_000,
                                             created: created, duration: 2.8, sidecars: [])] : []
                out.append(RawFile(name: "IMG_\(n).JPG", uti: "public.jpeg", size: Int64(20_000 + i * 613),
                                   created: created, duration: nil, sidecars: clip))
            }
        }
        files = out
    }

    /// Call once: announces the demo phone and its items.
    public func start() {
        continuation.yield(.found(name: "Demo iPhone"))
        continuation.yield(.itemsAdded(files))
    }

    public func openSession() async {}
    public func deviceIdentity() async -> String? { "demo" }
    public func list() async -> [RawFile]? { files }

    public func download(_ file: RawFile, to url: URL, progress: @escaping @Sendable (Int64) -> Void) async throws {
        try await Task.sleep(for: .milliseconds(120))
        progress(file.size / 2)
        try Data(count: Int(file.size)).write(to: url)
        progress(file.size)
    }

    public func delete(_ files: [RawFile]) async -> [String: String] {
        Dictionary(uniqueKeysWithValues: files.map { ($0.name, "demo mode never deletes") })
    }

    /// An abstract landscape: sky gradient, a sun, two hills. Stable per file name.
    public func thumbnail(for name: String) async -> CGImage? {
        let seed = name.unicodeScalars.reduce(UInt64(5381)) { ($0 &* 33) &+ UInt64($1.value) }
        func r(_ k: UInt64) -> CGFloat { CGFloat((seed >> (k * 5)) % 1000) / 1000 }
        let s = 240
        guard let ctx = CGContext(data: nil, width: s, height: s, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        let hue = r(1)
        func c(_ h: CGFloat, _ sat: CGFloat, _ b: CGFloat) -> CGColor { hsb(h.truncatingRemainder(dividingBy: 1), sat, b) }
        let sky = CGGradient(colorsSpace: nil, colors: [c(hue, 0.35, 0.95), c(hue + 0.08, 0.55, 0.75)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(sky, start: CGPoint(x: 0, y: CGFloat(s)), end: CGPoint(x: 0, y: 0), options: [])
        ctx.setFillColor(c(hue + 0.12, 0.45, 1))
        let sun = 30 + r(2) * 40
        ctx.fillEllipse(in: CGRect(x: 30 + r(3) * 150, y: 120 + r(4) * 70, width: sun, height: sun))
        for (k, (h, y)) in [(0.25, 90.0), (0.35, 50.0)].enumerated() {
            ctx.setFillColor(c(hue + CGFloat(h), 0.45, 0.55 - CGFloat(k) * 0.15))
            ctx.move(to: CGPoint(x: 0, y: 0))
            ctx.addLine(to: CGPoint(x: 0, y: y + r(UInt64(5 + k)) * 40))
            ctx.addQuadCurve(to: CGPoint(x: CGFloat(s), y: y + r(UInt64(7 + k)) * 40),
                             control: CGPoint(x: CGFloat(s) * r(UInt64(9 + k)), y: y + 70))
            ctx.addLine(to: CGPoint(x: CGFloat(s), y: 0))
            ctx.fillPath()
        }
        return ctx.makeImage()
    }
}

private func hsb(_ h: CGFloat, _ s: CGFloat, _ v: CGFloat) -> CGColor {
    let i = Int(h * 6) % 6, f = h * 6 - floor(h * 6)
    let p = v * (1 - s), q = v * (1 - f * s), t = v * (1 - (1 - f) * s)
    let (r, g, b): (CGFloat, CGFloat, CGFloat) = [(v, t, p), (q, v, p), (p, v, t), (p, q, v), (t, p, v), (v, p, q)][i]
    return CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
}
