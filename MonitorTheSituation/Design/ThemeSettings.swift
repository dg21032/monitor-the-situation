import Foundation
import Observation
import SwiftUI
import UIKit

// MARK: - Choices

enum ThemePalette: String, Codable, CaseIterable, Identifiable, Sendable {
    case matte, graphite, fathom, bivouac, dune, blackout
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum ThemeAccent: String, Codable, CaseIterable, Identifiable, Sendable {
    case signal, amber, ember, rose, violet, sky, teal, mint, custom
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    static let presets: [ThemeAccent] = allCases.filter { $0 != .custom }

    /// Nil for `custom`, whose color is stored in the choices.
    var hex: UInt32? {
        switch self {
        case .signal: 0xE6F24A
        case .amber: 0xFFB000
        case .ember: 0xFF6B2C
        case .rose: 0xF2557A
        case .violet: 0x8B6CF6
        case .sky: 0x3AA0FF
        case .teal: 0x14B8A6
        case .mint: 0x6EE7A0
        case .custom: nil
        }
    }
}

enum ThemePair: String, Codable, CaseIterable, Identifiable, Sendable {
    case greenRed, blueOrange, redGreen, ink
    var id: String { rawValue }
    var label: String {
        switch self {
        case .greenRed: "Green up, red down"
        case .blueOrange: "Blue up, orange down"
        case .redGreen: "Red up, green down"
        case .ink: "Ink only"
        }
    }
    var note: String {
        switch self {
        case .greenRed: "Common in the US and Europe"
        case .blueOrange: "Safe for color blindness"
        case .redGreen: "Used in East Asia"
        case .ink: "The sign shows direction"
        }
    }
}

enum ThemeDensity: String, Codable, CaseIterable, Identifiable, Sendable {
    case compact, standard, roomy
    var id: String { rawValue }
    var label: String { rawValue.capitalized }
    var gap: CGFloat { self == .compact ? 6 : self == .roomy ? 12 : 8 }
    var gutter: CGFloat { self == .compact ? 8 : self == .roomy ? 16 : 12 }
    var heightScale: CGFloat { self == .compact ? 0.88 : self == .roomy ? 1.15 : 1 }
}

enum ThemeFigures: String, Codable, CaseIterable, Identifiable, Sendable {
    case mono, rounded, helvetica
    var id: String { rawValue }
    var label: String {
        switch self {
        case .mono: "SF Mono"
        case .rounded: "Rounded"
        case .helvetica: "Helvetica"
        }
    }

    var figure: Font {
        switch self {
        case .mono: .system(.subheadline, design: .monospaced).weight(.medium)
        case .rounded: .system(.subheadline, design: .rounded).weight(.medium).monospacedDigit()
        case .helvetica: .custom("HelveticaNeue-Medium", size: 15, relativeTo: .subheadline).monospacedDigit()
        }
    }

    var figureLarge: Font {
        switch self {
        case .mono: .system(.title2, design: .monospaced).weight(.medium)
        case .rounded: .system(.title2, design: .rounded).weight(.medium).monospacedDigit()
        case .helvetica: .custom("HelveticaNeue-Medium", size: 22, relativeTo: .title2).monospacedDigit()
        }
    }

    var data: Font {
        switch self {
        case .mono: .system(.caption, design: .monospaced)
        case .rounded: .system(.caption, design: .rounded).monospacedDigit()
        case .helvetica: .custom("HelveticaNeue", size: 12, relativeTo: .caption).monospacedDigit()
        }
    }
}

/// What the person picked. Appearance is separate, under the "appearance" key.
struct ThemeChoices: Codable, Equatable, Sendable {
    var palette: ThemePalette = .matte
    var accent: ThemeAccent = .signal
    var customAccent: String = "E6F24A"
    var pair: ThemePair = .greenRed
    var density: ThemeDensity = .standard
    var figures: ThemeFigures = .mono

    init() {}

    /// A missing or unknown value falls back to its default, so old and newer saves both load.
    init(from decoder: Decoder) throws {
        self.init()
        let values = try decoder.container(keyedBy: CodingKeys.self)
        palette = (try? values.decode(ThemePalette.self, forKey: .palette)) ?? palette
        accent = (try? values.decode(ThemeAccent.self, forKey: .accent)) ?? accent
        customAccent = (try? values.decode(String.self, forKey: .customAccent)) ?? customAccent
        pair = (try? values.decode(ThemePair.self, forKey: .pair)) ?? pair
        density = (try? values.decode(ThemeDensity.self, forKey: .density)) ?? density
        figures = (try? values.decode(ThemeFigures.self, forKey: .figures)) ?? figures
    }

    var accentHex: UInt32 {
        accent.hex ?? ColorMath.parse(customAccent) ?? 0xE6F24A
    }
}

// MARK: - Color math

/// WCAG contrast on 0xRRGGBB values.
enum ColorMath {
    static func parse(_ text: String) -> UInt32? {
        let digits = text.hasPrefix("#") ? String(text.dropFirst()) : text
        guard digits.count == 6, digits.allSatisfy(\.isHexDigit) else { return nil }
        return UInt32(digits, radix: 16)
    }

