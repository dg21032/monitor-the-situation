import SwiftUI

/// Edits one module of the board draft. Only the fields its kind reads are shown.
struct ModuleEditorView: View {
    @Binding var module: Module
    @Environment(LibraryStore.self) private var library

    @State private var symbolsText: String

    init(module: Binding<Module>) {
        _module = module
        _symbolsText = State(initialValue: module.wrappedValue.config.symbols.joined(separator: ", "))
    }

    var body: some View {
        Form {
            generalSection
            configSections
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle(module.kind.label)
        .navigationBarTitleDisplayMode(.inline)
    }

    private var generalSection: some View {
        Section {
            TextField("Title", text: $module.title)
            Picker("Priority", selection: $module.priority) {
                ForEach(Priority.allCases) { priority in
                    Text(priority.label).tag(priority)
                }
            }
            Picker("Size", selection: $module.span) {
                ForEach(ModuleSpan.allCases) { span in
                    Text(span.label).tag(span)
                }
            }
        } footer: {
            Text(module.kind.summary)
        }
    }

    @ViewBuilder private var configSections: some View {
        switch module.kind {
        case .watchlist:
            symbolsSection(title: "Symbols", prompt: "NVDA, ^GSPC, BTC-USD", limit: nil)
        case .chart:
            symbolsSection(title: "Symbol", prompt: "^GSPC", limit: 1)
            rangeSection
        case .compare:
            symbolsSection(title: "Symbols, up to 5", prompt: "NVDA, AMD, ^GSPC", limit: 5)
            rangeSection
        case .feed:
            sourceSections
        case .media:
            querySection
            sourceSections
        case .situation, .volume:
            querySection
        case .clocks:
            TimeZoneSection(ids: $module.config.timeZoneIDs)
        case .traffic:
            Section("Region") {
                Picker("Region", selection: $module.config.query) {
                    ForEach(TrafficRegion.all) { region in
                        Text(region.name).tag(region.id)
                    }
                }
            }
            .textCase(nil)
        case .portfolio, .world, .calendar, .hazards, .notes:
            EmptyView()
        }
    }

    private func symbolsSection(title: String, prompt: String, limit: Int?) -> some View {
        Section(title) {
            TextField(prompt, text: $symbolsText)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .onChange(of: symbolsText) { _, new in
                    let all = new.uppercased()
                        .split(whereSeparator: { $0 == "," || $0.isWhitespace })
                        .map(String.init)
                    module.config.symbols = limit.map { Array(all.prefix($0)) } ?? all
                }
        }
        .textCase(nil)
    }

    private var rangeSection: some View {
        Section("Range") {
            Picker("Range", selection: $module.config.range) {
                ForEach(ChartRange.allCases) { range in
                    Text(range.rawValue).tag(range)
                }
            }
            .pickerStyle(.segmented)
        }
        .textCase(nil)
    }

    private var querySection: some View {
        Section {
            TextField("Search terms", text: $module.config.query)
                .autocorrectionDisabled()
        } header: {
            Text("Query")
        } footer: {
            Text("Use OR between alternatives.")
        }
        .textCase(nil)
    }

    private var sourceSections: some View {
        ForEach(FeedSource.Category.allCases) { category in
            let sources = library.sources.filter { $0.category == category }
            if !sources.isEmpty {
                Section(category.rawValue) {
                    ForEach(sources) { source in
                        sourceRow(source)
                    }
                }
                .textCase(nil)
            }
        }
    }

    private func sourceRow(_ source: FeedSource) -> some View {
        let isOn = module.config.sourceIDs.contains(source.id)
        return Button {
            if isOn {
                module.config.sourceIDs.removeAll { $0 == source.id }
            } else {
                module.config.sourceIDs.append(source.id)
            }
        } label: {
            HStack {
                Text(source.name).foregroundStyle(Theme.ink)
                Spacer()
                if isOn {
                    Image(systemName: "checkmark").foregroundStyle(Theme.accentMark)
                }
            }
        }
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

private struct TimeZoneSection: View {
    @Binding var ids: [String]

    var body: some View {
        Section("Time zones") {
            ForEach(ids, id: \.self) { id in
                Text(id.replacingOccurrences(of: "_", with: " "))
            }
            .onDelete { offsets in
                ids.remove(atOffsets: offsets)
            }
            .onMove { offsets, destination in
                ids.move(fromOffsets: offsets, toOffset: destination)
            }
            NavigationLink("Add time zone") {
                TimeZonePicker(ids: $ids)
            }
        }
        .textCase(nil)
    }
}

private struct TimeZonePicker: View {
    @Binding var ids: [String]
    @Environment(\.dismiss) private var dismiss
    @State private var search = ""

    private var matches: [String] {
        let wanted = search.replacingOccurrences(of: " ", with: "_")
        return TimeZone.knownTimeZoneIdentifiers.filter { id in
            !ids.contains(id) && (wanted.isEmpty || id.localizedCaseInsensitiveContains(wanted))
        }
    }

    var body: some View {
        List(matches, id: \.self) { id in
            Button(id.replacingOccurrences(of: "_", with: " ")) {
                ids.append(id)
                dismiss()
            }
        }
        .searchable(text: $search)
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Add time zone")
        .navigationBarTitleDisplayMode(.inline)
    }
}
