import SwiftUI
import UIKit

/// Flat color, hairline rules, square corners. One accent, used only for "live" and "selected".
/// Every value follows `ThemeSettings.shared`, so read them inside `body` and never keep them in a `static let`.
enum Theme {
    private static var paint: ThemePaint { ThemeSettings.shared.paint }

    static var background: Color { paint.background }
    static var surface: Color { paint.surface }
    static var raised: Color { paint.raised }
    static var line: Color { paint.line }
    static var ink: Color { paint.ink }
    static var muted: Color { paint.muted }
    /// Fill for the live/selected state. Put `onAccent` text on it.
    static var accent: Color { paint.accent }
    static var onAccent: Color { paint.onAccent }
    /// Accent for small marks, strokes and text, readable on the current theme.
    static var accentMark: Color { paint.accentMark }
    /// Border of an accent fill.
    static var accentEdge: Color { paint.accentEdge }
    static var up: Color { paint.up }
    static var down: Color { paint.down }
    static var caution: Color { paint.caution }
    /// Five line colors that stay apart on every palette.
    static var series: [Color] { paint.series }

    static var gutter: CGFloat { ThemeSettings.shared.choices.density.gutter }
    static var gap: CGFloat { ThemeSettings.shared.choices.density.gap }
    /// Multiply tile heights by this.
    static var heightScale: CGFloat { ThemeSettings.shared.choices.density.heightScale }

    static func change(_ value: Double) -> Color { value > 0 ? up : value < 0 ? down : muted }

    /// With "Ink only", gains and losses are told apart by sign and weight.
    static func changeWeight(_ value: Double) -> Font.Weight {
        ThemeSettings.shared.choices.pair == .ink && value < 0 ? .bold : .medium
    }

    static func status(_ status: DevelopmentStatus) -> Color {
        switch status {
        case .new: accentMark
        case .escalating: caution
        case .steady: ink
        case .fading: muted
        }
    }

    // MARK: Board color

    /// The board's own color, or the accent. Fill with it and put `onTint` on top.
    static func tint(for board: Board) -> Color {
        guard let hex = tintHex(board) else { return accent }
        return Color(hex: hex)
    }

    /// The board's color adjusted to read as a mark or text on the current theme.
    static func tintMark(for board: Board) -> Color {
        guard let hex = tintHex(board) else { return accentMark }
        let choices = ThemeSettings.shared.choices
        func mark(_ dark: Bool, _ high: Bool) -> UInt32 {
            ThemeSpec.mark(for: hex, choices: choices, dark: dark, increasedContrast: high)
        }
        return Color.adaptive(light: mark(false, false), dark: mark(true, false),
                              lightHigh: mark(false, true), darkHigh: mark(true, true))
    }

    static func onTint(for board: Board) -> Color {
        guard let hex = tintHex(board) else { return onAccent }
        return Color(hex: ColorMath.on(hex))
    }

    /// Nil when the board has no color of its own or the saved text is not a color.
    static func tintHex(_ board: Board) -> UInt32? {
        board.tint.flatMap(ColorMath.parse)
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

    static func adaptive(light: UInt32, dark: UInt32, lightHigh: UInt32, darkHigh: UInt32) -> Color {
        Color(uiColor: UIColor { traits in
            let high = traits.accessibilityContrast == .high
            if traits.userInterfaceStyle == .dark { return UIColor(hex: high ? darkHigh : dark) }
            return UIColor(hex: high ? lightHigh : light)
        })
    }

    /// 0xRRGGBB in sRGB, clamped, for saving a picked color.
    var rgbHex: UInt32 {
        var red: CGFloat = 0
        var green: CGFloat = 0
        var blue: CGFloat = 0
        var alpha: CGFloat = 0
        UIColor(self).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        func byte(_ value: CGFloat) -> UInt32 { UInt32((min(max(value, 0), 1) * 255).rounded()) }
        return byte(red) << 16 | byte(green) << 8 | byte(blue)
    }
}

/// Helvetica Neue for words, chosen figure font for numbers. All sizes follow Dynamic Type.
extension Font {
    static let mtsDisplay = Font.custom("HelveticaNeue-Bold", size: 28, relativeTo: .title)
    static let mtsTitle = Font.custom("HelveticaNeue-Medium", size: 20, relativeTo: .title3)
    static let mtsHeadline = Font.custom("HelveticaNeue-Medium", size: 15, relativeTo: .subheadline)
    static let mtsBody = Font.custom("HelveticaNeue", size: 15, relativeTo: .subheadline)
    static let mtsCaption = Font.custom("HelveticaNeue", size: 12, relativeTo: .caption)
    static var mtsFigure: Font { ThemeSettings.shared.choices.figures.figure }
    static var mtsFigureLarge: Font { ThemeSettings.shared.choices.figures.figureLarge }
    static var mtsData: Font { ThemeSettings.shared.choices.figures.data }
}
