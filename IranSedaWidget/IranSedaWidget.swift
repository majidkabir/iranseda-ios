import AppIntents
import SwiftUI
import WidgetKit

struct SedaEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct SedaProvider: TimelineProvider {
    func placeholder(in context: Context) -> SedaEntry {
        SedaEntry(date: .now, snapshot: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (SedaEntry) -> Void) {
        completion(SedaEntry(date: .now, snapshot: context.isPreview ? .sample : .load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SedaEntry>) -> Void) {
        // The app reloads the widget whenever favourites or history change.
        completion(Timeline(entries: [SedaEntry(date: .now, snapshot: .load())], policy: .never))
    }
}

struct SedaWidgetView: View {
    let snapshot: WidgetSnapshot
    @Environment(\.widgetFamily) private var family

    private let accent = Color(red: 0.04, green: 0.48, blue: 0.34)

    var body: some View {
        Group {
            if family == .accessoryCircular {
                circular
            } else if family == .accessoryRectangular {
                rectangular
            } else if family == .accessoryInline {
                inline
            } else if snapshot.recent == nil && snapshot.stations.isEmpty {
                empty
            } else if family == .systemSmall {
                small
            } else {
                medium
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
        .containerBackground(for: .widget) {
            if family == .accessoryCircular || family == .accessoryRectangular || family == .accessoryInline {
                Color.clear
            } else {
                Color(.systemBackground)
            }
        }
    }

    // Lock screen: what to go on with, one tap away.
    private var lockEntry: WidgetSnapshot.Entry? { snapshot.recent ?? snapshot.stations.first }

    private var circular: some View {
        ZStack {
            AccessoryWidgetBackground()
            Image(systemName: lockEntry?.isStation == true ? "dot.radiowaves.left.and.right" : "headphones")
                .font(.vz(.title3, .semibold))
        }
        .widgetURL(lockEntry?.url)
        .accessibilityLabel(lockEntry.map { ($0.isStation ? "پخش زنده " : "ادامهٔ ") + "«" + $0.title + "»" } ?? "\u{2068}Seda+\u{2069}، چیزی در حال پخش نیست")
    }

    private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Label(lockEntry?.isStation == true ? "پخش زنده" : "ادامهٔ شنیدن",
                  systemImage: lockEntry?.isStation == true ? "dot.radiowaves.left.and.right" : "headphones")
                .font(.vz(.caption, .semibold))
                .widgetAccentable()
            Text(lockEntry?.title ?? "چیزی پخش کنید").font(.vz(.headline)).lineLimit(1)
            if let subtitle = lockEntry?.subtitle, !subtitle.isEmpty {
                Text(subtitle).font(.vz(.caption)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetURL(lockEntry?.url)
    }

    private var inline: some View {
        Label(lockEntry?.title ?? "Seda+", systemImage: lockEntry?.isStation == true ? "dot.radiowaves.left.and.right" : "headphones")
            .widgetURL(lockEntry?.url)
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "waveform").font(.vz(.title2)).foregroundStyle(accent)
            Text("چیزی پخش کنید یا شبکه‌ای را به علاقه‌مندی‌ها اضافه کنید")
                .font(.vz(.caption))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    @ViewBuilder private var small: some View {
        if let entry = snapshot.recent ?? snapshot.stations.first {
            resume(entry).widgetURL(entry.url)
        }
    }

    private var medium: some View {
        HStack(spacing: 12) {
            if let entry = snapshot.recent {
                Link(destination: entry.url) { resume(entry) }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            if !snapshot.stations.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(snapshot.stations.prefix(3)) { station in
                        Link(destination: station.url) {
                            HStack(spacing: 8) {
                                Image(systemName: "dot.radiowaves.left.and.right")
                                    .font(.vz(.caption))
                                    .foregroundStyle(.white)
                                    .frame(width: 26, height: 26)
                                    .background(accent, in: Circle())
                                Text(station.title).font(.vz(.footnote, .medium)).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 5)
                            .padding(.horizontal, 8)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .accessibilityLabel("پخش زنده \(station.title)")
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    private func resume(_ entry: WidgetSnapshot.Entry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                Image(systemName: entry.isStation ? "dot.radiowaves.left.and.right" : "headphones")
                    .font(.vz(.headline))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(accent, in: RoundedRectangle(cornerRadius: 10))
                    .accessibilityHidden(true)
                Spacer(minLength: 0)
                if !entry.isStation {
                    // Plays right from the widget, without opening the app.
                    Button(intent: ResumeControlIntent()) {
                        Image(systemName: "play.fill")
                            .font(.vz(.subheadline, .bold))
                            .foregroundStyle(.white)
                            .frame(width: 36, height: 36)
                            .background(accent, in: Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("ادامهٔ پخش " + entry.title)
                }
            }
            Spacer(minLength: 0)
            Text(entry.isStation ? "پخش زنده" : "ادامهٔ شنیدن")
                .font(.vz(.caption2, .semibold))
                .foregroundStyle(accent)
            Text(entry.title).font(.vz(.subheadline, .semibold)).lineLimit(2)
            if !entry.subtitle.isEmpty {
                Text(entry.subtitle).font(.vz(.caption2)).foregroundStyle(.secondary).lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .accessibilityElement(children: .contain)
    }
}

@main
struct SedaWidgets: WidgetBundle {
    var body: some Widget {
        SedaWidget()
        if #available(iOS 18, *) {
            ResumeControl()
            PlayPauseControl()
        }
    }
}

/// Control Center / Lock Screen / Action button: "continue listening".
@available(iOS 18, *)
struct ResumeControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.majidkabir.iranseda.resume") {
            ControlWidgetButton(action: ResumeControlIntent()) {
                Label("ادامهٔ شنیدن", systemImage: "play.circle")
            }
        }
        .displayName("ادامهٔ شنیدن")
        .description("آخرین کتاب یا شبکه را از همان‌جا ادامه می‌دهد.")
    }
}

/// Play / pause from Control Center.
@available(iOS 18, *)
struct PlayPauseControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.majidkabir.iranseda.playpause") {
            ControlWidgetButton(action: TogglePlaybackIntent()) {
                Label("پخش یا مکث", systemImage: "playpause.fill")
            }
        }
        .displayName("پخش یا مکث \u{2068}Seda+\u{2069}")
    }
}

struct SedaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetSnapshot.kind, provider: SedaProvider()) { entry in
            SedaWidgetView(snapshot: entry.snapshot)
        }
        .configurationDisplayName("Seda+")
        .description("ادامهٔ شنیدن و شبکه‌های دلخواه شما، روی صفحهٔ اصلی و صفحهٔ قفل.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
