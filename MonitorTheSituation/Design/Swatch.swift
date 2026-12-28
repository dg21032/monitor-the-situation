import SwiftUI

/// One visual choice with its name. Selection shows a check, a border and a VoiceOver value.
struct SwatchOption<Sample: View>: View {
    let name: String
    var note: String? = nil
    let isSelected: Bool
    let action: () -> Void
    @ViewBuilder var sample: Sample

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 6) {
                sample
                    .frame(maxWidth: .infinity)
                    .accessibilityHidden(true)
                caption
            }
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(Theme.surface)
            .overlay(Rectangle().strokeBorder(isSelected ? Theme.accentMark : Theme.line,
                                              lineWidth: isSelected ? 2 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(note.map { "\(name). \($0)" } ?? name)
        .accessibilityValue(isSelected ? "Selected" : "Not selected")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private var caption: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                if isSelected {
                    Image(systemName: "checkmark")
                        .font(.mtsCaption)
                        .foregroundStyle(Theme.accentMark)
                }
                Text(name).font(.mtsCaption).foregroundStyle(Theme.ink)
            }
            if let note {
                Text(note).font(.mtsCaption).foregroundStyle(Theme.muted)
            }
        }
        .multilineTextAlignment(.leading)
    }
}
