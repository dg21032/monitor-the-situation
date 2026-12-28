import SwiftUI

/// Shown once, on first launch.
struct IntroView: View {
    @Environment(ShellState.self) private var shell
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    line("square.grid.2x2", title: "Boards", text: "Each board collects tiles on one topic.")
                    line("doc.text", title: "Brief", text: "The brief tells you what changed on a board.")
                    line("scope", title: "Focus", text: "Focus holds you on one board until you leave.")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.gutter)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                buttons
            }
            .background(Theme.background)
            .navigationTitle("How it works")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func line(_ symbol: String, title: String, text: String) -> some View {
        HStack(alignment: .top, spacing: Theme.gutter) {
            Image(systemName: symbol)
                .font(.mtsTitle)
                .foregroundStyle(Theme.ink)
                .frame(minWidth: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.mtsHeadline).foregroundStyle(Theme.ink)
                Text(text).font(.mtsBody).foregroundStyle(Theme.muted)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var buttons: some View {
        VStack(spacing: Theme.gap) {
            Button {
                dismiss()
            } label: {
                Text("Start").frame(maxWidth: .infinity)
            }
            .buttonStyle(SquareButtonStyle(isOn: true))
            .keyboardShortcut(.defaultAction)
            .accessibilityIdentifier("intro.start")
            Button {
                shell.sheet = .newBoard
            } label: {
                Text("Follow a situation").frame(maxWidth: .infinity)
            }
            .buttonStyle(SquareButtonStyle())
            .accessibilityIdentifier("intro.follow")
        }
        .padding(Theme.gutter)
        .background(Theme.background)
    }
}
