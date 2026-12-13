import SwiftUI
import WidgetKit

/// Watch face and Smart Stack: go on with the last book or station in one tap.
struct WatchEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
    /// Smart Stack: rise to the top when there is something to go on with.
    var relevance: TimelineEntryRelevance? {
        snapshot.recent != nil ? TimelineEntryRelevance(score: 50) : TimelineEntryRelevance(score: 0)
    }
}

struct WatchProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchEntry { WatchEntry(date: .now, snapshot: .sample) }

    func getSnapshot(in context: Context, completion: @escaping (WatchEntry) -> Void) {
        completion(WatchEntry(date: .now, snapshot: context.isPreview ? .sample : .load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchEntry>) -> Void) {
        // The watch app reloads this whenever history or favourites change.
        completion(Timeline(entries: [WatchEntry(date: .now, snapshot: .load())], policy: .never))
    }
}

struct WatchWidgetView: View {
    let snapshot: WidgetSnapshot
    @Environment(\.widgetFamily) private var family

    private var entry: WidgetSnapshot.Entry? { snapshot.recent ?? snapshot.stations.first }
    private var symbol: String { entry?.isStation == true ? "dot.radiowaves.left.and.right" : "headphones" }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                if entry?.isStation != true, let progress = snapshot.progress, progress > 0 {
                    // A book: how much is heard, around its symbol (as on the iPhone Lock Screen).
                    Gauge(value: min(max(progress, 0), 1)) {
                        Image(systemName: symbol)
                    } currentValueLabel: {
                        Image(systemName: symbol).font(.vz(.body, .semibold))
                    }
                    .gaugeStyle(.accessoryCircularCapacity)
                } else {
                    ZStack {
                        AccessoryWidgetBackground()
                        Image(systemName: symbol).font(.vz(.title3, .semibold))
                    }
                }
            case .accessoryCorner:
                Image(systemName: symbol)
                    .font(.vz(.title3, .semibold))
                    .widgetLabel {
                        if entry?.isStation != true, let progress = snapshot.progress, progress > 0 {
                            ProgressView(value: min(max(progress, 0), 1))
                        } else {
                            Text(entry?.title ?? "Seda+")
                        }
                    }
            case .accessoryInline:
                Label(entry?.title ?? "Seda+", systemImage: symbol)
            default:
                VStack(alignment: .leading, spacing: 1) {
                    Label(entry?.isStation == true ? "پخش زنده" : "ادامهٔ شنیدن", systemImage: symbol)
                        .font(.vz(.caption2, .semibold))
                        .widgetAccentable()
                    Text(entry?.title ?? "چیزی پخش کنید").font(.vz(.headline)).lineLimit(1)
                    if let subtitle = entry?.subtitle, !subtitle.isEmpty {
                        Text(subtitle).font(.vz(.caption2)).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .widgetURL(entry?.url)
        .containerBackground(for: .widget) { Color.clear }
        .accessibilityLabel(entry.map { ($0.isStation ? "پخش زنده " : "ادامهٔ ") + "«" + $0.title + "»" } ?? "\u{2068}Seda+\u{2069}، چیزی در حال پخش نیست")
    }
}

@main
struct SedaWatchWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.kind, provider: WatchProvider()) { entry in
            WatchWidgetView(snapshot: entry.snapshot)
        }
        .configurationDisplayName("Seda+")
        .description("ادامهٔ شنیدن با یک لمس.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner])
    }
}
