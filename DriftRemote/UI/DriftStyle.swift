import SwiftUI

enum DriftStyle {
    static let background = Color(red: 7 / 255, green: 8 / 255, blue: 11 / 255)
    static let backgroundLift = Color(red: 13 / 255, green: 16 / 255, blue: 23 / 255)
    static let surface = Color(red: 18 / 255, green: 21 / 255, blue: 28 / 255)
    static let surfacePressed = Color(red: 27 / 255, green: 32 / 255, blue: 42 / 255)
    static let stroke = Color.white.opacity(0.12)
    static let textPrimary = Color(red: 245 / 255, green: 246 / 255, blue: 242 / 255)
    static let textSecondary = Color(red: 167 / 255, green: 172 / 255, blue: 184 / 255)
    static let accent = Color(red: 125 / 255, green: 141 / 255, blue: 255 / 255)
    static let connected = Color(red: 118 / 255, green: 213 / 255, blue: 160 / 255)
    static let warning = Color(red: 241 / 255, green: 200 / 255, blue: 106 / 255)
    static let error = Color(red: 255 / 255, green: 125 / 255, blue: 134 / 255)
}

extension Font {
    static func driftRounded(_ style: TextStyle, weight: Weight = .regular) -> Font {
        .system(style, design: .rounded, weight: weight)
    }
}
