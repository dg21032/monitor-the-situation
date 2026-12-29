import StoreKit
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

        // The test store can need a moment before it knows its products.
        for _ in 0..<10 where store.offers.isEmpty {
            await store.loadOffers()
            if store.offers.isEmpty { try await Task.sleep(for: .seconds(1)) }
        }
        let direct = try await Product.products(for: [ProStore.monthlyID])
        let country = await Storefront.current?.countryCode ?? "none"
        XCTAssertEqual(direct.count, 1, "Storefront \(country)")
        XCTAssertEqual(store.offers.map(\.id), [ProStore.yearlyID, ProStore.monthlyID])
        XCTAssertEqual(store.offers.first?.trialDays, 7)
        XCTAssertEqual(store.offers.first?.saving, 33)

        await store.buy(try XCTUnwrap(store.offers.last))
        XCTAssertNil(store.problem)
        XCTAssertTrue(store.isPro)

        try session.expireSubscription(productIdentifier: ProStore.monthlyID)
        for _ in 0..<10 {
            await store.refresh()
            if !store.isPro { break }
            try await Task.sleep(for: .seconds(1))
        }
        let afterExpiry = await Self.records()
        XCTAssertFalse(store.isPro, afterExpiry)

        // A refund ends it as well.
        for bought in session.allTransactions() { try session.refundTransaction(identifier: bought.identifier) }
        for _ in 0..<10 {
            await store.refresh()
            if !store.isPro { break }
            try await Task.sleep(for: .seconds(1))
        }
        let afterRefund = await Self.records()
        XCTAssertFalse(store.isPro, afterRefund)
        session.clearTransactions()
    }

    /// What Apple says is owned, for the failure message.
    private static func records() async -> String {
        var lines: [String] = ["now \(Date.now)"]
        for await record in StoreKit.Transaction.currentEntitlements {
            let owned = record.unsafePayloadValue
            lines.append("\(owned.productID) bought \(owned.purchaseDate) ends \(String(describing: owned.expirationDate)) revoked \(String(describing: owned.revocationDate))")
        }
        let statuses = (try? await Product.SubscriptionInfo.status(for: "3A5B7C9D")) ?? []
        for status in statuses { lines.append("state \(status.state.rawValue)") }
        return lines.joined(separator: "; ")
    }

    private static func product(_ id: String, name: String, code: String, price: String, period: String) -> String {
        """
        {"adHocOffers": [], "codeOffers": [], "displayPrice": "\(price)", "familyShareable": false, "groupNumber": 1,
         "internalID": "\(code)", "introductoryOffer": {"displayPrice": "0.0", "internalID": "\(code.reversed().map(String.init).joined())",
         "numberOfPeriods": 1, "paymentMode": "free", "subscriptionPeriod": "P1W"},
         "localizations": [{"description": "Pro", "displayName": "\(name)", "locale": "en_US"}],
         "productID": "\(id)", "recurringSubscriptionPeriod": "\(period)", "referenceName": "\(name)",
         "subscriptionGroupID": "3A5B7C9D", "type": "RecurringSubscription", "winbackOffers": []}
        """
    }

    private static var products: String {
        """
        {"appPolicies": {"eula": "", "policies": [{"locale": "en_US", "policyText": "", "policyURL": ""}]},
         "identifier": "7E1F2A3B", "nonRenewingSubscriptions": [], "products": [],
         "settings": {"_failTransactionsEnabled": false, "_locale": "en_US", "_storefront": "USA", "_storeKitErrors": []},
         "subscriptionGroups": [{"id": "3A5B7C9D", "localizations": [], "name": "Awareness Pro", "subscriptions": [
         \(product(ProStore.monthlyID, name: "Monthly", code: "4D5E6F70", price: "4.99", period: "P1M")),
         \(product(ProStore.yearlyID, name: "Yearly", code: "8A9BACBD", price: "39.99", period: "P1Y"))]}],
         "version": {"major": 4, "minor": 0}}
        """
    }
}
