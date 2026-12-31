import AppIntents
import SwiftUI
import WidgetKit

/// One board, in every widget size. Also drawn inside the app for checking.
struct BoardWidgetView: View {
    let entry: WidgetBook.Entry?
    let paint: WidgetBook.Paint
    let family: WidgetFamily

    init(entry: WidgetBook.Entry?, paint: WidgetBook.Paint, family: WidgetFamily) {
        self.entry = entry
        self.paint = paint
        self.family = family
    }

    var body: some View {
        if let entry {
            switch family {
            case .accessoryInline:
                Text("\(entry.code): \(entry.headline)")
            case .accessoryCircular:
                circular(entry)
            case .accessoryRectangular:
                rectangular(entry)
            case .systemSmall:
                small(entry)
            case .systemLarge:
                panel(entry, storyLimit: 5, figureLimit: 4)
            default:
                panel(entry, storyLimit: entry.figures.isEmpty ? 3 : 2, figureLimit: 3)
            }
        } else {
            Text("Open the app once to fill this widget.")
                .font(.caption)
                .foregroundStyle(family.isAccessory ? Color.primary : color(paint.muted))
        }
    }

    /// In place of a medium or large widget on the free plan.
    static func proNote(_ paint: WidgetBook.Paint) -> some View {
        func color(_ hex: UInt32) -> Color {
            Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
        }
        return VStack(alignment: .leading, spacing: 6) {
            Text("Part of Awareness Pro").font(.headline).foregroundStyle(color(paint.ink))
            Text("Tap to see it, or pick the small widget, which is free.").font(.subheadline).foregroundStyle(color(paint.muted))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func color(_ hex: UInt32) -> Color {
        Color(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    // MARK: Lock Screen

    private func circular(_ entry: WidgetBook.Entry) -> some View {
        ZStack {
            AccessoryWidgetBackground()
            VStack(spacing: 0) {
                Text(entry.newCount > 0 ? "\(entry.newCount)" : "0")
                    .font(.system(.title3, design: .monospaced).weight(.semibold))
                    .widgetAccentable()
                Text(entry.code).font(.system(.caption2, design: .monospaced))
            }
            .minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.name), \(newText(entry))")
    }

    private func rectangular(_ entry: WidgetBook.Entry) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 4) {
                Text(entry.name).font(.caption.weight(.semibold)).widgetAccentable()
                Spacer(minLength: 0)
                if entry.newCount > 0 { Text("\(entry.newCount) new").font(.caption2) }
            }
            .lineLimit(1)
            Text(entry.headline).font(.caption).lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    // MARK: Home Screen

    private func small(_ entry: WidgetBook.Entry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                tag(entry.code)
                Spacer(minLength: 0)
                if entry.newCount > 0 {
                    Text("\(entry.newCount) new").font(.system(.caption2, design: .monospaced)).foregroundStyle(color(paint.ink))
                }
            }
            Text(entry.headline)
                .font(.custom("HelveticaNeue-Medium", size: 14, relativeTo: .footnote))
                .foregroundStyle(color(paint.ink))
                .lineLimit(5)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
            HStack(alignment: .bottom, spacing: 4) {
                if let figure = entry.figures.first {
                    figureRow(figure)
                    Spacer(minLength: 0)
                    refresh(entry, showsTime: false)
                } else {
                    refresh(entry, showsTime: true)
                    Spacer(minLength: 0)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func panel(_ entry: WidgetBook.Entry, storyLimit: Int, figureLimit: Int) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 8) {
                tag(entry.code)
                Text(entry.name)
                    .font(.custom("HelveticaNeue-Medium", size: 14, relativeTo: .footnote))
                    .foregroundStyle(color(paint.ink))
                    .lineLimit(1)
                Spacer(minLength: 0)
                refresh(entry, showsTime: true)
            }
            Rectangle().fill(color(paint.line)).frame(height: 1)
            if entry.stories.isEmpty {
                Text(entry.headline).font(.footnote).foregroundStyle(color(paint.ink)).lineLimit(3)
            }
            ForEach(entry.stories.prefix(storyLimit), id: \.self) { story in
                storyRow(story)
            }
            Spacer(minLength: 0)
            if !entry.figures.isEmpty {
                HStack(spacing: 12) {
                    ForEach(entry.figures.prefix(figureLimit), id: \.self) { figure in
                        figureColumn(figure)
                    }
                    Spacer(minLength: 0)
                }
            } else if !entry.note.isEmpty {
                Text(entry.note).font(.caption2).foregroundStyle(color(paint.muted)).lineLimit(family == .systemLarge ? 2 : 1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func tag(_ code: String) -> some View {
        Text(code)
            .font(.system(.caption2, design: .monospaced).weight(.semibold))
            .foregroundStyle(color(paint.onAccent))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .background(color(paint.accent))
            .widgetAccentable()
    }

    /// Loads the board without opening the app. The time next to it dims until the new stories are in.
    private func refresh(_ entry: WidgetBook.Entry, showsTime: Bool) -> some View {
        Button(intent: RefreshBoardIntent(entry.id)) {
            HStack(spacing: 5) {
                if showsTime { age(entry).invalidatableContent() }
                Image(systemName: "arrow.clockwise").font(.system(size: 12, weight: .semibold)).foregroundStyle(color(paint.ink))
            }
            .padding(.leading, showsTime ? 0 : 14)
            .frame(minHeight: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.vertical, -10)
        .accessibilityLabel("Refresh \(entry.name)")
    }

    private func age(_ entry: WidgetBook.Entry) -> some View {
        Group {
            if let problem = entry.problem {
                Text(problem).foregroundStyle(color(paint.caution))
            } else if let date = entry.updatedAt {
                Text(date, style: .time)
            } else {
                Text("Not loaded")
            }
        }
        .font(.system(.caption2, design: .monospaced))
        .foregroundStyle(color(paint.muted))
        .lineLimit(1)
    }

    private func storyRow(_ story: WidgetBook.Story) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Rectangle()
                .fill(story.isMoving ? color(story.status == "Escalating" ? paint.caution : paint.accent) : color(paint.line))
                .frame(width: 6, height: 6)
                .widgetAccentable(story.isMoving)
            Text(story.title)
                .font(.custom("HelveticaNeue", size: 13, relativeTo: .footnote))
                .foregroundStyle(color(paint.ink))
                .lineLimit(family == .systemLarge ? 2 : 1)
            Spacer(minLength: 4)
            if story.outlets > 1 {
                Text("\(story.outlets)").font(.system(.caption2, design: .monospaced)).foregroundStyle(color(paint.muted))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(story.status). \(story.title). \(story.outlets == 1 ? "1 outlet" : "\(story.outlets) outlets")")
    }

    private func figureRow(_ figure: WidgetBook.Figure) -> some View {
        HStack(spacing: 4) {
            Text(figure.value).foregroundStyle(color(paint.ink))
            Text(figure.change).foregroundStyle(changeColor(figure))
        }
        .font(.system(.caption2, design: .monospaced))
        .lineLimit(1)
        .minimumScaleFactor(0.8)
    }

    private func figureColumn(_ figure: WidgetBook.Figure) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(figure.name).font(.caption2).foregroundStyle(color(paint.muted)).lineLimit(1)
            figureRow(figure)
        }
        .accessibilityElement(children: .combine)
    }

    private func changeColor(_ figure: WidgetBook.Figure) -> Color {
        color(figure.direction > 0 ? paint.up : figure.direction < 0 ? paint.down : paint.muted)
    }

    private func newText(_ entry: WidgetBook.Entry) -> String {
        entry.newCount == 1 ? "1 new item" : "\(entry.newCount) new items"
    }
}

extension WidgetFamily {
    var isAccessory: Bool {
        switch self {
        case .accessoryInline, .accessoryCircular, .accessoryRectangular: true
        default: false
        }
    }
}
