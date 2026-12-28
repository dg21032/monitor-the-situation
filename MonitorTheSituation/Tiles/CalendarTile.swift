import SwiftUI
import EventKit
import EventKitUI

/// How events are placed on the user's own days.
enum CalendarFormat {
    /// Start of the local day. An event without a time keeps its Eastern calendar date.
    static func day(of event: EconomicEvent, calendar: Calendar = .current) -> Date {
        if event.hasTime { return calendar.startOfDay(for: event.date) }
        var source = Calendar(identifier: .gregorian)
        source.timeZone = CalendarClient.eastern
        let parts = source.dateComponents([.year, .month, .day], from: event.date)
        var local = Calendar(identifier: .gregorian)
        local.timeZone = calendar.timeZone
        return local.date(from: parts) ?? calendar.startOfDay(for: event.date)
    }

    static func isUpcoming(_ event: EconomicEvent, now: Date, calendar: Calendar = .current) -> Bool {
        if event.hasTime { return event.date >= now }
        return day(of: event, calendar: calendar) >= calendar.startOfDay(for: now)
    }

    /// "in 25m" or "in 2h", only within a day of a timed event.
    static func countdown(to event: EconomicEvent, now: Date) -> String? {
        let seconds = event.date.timeIntervalSince(now)
        guard event.hasTime, seconds > 0, seconds < 86_400 else { return nil }
        if seconds < 3600 { return "in \(max(1, Int(seconds / 60)))m" }
        return "in \(Int(seconds / 3600))h"
    }

    static func shortDay(_ event: EconomicEvent) -> String {
        day(of: event).formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day())
    }

    static func time(_ event: EconomicEvent) -> String {
        event.hasTime ? Fmt.clock(event.date) : "Time not given"
    }
}

/// Square mark for high importance. The row's spoken label carries the words.
private struct ImportanceMark: View {
    let importance: EconomicEvent.Importance

    var body: some View {
        Rectangle()
            .fill(importance == .high ? Theme.ink : Color.clear)
            .frame(width: 6, height: 6)
            .accessibilityHidden(true)
    }
}

private struct CalendarTileRow: View {
    let event: EconomicEvent
    let now: Date
    @Environment(\.dynamicTypeSize) private var typeSize

    init(event: EconomicEvent, now: Date) {
        self.event = event
        self.now = now
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            ImportanceMark(importance: event.importance)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title)
                    .font(.mtsBody)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(typeSize.isAccessibilitySize ? 1 : 2)
                when
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var when: some View {
        HStack(spacing: 6) {
            Text(CalendarFormat.shortDay(event)).font(.mtsCaption).foregroundStyle(Theme.muted)
            if event.hasTime {
                Text(Fmt.clock(event.date)).font(.mtsData).foregroundStyle(Theme.muted)
            }
            if let countdown = CalendarFormat.countdown(to: event, now: now) {
                Text(countdown).font(.mtsData).foregroundStyle(Theme.ink)
            }
        }
        .lineLimit(1)
    }

    private var spoken: String {
        var parts = [event.title, CalendarFormat.shortDay(event), CalendarFormat.time(event)]
        if let countdown = CalendarFormat.countdown(to: event, now: now) { parts.append(countdown) }
        if event.importance == .high { parts.insert("High importance", at: 0) }
        return parts.joined(separator: ", ")
    }
}

struct CalendarTile: View {
    private let module: Module
    @Environment(DeskStore.self) private var desk

