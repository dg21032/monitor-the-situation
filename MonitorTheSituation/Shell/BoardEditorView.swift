import SwiftUI

/// Edits a draft copy of a board. Nothing changes until Save.
struct BoardEditorView: View {
    @Environment(BoardStore.self) private var boards
    @Environment(\.dismiss) private var dismiss

    @State private var original: Board
    @State private var draft: Board
    @State private var tracked: String
    @State private var muted: String
    @State private var isConfirmingDiscard = false

    init(board: Board) {
        _original = State(initialValue: board)
        _draft = State(initialValue: board)
        _tracked = State(initialValue: board.trackedTerms.joined(separator: ", "))
        _muted = State(initialValue: board.mutedTerms.joined(separator: ", "))
    }

    /// The draft with the term fields applied.
    private var result: Board {
        var board = draft
        board.trackedTerms = Self.terms(tracked)
        board.mutedTerms = Self.terms(muted)
        let name = board.name.trimmingCharacters(in: .whitespacesAndNewlines)
        board.name = name.isEmpty ? original.name : name
        if board.code.isEmpty { board.code = original.code }
        return board
    }

    private var isDirty: Bool { result != original }

    private static func terms(_ text: String) -> [String] {
        text.split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    var body: some View {
        NavigationStack {
            Form {
                boardSection
                colorSection
                termsSection
                modulesSection
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Edit board")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { cancel() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                }
            }
            .alert("Discard changes?", isPresented: $isConfirmingDiscard) {
                Button("Discard", role: .destructive) { dismiss() }
                Button("Keep editing", role: .cancel) {}
            }
        }
        .interactiveDismissDisabled(isDirty)
    }

    private var boardSection: some View {
        Section("Board") {
            TextField("Name", text: $draft.name)
            TextField("Code, up to 3 letters", text: $draft.code)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .onChange(of: draft.code) { _, new in
                    let clean = String(new.uppercased().filter(\.isLetter).prefix(3))
                    if clean != new { draft.code = clean }
                }
            Picker("Kind", selection: $draft.kind) {
                ForEach(BoardKind.allCases, id: \.self) { kind in
                    Text(kind.label).tag(kind)
                }
            }
            Stepper("Refresh every \(draft.refreshMinutes) min", value: $draft.refreshMinutes, in: 1...60)
        }
        .textCase(nil)
    }

    private var colorSection: some View {
        Section {
            BoardColorPicker(tint: $draft.tint)
        } header: {
            Text("Color")
        } footer: {
            Text("Colors this board's selected tab.")
        }
        .textCase(nil)
    }

    private var termsSection: some View {
        Section {
            TextField("Tracked terms", text: $tracked, axis: .vertical)
            TextField("Muted terms", text: $muted, axis: .vertical)
        } header: {
            Text("Terms")
        } footer: {
            Text("Separate with commas. Tracked terms rank higher. Items with muted terms are hidden.")
        }
        .textCase(nil)
    }

    private var modulesSection: some View {
        Section {
            ForEach($draft.modules) { $module in
                NavigationLink {
                    ModuleEditorView(module: $module)
                } label: {
                    moduleLabel(module)
                }
            }
            .onMove { offsets, destination in
                draft.modules.move(fromOffsets: offsets, toOffset: destination)
            }
            .onDelete { offsets in
                draft.modules.remove(atOffsets: offsets)
            }
            addMenu
        } header: {
            HStack {
                Text("Modules")
                Spacer()
                EditButton()
            }
        }
        .textCase(nil)
    }

    private func moduleLabel(_ module: Module) -> some View {
        HStack(spacing: Theme.gap) {
            Image(systemName: module.kind.symbol)
                .foregroundStyle(Theme.muted)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(module.title).font(.mtsBody)
                Text(module.kind.label).font(.mtsCaption).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
            Text(module.priority.label).font(.mtsData).foregroundStyle(Theme.muted)
        }
    }

    private var addMenu: some View {
        Menu("Add module") {
            ForEach(ModuleKind.allCases) { kind in
                Button(kind.label, systemImage: kind.symbol) {
                    draft.modules.append(Module(title: kind.label, kind: kind))
                }
            }
        }
    }

    private func cancel() {
        if isDirty {
            isConfirmingDiscard = true
        } else {
            dismiss()
        }
    }

    private func save() {
        var board = result
        // Notes are typed on the board itself, so keep the latest text.
        if let live = boards.board(board.id) {
            for index in board.modules.indices where board.modules[index].kind == .notes {
                if let current = live.modules.first(where: { $0.id == board.modules[index].id }) {
                    board.modules[index].config.note = current.config.note
                }
            }
        }
        boards.update(board)
        dismiss()
    }
}

private struct BoardColorPicker: View {
    @Binding var tint: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        LazyVGrid(columns: columns, spacing: Theme.gap) {
            SwatchOption(name: "App accent", isSelected: tint == nil, action: { tint = nil }) {
                swatch(Theme.accent)
            }
            ForEach(ThemeAccent.presets) { preset in
                presetOption(preset)
            }
        }
        ColorPicker("Custom color", selection: custom, supportsOpacity: false)
            .frame(minHeight: 44)
            .accessibilityValue(isCustom ? "Selected" : "Not selected")
    }

    private var columns: [GridItem] {
        Array(repeating: GridItem(.flexible(), spacing: Theme.gap), count: typeSize.isAccessibilitySize ? 2 : 4)
    }

    private var isCustom: Bool {
        guard let tint else { return false }
        return !ThemeAccent.presets.contains { $0.hex == ColorMath.parse(tint) }
    }

    private func presetOption(_ preset: ThemeAccent) -> some View {
        let hex = preset.hex ?? 0
        let isSelected = tint.flatMap(ColorMath.parse) == hex
        return SwatchOption(name: preset.label, isSelected: isSelected, action: { tint = ColorMath.string(hex) }) {
            swatch(Color(hex: hex))
        }
    }

    private func swatch(_ color: Color) -> some View {
        Rectangle().fill(color).frame(height: 24)
    }

    private var custom: Binding<Color> {
        Binding<Color>(
            get: { Color(hex: tint.flatMap(ColorMath.parse) ?? ThemeSettings.shared.choices.accentHex) },
            set: { color in
                let hex = color.rgbHex
                // The picker can report the color it was given. That is not a choice.
                if hex != (tint.flatMap(ColorMath.parse) ?? ThemeSettings.shared.choices.accentHex) {
                    tint = ColorMath.string(hex)
                }
            })
    }
}
