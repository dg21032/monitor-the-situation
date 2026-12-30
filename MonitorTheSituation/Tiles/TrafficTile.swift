import SwiftUI
import MapKit
import Charts

extension Module {
    var trafficRegion: TrafficRegion { TrafficRegion.preset(config.query) ?? TrafficRegion.all[0] }
}

private enum TrafficFilter: String, CaseIterable, Identifiable {
    case all = "All", ships = "Ships", tankers = "Tankers", planes = "Planes"
    var id: String { rawValue }

    func vessels(_ vessels: [Vessel]) -> [Vessel] {
        switch self {
        case .all, .ships: return vessels
        case .tankers: return vessels.filter { $0.kind == .tanker }
        case .planes: return []
        }
    }

    func aircraft(_ aircraft: [Aircraft]) -> [Aircraft] {
        self == .all || self == .planes ? aircraft : []
    }
}

private struct TrafficMap: View {
    let region: TrafficRegion
    let aircraft: [Aircraft]
    let vessels: [Vessel]
    let isInteractive: Bool
    static let vesselLimit = 250
    @Binding var selection: String?
    @State private var position: MapCameraPosition

    init(region: TrafficRegion, aircraft: [Aircraft], vessels: [Vessel], isInteractive: Bool,
         selection: Binding<String?> = .constant(nil)) {
        self.region = region
        self.aircraft = aircraft
        self.vessels = vessels
        self.isInteractive = isInteractive
        _selection = selection
        let center = CLLocationCoordinate2D(latitude: region.latitude, longitude: region.longitude)
        // The strait itself matters more than the edges of the circle.
        let span = region.radius * 1852 * 1.6
        _position = State(initialValue: .region(MKCoordinateRegion(center: center, latitudinalMeters: span, longitudinalMeters: span)))
    }

    var body: some View {
        Map(position: $position, interactionModes: isInteractive ? [.pan, .zoom] : [], selection: $selection) {
            ForEach(vessels.prefix(isInteractive ? Self.vesselLimit : 100)) { vessel in
                Annotation(vessel.name, coordinate: CLLocationCoordinate2D(latitude: vessel.latitude, longitude: vessel.longitude)) {
                    VesselMarker(vessel: vessel, isSelected: selection == vessel.id)
                }
                .annotationTitles(.hidden)
                .tag(vessel.id)
            }
            ForEach(aircraft.prefix(isInteractive ? 200 : 80)) { plane in
                Annotation(plane.callsign, coordinate: CLLocationCoordinate2D(latitude: plane.latitude, longitude: plane.longitude)) {
                    AircraftMarker(aircraft: plane, isSelected: selection == plane.id)
                }
                .annotationTitles(.hidden)
                .tag(plane.id)
            }
        }
        .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
    }
}

/// Moving ships point along their course. Stopped ones are squares. Tankers are filled with the caution color.
private struct VesselMarker: View {
    let vessel: Vessel
    let isSelected: Bool

    private var color: Color { vessel.kind == .tanker ? Theme.caution : Theme.muted }

    var body: some View {
        Group {
            if vessel.isMoving, let course = vessel.course {
                Image(systemName: "location.north.fill")
                    .font(.system(size: vessel.kind == .tanker ? 13 : 10))
                    .rotationEffect(.degrees(course))
            } else {
                Rectangle().frame(width: 7, height: 7)
            }
        }
        .foregroundStyle(color)
        .padding(4)
        .overlay { if isSelected { Rectangle().strokeBorder(Theme.ink, lineWidth: 1.5) } }
        .accessibilityLabel(TrafficText.title(vessel))
    }
}

private struct AircraftMarker: View {
    let aircraft: Aircraft
    let isSelected: Bool

    var body: some View {
        Image(systemName: "airplane")
            .font(.system(size: 13))
            .foregroundStyle(aircraft.hasPoorGPS ? Theme.down : Theme.ink)
            .rotationEffect(.degrees((aircraft.track ?? 0) - 90))
            .padding(4)
            .overlay { if isSelected { Rectangle().strokeBorder(Theme.ink, lineWidth: 1.5) } }
            .accessibilityLabel(TrafficText.title(aircraft))
    }
}

enum TrafficText {
    static func title(_ vessel: Vessel) -> String { vessel.name.isEmpty ? "Ship \(vessel.id)" : vessel.name }
    static func title(_ aircraft: Aircraft) -> String { aircraft.callsign.isEmpty ? "No callsign" : aircraft.callsign }

