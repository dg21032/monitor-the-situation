import Foundation
import Observation
import UserNotifications

enum AlertPermission: Sendable {
    case notAsked, denied, allowed
}

struct AlertNotice: Equatable, Sendable {
    var id: String
    var title: String
    var body: String
    var threadID: String
    var boardID: UUID?
}

/// The part of the notification center that alerts use.
protocol AlertNotifying: Sendable {
    func permission() async -> AlertPermission
    func requestPermission() async -> Bool
    func post(_ notice: AlertNotice) async
}

struct SystemNotifications: AlertNotifying {
    static let boardKey = "boardID"

    func permission() async -> AlertPermission {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: return .notAsked
        case .denied: return .denied
        default: return .allowed
        }
    }

    func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func post(_ notice: AlertNotice) async {
        let content = UNMutableNotificationContent()
        content.title = notice.title
        content.body = notice.body
        content.sound = .default
        content.threadIdentifier = notice.threadID
        if let boardID = notice.boardID { content.userInfo = [Self.boardKey: boardID.uuidString] }
        let request = UNNotificationRequest(identifier: notice.id, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}

/// Alert rules, the times they were met, and the memory that stops repeats.
@MainActor
@Observable
final class AlertStore {
    private struct Log: Codable {
        var hits: [AlertHit] = []
        var unread: Set<UUID> = []
    }

    static let hitLimit = 100
    static let noticeLimit = 5

    private(set) var rules: [AlertRule]
    private(set) var permission: AlertPermission = .notAsked
    private var log: Log
    @ObservationIgnored private var memory: AlertMemory
    @ObservationIgnored private var running: [UUID: Task<Void, Never>] = [:]
    /// A board that lists the symbol, so that a tapped price alert has somewhere to go.
    @ObservationIgnored var boardHolding: (@MainActor (String) -> UUID?)?
    /// Loads a region's traffic for the traffic rules, which run with no map on screen.
    @ObservationIgnored var trafficFindings: (@MainActor (String) async -> [TrafficFinding])?

    private let notifier: any AlertNotifying
    private let disk: DiskStore

    init(notifier: any AlertNotifying = SystemNotifications(), disk: DiskStore = .shared) {
        self.notifier = notifier
        self.disk = disk
        rules = disk.load("alerts") ?? []
        log = disk.load("alert-hits") ?? Log()
        memory = disk.load("alert-memory") ?? AlertMemory()
    }

    /// Newest first.
    var hits: [AlertHit] { log.hits }
    var unreadCount: Int { log.unread.count }
    func isUnread(_ hitID: UUID) -> Bool { log.unread.contains(hitID) }

    // MARK: Rules

    func add(_ rule: AlertRule) {
        rules.append(rule)
        saveRules()
    }

    /// A changed or re-enabled rule starts over, so that it does not fire on what came before.
    func update(_ rule: AlertRule) {
        guard let index = rules.firstIndex(where: { $0.id == rule.id }) else { return }
        let old = rules[index]
        var next = rule
        if old.condition != rule.condition || (rule.isOn && !old.isOn) {
            next.createdAt = .now
            memory.latched.remove(rule.id)
            if old.condition != rule.condition { memory.forget(rule.id) }
            saveMemory()
        }
        rules[index] = next
        saveRules()
    }

    func delete(_ id: UUID) {
        rules.removeAll { $0.id == id }
        memory.forget(id)
        saveRules()
        saveMemory()
    }

    func isNotifying(_ condition: AlertRule.Condition) -> Bool {
        rules.contains { $0.isOn && $0.condition.isSame(as: condition) }
    }

    /// For the one-tap buttons. True when this turned notifying on.
    @discardableResult
    func toggleNotifying(_ condition: AlertRule.Condition) -> Bool {
        let matching = rules.filter { $0.condition.isSame(as: condition) }
        if matching.contains(where: \.isOn) {
            for rule in matching { delete(rule.id) }
            return false
        }
        if var rule = matching.first {
            rule.isOn = true
            update(rule)
        } else {
            add(AlertRule(condition: condition))
        }
        return true
    }

    func markRead() {
        guard !log.unread.isEmpty else { return }
        log.unread = []
        saveLog()
    }

    // MARK: Permission

    func refreshPermission() async {
        permission = await notifier.permission()
    }

    func requestPermission() async {
        _ = await notifier.requestPermission()
        await refreshPermission()
    }

    // MARK: Checking

    /// Starts a check that `drain` can wait for.
    func refreshed(board: Board, feed: FeedStore) {
        let id = UUID()
        running[id] = Task {
            await evaluate(board: board, feed: feed)
            running[id] = nil
        }
    }

    func drain() async {
        for task in Array(running.values) { await task.value }
    }

    /// The boards worth refreshing in the background: those rules name, then the selected one,
    /// then the rest when a rule covers every board.
    func boardsToCheck(_ boards: [Board], selected: UUID?) -> [Board] {
        var named: Set<UUID> = []
        var coversAll = false
        for rule in rules where rule.isOn {
            switch rule.condition {
            case .storyReach(let boardID, _), .mention(let boardID, _):
                if let boardID { named.insert(boardID) } else { coversAll = true }
            case .boardUpdate(let boardID), .story(let boardID, _, _):
                named.insert(boardID)
            case .quake:
                let mapped = boards.filter { (board: Board) -> Bool in board.modules.contains { $0.kind == .hazards } }
                named.formUnion(mapped.map(\.id))
            case .priceAbove, .priceBelow, .dayMove, .traffic:
                break
            }
        }
        var result = boards.filter { named.contains($0.id) }
        result += boards.filter { $0.id == selected && !named.contains($0.id) }
        if coversAll { result += boards.filter { $0.id != selected && !named.contains($0.id) } }
        return result
    }

    /// Nil board checks prices only.
    func evaluate(board: Board?, feed: FeedStore) async {
        let symbols = priceSymbols
        if !symbols.isEmpty { await feed.loadPrices(symbols) }
        guard rules.contains(where: \.isOn) else { return }
        // Loaded first, so that nothing below waits between reading the memory and writing it.
        let traffic = await loadTraffic()

        var input = AlertEvaluator.Input(rules: rules, quotes: feed.quotes, board: board)
        input.traffic = traffic
        if let board {
            let state = feed.state(board.id)
            input.items = state.items
            input.newItemIDs = Set(state.dumps.first?.itemIDs ?? [])
            input.report = state.reports.first
            input.isFirstLoad = state.reports.count <= 1
            input.threads = feed.threads[board.id] ?? []
        }
        let output = AlertEvaluator.evaluate(input, memory: memory)
        if output.memory != memory {
            memory = output.memory
            saveMemory()
        }
        guard !output.hits.isEmpty else { return }

        let found = output.hits.map { placed($0) }
        log.hits = Array((found + log.hits).prefix(Self.hitLimit))
        log.unread.formUnion(found.map(\.id))
        log.unread.formIntersection(log.hits.map(\.id))
        saveLog()
        await post(found)
    }

    private func loadTraffic() async -> [String: [TrafficFinding]] {
        guard let trafficFindings else { return [:] }
        let regions: [String] = rules.filter(\.isOn).compactMap { (rule: AlertRule) -> String? in
            if case .traffic(let regionID) = rule.condition { return regionID }
            return nil
        }
        var result: [String: [TrafficFinding]] = [:]
        for region in Set(regions) { result[region] = await trafficFindings(region) }
        return result
    }

    private var priceSymbols: [String] {
        rules.filter(\.isOn).compactMap { Self.symbol(of: $0.condition) }
    }

    static func symbol(of condition: AlertRule.Condition) -> String? {
        switch condition {
        case .priceAbove(let symbol, _), .priceBelow(let symbol, _), .dayMove(let symbol, _): symbol
        case .storyReach, .mention, .boardUpdate, .story, .quake, .traffic: nil
        }
    }

    private func placed(_ hit: AlertHit) -> AlertHit {
        guard hit.boardID == nil, let rule = rules.first(where: { $0.id == hit.ruleID }),
              let symbol = Self.symbol(of: rule.condition) else { return hit }
        var result = hit
        result.boardID = boardHolding?(symbol)
        return result
    }

    private func post(_ found: [AlertHit]) async {
        permission = await notifier.permission()
        guard permission == .allowed else { return }
        for hit in found.prefix(Self.noticeLimit) {
            await notifier.post(AlertNotice(id: hit.id.uuidString, title: hit.title, body: hit.detail,
                                            threadID: "alert-\(hit.ruleID.uuidString)", boardID: hit.boardID))
        }
    }

    private func saveRules() { disk.save(rules, as: "alerts") }
    private func saveLog() { disk.save(log, as: "alert-hits") }
    private func saveMemory() { disk.save(memory, as: "alert-memory") }
}
