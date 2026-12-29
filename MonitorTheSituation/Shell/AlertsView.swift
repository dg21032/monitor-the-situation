import SwiftUI
import UIKit

/// The kinds of alert, in the words shown in the form.
enum AlertKind: String, CaseIterable, Identifiable {
    case above, below, move, reach, word, news, traffic, quake
    var id: String { rawValue }
    var label: String {
        switch self {
        case .above: "Price goes above"
        case .below: "Price goes below"
        case .move: "Moves in a day"
        case .reach: "Story reaches"
        case .word: "Word appears"
        case .news: "Board has news"
        case .traffic: "Strange ship or plane traffic"
        case .quake: "Earthquake at least"
        }
    }
    var needsSymbol: Bool { self == .above || self == .below || self == .move }
}

/// What the add form holds, and the condition it makes once it is complete.
struct AlertDraft {
    var kind: AlertKind = .above
    var symbol = ""
    var number = ""
    var outlets = 3
    var term = ""
    var boardID: UUID?
    var regionID = TrafficRegion.all[0].id
    var magnitude = 6.0

    var cleanSymbol: String { symbol.trimmingCharacters(in: .whitespacesAndNewlines).uppercased() }
    private var cleanTerm: String { term.trimmingCharacters(in: .whitespacesAndNewlines) }

    static func value(_ text: String, locale: Locale = .current) -> Double? {
        let decimal = locale.decimalSeparator ?? "."
        var plain = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let grouping = locale.groupingSeparator { plain = plain.replacingOccurrences(of: grouping, with: "") }
        plain = plain.replacingOccurrences(of: decimal, with: ".")
        guard let value = Double(plain), value.isFinite, value > 0 else { return nil }
        return value
    }

    /// What is still missing, or nil when the alert can be added.
    var problem: String? {
        if kind.needsSymbol {
            let allowed = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-^=")
            let symbol = cleanSymbol
            if symbol.isEmpty || symbol.count > 15 || !symbol.unicodeScalars.allSatisfy({ allowed.contains($0) }) {
                return "Enter a symbol, such as AAPL."
            }
            if Self.value(number) == nil {
                return kind == .move ? "Enter a percent above zero." : "Enter a price above zero."
            }
        }
        if kind == .word && FeedStore.terms(in: cleanTerm).isEmpty { return "Enter a word or phrase." }
        if kind == .news && boardID == nil { return "Choose a board." }
        return nil
    }

    var condition: AlertRule.Condition? {
        guard problem == nil else { return nil }
        switch kind {
        case .above: return Self.value(number).map { .priceAbove(symbol: cleanSymbol, price: $0) }
        case .below: return Self.value(number).map { .priceBelow(symbol: cleanSymbol, price: $0) }
        case .move: return Self.value(number).map { .dayMove(symbol: cleanSymbol, percent: $0) }
        case .reach: return .storyReach(boardID: boardID, outlets: outlets)
        case .word: return .mention(boardID: boardID, term: cleanTerm)
        case .news: return boardID.map { .boardUpdate(boardID: $0) }
        case .traffic: return .traffic(regionID: regionID)
        case .quake: return .quake(magnitude: magnitude)
        }
    }
}

enum AlertWording {
    static func sentence(_ condition: AlertRule.Condition, boards: [Board]) -> String {
        switch condition {
        case .priceAbove(let symbol, let price):
            return "Tells you when \(symbol) goes above \(Fmt.price(price))."
        case .priceBelow(let symbol, let price):
            return "Tells you when \(symbol) goes below \(Fmt.price(price))."
        case .dayMove(let symbol, let percent):
            return "Tells you when \(symbol) moves \(percent.formatted())% or more in a day, up or down. Once a day."
        case .storyReach(let boardID, let outlets):
            return "Tells you when a story on \(name(boardID, boards)) is carried by \(outlets) or more outlets."
        case .mention(let boardID, let term):
            return "Tells you when a new item on \(name(boardID, boards)) mentions \(term)."
        case .boardUpdate(let boardID):
            return "Tells you when \(name(boardID, boards)) has new or escalating stories."
        case .story(let boardID, _, let title):
            return "Tells you when \"\(title)\" on \(name(boardID, boards)) gains 2 or more outlets or starts escalating."
        case .quake(let magnitude):
            return "Tells you about new earthquakes of magnitude \(magnitude.formatted()) or more, from boards with a hazard map."
        case .traffic(let regionID):
            let region = TrafficRegion.preset(regionID)?.name ?? "an unknown area"
            return "Tells you when ship or plane traffic around \(region) looks unusual. Once a day for each finding."
        }
    }