    static func identity(_ vessel: Vessel) -> String {
        var parts = [vessel.kind.label]
        if !vessel.flag.isEmpty { parts.append("\(vessel.flag) flag") }
        if let length = vessel.lengthMeters { parts.append("\(Int(length.rounded())) m long") }
        if let draught = vessel.draughtMeters {
            parts.append("draught \(draught.formatted(.number.precision(.fractionLength(1)))) m")
        }
        return parts.joined(separator: ", ")
    }

    static func movement(_ vessel: Vessel) -> String {
        var parts: [String] = []
        if !vessel.status.isEmpty { parts.append(vessel.status) }
        if let speed = vessel.speedKnots { parts.append("\(speed.formatted(.number.precision(.fractionLength(1)))) kn") }
        if vessel.isMoving, let course = vessel.course { parts.append(compass(course)) }
        parts.append(Fmt.age(vessel.seenAt))
        return parts.joined(separator: "  ")
    }

    static func movement(_ aircraft: Aircraft) -> String {
        var parts: [String] = []
        if aircraft.isOnGround {
            parts.append("On the ground")
        } else if let altitude = aircraft.altitudeFeet {
            parts.append("\(Int(altitude).formatted()) ft")
        }
        if let speed = aircraft.speedKnots { parts.append("\(Int(speed.rounded())) kn") }
        if let track = aircraft.track { parts.append(compass(track)) }
        return parts.joined(separator: "  ")
    }

    static func compass(_ degrees: Double) -> String {
        let names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
        let turn = (degrees.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        return names[Int((turn / 45).rounded()) % 8]
    }

    /// Transit days are UTC days.
    static func utcDay(_ date: Date) -> String {
        var style = Date.FormatStyle.dateTime.month(.abbreviated).day()
        style.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        return date.formatted(style)
    }

    static func counts(_ snapshot: TrafficStore.Snapshot) -> String {
        var parts: [String] = []
        if let vessels = snapshot.vessels {
            let tankers = vessels.filter { $0.kind == .tanker }.count
            parts.append(vessels.count == 1 ? "1 ship" : "\(vessels.count) ships")
            if tankers > 0 { parts.append(tankers == 1 ? "1 tanker" : "\(tankers) tankers") }
        }
        if let aircraft = snapshot.aircraft { parts.append(aircraft.count == 1 ? "1 plane" : "\(aircraft.count) planes") }
        return parts.joined(separator: ", ")
    }
}

/// Seven-day average, so single quiet days do not dominate.
private struct TransitChart: View {
    private struct Point: Identifiable {
        let id: Date
        let value: Double
    }

    private let points: [Point]
    private let latest: String

    init(days: [DailyTransits]) {
        var result: [Point] = []
        for index in days.indices where index >= 6 {
            let sum = days[(index - 6)...index].reduce(0) { $0 + $1.total }
            result.append(Point(id: days[index].date, value: Double(sum) / 7))
        }
        points = result
        latest = days.last.map { TrafficText.utcDay($0.date) } ?? ""
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            Text("Ships a day, 7-day average").font(.mtsHeadline).foregroundStyle(Theme.ink)
            Chart(points) { point in
                LineMark(x: .value("Day", point.id), y: .value("Ships", point.value))
                    .foregroundStyle(Theme.series[0])
                    .lineStyle(StrokeStyle(lineWidth: 2))
            }
            .chartYAxis {
                AxisMarks(position: .trailing, values: .automatic(desiredCount: 4)) { _ in
                    AxisGridLine().foregroundStyle(Theme.line)
                    AxisValueLabel().font(.mtsCaption).foregroundStyle(Theme.muted)
                }
            }
            .chartXAxis {
                AxisMarks(values: .automatic(desiredCount: 4)) { _ in
                    AxisValueLabel(format: points.count > 120 ? .dateTime.month(.abbreviated).year(.twoDigits) : .dateTime.month(.abbreviated).day()).font(.mtsCaption).foregroundStyle(Theme.muted)
                }
            }
            .frame(height: 150)
            Text(Edition.isStore
                 ? "Cargo ships and tankers through \(latest), counted from their own signals. Ships that go dark are missed, so the real number is higher. Based on data from hormuz.data-tracking.net (CC BY 4.0)."
                 : "Counts run to \(latest) and arrive about a week late. Sources: UN Global Platform; IMF PortWatch (portwatch.imf.org), through Straits.")
                .font(.mtsCaption)
                .foregroundStyle(Theme.muted)
        }
        .padding(Theme.gutter)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct FindingRow: View {
    let finding: TrafficFinding

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Rectangle()
                .fill(finding.isUnusual ? Theme.caution : Theme.line)
                .frame(width: 6, height: 6)
                .accessibilityHidden(true)
            Text(finding.text).font(.mtsBody).foregroundStyle(Theme.ink)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(finding.isUnusual ? "Unusual. \(finding.text)" : finding.text)
    }
}

struct TrafficTile: View {
    private let module: Module
    @Environment(TrafficStore.self) private var traffic

