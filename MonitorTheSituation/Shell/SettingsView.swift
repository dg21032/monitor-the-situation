import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(ShellState.self) private var shell
    @AppStorage("appearance") private var appearance = "dark"
    @AppStorage("useModelAnalysis") private var useModelAnalysis = true

    var body: some View {
        NavigationStack {
            Form {
                PlanSection()
                Section {
                    entry("Theme and colors", symbol: "paintpalette", sheet: .themes)
                    entry("Alerts", symbol: "bell", sheet: .alerts)
                }
                Section("Widgets") {
                    Text("Touch and hold your Home Screen or Lock Screen to add a board as a widget. To pick another board, touch and hold the widget and choose Edit. Widgets update about every 30 minutes, when iOS allows it. On the Home Screen, tap the arrow to update one now. Medium and large ones are part of Awareness Pro.")
                        .font(.mtsBody)
                }
                .textCase(nil)
                Section("Analysis") {
                    Toggle("Write analysis with the on-device model", isOn: $useModelAnalysis)
                        .tint(Theme.accentMark)
                }
                .textCase(nil)
                if Edition.isStore { CustomSourcesSection() }
                ContactSection()
                PriceKeySection()
                if !Edition.isStore { CustomSourcesSection() }
                outletSection
                AboutSection()
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .preferredColorScheme(colorScheme)
    }

    private var colorScheme: ColorScheme? {
        switch appearance {
        case "light": return .light
        case "system": return nil
        default: return .dark
        }
    }

    private func entry(_ title: String, symbol: String, sheet: ShellSheet) -> some View {
        Button {
            shell.sheet = sheet
        } label: {
            HStack {
                Label(title, systemImage: symbol).foregroundStyle(Theme.ink)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").foregroundStyle(Theme.muted).accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
    }

    private var outletSection: some View {
        Section(Edition.isStore ? "Built-in sources" : "Built-in outlets") {
            ForEach(SourceCatalog.builtIn) { source in
                LabeledContent(source.name, value: source.category.rawValue)
            }
        }
        .textCase(nil)
    }
}

private struct ContactSection: View {
    @Environment(DeskStore.self) private var desk
    @AppStorage(ContactIdentity.key) private var email = ""

    var body: some View {
        Section {
            TextField("Contact email", text: $email)
                .keyboardType(.emailAddress)
                .textContentType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit { reload() }
        } header: {
            Text("Company filings and jobs data")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if !email.isEmpty && !ContactIdentity.isValid(ContactIdentity.clean(email)) {
                    Text("That does not look like an email address yet.")
                }
                Text("The SEC and the Bureau of Labor Statistics only answer apps that give a contact email. Yours stays on this phone and is sent only to those two.")
            }
        }
        .textCase(nil)
        .onDisappear { reload() }
    }

    private func reload() {
        guard ContactIdentity.isSet else { return }
        desk.retryAfterContactChange()
    }
}

private struct PriceKeySection: View {
    @State private var key = ""
    @State private var hasKey = false

    var body: some View {
        Section {
            SecureField(Edition.isStore ? "Finnhub key" : "Finnhub key (optional)", text: $key)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .onSubmit { save() }
            Button("Save key") { save() }
                .disabled(key.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            if hasKey {
                Button("Remove saved key", role: .destructive) { remove() }
            }
        } header: {
            Text("Prices")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if hasKey { Text("A key is saved.") }
                #if STORE_EDITION
                Text("US stock prices need your own free key from finnhub.io. Rates and currencies work without one.")
                #else
                Text("Without a key, prices come from an unofficial Yahoo feed that can lag or stop.")
                #endif
                Text("Prices may be delayed. Not investment advice.")
            }
        }
        .textCase(nil)
        .onAppear { reload() }
    }

    private func reload() {
        hasKey = KeychainStore.read(KeychainStore.finnhub) != nil
    }

    private func save() {
        let value = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return }
        KeychainStore.save(value, account: KeychainStore.finnhub)
        key = ""
        reload()
    }

    private func remove() {
        KeychainStore.delete(KeychainStore.finnhub)
        reload()
    }
}

private struct CustomSourcesSection: View {
    @Environment(LibraryStore.self) private var library
    @State private var name = ""
    @State private var address = ""
    @State private var problem: String? = nil

    var body: some View {
        Section {
            ForEach(library.customSources) { source in
                VStack(alignment: .leading, spacing: 2) {
                    Text(source.name)
                    Text(source.url.absoluteString).font(.mtsCaption).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
            .onDelete { offsets in
                library.customSources.remove(atOffsets: offsets)
            }
            TextField("Name", text: $name)
            TextField("https://example.com/feed.xml", text: $address)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Add source") { add() }
                .disabled(name.isEmpty || address.isEmpty)
        } header: {
            Text("Custom RSS sources")
        } footer: {
            Text(problem ?? "Pick added sources in a news feed module. Swipe to remove one.")
        }
        .textCase(nil)
    }

    private func add() {
        let title = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let text = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty else {
            problem = "Enter a name."
            return
        }
        guard let url = URL(string: text), url.scheme?.lowercased() == "https",
              let host = url.host(), host.contains(".") else {
            problem = "Enter a full https address."
            return
        }
        guard !library.sources.contains(where: { $0.url == url }) else {
            problem = "That source is already listed."
            return
        }
        library.customSources.append(FeedSource(id: "custom-\(UUID().uuidString)", name: title, url: url, category: .custom))
        name = ""
        address = ""
        problem = nil
    }
}

private struct DataSource: Identifiable {
    let name: String
    let use: String
    let url: URL
    var id: String { name }

    init(_ name: String, _ use: String, _ address: String) {
        self.name = name
        self.use = use
        url = URL(string: address)!
    }
}

private struct AboutSection: View {
    private static let sources: [DataSource] = editionSources + [
        DataSource("Finnhub", "US stock prices, with your key", "https://finnhub.io"),
        DataSource("SEC EDGAR", "Company filings", "https://www.sec.gov/edgar"),
        DataSource("USGS", "Earthquakes", "https://earthquake.usgs.gov"),
        DataSource("NASA EONET", "Natural events", "https://eonet.gsfc.nasa.gov"),
        DataSource("adsb.lol", "Aircraft positions, open data under the ODbL 1.0 license", "https://adsb.lol"),
        DataSource("GDELT Project", Edition.isStore ? "Story search and coverage volume" : "Coverage volume", "https://www.gdeltproject.org"),
        DataSource("Bureau of Labor Statistics", "Economic calendar", "https://www.bls.gov"),
        DataSource("Bureau of Economic Analysis", "Economic calendar", "https://www.bea.gov"),
        DataSource("Federal Reserve", "Meeting dates", "https://www.federalreserve.gov"),
    ]
    #if STORE_EDITION
    private static let editionSources = [
        DataSource("Hormuz Tracker", "Ships at Hormuz and Bab el-Mandeb, and daily Hormuz crossings, CC BY 4.0", "https://hormuz.data-tracking.net"),
        DataSource("Fintraffic", "Ships in the Gulf of Finland, CC BY 4.0, changed to fit this app", "https://www.digitraffic.fi/en/"),
        DataSource("US Treasury", "Daily yields", "https://home.treasury.gov"),
        DataSource("European Central Bank", "Daily reference exchange rates", "https://www.ecb.europa.eu"),
    ]
    #else
    private static let editionSources = [
        DataSource("Open Waters AIS", "Ship positions, with AISHub and volunteer receivers", "https://openwaters.io/ais/"),
        DataSource("IMF PortWatch", "Daily ships through Hormuz, with UN Global Platform", "https://portwatch.imf.org"),
        DataSource("Straits", "Republishes the PortWatch counts", "https://straits.live"),
        DataSource("Yahoo Finance", "Prices and symbol search", "https://finance.yahoo.com"),
        DataSource("Google News", "Story search", "https://news.google.com"),
    ]
    #endif
    private static let projectPage = URL(string: "https://github.com/dg21032/monitor-the-situation")!

    var body: some View {
        Section("About") {
            LabeledContent("Version", value: version)
            Text("There is no account, and the app talks directly to the sources listed here and the picture and video hosts they link to. Your holdings stay on this phone, though price sources receive the symbols you follow.")
            Text("Prices may be delayed. Not investment advice.")
            Link("Project page", destination: Self.projectPage)
        }
        .textCase(nil)
        Section("Data sources") {
            ForEach(Self.sources) { source in
                sourceLink(source)
            }
        }
        .textCase(nil)
    }

    private var version: String {
        let info = Bundle.main.infoDictionary
        let version = info?["CFBundleShortVersionString"] as? String ?? "?"
        let build = info?["CFBundleVersion"] as? String ?? "?"
        return "\(version) (\(build))"
    }

    private func sourceLink(_ source: DataSource) -> some View {
        Link(destination: source.url) {
            VStack(alignment: .leading, spacing: 2) {
                Text(source.name).foregroundStyle(Theme.ink)
                Text(source.use).font(.mtsCaption).foregroundStyle(Theme.muted)
            }
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
    }
}
