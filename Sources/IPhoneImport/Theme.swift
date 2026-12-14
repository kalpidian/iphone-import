import SwiftUI
import AppKit

/// Ocean theme, light and dark, converted from the Hallmark mockup's OKLCH tokens
/// (docs/design/ocean-light-dark-v4.html). accentDeep in dark is the mockup's focus colour.
enum Ocean {
    static let paper = dynamic(light: (0.899, 0.942, 0.974), dark: (0.022, 0.057, 0.082))
    static let paper2 = dynamic(light: (0.843, 0.907, 0.954), dark: (0.039, 0.088, 0.122))
    static let paper3 = dynamic(light: (0.796, 0.870, 0.925), dark: (0.059, 0.121, 0.163))
    static let ink = dynamic(light: (0.043, 0.073, 0.094), dark: (0.865, 0.918, 0.958))
    static let muted = dynamic(light: (0.244, 0.336, 0.403), dark: (0.571, 0.659, 0.724))
    static let rule = dynamic(light: (0.724, 0.807, 0.869), dark: (0.125, 0.188, 0.233))
    static let accent = dynamic(light: (0.000, 0.393, 0.659), dark: (0.000, 0.513, 0.788))
    static let accentDeep = dynamic(light: (0.000, 0.312, 0.544), dark: (0.321, 0.709, 0.957))
    static let accentSoft = dynamic(light: (0.682, 0.872, 1.000), dark: (0.045, 0.235, 0.346))
    static let accentInk = dynamic(light: (0.952, 0.978, 0.999), dark: (0.952, 0.978, 0.999))
    static let surface = dynamic(light: (0.946, 0.972, 0.991), dark: (0.039, 0.088, 0.122))

    static let tiles: [Color] = [
        dynamic(light: (0.776, 0.831, 0.890), dark: (0.204, 0.263, 0.333)),
        dynamic(light: (0.835, 0.855, 0.906), dark: (0.267, 0.298, 0.380)),
        dynamic(light: (0.710, 0.792, 0.859), dark: (0.153, 0.220, 0.282)),
        dynamic(light: (0.878, 0.898, 0.925), dark: (0.302, 0.341, 0.392)),
        dynamic(light: (0.737, 0.827, 0.851), dark: (0.196, 0.282, 0.306)),
        dynamic(light: (0.820, 0.816, 0.906), dark: (0.282, 0.271, 0.373)),
    ]

    private static func dynamic(light: (Double, Double, Double), dark: (Double, Double, Double)) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let c = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: c.0, green: c.1, blue: c.2, alpha: 1)
        })
    }
}

/// Helvetica Neue everywhere (owner decision 2026-12-13).
enum Type {
    static func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .custom("Helvetica Neue", size: size).weight(weight)
    }
}

/// Ocean accent button that stays blue when the window is not in focus
/// (`.borderedProminent` turns grey there). Muted when disabled.
struct OceanProminentButtonStyle: ButtonStyle {
    var large = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Type.ui(large ? 14 : 13, .semibold))
            .foregroundStyle(isEnabled ? Ocean.accentInk : Ocean.muted)
            .padding(.horizontal, large ? 16 : 12).padding(.vertical, large ? 8 : 5)
            .background(RoundedRectangle(cornerRadius: 8).fill(isEnabled ? Ocean.accent : Ocean.rule))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}
