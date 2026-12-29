import StoreKitTest
import XCTest
@testable import MonitorTheSituation

@MainActor
final class ProTests: XCTestCase {
    func testFreePlanLimits() {
        let free = Plan(isPro: false)
        XCTAssertTrue(free.canAddBoard(having: BoardTemplates.starters().count), "The first launch leaves room for a board of your own")
        XCTAssertFalse(free.canAddBoard(having: Plan.freeBoards))
        XCTAssertTrue(free.canTurnOnAlert(having: Plan.freeAlerts - 1))
        XCTAssertFalse(free.canTurnOnAlert(having: Plan.freeAlerts))
        XCTAssertTrue(free.allows(ThemeChoices().palette))
        XCTAssertTrue(free.allows(ThemeChoices().figures))
        XCTAssertFalse(free.allows(.dune))
    }

    func testProHasNoLimits() {
        let pro = Plan(isPro: true)
        XCTAssertTrue(pro.canAddBoard(having: 500))
        XCTAssertTrue(pro.canTurnOnAlert(having: 500))
        XCTAssertTrue(ThemePalette.allCases.allSatisfy { pro.allows($0) })
    }

    func testABookSavedBeforeProStillLoads() throws {
        let data = try JSONEncoder().encode(WidgetBook.sample)
        var object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        object["hasPro"] = nil
        let book = try JSONDecoder().decode(WidgetBook.self, from: JSONSerialization.data(withJSONObject: object))
        XCTAssertNil(book.hasPro)
    }

    /// Buys, ends and restores a subscription in Apple's local test store.
    func testBuyingTurnsProOnAndExpiryTurnsItOff() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "Pro.storekit")
        try Data(Self.products.utf8).write(to: file)
        let session = try SKTestSession(contentsOf: file)
        session.resetToDefaultState()
        session.clearTransactions()
        session.disableDialogs = true
        let store = ProStore()
        await store.refresh()
        XCTAssertFalse(store.isPro)

        await store.loadOffers()
        XCTAssertEqual(store.offers.map(\.id), [ProStore.yearlyID, ProStore.monthlyID])
        XCTAssertEqual(store.offers.first?.trialDays, 7)
        XCTAssertEqual(store.offers.first?.saving, 33)

        await store.buy(try XCTUnwrap(store.offers.last))
        XCTAssertNil(store.problem)
        XCTAssertTrue(store.isPro)

        try session.expireSubscription(productIdentifier: ProStore.monthlyID)
        await store.refresh()
        XCTAssertFalse(store.isPro)
        session.clearTransactions()
    }

    private static func product(_ id: String, name: String, price: String, period: String) -> String {
        """
        {"adHocOffers": [], "codeOffers": [], "displayPrice": "\(price)", "familyShareable": false, "groupNumber": 1,
         "internalID": "\(name)", "introductoryOffer": {"internalID": "\(name)T", "paymentMode": "free", "subscriptionPeriod": "P1W"},
         "localizations": [{"description": "Pro", "displayName": "\(name)", "locale": "en_US"}],
         "productID": "\(id)", "recurringSubscriptionPeriod": "\(period)", "referenceName": "\(name)",
         "subscriptionGroupID": "PROGROUP", "type": "RecurringSubscription"}
        """
    }

    private static var products: String {
        """
        {"identifier": "PROTEST1", "nonRenewingSubscriptions": [], "products": [], "settings": {},
         "subscriptionGroups": [{"id": "PROGROUP", "localizations": [], "name": "Awareness Pro", "subscriptions": [
         \(product(ProStore.monthlyID, name: "Monthly", price: "4.99", period: "P1M")),
         \(product(ProStore.yearlyID, name: "Yearly", price: "39.99", period: "P1Y"))]}],
         "version": {"major": 3, "minor": 0}}
        """
    }
}
