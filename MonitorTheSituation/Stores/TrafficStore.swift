import Foundation
import Observation

/// Planes and ships for the regions on screen. Nothing is requested for a region nobody is looking at.
@MainActor
@Observable
final class TrafficStore {
    struct Snapshot {
        /// Nil until the first answer.
        var aircraft: [Aircraft]?
        var aircraftError: String?
        /// Tankers first, then the longest. Nil until the first answer.
        var vessels: [Vessel]?
        var vesselError: String?
        var credits: [String] = []
        /// Oldest first.
        var transits: [DailyTransits] = []
        var history: [TrafficReading] = []
    }

    private(set) var snapshots: [String: Snapshot] = [:]

    @ObservationIgnored private let aircraftSource: any AircraftProviding
    @ObservationIgnored private let vesselSource: any VesselProviding
    @ObservationIgnored private let transitSource: any TransitProviding
    @ObservationIgnored private let disk: DiskStore
    @ObservationIgnored private var viewers: [String: Int] = [:]
    @ObservationIgnored private var loops: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var dueAt: [String: Date] = [:]

    /// The plane feed allows 500 requests a day.
    static let interval: TimeInterval = 120

    init(aircraft: any AircraftProviding, vessels: any VesselProviding, transits: any TransitProviding, disk: DiskStore = .shared) {
        aircraftSource = aircraft
        vesselSource = vessels
        transitSource = transits
        self.disk = disk
    }

    func snapshot(_ region: TrafficRegion) -> Snapshot { snapshots[region.id] ?? Snapshot() }

    /// Keeps a region live until the calling task is cancelled.
    func watch(_ region: TrafficRegion) async {
        viewers[region.id, default: 0] += 1
        if viewers[region.id] == 1 { start(region) }
        while !Task.isCancelled {
            try? await Task.sleep(for: .seconds(600))
        }
        viewers[region.id, default: 1] -= 1
        if viewers[region.id] == 0 {
            loops[region.id]?.cancel()
            loops[region.id] = nil
        }
    }

    /// One check for alerts, with no map on screen. A feed asked in the last 2 minutes is not asked again.
    func findingsNow(_ regionID: String) async -> [TrafficFinding] {
        guard let region = TrafficRegion.preset(regionID) else { return [] }
        prepare(region)
        async let planes: Void = refreshPlanes(region)
        async let ships: Void = refreshShips(region)
        async let crossings: Void = refreshTransits(region)
        _ = await (planes, ships, crossings)
        record(region)
        let snapshot = self.snapshot(region)
        return TrafficAnalyzer.findings(region: region, aircraft: snapshot.aircraft, vessels: snapshot.vessels ?? [],
                                        history: snapshot.history, transits: snapshot.transits)
    }

    private func prepare(_ region: TrafficRegion) {
        guard snapshots[region.id] == nil else { return }
        snapshots[region.id] = Snapshot(transits: disk.load(Self.transitsKey + region.id) ?? [],
                                        history: disk.load("traffic-" + region.id) ?? [])
    }