    static func string(_ hex: UInt32) -> String { String(format: "%06X", Int(hex)) }

    static func luminance(_ hex: UInt32) -> Double {
        func linear(_ byte: UInt32) -> Double {
            let value = Double(byte & 0xFF) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(hex >> 16) + 0.7152 * linear(hex >> 8) + 0.0722 * linear(hex)
    }

    static func contrast(_ a: UInt32, _ b: UInt32) -> Double {
        let first = luminance(a)
        let second = luminance(b)
        return (max(first, second) + 0.05) / (min(first, second) + 0.05)
    }

    static func mix(_ a: UInt32, _ b: UInt32, _ amount: Double) -> UInt32 {
        var result: UInt32 = 0
        for shift in [16, 8, 0] {
            let from = Double((a >> UInt32(shift)) & 0xFF)
            let to = Double((b >> UInt32(shift)) & 0xFF)
            result |= UInt32((from * (1 - amount) + to * amount).rounded()) << UInt32(shift)
        }
        return result
    }

    /// The color nearest to `color` (toward white on dark, black on light) that reaches `ratio` on every background.
    static func readable(_ color: UInt32, on backgrounds: [UInt32], ratio: Double) -> UInt32 {
        func passes(_ candidate: UInt32) -> Bool {
            backgrounds.allSatisfy { contrast(candidate, $0) >= ratio }
        }
        if passes(color) { return color }
        let target: UInt32 = luminance(backgrounds.first ?? 0) < 0.18 ? 0xFFFFFF : 0x000000
        for step in 1...20 {
            let candidate = mix(color, target, Double(step) / 20)
            if passes(candidate) { return candidate }
        }
        return target
    }

    /// Black or white, whichever contrasts more with `fill`.
    static func on(_ fill: UInt32) -> UInt32 {
        let black: UInt32 = 0x0B0B0A
        let white: UInt32 = 0xFFFFFF
        let choice = contrast(fill, black) >= contrast(fill, white) ? black : white
        // Mid tones can fall just short with the soft black.
        return contrast(fill, choice) >= 4.5 ? choice : 0x000000
    }
}

// MARK: - Resolved values

/// Every color of one theme in one appearance, as hex. Pure, so tests can check it.
struct ThemeSpec: Sendable {
    let background, surface, raised, line, ink, muted: UInt32
    let up, down, caution: UInt32
    let accent, onAccent, accentMark, accentEdge: UInt32
    let series: [UInt32]

    private struct Base {
        let background, surface, raised, line, ink, muted: UInt32
    }

    private static func base(_ palette: ThemePalette, dark: Bool) -> Base {
        switch palette {
        case .matte:
            dark ? Base(background: 0x050505, surface: 0x0E0E0D, raised: 0x191918, line: 0x2A2A28, ink: 0xF1EFE9, muted: 0x9A978F)
                : Base(background: 0xF3F2EE, surface: 0xFBFAF7, raised: 0xE9E7E1, line: 0xCFCCC4, ink: 0x0B0B0A, muted: 0x5C5A54)
        case .graphite:
            dark ? Base(background: 0x16181B, surface: 0x1E2125, raised: 0x282C31, line: 0x3A3F46, ink: 0xECEEF1, muted: 0x9DA3AC)
                : Base(background: 0xEDEEF0, surface: 0xF8F9FA, raised: 0xE1E3E6, line: 0xC5C8CD, ink: 0x14161A, muted: 0x525760)
        case .fathom:
            dark ? Base(background: 0x060B16, surface: 0x0C1424, raised: 0x142036, line: 0x243452, ink: 0xE8EEF8, muted: 0x8D9CB8)
                : Base(background: 0xECF0F5, surface: 0xF8FAFD, raised: 0xDEE5EE, line: 0xC0CBDA, ink: 0x0A1424, muted: 0x48566C)
        case .bivouac:
            dark ? Base(background: 0x12140C, surface: 0x1A1D11, raised: 0x252918, line: 0x3A4027, ink: 0xEDEFDF, muted: 0xA0A588)
                : Base(background: 0xEEEFE4, surface: 0xF8F9F0, raised: 0xE2E4D3, line: 0xC6C9B0, ink: 0x15180C, muted: 0x545840)
        case .dune:
            dark ? Base(background: 0x15110A, surface: 0x1E1910, raised: 0x2A2317, line: 0x413725, ink: 0xF3EBDA, muted: 0xAD9F84)
                : Base(background: 0xF2EADB, surface: 0xFBF5E9, raised: 0xE8DDC8, line: 0xD1C2A4, ink: 0x1D160B, muted: 0x655639)
        case .blackout:
            dark ? Base(background: 0x000000, surface: 0x000000, raised: 0x141414, line: 0x6B6B6B, ink: 0xFFFFFF, muted: 0xC4C4C4)
                : Base(background: 0xFFFFFF, surface: 0xFFFFFF, raised: 0xEBEBEB, line: 0x8A8A8A, ink: 0x000000, muted: 0x3D3D3D)
        }
    }

