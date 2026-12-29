import SwiftUI
import UIKit

/// What to show after a rule is turned on without notification permission.
enum NotificationPrompt {
    case explain, off
    /// All free alerts are in use.
    case pro
}

extension AlertStore {
    /// False when one more alert that's on needs Pro.
    var hasRoom: Bool { ProStore.shared.plan.canTurnOnAlert(having: rules.filter(\.isOn).count) }

    /// Turns the rule on or off, then says what the person still needs to hear about permission.
    func tapNotify(_ condition: AlertRule.Condition) async -> NotificationPrompt? {
        if !isNotifying(condition), !hasRoom { return .pro }
        guard toggleNotifying(condition) else { return nil }
        await refreshPermission()
        switch permission {
        case .notAsked: return .explain
        case .denied: return .off
        case .allowed: return nil
        }
    }
}

/// The explanation before the system asks, and the note for when notifications are off.
struct NotificationPrompts: ViewModifier {
    @Binding var isExplaining: Bool
    @Binding var isOff: Bool

    @Environment(AlertStore.self) private var alerts
    @Environment(\.openURL) private var openURL

    func body(content: Content) -> some View {
        content
            .alert("Allow notifications?", isPresented: $isExplaining) {
                Button("Continue") { Task { await alerts.requestPermission() } }
                Button("Not now", role: .cancel) {}
            } message: {
                Text("The app uses notifications only to tell you when one of your alerts is met.")
            }
            .alert("Notifications are off", isPresented: $isOff) {
                Button("Open notification settings") {
                    if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                }
                Button("Not now", role: .cancel) {}
            } message: {
                Text("Your alert is saved. Notifications are off for this app, so it only shows under Alerts.")
            }
    }
}

extension View {
    func notificationPrompts(isExplaining: Binding<Bool>, isOff: Binding<Bool> = .constant(false)) -> some View {
        modifier(NotificationPrompts(isExplaining: isExplaining, isOff: isOff))
    }
}

/// One tap to be told about what is on screen, and one more to stop.
struct NotifyButton: View {
    let condition: AlertRule.Condition
    /// Names the subject for VoiceOver.
    let about: String

    @Environment(AlertStore.self) private var alerts
    @State private var isExplaining = false
    @State private var isOff = false
    @State private var wanted: ProFeature?

    var body: some View {
        let isOn = alerts.isNotifying(condition)
        Button {
            Task {
                switch await alerts.tapNotify(condition) {
                case .explain: isExplaining = true
                case .off: isOff = true
                case .pro: wanted = .alerts
                case nil: break
                }
            }
        } label: {
            Label(isOn ? "Notifying you" : "Notify me", systemImage: isOn ? "bell.fill" : "bell")
        }
        .buttonStyle(SquareButtonStyle(isOn: isOn))
        .accessibilityLabel(isOn ? "Notifying you about \(about)" : "Notify me about \(about)")
        .accessibilityHint(isOn ? "Stops these notifications" : "Turns on notifications")
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .notificationPrompts(isExplaining: $isExplaining, isOff: $isOff)
        .proSheet($wanted)
    }
}