    private func start(_ region: TrafficRegion) {
        prepare(region)
        loops[region.id] = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                async let planes: Void = self.refreshPlanes(region)
                async let ships: Void = self.refreshShips(region)
                async let crossings: Void = self.refreshTransits(region)
                _ = await (planes, ships, crossings)
                if Task.isCancelled { return }
                self.record(region)
                try? await Task.sleep(for: .seconds(15))
            }
        }
    }

    /// True when this feed may be asked again, and books the next time.
    private func claim(_ feed: String, _ region: TrafficRegion, every interval: TimeInterval) -> Bool {
        let key = feed + region.id
        if let due = dueAt[key], due > .now { return false }
        dueAt[key] = Date.now.addingTimeInterval(interval)
        return true
    }

    private func refreshPlanes(_ region: TrafficRegion) async {
        guard claim("planes", region, every: Self.interval) else { return }
        do {
            // Awaiting inside the assignment would hold `snapshots` open while ships load.
            let aircraft = try await aircraftSource.aircraft(in: region)
            snapshots[region.id]?.aircraft = aircraft
            snapshots[region.id]?.aircraftError = nil
        } catch is CancellationError {
            dueAt["planes" + region.id] = nil
        } catch ServiceError.badStatus(429) {
            dueAt["planes" + region.id] = Date.now.addingTimeInterval(15 * 60)
            snapshots[region.id]?.aircraftError = "The plane feed has reached its daily limit. Trying again in 15 minutes."
        } catch {
            snapshots[region.id]?.aircraftError = "Planes: " + Self.describe(error)
        }
    }

    private func refreshShips(_ region: TrafficRegion) async {
        guard claim("ships", region, every: Self.interval) else { return }
        do {
            let report = try await vesselSource.vessels(in: region)
            snapshots[region.id]?.vessels = Self.ordered(report.vessels)
            snapshots[region.id]?.credits = report.credits
            snapshots[region.id]?.vesselError = nil
            dueAt["ships" + region.id] = Date.now.addingTimeInterval(report.interval)
        } catch is ShipsUnavailable {
            snapshots[region.id]?.vessels = nil
            snapshots[region.id]?.credits = []
            snapshots[region.id]?.vesselError = "Ship positions aren't available here, so only planes are shown."
            dueAt["ships" + region.id] = Date.now.addingTimeInterval(3600)
        } catch is CancellationError {
            dueAt["ships" + region.id] = nil
        } catch {
            snapshots[region.id]?.vesselError = "Ships: " + Self.describe(error)
        }
    }

    /// New days appear about once a week. On failure the saved ones stay and the next try is in 30 minutes.
    private func refreshTransits(_ region: TrafficRegion) async {
        guard let passage = region.passage, claim("transits", region, every: 6 * 3600) else { return }
        do {
            let days = try await transitSource.transits(passage: passage)
            // The open tracker only has the last 30 days, so older ones are kept here.
            let kept = Edition.isStore ? Self.merged(snapshots[region.id]?.transits ?? [], days) : days
            snapshots[region.id]?.transits = kept
            disk.save(kept, as: Self.transitsKey + region.id)
        } catch is CancellationError {
            dueAt["transits" + region.id] = nil
        } catch {
            dueAt["transits" + region.id] = Date.now.addingTimeInterval(30 * 60)
        }
    }

    /// The two editions count differently, so their days are never mixed.
    private static let transitsKey = Edition.isStore ? "crossings-" : "transits-"

    /// New counts replace old ones for the same day. Two years are kept.
    static func merged(_ old: [DailyTransits], _ new: [DailyTransits]) -> [DailyTransits] {
        var days = Dictionary(old.map { ($0.date, $0) }, uniquingKeysWith: { (_: DailyTransits, b: DailyTransits) -> DailyTransits in b })
        for day in new { days[day.date] = day }
        return Array(days.values.sorted { $0.date < $1.date }.suffix(730))
    }

    private static func describe(_ error: Error) -> String {
        (error as? ServiceError)?.errorDescription ?? "Could not load. Trying again soon."
    }

    /// Tankers first, then the longest.
    static func ordered(_ vessels: [Vessel]) -> [Vessel] {
        vessels.sorted { (a: Vessel, b: Vessel) -> Bool in
            if (a.kind == .tanker) != (b.kind == .tanker) { return a.kind == .tanker }
            let first = a.lengthMeters ?? 0
            let second = b.lengthMeters ?? 0
            return first != second ? first > second : a.id < b.id
        }
    }

    /// Keeps one reading per 15 minutes on screen, for comparing with usual.
    private func record(_ region: TrafficRegion) {
        guard var snapshot = snapshots[region.id], snapshot.aircraft != nil || snapshot.vessels != nil else { return }
        if let last = snapshot.history.last, Date.now.timeIntervalSince(last.date) < 15 * 60 { return }
        let reading = TrafficReading(date: .now, aircraft: snapshot.aircraft?.count,
                                     poorGPS: snapshot.aircraft?.filter(\.hasPoorGPS).count,
                                     vessels: snapshot.vessels?.count,
                                     tankers: snapshot.vessels?.filter { $0.kind == .tanker }.count,
                                     movingVessels: snapshot.vessels?.filter(\.isMoving).count)
        snapshot.history = Array((snapshot.history + [reading]).suffix(600))
        snapshots[region.id] = snapshot
        disk.save(snapshot.history, as: "traffic-" + region.id)
    }
}
