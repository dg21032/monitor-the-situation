import SwiftUI

private struct TileClockZone: Identifiable {
    let id: String
    let zone: TimeZone

    var city: String {
        let last = id.split(separator: "/").last.map(String.init) ?? id
        return last.replacingOccurrences(of: "_", with: " ")
    }

    func time(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, timeZone: zone))
    }

    func day(_ date: Date) -> String {
        date.formatted(Date.FormatStyle(timeZone: zone).weekday(.abbreviated).month(.abbreviated).day())
    }

    /// Regular weekday sessions as minutes after local midnight. Holidays are not known.
    private var sessions: [Range<Int>]? {
        switch id {
        case "America/New_York": [570..<960]
        case "Europe/London": [480..<990]
        case "Asia/Tokyo": [540..<690, 750..<930]
        case "Asia/Hong_Kong": [570..<720, 780..<960]
        default: nil
        }
    }

    func isOpen(_ date: Date) -> Bool? {
        guard let sessions else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        guard let weekday = parts.weekday, let hour = parts.hour, let minute = parts.minute else { return nil }
        if weekday == 1 || weekday == 7 { return false }
        let now = hour * 60 + minute
        return sessions.contains { $0.contains(now) }
    }
}

private func clockZones(_ module: Module) -> [TileClockZone] {
    var seen = Set<String>()
    return module.config.timeZoneIDs.compactMap { id -> TileClockZone? in
        guard seen.insert(id).inserted, let zone = TimeZone(identifier: id) else { return nil }
        return TileClockZone(id: id, zone: zone)
    }
}

private struct ClockRow: View {
    let clock: TileClockZone
    let date: Date
    let showsDay: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    init(clock: TileClockZone, date: Date, showsDay: Bool = false) {
        self.clock = clock
        self.date = date
        self.showsDay = showsDay
    }

    var body: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2))
            : AnyLayout(HStackLayout(spacing: 8))
        layout {
            VStack(alignment: .leading, spacing: 1) {
                Text(clock.city).font(.mtsBody).foregroundStyle(Theme.ink).lineLimit(1)
                if showsDay {
                    Text(clock.day(date)).font(.mtsCaption).foregroundStyle(Theme.muted)
                }
                status
            }
            if !typeSize.isAccessibilitySize { Spacer(minLength: 4) }
            Text(clock.time(date))
                .font(.mtsFigure)
                .foregroundStyle(Theme.ink)
                .lineLimit(1)
                .fixedSize()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private var status: some View {
        if let open = clock.isOpen(date) {
            HStack(spacing: 4) {
                if open {
                    Rectangle().fill(Theme.accentMark).frame(width: 6, height: 6)
                }
                Text(open ? "Open" : "Closed")
                    .font(.mtsCaption)
                    .foregroundStyle(open ? Theme.ink : Theme.muted)
            }
        }
    }
}

struct ClocksTile: View {
    private let module: Module

    init(module: Module) {
        self.module = module
    }

    var body: some View {
        let zones = clockZones(module)
        if zones.isEmpty {
            TileMessage(text: "Add time zones in the module settings.")
        } else {
            TimelineView(.everyMinute) { context in
                TileFittingRows(items: zones) { clock in
                    ClockRow(clock: clock, date: context.date)
                }
            }
        }
    }
}

struct ClocksDetail: View {
    private let module: Module

    init(module: Module) {
        self.module = module
    }

    var body: some View {
        let zones = clockZones(module)
        if zones.isEmpty {
            TileMessage(text: "Add time zones in the module settings.")
        } else {
            VStack(alignment: .leading, spacing: 0) {
                TimelineView(.everyMinute) { context in
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(zones) { clock in
                            ClockRow(clock: clock, date: context.date, showsDay: true)
                            Hairline()
                        }
                    }
                }
                Text("Open and closed follow regular weekday trading hours. Holidays are not included.")
                    .font(.mtsCaption)
                    .foregroundStyle(Theme.muted)
                    .padding(Theme.gutter)
            }
        }
    }
}