    init(module: Module) {
        self.module = module
    }

    var body: some View {
        let region = module.trafficRegion
        let snapshot = traffic.snapshot(region)
        VStack(alignment: .leading, spacing: 0) {
            TrafficMap(region: region, aircraft: snapshot.aircraft ?? [], vessels: snapshot.vessels ?? [], isInteractive: false)
                .id(region.id)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            Hairline()
            VStack(alignment: .leading, spacing: 2) {
                Text(headline(region, snapshot))
                    .font(.mtsBody)
                    .foregroundStyle(Theme.ink)
                    .lineLimit(2)
                Text(secondLine(region, snapshot))
                    .font(.mtsCaption)
                    .foregroundStyle(Theme.muted)
                    .lineLimit(1)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine)
        }
        .task(id: region.id) { await traffic.watch(region) }
    }

    /// The most telling fact, or the counts.
    private func headline(_ region: TrafficRegion, _ snapshot: TrafficStore.Snapshot) -> String {
        let findings = TrafficAnalyzer.findings(region: region, aircraft: snapshot.aircraft, vessels: snapshot.vessels ?? [], history: snapshot.history, transits: snapshot.transits)
        if let unusual = findings.first(where: \.isUnusual) { return unusual.text }
        if let tankers = findings.first(where: { $0.id == "tankers" }) { return tankers.text }
        if let first = findings.first { return first.text }
        return snapshot.vesselError ?? snapshot.aircraftError ?? "Loading"
    }

    private func secondLine(_ region: TrafficRegion, _ snapshot: TrafficStore.Snapshot) -> String {
        let counts = TrafficText.counts(snapshot)
        return counts.isEmpty ? region.name : "\(region.name). \(counts)"
    }
}

struct TrafficDetail: View {
    private let module: Module
    @Environment(TrafficStore.self) private var traffic
    @State private var filter = TrafficFilter.all
    @State private var selection: String?

    init(module: Module) {
        self.module = module
    }

    var body: some View {
        let region = module.trafficRegion
        let snapshot = traffic.snapshot(region)
        let vessels = filter.vessels(snapshot.vessels ?? [])
        let aircraft = filter.aircraft(snapshot.aircraft ?? [])
        VStack(alignment: .leading, spacing: 0) {
            TrafficMap(region: region, aircraft: aircraft, vessels: vessels, isInteractive: true, selection: $selection)
                .id(region.id)
                .frame(height: 340)
                // A map draws under the safe area, where iPhone Duo keeps its clock.
                .clipShape(Rectangle())
            Hairline()
            selected(snapshot)
            filters
            NotifyButton(condition: .traffic(regionID: region.id), about: "unusual traffic around \(region.name)")
                .padding(.horizontal, Theme.gutter)
                .padding(.bottom, Theme.gap)
            Hairline()
            summary(region, snapshot)
            Hairline()
            if snapshot.transits.count >= 14 {
                TransitChart(days: snapshot.transits)
                Hairline()
            }
            LazyVStack(alignment: .leading, spacing: 0) {
                if !vessels.isEmpty {
                    sectionTitle("Ships")
                    ForEach(vessels) { vessel in
                        VesselRow(vessel: vessel)
                        Hairline()
                    }
                }
                if !aircraft.isEmpty {
                    sectionTitle("Planes")
                    ForEach(aircraft) { plane in
                        AircraftRow(aircraft: plane)
                        Hairline()
                    }
                }
            }
            Text(footnote(snapshot))
                .font(.mtsCaption)
                .foregroundStyle(Theme.muted)
                .padding(Theme.gutter)
        }
        .task(id: region.id) { await traffic.watch(region) }
    }

