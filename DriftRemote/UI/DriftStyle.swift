import OuroHX
import SwiftUI

/// Dusk: deep night blue going up to plum, and moonlight as the only accent. Warm, because blue light is harsh in a
/// dark room.
enum DriftStyle {
    static let night = Color(red: 0x0E / 255, green: 0x12 / 255, blue: 0x26 / 255)
    static let plum = Color(red: 0x3A / 255, green: 0x2A / 255, blue: 0x55 / 255)
    static let moonlight = Color(red: 1, green: 0xE3 / 255, blue: 0xB0 / 255)
    static let words = Color(red: 0xFB / 255, green: 0xF4 / 255, blue: 0xE9 / 255)
    static let quietWords = Color(red: 0xC6 / 255, green: 0xBE / 255, blue: 0xD2 / 255)
    static let surface = Color.white.opacity(0.08)
    static let surfacePressed = Color.white.opacity(0.18)
    static let edge = Color.white.opacity(0.14)
    static let trouble = Color(red: 1, green: 0xA8 / 255, blue: 0x9E / 255)

    static let theme = OuroTokens.pearl
        .withPrimary(light: moonlight, dark: moonlight, lightLabel: night, darkLabel: night)
        .withBackground(light: night, dark: night)
        .withDarkSurfaces(raised: Color(red: 0x1B / 255, green: 0x19 / 255, blue: 0x38 / 255),
                          quiet: Color(red: 0x2D / 255, green: 0x27 / 255, blue: 0x4C / 255),
                          line: Color(red: 0x4A / 255, green: 0x42 / 255, blue: 0x6B / 255))

    static let padCorner: CGFloat = 36
    static let buttonCorner: CGFloat = 22

    /// The clock and battery sit on the darkest part.
    static var dusk: some View {
        LinearGradient(stops: [.init(color: night, location: 0.15), .init(color: plum, location: 1)], startPoint: .top, endPoint: .bottom)
            .ignoresSafeArea()
    }
}

extension Font {
    static func driftRounded(_ style: TextStyle, weight: Weight = .regular) -> Font {
        .system(style, design: .rounded, weight: weight)
    }
}

/// The remote's round pad, which is also the moon: lit when connected, a new moon's thin ring while it isn't.
struct Moon: View {
    var lit: Bool
    var size: CGFloat

    var body: some View {
        Circle()
            .fill(DriftStyle.moonlight.opacity(lit ? 0.92 : 0.07))
            .overlay {
                Circle()
                    .fill(RadialGradient(colors: [.clear, DriftStyle.plum.opacity(lit ? 0.28 : 0.2)], center: .init(x: 0.36, y: 0.32),
                                         startRadius: size * 0.2, endRadius: size * 0.75))
            }
            .overlay { Circle().strokeBorder(DriftStyle.moonlight.opacity(lit ? 0 : 0.45), lineWidth: 1.5) }
            .frame(width: size, height: size)
            .shadow(color: DriftStyle.moonlight.opacity(lit ? 0.45 : 0), radius: size * 0.35)
            .accessibilityHidden(true)
    }
}
