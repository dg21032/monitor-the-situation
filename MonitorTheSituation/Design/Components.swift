import SwiftUI

/// The frame around every module: hairline border, title row, content.
struct TilePanel<Content: View>: View {
    let title: String
    var detail: String?
    var priority: Priority = .secondary
    var isLoading = false
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                if priority == .primary {
                    Rectangle().fill(Theme.accentMark).frame(width: 6, height: 6)
                        .accessibilityLabel("Priority 1")
                }
                Text(title).font(.mtsHeadline).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer(minLength: 4)
                if isLoading {
                    ProgressView().controlSize(.mini)
                } else if let detail {
                    Text(detail).font(.mtsData).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 44)
            Hairline()
            content.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Theme.surface)
        .overlay(Rectangle().strokeBorder(Theme.line, lineWidth: 1))
        .clipped()
    }
}

struct Hairline: View {
    var body: some View { Rectangle().fill(Theme.line).frame(height: 1) }
}

/// Square, bordered. `isOn` fills it with the accent.
struct SquareButtonStyle: ButtonStyle {
    var isOn = false
    func makeBody(configuration: Configuration) -> some View {
        SquareButtonFace(configuration: configuration, isOn: isOn)
    }
}

/// A view of its own so that theme changes redraw the button.
private struct SquareButtonFace: View {
    let configuration: ButtonStyleConfiguration
    let isOn: Bool

    var body: some View {
        configuration.label
            .font(.mtsHeadline)
            .foregroundStyle(isOn ? Theme.onAccent : Theme.ink)
            .padding(.horizontal, 12)
            .frame(minWidth: 44, minHeight: 44)
            .background(isOn ? Theme.accent : configuration.isPressed ? Theme.raised : Theme.surface)
            .overlay(Rectangle().strokeBorder(isOn ? Theme.accentEdge : Theme.line, lineWidth: 1))
            .contentShape(Rectangle())
    }
}

struct StatusTag: View {
    let status: DevelopmentStatus
    var body: some View {
        Text(status.label)
            .font(.mtsCaption)
            .foregroundStyle(status == .new ? Theme.onAccent : Theme.status(status))
            .padding(.horizontal, 5).padding(.vertical, 2)
            .background(status == .new ? Theme.accent : Color.clear)
            .overlay(Rectangle().strokeBorder(status == .new ? Theme.accentEdge : Theme.status(status).opacity(0.5), lineWidth: 1))
    }
}

/// Text for a tile that has nothing to show, with one optional action.
struct TileMessage: View {
    let text: String
    var actionTitle: String?
    var action: (() -> Void)?
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(text).font(.mtsBody).foregroundStyle(Theme.muted)
            if let actionTitle, let action {
                Button(actionTitle, action: action).buttonStyle(SquareButtonStyle())
            }
        }
        .padding(10)
    }
}

enum Fmt {
    static func price(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(abs(value) < 1 ? 4 : 2)))
    }
    static func percent(_ value: Double) -> String { String(format: "%+.2f%%", value) }
    static func signed(_ value: Double) -> String {
        (value >= 0 ? "+" : "−") + abs(value).formatted(.number.precision(.fractionLength(2)))
    }
    static func money(_ value: Double, _ code: String = "USD") -> String { value.formatted(.currency(code: code)) }
    /// "now", "4m", "3h", "2d"
    static func age(_ date: Date, now: Date = .now) -> String {
        let seconds = max(0, now.timeIntervalSince(date))
        switch seconds {
        case ..<60: return "now"
        case ..<3600: return "\(Int(seconds / 60))m"
        case ..<86400: return "\(Int(seconds / 3600))h"
        default: return "\(Int(seconds / 86400))d"
        }
    }
    static func clock(_ date: Date) -> String { date.formatted(date: .omitted, time: .shortened) }
}