    init(module: Module) {
        self.module = module
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if desk.events.isEmpty {
                TileMessage(text: emptyText)
            } else {
                list
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task { await desk.loadEvents() }
    }

    private var emptyText: String {
        if let error = desk.eventsError { return error }
        return desk.eventsLoadedAt == nil ? "Loading" : "No events listed. Open to try again."
    }

    private var list: some View {
        TimelineView(.everyMinute) { context in
            VStack(alignment: .leading, spacing: 0) {
                if desk.eventsError != nil {
                    Text("Stale")
                        .font(.mtsCaption)
                        .foregroundStyle(Theme.muted)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                }
                rows(now: context.date)
            }
        }
    }

    @ViewBuilder private func rows(now: Date) -> some View {
        let next = desk.events.filter { (event: EconomicEvent) -> Bool in
            event.importance >= .medium && CalendarFormat.isUpcoming(event, now: now)
        }
        if next.isEmpty {
            TileMessage(text: "No major releases ahead. Open to see all events.")
        } else {
            TileFittingRows(items: next) { event in
                CalendarTileRow(event: event, now: now)
            }
        }
    }
}

private struct CalendarDay: Identifiable {
    let id: Date
    let events: [EconomicEvent]

    static func group(_ events: [EconomicEvent]) -> [CalendarDay] {
        let grouped = Dictionary(grouping: events) { (event: EconomicEvent) -> Date in
            CalendarFormat.day(of: event)
        }
        return grouped.keys.sorted().map { (day: Date) -> CalendarDay in
            CalendarDay(id: day, events: grouped[day] ?? [])
        }
    }
}

struct CalendarDetail: View {
    private let module: Module
    @Environment(DeskStore.self) private var desk
    @AppStorage("calendarImportantOnly") private var importantOnly = false
    @State private var showsPast = false
    @State private var adding: EconomicEvent?

    init(module: Module) {
        self.module = module
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 0) {
            header
            if desk.events.isEmpty {
                emptyState
            } else {
                schedule
            }
        }
        .task { await desk.loadEvents() }
        .sheet(item: $adding) { event in
            CalendarEventEditor(event: event) { adding = nil }
                .ignoresSafeArea()
        }
    }

    private var zoneName: String {
        TimeZone.current.localizedName(for: .generic, locale: .current) ?? TimeZone.current.identifier
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            HStack(spacing: Theme.gap) {
                filterButton("All", importantOnly: false)
                filterButton("Important", importantOnly: true)
            }
            note("Times are in your time zone, \(zoneName). Forecasts are not included.")
            if desk.eventsError != nil && !desk.events.isEmpty {
                note("Stale. \(desk.eventsError ?? "")")
                retryButton
            }
            if !desk.events.isEmpty && !missingSources.isEmpty {
                if missingSources.contains("BLS") && !ContactIdentity.isSet {
                    note("Jobs and inflation dates come from the Bureau of Labor Statistics, which needs a contact email. Add one in Settings.")
                } else {
                    note("Nothing from \(missingSources.formatted()) in this list. It may not have loaded.")
                    retryButton
                }
            }
        }
        .padding(Theme.gutter)
    }

    private var missingSources: [String] {
        let present = Set(desk.events.map(\.source))
        return ["BLS", "BEA", "Federal Reserve"].filter { !present.contains($0) }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.mtsCaption).foregroundStyle(Theme.muted)
    }

    private var retryButton: some View {
        Button("Try again") {
            Task { await desk.loadEvents(force: true) }
        }
        .buttonStyle(SquareButtonStyle())
    }

    private func filterButton(_ title: String, importantOnly value: Bool) -> some View {
        Button(title) { importantOnly = value }
            .buttonStyle(SquareButtonStyle(isOn: importantOnly == value))
            .accessibilityAddTraits(importantOnly == value ? .isSelected : [])
    }

    @ViewBuilder private var emptyState: some View {
        if let error = desk.eventsError {
            TileMessage(text: error, actionTitle: "Try again") {
                Task { await desk.loadEvents(force: true) }
            }
        } else if desk.eventsLoadedAt == nil {
            TileMessage(text: "Loading")
        } else {
            TileMessage(text: "No events listed.", actionTitle: "Try again") {
                Task { await desk.loadEvents(force: true) }
            }
        }
    }

    @ViewBuilder private var schedule: some View {
        let shown = desk.events.filter { (event: EconomicEvent) -> Bool in
            !importantOnly || event.importance >= .medium
        }
        let today = Calendar.current.startOfDay(for: .now)
        let days = CalendarDay.group(shown)
        let past = days.filter { $0.id < today }
        let ahead = days.filter { $0.id >= today }

        if !past.isEmpty {
            Button(showsPast ? "Hide past week" : "Show past week") { showsPast.toggle() }
                .buttonStyle(SquareButtonStyle())
                .padding(.horizontal, Theme.gutter)
                .padding(.bottom, Theme.gap)
        }
        if showsPast {
            ForEach(past) { day in daySection(day) }
        }
        if ahead.isEmpty {
            TileMessage(text: importantOnly ? "Nothing important ahead. Choose All." : "Nothing scheduled ahead.")
        }
        ForEach(ahead) { day in daySection(day) }
    }

    private func daySection(_ day: CalendarDay) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title(of: day.id))
                .font(.mtsHeadline)
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, Theme.gutter)
                .padding(.top, Theme.gutter)
                .padding(.bottom, Theme.gap)
                .accessibilityAddTraits(.isHeader)
            Hairline()
            ForEach(day.events) { event in
                CalendarDetailRow(event: event) { adding = event }
                Hairline()
            }
        }
    }

    private func title(of day: Date) -> String {
        let date = day.formatted(.dateTime.weekday(.wide).month(.wide).day())
        if Calendar.current.isDateInToday(day) { return "Today, \(date)" }
        return date
    }
}

