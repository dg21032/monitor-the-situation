import SwiftUI

/// Theme and colors. Every choice applies and saves at once.
struct ThemeSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var scheme
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.verticalSizeClass) private var heightClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @AppStorage("appearance") private var appearance = "dark"
    @State private var wanted: ProFeature?

    private var plan: Plan { ProStore.shared.plan }

    private var settings: ThemeSettings { .shared }
    private var choices: ThemeChoices { settings.choices }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if pinsPreview {
                    ThemePreview().padding(Theme.gutter)
                    Hairline()
                }
                choiceList
            }
            .background(Theme.background)
            .navigationTitle("Theme and colors")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(preferredScheme)
        .proSheet($wanted)
    }

    /// A pinned preview would leave no room on a short display or with very large text.
    private var pinsPreview: Bool { !typeSize.isAccessibilitySize && heightClass != .compact }

    private var preferredScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "system": return nil
        default: return .dark
        }
    }

    private var choiceList: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if !pinsPreview { ThemePreview() }
                appearanceSection
                paletteSection
                accentSection
                pairSection
                densitySection
                figureSection
                resetButton
            }
            .padding(Theme.gutter)
        }
    }

    // MARK: Sections

    private var appearanceSection: some View {
        section("Appearance") {
            appearanceOption("System", tag: "system", symbol: "circle.lefthalf.filled")
            appearanceOption("Dark", tag: "dark", symbol: "moon")
            appearanceOption("Light", tag: "light", symbol: "sun.max")
        }
    }

    private var paletteSection: some View {
        section("Palette") {
            ForEach(ThemePalette.allCases) { palette in
                paletteOption(palette)
            }
        }
    }

    private var accentSection: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            section("Accent") {
                ForEach(ThemeAccent.allCases) { accent in
                    accentOption(accent)
                }
            }
            if plan.isPro {
                ColorPicker("Custom accent color", selection: customColor, supportsOpacity: false)
                    .font(.mtsBody)
                    .foregroundStyle(Theme.ink)
                    .frame(minHeight: 44)
            }
        }
    }

    private var pairSection: some View {
        section("Gains and losses") {
            ForEach(ThemePair.allCases) { pair in
                pairOption(pair)
            }
        }
    }

    private var densitySection: some View {
        section("Density") {
            ForEach(ThemeDensity.allCases) { density in
                densityOption(density)
            }
        }
    }

    private var figureSection: some View {
        section("Figures") {
            ForEach(ThemeFigures.allCases) { figures in
                figureOption(figures)
            }
        }
    }

    private var resetButton: some View {
        Button("Reset to defaults", systemImage: "arrow.counterclockwise") {
            settings.reset()
            appearance = "dark"
        }
        .buttonStyle(SquareButtonStyle())
    }

    private func section<Options: View>(_ title: String, @ViewBuilder options: () -> Options) -> some View {
        let content = options()
        return VStack(alignment: .leading, spacing: Theme.gap) {
            Text(title)
                .font(.mtsHeadline)
                .foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: columns, spacing: Theme.gap) {
                content
            }
        }
    }

    private var columns: [GridItem] {
        let count = sizeClass == .regular ? 4 : 2
        return Array(repeating: GridItem(.flexible(), spacing: Theme.gap, alignment: .top), count: count)
    }

    // MARK: Options

    private func choose(_ isAllowed: Bool, _ change: () -> Void) {
        if isAllowed { change() } else { wanted = .themes }
    }

    private func appearanceOption(_ name: String, tag: String, symbol: String) -> some View {
        SwatchOption(name: name, isSelected: appearance == tag, action: { appearance = tag }) {
            Image(systemName: symbol)
                .font(.mtsTitle)
                .foregroundStyle(Theme.ink)
                .frame(height: 28)
        }
    }

    private func paletteOption(_ palette: ThemePalette) -> some View {
        var sample = choices
        sample.palette = palette
        let spec = ThemeSpec(sample, dark: scheme == .dark)
        return SwatchOption(name: palette.label, note: plan.allows(palette) ? nil : "Pro", isSelected: choices.palette == palette,
                            action: { choose(plan.allows(palette)) { settings.choices.palette = palette } }) {
            HStack(spacing: 0) {
                ForEach(Array([spec.background, spec.surface, spec.line, spec.muted, spec.ink].enumerated()), id: \.offset) { _, hex in
                    Rectangle().fill(Color(hex: hex))
                }
            }
            .frame(height: 28)
            .overlay(Rectangle().strokeBorder(Theme.line, lineWidth: 1))
        }
    }

    private func accentOption(_ accent: ThemeAccent) -> some View {
        let fill = accent.hex ?? ColorMath.parse(choices.customAccent) ?? 0xE6F24A
        let isFree = accent != .custom || plan.isPro
        return SwatchOption(name: accent.label, note: isFree ? nil : "Pro", isSelected: choices.accent == accent,
                            action: { choose(isFree) { settings.choices.accent = accent } }) {
            Text("Live")
                .font(.mtsCaption)
                .foregroundStyle(Color(hex: ColorMath.on(fill)))
                .frame(maxWidth: .infinity, minHeight: 28)
                .background(Color(hex: fill))
        }
    }

    private var customColor: Binding<Color> {
        Binding<Color>(
            get: { Color(hex: ColorMath.parse(ThemeSettings.shared.choices.customAccent) ?? 0xE6F24A) },
            set: { color in
                let text = ColorMath.string(color.rgbHex)
                // The picker can report the color it was given. That is not a choice.
                guard text != ThemeSettings.shared.choices.customAccent else { return }
                var next = ThemeSettings.shared.choices
                next.customAccent = text
                next.accent = .custom
                ThemeSettings.shared.choices = next
            })
    }

    private func pairOption(_ pair: ThemePair) -> some View {
        var sample = choices
        sample.pair = pair
        let spec = ThemeSpec(sample, dark: scheme == .dark)
        return SwatchOption(name: pair.label, note: pair.note, isSelected: choices.pair == pair,
                            action: { settings.choices.pair = pair }) {
            HStack {
                Text(Fmt.percent(1.2)).foregroundStyle(Color(hex: spec.up))
                Spacer(minLength: 4)
                Text(Fmt.percent(-0.8)).foregroundStyle(Color(hex: spec.down))
                    .fontWeight(pair == .ink ? .bold : nil)
            }
            .font(.mtsData)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(minHeight: 28)
        }
    }

    private func densityOption(_ density: ThemeDensity) -> some View {
        SwatchOption(name: density.label, isSelected: choices.density == density,
                     action: { settings.choices.density = density }) {
            VStack(spacing: density.gap / 2) {
                ForEach(0..<(density == .compact ? 4 : density == .standard ? 3 : 2), id: \.self) { _ in
                    Rectangle().fill(Theme.muted).frame(height: 3)
                }
            }
            .frame(height: 30)
        }
    }

    private func figureOption(_ figures: ThemeFigures) -> some View {
        SwatchOption(name: figures.label, note: plan.allows(figures) ? nil : "Pro", isSelected: choices.figures == figures,
                     action: { choose(plan.allows(figures)) { settings.choices.figures = figures } }) {
            Text(Fmt.price(1284.50))
                .font(figures.figure)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(minHeight: 28)
        }
    }
}