    private static func name(_ boardID: UUID?, _ boards: [Board]) -> String {
        guard let boardID else { return "any board" }
        return boards.first { $0.id == boardID }?.name ?? "a deleted board"
    }
}

struct AlertsView: View {
    @Environment(AlertStore.self) private var alerts
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var isExplaining = false

    var body: some View {
        NavigationStack {
            Form {
                if alerts.permission == .denied { PermissionOffSection() }
                AlertHitsSection()
                AlertRulesSection(turnedOn: askIfNeeded)
                addSection
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Alerts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .task { await alerts.refreshPermission() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await alerts.refreshPermission() } }
        }
        .onDisappear { alerts.markRead() }
        .notificationPrompts(isExplaining: $isExplaining)
    }

    private var addSection: some View {
        Section {
            NavigationLink {
                AlertFormView(added: askIfNeeded)
            } label: {
                Label("Add alert", systemImage: "plus")
                    .font(.mtsHeadline)
                    .frame(minHeight: 44)
            }
            if alerts.permission == .notAsked && alerts.rules.contains(where: \.isOn) {
                Button("Turn on notifications") { isExplaining = true }
                    .frame(minHeight: 44)
            }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("While the app is closed, iOS decides when to check. Alerts can be hours late.")
                Text("Prices are delayed and are not investment advice.")
            }
        }
        .textCase(nil)
    }

    private func askIfNeeded() {
        if alerts.permission == .notAsked { isExplaining = true }
    }
}

private struct PermissionOffSection: View {
    @Environment(\.openURL) private var openURL

    var body: some View {
        Section {
            Text("Notifications are off for this app, so alerts only show on this screen.")
                .font(.mtsBody)
            Button("Open notification settings") {
                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
            }
            .frame(minHeight: 44)
        }
    }
}

private struct AlertHitsSection: View {
    @Environment(AlertStore.self) private var alerts

    var body: some View {
        Section("Recent") {
            if alerts.hits.isEmpty {
                Text("Nothing yet. Add an alert and what it finds shows here.")
                    .font(.mtsBody)
                    .foregroundStyle(Theme.muted)
            }
            ForEach(alerts.hits) { hit in
                AlertHitRow(hit: hit, isUnread: alerts.isUnread(hit.id))
            }
        }
        .textCase(nil)
    }
}

private struct AlertHitRow: View {
    @Environment(BoardStore.self) private var boards
    @Environment(\.openURL) private var openURL
    let hit: AlertHit
    let isUnread: Bool

    var body: some View {
        HStack(spacing: 8) {
            if boards.board(hit.boardID) != nil {
                Button {
                    if let id = hit.boardID { AppRouter.shared.open(id) }
                } label: {
                    summary
                }
                .buttonStyle(.plain)
                .accessibilityHint("Opens the board")
            } else {
                summary
            }
            if let url = hit.url {
                Button {
                    openURL(url)
                } label: {
                    Image(systemName: "arrow.up.right")
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Open story")
            }
        }
    }

    private var summary: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if isUnread {
                    Rectangle().fill(Theme.accentMark).frame(width: 6, height: 6)
                        .accessibilityLabel("Unread")
                }
                Text(hit.title).font(.mtsHeadline).foregroundStyle(Theme.ink)
            }
            Text(hit.detail).font(.mtsBody).foregroundStyle(Theme.muted)
            Text(hit.date.formatted(date: .abbreviated, time: .shortened))
                .font(.mtsData)
                .foregroundStyle(Theme.muted)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct AlertRulesSection: View {
    @Environment(AlertStore.self) private var alerts
    @Environment(BoardStore.self) private var boards
    @State private var wanted: ProFeature?
    let turnedOn: @MainActor () -> Void

    var body: some View {
        Section {
            if alerts.rules.isEmpty {
                Text("No alerts. Use Add alert below.")
                    .font(.mtsBody)
                    .foregroundStyle(Theme.muted)
            }
            ForEach(alerts.rules) { rule in
                row(rule)
            }
            .onDelete { (offsets: IndexSet) in
                let ids = offsets.map { alerts.rules[$0].id }
                for id in ids { alerts.delete(id) }
            }
        } header: {
            Text("Your alerts").proSheet($wanted)
        } footer: {
            if !alerts.rules.isEmpty { Text("Swipe to remove one.") }
        }
        .textCase(nil)
    }

    private func row(_ rule: AlertRule) -> some View {
        Toggle(isOn: isOn(rule)) {
            Text(AlertWording.sentence(rule.condition, boards: boards.boards))
                .font(.mtsBody)
        }
        .tint(Theme.accentMark)
        .frame(minHeight: 44)
    }

    private func isOn(_ rule: AlertRule) -> Binding<Bool> {
        Binding(get: { rule.isOn }, set: { (value: Bool) in
            if value, !alerts.hasRoom { wanted = .alerts; return }
            var next = rule
            next.isOn = value
            alerts.update(next)
            if value { turnedOn() }
        })
    }
}

private struct AlertFormView: View {
    @Environment(AlertStore.self) private var alerts
    @Environment(BoardStore.self) private var boards
    @Environment(FeedStore.self) private var feed
    @Environment(\.dismiss) private var dismiss
    @State private var draft = AlertDraft()
    @State private var wanted: ProFeature?
    let added: @MainActor () -> Void