private struct CalendarDetailRow: View {
    let event: EconomicEvent
    let onAdd: () -> Void
    @Environment(\.openURL) private var openURL

    init(event: EconomicEvent, onAdd: @escaping () -> Void) {
        self.event = event
        self.onAdd = onAdd
    }

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            summary
            Spacer(minLength: Theme.gap)
            actions
        }
        .padding(.leading, Theme.gutter)
        .padding(.trailing, 4)
        .padding(.vertical, 4)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var summary: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            ImportanceMark(importance: event.importance)
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title).font(.mtsBody).foregroundStyle(Theme.ink)
                Text(CalendarFormat.time(event)).font(.mtsData).foregroundStyle(Theme.muted)
                Text(event.source).font(.mtsCaption).foregroundStyle(Theme.muted)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }

    private var spoken: String {
        let base = "\(event.title), \(CalendarFormat.time(event)), \(event.source)"
        return event.importance == .high ? "High importance, \(base)" : base
    }

    private var actions: some View {
        HStack(spacing: 0) {
            Button(action: onAdd) { icon("calendar.badge.plus") }
                .buttonStyle(.plain)
                .accessibilityLabel("Add to Calendar, \(event.title)")
            if let url = event.url {
                Button { openURL(url) } label: { icon("arrow.up.right") }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Source page, \(event.title)")
                    .accessibilityAddTraits(.isLink)
            }
        }
    }

    private func icon(_ name: String) -> some View {
        Image(systemName: name)
            .font(.mtsHeadline)
            .foregroundStyle(Theme.ink)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// The system's new event sheet. It runs out of process, so the app needs no calendar permission.
private struct CalendarEventEditor: UIViewControllerRepresentable {
    let event: EconomicEvent
    let onFinish: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let store = EKEventStore()
        let item = EKEvent(eventStore: store)
        item.title = event.title
        item.notes = "From \(event.source). Schedules can change."
        item.url = event.url
        if event.hasTime {
            item.startDate = event.date
            item.endDate = event.date.addingTimeInterval(30 * 60)
        } else {
            let day = CalendarFormat.day(of: event)
            item.isAllDay = true
            item.startDate = day
            item.endDate = day
        }
        let controller = EKEventEditViewController()
        controller.eventStore = store
        controller.event = item
        controller.editViewDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}

    final class Coordinator: NSObject, EKEventEditViewDelegate {
        private let onFinish: () -> Void

        init(onFinish: @escaping () -> Void) {
            self.onFinish = onFinish
        }

        func eventEditViewController(_ controller: EKEventEditViewController,
                                     didCompleteWith action: EKEventEditViewAction) {
            onFinish()
        }
    }
}