/// A small board built from the real components, with sample values.
private struct ThemePreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            HStack(spacing: 4) {
                Button {} label: { Text("FAV") }.buttonStyle(SquareButtonStyle(isOn: true))
                Button {} label: { Text("MKT") }.buttonStyle(SquareButtonStyle())
                Spacer(minLength: 0)
                StatusTag(status: .new)
                StatusTag(status: .escalating)
            }
            TilePanel(title: "Watchlist", detail: "2m", priority: .primary) {
                rows
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.gap)
        .background(Theme.background)
        .overlay(Rectangle().strokeBorder(Theme.line, lineWidth: 1))
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .allowsHitTesting(false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Preview of a board with sample values")
    }

    private var rows: some View {
        VStack(spacing: Theme.gap) {
            row("ACME", price: 184.20, percent: 1.24)
            row("GLOBEX", price: 72.05, percent: -0.83)
            seriesBar
        }
        .padding(10)
    }

    private func row(_ symbol: String, price: Double, percent: Double) -> some View {
        HStack {
            Text(symbol).font(.mtsFigure).foregroundStyle(Theme.ink)
            Spacer()
            Text(Fmt.price(price)).font(.mtsFigure).foregroundStyle(Theme.ink)
            Text(Fmt.percent(percent))
                .font(.mtsData)
                .fontWeight(Theme.changeWeight(percent))
                .foregroundStyle(Theme.change(percent))
                .frame(minWidth: 64, alignment: .trailing)
        }
    }

    private var seriesBar: some View {
        HStack(spacing: 2) {
            ForEach(Array(Theme.series.enumerated()), id: \.offset) { _, color in
                Rectangle().fill(color).frame(height: 3)
            }
        }
    }
}
