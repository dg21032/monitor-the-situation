import Foundation
import Observation
import StoreKit

/// Who has Awareness Pro, and buying it. Apple's signed records decide. The saved answer only stops the free plan
/// from showing for a moment at launch.
@MainActor
@Observable
final class ProStore {
    static let shared = ProStore()

    struct Offer: Identifiable, Equatable {
        let id: String
        let price: String
        let isYearly: Bool
        /// What a year comes to each month, and how much less that is than paying monthly.
        var monthly: String?
        var saving: Int?
        /// Free days this person can still get.
        var trialDays: Int?
    }

    static let monthlyID = "com.dg21032.monitorthesituation.pro.monthly"
    static let yearlyID = "com.dg21032.monitorthesituation.pro.yearly"
    private static let savedKey = "hasPro"

    private(set) var isPro: Bool = UserDefaults.standard.bool(forKey: ProStore.savedKey)
    private(set) var paidUntil: Date?
    private(set) var offers: [Offer] = []
    private(set) var isLoading = false
    private(set) var isBuying = false
    var problem: String?

    var plan: Plan { Plan(isPro: isPro) }

    @ObservationIgnored private var products: [Product] = []
    @ObservationIgnored private var updates: Task<Void, Never>?

    /// Listens for renewals, refunds and purchases made elsewhere, for as long as the app runs.
    func start() {
        #if DEBUG
        if isSample {
            isPro = !UserDefaults.standard.bool(forKey: "free")
            offers = Self.samples
            return
        }
        #endif
        guard updates == nil else { return }
        updates = Task {
            for await update in StoreKit.Transaction.updates {
                if case .verified(let bought) = update { await bought.finish() }
                await refresh()
            }
        }
        Task { await refresh() }
    }

    func refresh() async {
        guard !isSample else { return }
        var found = false
        var until: Date?
        for await record in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let owned) = record, owned.revocationDate == nil,
                  owned.productID == Self.yearlyID || owned.productID == Self.monthlyID else { continue }
            found = true
            until = [until, owned.expirationDate].compactMap { $0 }.max()
        }
        UserDefaults.standard.set(found, forKey: Self.savedKey)
        paidUntil = until
        if isPro != found { isPro = found }
    }

    // MARK: Buying

    func loadOffers() async {
        guard offers.isEmpty, !isLoading, !isSample else { return }
        isLoading = true
        defer { isLoading = false }
        let found: [Product] = (try? await Product.products(for: [Self.yearlyID, Self.monthlyID])) ?? []
        products = found
        let monthly = found.first { $0.id == Self.monthlyID }
        var made: [Offer] = []
        for product in found.sorted(by: { (a: Product, b: Product) -> Bool in a.price > b.price }) {
            var offer = Offer(id: product.id, price: product.displayPrice, isYearly: product.id == Self.yearlyID)
            if offer.isYearly {
                offer.monthly = (product.price / 12).formatted(product.priceFormatStyle)
                if let monthly, monthly.price > 0 {
                    let share = NSDecimalNumber(decimal: product.price / (monthly.price * 12)).doubleValue
                    if share < 1 { offer.saving = Int((1 - share) * 100) }
                }
            }
            if let subscription = product.subscription, let trial = subscription.introductoryOffer, trial.paymentMode == .freeTrial,
               await subscription.isEligibleForIntroOffer {
                offer.trialDays = Self.days(trial.period)
            }
            made.append(offer)
        }
        offers = made
    }

    private static func days(_ period: Product.SubscriptionPeriod) -> Int {
        switch period.unit {
        case .day: return period.value
        case .week: return period.value * 7
        case .month: return period.value * 30
        case .year: return period.value * 365
        @unknown default: return period.value
        }
    }

    func buy(_ offer: Offer) async {
        guard !isBuying, let product = products.first(where: { $0.id == offer.id }) else { return }
        isBuying = true
        problem = nil
        defer { isBuying = false }
        do {
            let result = try await product.purchase()
            switch result {
            case .success(.verified(let bought)):
                await bought.finish()
                await refresh()
            case .success(.unverified):
                problem = "Apple couldn't confirm that purchase. Try Restore purchases."
            case .pending:
                problem = "This is waiting for approval. Pro turns on by itself once it's approved."
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            problem = error.localizedDescription
        }
    }

    func restore() async {
        problem = nil
        do {
            try await AppStore.sync()
        } catch {
            return // They closed Apple's sign-in.
        }
        await refresh()
        if !isPro { problem = "There's no active Pro subscription on this Apple account." }
    }

    private var isSample: Bool {
        #if DEBUG
        return SampleData.isOn
        #else
        return false
        #endif
    }

    #if DEBUG
    private static let samples = [
        Offer(id: yearlyID, price: "$39.99", isYearly: true, monthly: "$3.33", saving: 33, trialDays: 7),
        Offer(id: monthlyID, price: "$4.99", isYearly: false, trialDays: 7),
    ]
    #endif
}
