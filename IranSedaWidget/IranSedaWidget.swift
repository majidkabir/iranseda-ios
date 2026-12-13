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
    /// Tinted and clear Home Screens: no solid fills, the glyphs take the system tint.
    @Environment(\.widgetRenderingMode) private var renderingMode
    private var fill: Color { renderingMode == .fullColor ? accent : Color.primary.opacity(0.15) }

    private let accent = Color(red: 0.04, green: 0.48, blue: 0.34)
    @Environment(\.colorScheme) private var scheme
    private var labelGreen: Color { scheme == .dark ? Color(red: 0.24, green: 0.86, blue: 0.59) : accent }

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

    @ViewBuilder private var circular: some View {
        let symbol = lockEntry?.isStation == true ? "dot.radiowaves.left.and.right" : "headphones"
        Group {
            if lockEntry?.isStation != true, let progress = snapshot.progress, progress > 0 {
                // A book: how much is heard, around its symbol.
                Gauge(value: min(max(progress, 0), 1)) {
                    Image(systemName: symbol)
                } currentValueLabel: {
                    Image(systemName: symbol).font(.vz(.body, .semibold))
                }
                .gaugeStyle(.accessoryCircularCapacity)
            } else {
                ZStack {
                    AccessoryWidgetBackground()
                    Image(systemName: symbol)
                        .font(.vz(.title3, .semibold))
                }
            }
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
                resume(entry)
                    .widgetURL(entry.url)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            if !snapshot.stations.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(snapshot.stations.prefix(3)) { station in
                        // A station plays in place; on air, its disc turns into stop.
                        let on = snapshot.playingID == station.id
                        Button(intent: PlaySavedIntent(itemID: station.id)) {
                            HStack(spacing: 8) {
                                Image(systemName: on ? "stop.fill" : "dot.radiowaves.left.and.right")
                                    .font(.vz(.caption))
                                    .foregroundStyle(.white)
                                    .frame(width: 26, height: 26)
                                    .background(fill, in: Circle())
                                    .widgetAccentable()
                                Text(station.title).font(.vz(.footnote, .medium)).lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .padding(.vertical, 5)
                            .padding(.horizontal, 8)
                            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 10))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel((on ? "توقف " : "پخش زنده ") + station.title)
                    }
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    /// The item's cover when the app saved one, else the kind's symbol on the accent.
    @ViewBuilder private func cover(_ entry: WidgetSnapshot.Entry, side: CGFloat) -> some View {
        if let name = entry.thumb, let folder = WidgetSnapshot.thumbFolder,
           let image = UIImage(contentsOfFile: folder.appendingPathComponent(name).path) {
            DesaturatedCover(image: image)
                .frame(width: side, height: side)
                .clipShape(RoundedRectangle(cornerRadius: 10))
                .accessibilityHidden(true)
        } else {
            Image(systemName: entry.isStation ? "dot.radiowaves.left.and.right" : "headphones")
                .font(.vz(.headline))
                .foregroundStyle(.white)
                .frame(width: side, height: side)
                .background(fill, in: RoundedRectangle(cornerRadius: 10))
                .widgetAccentable()
                .accessibilityHidden(true)
        }
    }

    private func resume(_ entry: WidgetSnapshot.Entry) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                cover(entry, side: 44)
                Spacer(minLength: 0)
                // Plays (or pauses) right from the widget, without opening the app.
                let playing = snapshot.playingID == entry.id
                Button(intent: PlaySavedIntent(itemID: entry.id)) {
                    Image(systemName: playing ? (entry.isStation ? "stop.fill" : "pause.fill") : "play.fill")
                        .font(.vz(.subheadline, .bold))
                        .foregroundStyle(.white)
                        .frame(width: 36, height: 36)
                        .background(fill, in: Circle())
                        .widgetAccentable()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(playing ? (entry.isStation ? "توقف " : "مکث ") + entry.title : (entry.isStation ? "پخش زنده " : "ادامهٔ پخش ") + entry.title)
            }
            Spacer(minLength: 0)
            Text(entry.isStation ? "پخش زنده" : "ادامهٔ شنیدن")
                .font(.vz(.caption2, .semibold))
                // Deep green on white, mint on black: 4.5:1 either way.
                .foregroundStyle(labelGreen)
                .widgetAccentable()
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

/// Play / pause from Control Center: a toggle that shows whether sound is playing.
@available(iOS 18, *)
struct PlayPauseControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.majidkabir.iranseda.playpause", provider: PlayingValue()) { playing in
            ControlWidgetToggle("پخش یا مکث", isOn: playing, action: TogglePlaybackIntent()) { on in
                Label(on ? "در حال پخش" : "متوقف", systemImage: on ? "pause.fill" : "play.fill")
            }
        }
        .displayName("پخش یا مکث \u{2068}Seda+\u{2069}")
    }
}

/// Whether sound is playing, from the snapshot the app keeps current.
@available(iOS 18, *)
struct PlayingValue: ControlValueProvider {
    var previewValue: Bool { false }
    func currentValue() async throws -> Bool { WidgetSnapshot.load().playingID != nil }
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

/// A cover that turns grey on tinted Home Screens (iOS 18), instead of a flat tinted block.
private struct DesaturatedCover: View {
    let image: UIImage
    var body: some View {
        if #available(iOS 18, *) {
            Image(uiImage: image).resizable().widgetAccentedRenderingMode(.desaturated).scaledToFill()
        } else {
            Image(uiImage: image).resizable().scaledToFill()
        }
    }
}
