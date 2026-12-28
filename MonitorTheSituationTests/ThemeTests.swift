import XCTest
@testable import MonitorTheSituation

final class ThemeTests: XCTestCase {
    private func luminance(_ hex: UInt32) -> Double {
        let parts = [(hex >> 16) & 0xFF, (hex >> 8) & 0xFF, hex & 0xFF].map { byte -> Double in
            let value = Double(byte) / 255
            return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
    }

    private func ratio(_ a: UInt32, _ b: UInt32) -> Double {
        let values = [luminance(a), luminance(b)].sorted()
        return (values[1] + 0.05) / (values[0] + 0.05)
    }

    private func check(_ choices: ThemeChoices, dark: Bool, high: Bool) {
        let spec = ThemeSpec(choices, dark: dark, increasedContrast: high)
        let name = "\(choices.palette) \(choices.accent) \(choices.customAccent) \(choices.pair) dark \(dark) high \(high)"
        for ground in [spec.background, spec.surface] {
            XCTAssertGreaterThanOrEqual(ratio(spec.ink, ground), 7, name)
            XCTAssertGreaterThanOrEqual(ratio(spec.muted, ground), 4.5, name)
            XCTAssertGreaterThanOrEqual(ratio(spec.up, ground), 4.5, name)
            XCTAssertGreaterThanOrEqual(ratio(spec.down, ground), 4.5, name)
            XCTAssertGreaterThanOrEqual(ratio(spec.caution, ground), 4.5, name)
            XCTAssertGreaterThanOrEqual(ratio(spec.accentMark, ground), 4.5, name)
            for color in spec.series {
                XCTAssertGreaterThanOrEqual(ratio(color, ground), 3, name)
            }
        }
        XCTAssertGreaterThanOrEqual(ratio(spec.onAccent, spec.accent), 4.5, name)
        XCTAssertEqual(Set(spec.series).count, 5, name)
    }

    func testEveryPaletteAccentAndPair() {
        for palette in ThemePalette.allCases {
            for accent in ThemeAccent.presets {
                for pair in ThemePair.allCases {
                    var choices = ThemeChoices()
                    choices.palette = palette
                    choices.accent = accent
                    choices.pair = pair
                    for dark in [false, true] {
                        check(choices, dark: dark, high: false)
                        check(choices, dark: dark, high: true)
                    }
                }
            }
        }
    }

    func testAwkwardCustomAccentsStayReadable() {
        for custom in ["000000", "FFFFFF", "777777", "7A7A7A", "0000FF", "FF0000", "0E0E0D", "FBFAF7"] {
            for palette in ThemePalette.allCases {
                var choices = ThemeChoices()
                choices.palette = palette
                choices.accent = .custom
                choices.customAccent = custom
                check(choices, dark: false, high: false)
                check(choices, dark: true, high: false)
            }
        }
    }

    func testDefaultsKeepTheOriginalColors() {
        let light = ThemeSpec(ThemeChoices(), dark: false)
        let dark = ThemeSpec(ThemeChoices(), dark: true)
        XCTAssertEqual(dark.surface, 0x0E0E0D)
        XCTAssertEqual(dark.accentMark, 0xE6F24A)
        XCTAssertEqual(light.accentMark, 0x5F6600)
        XCTAssertEqual(light.up, 0x1B7A46)
        XCTAssertEqual(light.down, 0xB3261E)
    }

    func testOnAccentPicksTheStrongerSide() {
        XCTAssertEqual(ColorMath.on(0xE6F24A), 0x0B0B0A)
        XCTAssertEqual(ColorMath.on(0x1A1A80), 0xFFFFFF)
    }

    func testDecodingToleratesMissingAndUnknownValues() throws {
        let data = Data(#"{"palette":"dune","accent":"not-a-color","extra":1}"#.utf8)
        let choices = try JSONDecoder().decode(ThemeChoices.self, from: data)
        XCTAssertEqual(choices.palette, .dune)
        XCTAssertEqual(choices.accent, .signal)
        XCTAssertEqual(choices.pair, .greenRed)
        XCTAssertEqual(choices.density, .standard)
    }

    func testChoicesAreSavedAndReset() throws {
        let suite = "theme-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let settings = ThemeSettings(defaults: defaults)
        settings.choices.density = .roomy
        XCTAssertEqual(ThemeSettings.load(defaults).density, .roomy)
        settings.reset()
        XCTAssertEqual(ThemeSettings.load(defaults), ThemeChoices())
    }

    func testTintFallsBackWithoutAUsableColor() {
        var board = Board(name: "Test", code: "TST", symbol: "star", kind: .standing, modules: [])
        XCTAssertNil(Theme.tintHex(board))
        board.tint = "nonsense"
        XCTAssertNil(Theme.tintHex(board))
        board.tint = "#3AA0FF"
        XCTAssertEqual(Theme.tintHex(board), 0x3AA0FF)
    }
}