    private func footnote(_ snapshot: TrafficStore.Snapshot) -> String {
        let credits = (snapshot.credits + ["Planes: adsb.lol (ODbL 1.0)."]).joined(separator: " ")
        let start = Edition.isStore ? "Positions come from ground receivers" : "Heard by volunteer receivers"
        return "\(start), so gaps are normal, and a ship or plane can switch its transponder off or send a false position. Destinations are typed by the crew. \(credits)"
    }

    private var filters: some View {
        ScrollView(.horizontal) {
            HStack(spacing: Theme.gap) {
                ForEach(TrafficFilter.allCases) { choice in
                    Button(choice.rawValue) { filter = choice }
                        .buttonStyle(SquareButtonStyle(isOn: filter == choice))
                        .accessibilityAddTraits(filter == choice ? .isSelected : [])
                }
            }
            .padding(.horizontal, Theme.gutter)
            .padding(.vertical, Theme.gap)
        }
        .scrollIndicators(.hidden)
    }

    @ViewBuilder private func selected(_ snapshot: TrafficStore.Snapshot) -> some View {
        if let vessel = snapshot.vessels?.first(where: { $0.id == selection }) {
            VesselRow(vessel: vessel).background(Theme.raised)
            Hairline()
        } else if let plane = snapshot.aircraft?.first(where: { $0.id == selection }) {
            AircraftRow(aircraft: plane).background(Theme.raised)
            Hairline()
        }
    }

    private func summary(_ region: TrafficRegion, _ snapshot: TrafficStore.Snapshot) -> some View {
        VStack(alignment: .leading, spacing: Theme.gap) {
            ForEach(TrafficAnalyzer.findings(region: region, aircraft: snapshot.aircraft, vessels: snapshot.vessels ?? [], history: snapshot.history, transits: snapshot.transits)) { finding in
                FindingRow(finding: finding)
            }
            if let error = snapshot.aircraftError { note(error) }
            if let error = snapshot.vesselError { note(error) }
            if (snapshot.vessels?.count ?? 0) > TrafficMap.vesselLimit {
                note("The map shows \(TrafficMap.vesselLimit) ships, tankers and the largest first. The list has them all.")
            }
        }
        .padding(Theme.gutter)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.mtsCaption).foregroundStyle(Theme.muted)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(.mtsHeadline)
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, Theme.gutter)
            .padding(.top, Theme.gutter)
            .padding(.bottom, Theme.gap)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct VesselRow: View {
    let vessel: Vessel

    /// Registry pages list the owner and manager of commercial ships. Private yachts get no link.
    private var registryPage: URL? {
        guard vessel.kind == .tanker || vessel.kind == .cargo || vessel.kind == .passenger else { return nil }
        return URL(string: "https://www.marinetraffic.com/en/ais/details/ships/mmsi:\(vessel.id)")
    }

    var body: some View {
        HStack(alignment: .center, spacing: Theme.gap) {
            VStack(alignment: .leading, spacing: 2) {
                Text(TrafficText.title(vessel)).font(.mtsBody).foregroundStyle(Theme.ink)
                Text(TrafficText.identity(vessel)).font(.mtsCaption).foregroundStyle(Theme.muted)
                Text(TrafficText.movement(vessel)).font(.mtsData).foregroundStyle(Theme.muted)
                if !vessel.destination.isEmpty {
                    Text("To \(vessel.destination)").font(.mtsCaption).foregroundStyle(Theme.muted)
                }
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            if let registryPage {
                Link(destination: registryPage) {
                    Image(systemName: "arrow.up.right")
                        .font(.mtsHeadline)
                        .foregroundStyle(Theme.ink)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .accessibilityLabel("Ship page, \(TrafficText.title(vessel))")
            }
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }
}

private struct AircraftRow: View {
    let aircraft: Aircraft

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(TrafficText.title(aircraft)).font(.mtsBody).foregroundStyle(Theme.ink)
                if !aircraft.type.isEmpty { Text(aircraft.type).font(.mtsData).foregroundStyle(Theme.muted) }
            }
            Text(TrafficText.movement(aircraft)).font(.mtsData).foregroundStyle(Theme.muted)
            if aircraft.hasPoorGPS {
                Text("Reports unreliable GPS").font(.mtsCaption).foregroundStyle(Theme.down)
            }
        }
        .padding(.horizontal, Theme.gutter)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
