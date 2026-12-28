import SwiftUI

struct SettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appearance") private var appearance = "dark"
    @AppStorage("useModelAnalysis") private var useModelAnalysis = true

    var body: some View {
        NavigationStack {
            Form {
                Section("Appearance") {
                    Picker("Appearance", selection: $appearance) {
                        Text("System").tag("system")
                        Text("Dark").tag("dark")
                        Text("Light").tag("light")
                    }
                    .pickerStyle(.segmented)
                }
                .textCase(nil)
                Section("Analysis") {
                    Toggle("Write analysis with the on-device model", isOn: $useModelAnalysis)
                        .tint(Theme.accentMark)
                }
                .textCase(nil)
                PriceKeySection()
                CustomSourcesSection()
                outletSection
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

    private var outletSection: some View {
        Section("Built-in outlets") {
            ForEach(SourceCatalog.builtIn) { source in
                LabeledContent(source.name, value: source.category.rawValue)
            }
        }
        .textCase(nil)
    }
}

private struct PriceKeySection: View {
    @State private var key = ""
    @State private var hasKey = false

    var body: some View {
        Section {
            SecureField("Finnhub key (optional)", text: $key)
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
                Text("Without a key, prices come from an unofficial Yahoo feed that can lag or stop.")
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