    init(_ choices: ThemeChoices, dark: Bool, increasedContrast: Bool = false) {
        let base = Self.base(choices.palette, dark: dark)
        background = base.background
        surface = base.surface
        raised = base.raised
        ink = base.ink
        line = increasedContrast ? ColorMath.mix(base.line, base.ink, 0.4) : base.line
        muted = increasedContrast ? ColorMath.mix(base.muted, base.ink, 0.45) : base.muted

        let grounds = [base.surface, base.background]
        let textRatio: Double = increasedContrast ? 7 : 4.5
        func text(_ color: UInt32) -> UInt32 { ColorMath.readable(color, on: grounds, ratio: textRatio) }

        let pair: (UInt32, UInt32)
        switch choices.pair {
        case .greenRed: pair = dark ? (0x5BC98A, 0xFF6A5C) : (0x1B7A46, 0xB3261E)
        case .blueOrange: pair = dark ? (0x6DB3FF, 0xFFA445) : (0x0B5FA5, 0xA04A00)
        case .redGreen: pair = dark ? (0xFF6A5C, 0x5BC98A) : (0xB3261E, 0x1B7A46)
        case .ink: pair = (base.ink, base.ink)
        }
        up = text(pair.0)
        down = text(pair.1)
        caution = text(dark ? 0xF0A43A : 0x9A5B00)

        let fill = choices.accentHex
        accent = fill
        onAccent = ColorMath.on(fill)
        accentMark = Self.mark(for: fill, choices: choices, dark: dark, increasedContrast: increasedContrast)
        // A fill that vanishes into the surface gets a visible border.
        accentEdge = ColorMath.contrast(fill, base.surface) >= 1.1 ? fill : accentMark

        series = dark ? [0x5AA9FF, 0xF0A43A, 0xC08BFF, 0x35CDB0, 0xFF7AA8]
            : [0x0B5FA5, 0xA85300, 0x7B3FB5, 0x00756A, 0xA3245C]
    }

    /// `fill` adjusted until it reads as text (and so also as a mark) on this theme.
    static func mark(for fill: UInt32, choices: ThemeChoices, dark: Bool, increasedContrast: Bool) -> UInt32 {
        let base = Self.base(choices.palette, dark: dark)
        // The original light mark for the default accent.
        let start: UInt32 = !dark && fill == 0xE6F24A ? 0x5F6600 : fill
        return ColorMath.readable(start, on: [base.surface, base.background, base.raised],
                                  ratio: increasedContrast ? 7 : 4.5)
    }
}

/// SwiftUI values built once per change. Colors follow light, dark and Increase Contrast by themselves.
struct ThemePaint {
    let background, surface, raised, line, ink, muted: Color
    let up, down, caution: Color
    let accent, onAccent, accentMark, accentEdge: Color
    let series: [Color]

    init(_ choices: ThemeChoices) {
        let light = ThemeSpec(choices, dark: false)
        let dark = ThemeSpec(choices, dark: true)
        let lightHigh = ThemeSpec(choices, dark: false, increasedContrast: true)
        let darkHigh = ThemeSpec(choices, dark: true, increasedContrast: true)
        func color(_ path: KeyPath<ThemeSpec, UInt32>) -> Color {
            Color.adaptive(light: light[keyPath: path], dark: dark[keyPath: path],
                           lightHigh: lightHigh[keyPath: path], darkHigh: darkHigh[keyPath: path])
        }
        background = color(\.background)
        surface = color(\.surface)
        raised = color(\.raised)
        line = color(\.line)
        ink = color(\.ink)
        muted = color(\.muted)
        up = color(\.up)
        down = color(\.down)
        caution = color(\.caution)
        accent = color(\.accent)
        onAccent = color(\.onAccent)
        accentMark = color(\.accentMark)
        accentEdge = color(\.accentEdge)
        series = light.series.indices.map { index in
            Color.adaptive(light: light.series[index], dark: dark.series[index],
                           lightHigh: light.series[index], darkHigh: dark.series[index])
        }
    }
}

// MARK: - Store

/// The saved theme. `Theme` reads it, so a view that reads `Theme` in its body updates on change.
@Observable
final class ThemeSettings {
    static let shared = ThemeSettings()
    static let key = "themeChoices"

    var choices: ThemeChoices {
        didSet {
            guard choices != oldValue else { return }
            paint = ThemePaint(choices)
            save()
        }
    }
    private(set) var paint: ThemePaint
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        let loaded = Self.load(defaults)
        self.defaults = defaults
        choices = loaded
        paint = ThemePaint(loaded)
    }

    static func load(_ defaults: UserDefaults) -> ThemeChoices {
        guard let data = defaults.data(forKey: key),
              let saved = try? JSONDecoder().decode(ThemeChoices.self, from: data) else { return ThemeChoices() }
        return saved
    }

    func reset() { choices = ThemeChoices() }

    private func save() {
        guard let data = try? JSONEncoder().encode(choices) else { return }
        defaults.set(data, forKey: Self.key)
    }
}