    var body: some View {
        Form {
            Section {
                Picker("Tell me when", selection: $draft.kind) {
                    ForEach(AlertKind.allCases) { kind in
                        Text(kind.label).tag(kind)
                    }
                }
                fields
            }
            previewSection
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Add alert")
        .proSheet($wanted)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    add()
                } label: {
                    Label("Add", systemImage: "checkmark")
                }
                .disabled(draft.condition == nil)
            }
        }
        .onChange(of: draft.kind) { _, _ in
            draft.number = ""
        }
    }

    @ViewBuilder private var fields: some View {
        switch draft.kind {
        case .above, .below:
            symbolField
            numberField("Price")
        case .move:
            symbolField
            numberField("Percent, such as 3")
        case .reach:
            Stepper("\(draft.outlets) outlets", value: $draft.outlets, in: 2...10)
            boardPicker
        case .word:
            TextField("Word or phrase", text: $draft.term)
                .autocorrectionDisabled()
            boardPicker
        case .news:
            Picker("Board", selection: $draft.boardID) {
                Text("Choose a board").tag(UUID?.none)
                ForEach(boards.boards) { board in
                    Text(board.name).tag(UUID?.some(board.id))
                }
            }
        case .traffic:
            Picker("Region", selection: $draft.regionID) {
                ForEach(TrafficRegion.all) { region in
                    Text(region.name).tag(region.id)
                }
            }
        case .quake:
            Stepper("Magnitude \(draft.magnitude.formatted())", value: $draft.magnitude, in: 4.5...8, step: 0.5)
        }
    }

    private var symbolField: some View {
        TextField("Symbol, such as AAPL", text: $draft.symbol)
            .textInputAutocapitalization(.characters)
            .autocorrectionDisabled()
    }

    private func numberField(_ title: String) -> some View {
        TextField(title, text: $draft.number)
            .keyboardType(.decimalPad)
            .font(.mtsFigure)
    }

    private var boardPicker: some View {
        Picker("Board", selection: $draft.boardID) {
            Text("Every board").tag(UUID?.none)
            ForEach(boards.boards) { board in
                Text(board.name).tag(UUID?.some(board.id))
            }
        }
    }

    private var previewSection: some View {
        Section("What happens") {
            if let condition = draft.condition {
                Text(AlertWording.sentence(condition, boards: boards.boards)).font(.mtsBody)
                if let note = priceNote(condition) {
                    Text(note).font(.mtsCaption).foregroundStyle(Theme.muted)
                }
            } else {
                Text(draft.problem ?? "").font(.mtsBody).foregroundStyle(Theme.muted)
            }
        }
        .textCase(nil)
    }

    private func priceNote(_ condition: AlertRule.Condition) -> String? {
        guard let symbol = AlertStore.symbol(of: condition), let quote = feed.quotes[symbol] else { return nil }
        let last = "Last price \(Fmt.price(quote.price))."
        switch condition {
        case .priceAbove(_, let price) where quote.price > price,
             .priceBelow(_, let price) where quote.price < price:
            return last + " It is already past that, so you are told at the next check with a newer price."
        default:
            return last
        }
    }

    private func add() {
        guard let condition = draft.condition else { return }
        guard alerts.hasRoom else { wanted = .alerts; return }
        alerts.add(AlertRule(condition: condition))
        dismiss()
        added()
    }
}
