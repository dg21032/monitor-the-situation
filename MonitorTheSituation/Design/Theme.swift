import SwiftUI
import UIKit

/// Matte black, bone white, hairline rules, square corners. One accent, used only for "live" and "selected".
enum Theme {
    static let background = dynamic(light: 0xF3F2EE, dark: 0x050505)
    static let surface = dynamic(light: 0xFBFAF7, dark: 0x0E0E0D)
    static let raised = dynamic(light: 0xE9E7E1, dark: 0x191918)
    static let line = dynamic(light: 0xCFCCC4, dark: 0x2A2A28)
    static let ink = dynamic(light: 0x0B0B0A, dark: 0xF1EFE9)
    static let muted = dynamic(light: 0x5C5A54, dark: 0x9A978F)
    /// Fill for the live/selected state. Put `onAccent` text on it.
    static let accent = Color(hex: 0xE6F24A)
    static let onAccent = Color(hex: 0x0B0B0A)
    /// Accent for small marks and strokes, readable on both themes.
    static let accentMark = dynamic(light: 0x5F6600, dark: 0xE6F24A)
    static let up = dynamic(light: 0x1B7A46, dark: 0x5BC98A)
    static let down = dynamic(light: 0xB3261E, dark: 0xFF6A5C)
    static let caution = dynamic(light: 0x9A5B00, dark: 0xF0A43A)

    static let gutter: CGFloat = 12
    static let gap: CGFloat = 8

    static func change(_ value: Double) -> Color { value > 0 ? up : value < 0 ? down : muted }

    static func status(_ status: DevelopmentStatus) -> Color {
        switch status {
        case .new: accentMark
        case .escalating: caution
        case .steady: ink
        case .fading: muted
        }
    }

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(uiColor: UIColor { $0.userInterfaceStyle == .dark ? UIColor(hex: dark) : UIColor(hex: light) })
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }
}

extension Color {
    init(hex: UInt32) { self.init(uiColor: UIColor(hex: hex)) }
}

/// Helvetica Neue for words, SF Mono for figures. All sizes follow Dynamic Type.
extension Font {
    static let mtsDisplay = Font.custom("HelveticaNeue-Bold", size: 28, relativeTo: .title)
    static let mtsTitle = Font.custom("HelveticaNeue-Medium", size: 20, relativeTo: .title3)
    static let mtsHeadline = Font.custom("HelveticaNeue-Medium", size: 15, relativeTo: .subheadline)
    static let mtsBody = Font.custom("HelveticaNeue", size: 15, relativeTo: .subheadline)
    static let mtsCaption = Font.custom("HelveticaNeue", size: 12, relativeTo: .caption)
    static let mtsFigure = Font.system(.subheadline, design: .monospaced).weight(.medium)
    static let mtsFigureLarge = Font.system(.title2, design: .monospaced).weight(.medium)
    static let mtsData = Font.system(.caption, design: .monospaced)
}
