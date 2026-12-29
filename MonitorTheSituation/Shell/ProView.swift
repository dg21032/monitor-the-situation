import StoreKit
import SwiftUI

enum LegalPages {
    static let terms = URL(string: "https://www.apple.com/legal/internet-services/itunes/dev/stdeula/")!
    static let privacy = URL(string: "https://github.com/dg21032/monitor-the-situation/blob/main/PRIVACY.md")!
}

extension View {
    /// Opens the Pro page when something asks for it.
    func proSheet(_ feature: Binding<ProFeature?>) -> some View {
        sheet(item: feature) { (wanted: ProFeature) in ProView(reason: wanted) }
    }
}

/// What Pro adds and costs. What brought the person here comes first.
struct ProView: View {
    let reason: ProFeature

    @Environment(\.dismiss) private var dismiss
    @State private var pickedID: String?
    @State private var isRedeeming = false

    private var store: ProStore { .shared }
    private var picked: ProStore.Offer? { store.offers.first { $0.id == pickedID } ?? store.offers.first }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    heading
                    features
                    Text("Always free: following topics, the Brief, live ships and planes, hazards, article pages and notes. If Pro ends, you keep the boards and alerts you made.")
                        .font(.mtsBody)
                        .foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    links
                }
                .frame(maxWidth: 560, alignment: .leading)
                .padding(Theme.gutter)
                .frame(maxWidth: .infinity)
            }
            .background(Theme.background)
            .safeAreaInset(edge: .bottom, spacing: 0) { buyBar }
            .navigationTitle("Awareness Pro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Not now") { dismiss() }
                }
            }
        }
        .task {
            store.problem = nil
            await store.loadOffers()
        }
        .offerCodeRedemption(isPresented: $isRedeeming) { _ in
            Task { await ProStore.shared.refresh() }
        }
        .onChange(of: store.isPro) { (_: Bool, isPro: Bool) in
            if isPro { dismiss() }
        }
    }

    private var heading: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(reason.title).font(.mtsDisplay).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text("Part of Awareness Pro.").font(.mtsBody).foregroundStyle(Theme.muted)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private var features: some View {
        VStack(spacing: 0) {
            ForEach([reason] + ProFeature.allCases.filter { $0 != reason }) { (feature: ProFeature) in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: feature.symbol)
                        .foregroundStyle(Theme.accentMark)
                        .frame(width: 24)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(feature.title).font(.mtsHeadline).foregroundStyle(Theme.ink)
                        Text(feature.detail).font(.mtsCaption).foregroundStyle(Theme.muted)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .padding(12)
                .accessibilityElement(children: .combine)
                if feature != lastFeature { Hairline() }
            }
        }
        .background(Theme.surface)
        .overlay(Rectangle().strokeBorder(Theme.line, lineWidth: 1))
    }

    private var lastFeature: ProFeature? { ProFeature.allCases.last { $0 != reason } }

    private var links: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button("Restore purchases") { Task { await store.restore() } }.frame(minHeight: 44)
            Button("Redeem a code") { isRedeeming = true }.frame(minHeight: 44)
            Link("Terms of use", destination: LegalPages.terms).frame(minHeight: 44)
            Link("Privacy policy", destination: LegalPages.privacy).frame(minHeight: 44)
        }
        .font(.mtsBody)
        .foregroundStyle(Theme.ink)
        .underline()
    }

    // MARK: Buying

    private var buyBar: some View {
        VStack(spacing: 0) {
            Hairline()
            VStack(alignment: .leading, spacing: 10) {
                if let picked {
                    HStack(spacing: Theme.gap) {
                        ForEach(store.offers) { (offer: ProStore.Offer) in option(offer, isOn: offer == picked) }
                    }
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    buyButton(picked)
                    Text(terms(picked)).font(.mtsCaption).foregroundStyle(Theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                } else if store.isLoading {
                    ProgressView("Getting prices").font(.mtsBody)
                } else {
                    Text("Prices couldn't be loaded. Check your connection.").font(.mtsBody).foregroundStyle(Theme.ink)
                    Button("Try again") { Task { await store.loadOffers() } }.buttonStyle(SquareButtonStyle())
                }
                if let problem = store.problem {
                    Text(problem).font(.mtsBody).foregroundStyle(Theme.caution)
                }
            }
            .frame(maxWidth: 560, alignment: .leading)
            .padding(Theme.gutter)
        }
        .frame(maxWidth: .infinity)
        .background(Theme.background)
    }

    private func option(_ offer: ProStore.Offer, isOn: Bool) -> some View {
        Button { pickedID = offer.id } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(offer.isYearly ? "Yearly" : "Monthly").font(.mtsCaption)
                Text(offer.price).font(.mtsFigureLarge)
                Text(note(offer)).font(.mtsCaption).lineLimit(1).minimumScaleFactor(0.7)
            }
            .foregroundStyle(Theme.ink)
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isOn ? Theme.raised : Theme.surface)
            .overlay(Rectangle().strokeBorder(isOn ? Theme.accentMark : Theme.line, lineWidth: isOn ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }

    private func note(_ offer: ProStore.Offer) -> String {
        guard let monthly = offer.monthly else { return "Billed every month" }
        guard let saving = offer.saving else { return "\(monthly) a month" }
        return "\(monthly) a month, save \(saving)%"
    }

    private func buyButton(_ offer: ProStore.Offer) -> some View {
        Button {
            Task { await store.buy(offer) }
        } label: {
            Text(store.isBuying ? "One moment" : offer.trialDays.map { "Start \($0) free days" } ?? "Get Pro")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(SquareButtonStyle(isOn: true))
        .disabled(store.isBuying)
        .accessibilityIdentifier("pro.buy")
    }

    private func terms(_ offer: ProStore.Offer) -> String {
        let price = "\(offer.price) a \(offer.isYearly ? "year" : "month")"
        let start = offer.trialDays.map { "Free for \($0) days, then \(price)." } ?? "\(price)."
        return start + " It renews by itself until you cancel. Cancel in your Apple account at least a day before it renews."
    }
}

/// Stands where something from Pro would be.
struct ProMessage: View {
    let text: String
    let feature: ProFeature
    @State private var wanted: ProFeature?

    init(_ text: String, feature: ProFeature) {
        self.text = text
        self.feature = feature
    }

    var body: some View {
        TileMessage(text: text, actionTitle: "See Awareness Pro") { wanted = feature }
            .proSheet($wanted)
    }
}

/// In Settings: the plan, and how to change it.
struct PlanSection: View {
    @State private var wanted: ProFeature?
    @State private var isManaging = false

    private var store: ProStore { .shared }

    var body: some View {
        Section("Your plan") {
            LabeledContent("Plan", value: store.isPro ? "Awareness Pro" : "Free")
            if store.isPro {
                if let until = store.paidUntil {
                    LabeledContent("Paid until", value: until.formatted(date: .abbreviated, time: .omitted))
                }
                Button("Manage subscription") { isManaging = true }
                    .manageSubscriptionsSheet(isPresented: $isManaging)
            } else {
                Button("See Awareness Pro") { wanted = .boards }
                    .accessibilityIdentifier("settings.pro")
                    .proSheet($wanted)
            }
        }
        .textCase(nil)
    }
}
