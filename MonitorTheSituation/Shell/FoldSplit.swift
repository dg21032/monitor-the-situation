import SwiftUI

/// Two panes side by side. On iOS 27.1 the system arranges them around the hinge.
struct FoldSplit<Primary: View, Secondary: View>: View {
    private let primary: Primary
    private let secondary: Secondary

    init(@ViewBuilder primary: () -> Primary, @ViewBuilder secondary: () -> Secondary) {
        self.primary = primary()
        self.secondary = secondary()
    }

    var body: some View {
        if #available(iOS 27.1, *) {
            ArrangementView {
                primary
            } secondary: {
                secondary
            }
            .arrangementViewStyle(.split)
        } else {
            HStack(spacing: 0) {
                primary.frame(maxWidth: .infinity, maxHeight: .infinity)
                Rectangle().fill(Theme.line).frame(width: 1)
                secondary.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
}
