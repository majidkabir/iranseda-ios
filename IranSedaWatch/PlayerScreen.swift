import SwiftUI
import WatchKit

/// The player, as pages you swipe up and down. On a device: the system's Now Playing view (the
/// Digital Crown sets the volume, the output is one tap away), then options with where you are
/// in the book or programme. One transport page, never two. The simulator cannot draw the
/// system view, so demo shots show the app's own controls in its place.
struct PlayerScreen: View {
    @EnvironmentObject private var player: Player

    var body: some View {
        TabView {
            if Demo.isOn {
                PlayerControls()
                    // The item's own colour behind the controls, not whatever screen is underneath.
                    .containerBackground(Theme.tint(for: player.album?.displayTitle ?? "",
                                                    symbol: player.isLive ? "dot.radiowaves.left.and.right" : "headphones").gradient,
                                         for: .tabView)
            } else {
                NowPlayingView()
            }
            PlayerOptions()
        }
        .tabViewStyle(.verticalPage)
    }
}

/// Live radio on the wrist: how far into the programme, until when, and what is next.
struct WatchLiveNow: View {
    @EnvironmentObject private var player: Player
    @State private var now: ScheduleRecord?
    @State private var next: ScheduleRecord?

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let now, let next, let from = Double(now.start), let to = Double(next.start), to > from {
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    let done = (context.date.timeIntervalSince1970 * 1000 - from) / (to - from)
                    ProgressLine(value: done).frame(height: 3)
                        .accessibilityHidden(false)
                        .accessibilityElement()
                        .accessibilityLabel("پیشرفت برنامه")
                        .accessibilityValue("تا " + Format.time(epochMs: next.start))
                }
                Text("تا " + Format.time(epochMs: next.start) + "، بعدی: " + Format.dropLiveTag(next.programname))
                    .font(.vz(.caption2))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            } else if let station = player.source?.title, !station.isEmpty {
                // No schedule to read: say where the sound comes from instead of leaving a gap.
                Text("پخش زنده از " + station)
                    .font(.vz(.caption2))
                    .foregroundStyle(.secondary)
            }
        }
        .task(id: player.source?.ref) { await load() }
    }

    private func load() async {
        guard let id = player.source?.ref, player.source?.kind == .channel,
              let list = try? await API.get(RadioList.self, API.radioPath),
              let channel = list.channels.first(where: { $0.id == id }),
              let tab = channel.tabs.first(where: { $0.type == "2" && !$0.feedAddress.isEmpty }),
              let schedule = try? await API.get(Schedule.self, tab.feedAddress) else { return }
        let ms = Date().timeIntervalSince1970 * 1000
        let records = schedule.EPGRecords
        if let i = records.lastIndex(where: { (Double($0.start) ?? .infinity) <= ms }) {
            now = records[i]
            next = records.indices.contains(i + 1) ? records[i + 1] : nil
        }
    }
}

private struct PlayerControls: View {
    @EnvironmentObject private var player: Player
    @ScaledMetric(relativeTo: .body) private var skipSize: CGFloat = 26

    var body: some View {
        VStack(spacing: 6) {
            // The title gets the full width; the cover is already the system Now Playing page.
            VStack(alignment: .leading, spacing: 1) {
                Text(Format.dropLiveTag(player.title)).font(.vz(.footnote, .semibold)).lineLimit(2)
                Text(player.subtitle).font(.vz(.caption2)).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if player.isLive {
                LiveBadge(compact: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                WatchLiveNow()
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                VStack(spacing: 3) {
                    ProgressLine(value: player.progress).frame(height: 4)
                        .accessibilityHidden(false)
                        .accessibilityElement()
                        .accessibilityLabel("موقعیت پخش")
                        .accessibilityValue(Format.spoken(player.position) + " از " + Format.spoken(player.duration)
                                            + "، " + Format.spoken(max(player.duration - player.position, 0) / Double(player.rate)) + " مانده")
                        .accessibilityAdjustableAction { direction in
                            switch direction {
                            case .increment: player.skip(15)
                            case .decrement: player.skip(-15)
                            @unknown default: break
                            }
                        }
                    HStack {
                        Text(Format.clock(player.position))
                        Spacer()
                        // What is left at the chosen speed, as on iPhone.
                        Text("−" + Format.clock(max(player.duration - player.position, 0) / Double(player.rate)))
                    }
                    .font(.vz(.caption2))
                    .foregroundStyle(.secondary)
                }
                // One timeline direction with the transport row, as on iPhone.
                .environment(\.layoutDirection, .leftToRight)
            }

            Spacer(minLength: 0)

            HStack {
                if player.isLive {
                    Spacer()
                    playButton
                    Spacer()
                } else {
                    skip(forward: false)
                    Spacer(minLength: 0)
                    playButton
                    Spacer(minLength: 0)
                    skip(forward: true)
                }
            }
            .environment(\.layoutDirection, .leftToRight)

            if !player.isLive, (player.album?.items.count ?? 0) > 1 {
                HStack {
                    control("backward.end.fill", label: "بخش قبلی") { player.previous() }
                        .disabled(!player.hasPrevious)
                    Spacer()
                    Text("بخش " + Format.fa(player.index + 1) + " از " + Format.fa(player.album?.items.count ?? 0))
                        .font(.vz(.caption2))
                        .foregroundStyle(.secondary)
                    Spacer()
                    control("forward.end.fill", label: "بخش بعدی") { player.next() }
                        .disabled(!player.hasNext)
                }
                .environment(\.layoutDirection, .leftToRight)
            }
        }
        .padding(.horizontal, 4)
        // Clear of the sheet's close button, which sits in the top corner.
        .padding(.top, 30)
        // Clear of the page dots on the right edge (leading in right-to-left) and the close button.
        .padding(.leading, 16)
        .padding(.trailing, 14)
    }

    private var playButton: some View {
        Button {
            Haptics.tap()
            player.toggle()
        } label: {
            ZStack {
                Circle().fill(Theme.accentFill)
                if player.isBuffering {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: player.isPlaying ? (player.isLive ? "stop.fill" : "pause.fill") : "play.fill")
                        .font(.vz(.title2, .bold))
                        .foregroundStyle(.white)
                }
            }
            .frame(width: 58, height: 58)
        }
        .buttonStyle(.plain)
        // Double tap (pinch twice) plays and pauses.
        .modifier(PrimaryDoubleTap())
        .accessibilityLabel(player.isPlaying ? (player.isLive ? "توقف" : "مکث") : "پخش")
        .accessibilityAddTraits(.startsMediaSession)
    }

    /// Transport controls are a universal sign and are never mirrored, as on iPhone.
    private func control(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.vz(.body))
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func skip(forward: Bool) -> some View {
        Button {
            Haptics.tap()
            player.skip(forward ? 15 : -15)
        } label: {
            ZStack {
                Image(systemName: forward ? "goforward" : "gobackward")
                    .font(.system(size: min(skipSize, 34)))
                Text("۱۵").font(.custom("Vazirmatn-Bold", fixedSize: max(min(skipSize, 34) * 0.36, 11))).offset(y: 1)
            }
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(forward ? "۱۵ ثانیه جلو" : "۱۵ ثانیه عقب")
    }
}

private struct PlayerOptions: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var nav: WatchNav

    var body: some View {
        List {
            if !Demo.isOn && (player.isLive || (player.album?.items.count ?? 0) > 1) {
                // Where you are: what the system page does not say.
                Section {
                    VStack(alignment: .leading, spacing: 4) {
                        if player.isLive {
                            LiveBadge(compact: true)
                            WatchLiveNow()
                        } else if let count = player.album?.items.count, count > 1 {
                            HStack {
                                Button { Haptics.tap(); player.previous() } label: {
                                    Image(systemName: "backward.end.fill").frame(width: 40, height: 40)
                                }
                                .buttonStyle(.plain)
                                .disabled(!player.hasPrevious)
                                .accessibilityLabel("بخش قبلی")
                                Spacer(minLength: 0)
                                Text("بخش " + Format.fa(player.index + 1) + " از " + Format.fa(count))
                                    .font(.vz(.footnote, .semibold))
                                Spacer(minLength: 0)
                                Button { Haptics.tap(); player.next() } label: {
                                    Image(systemName: "forward.end.fill").frame(width: 40, height: 40)
                                }
                                .buttonStyle(.plain)
                                .disabled(!player.hasNext)
                                .accessibilityLabel("بخش بعدی")
                            }
                            .environment(\.layoutDirection, .leftToRight)
                        }
                    }
                }
            }
            if let album = player.album, album.items.count > 1 {
                Section(header: WatchHeader(text: "بخش‌ها")) {
                    ForEach(Array(album.items.enumerated()), id: \.offset) { index, track in
                        Button {
                            Haptics.tap()
                            player.jump(to: index)
                        } label: {
                            HStack {
                                Text(track.name.isEmpty ? album.displayTitle : track.name)
                                    .font(.vz(.footnote, index == player.index ? .semibold : .regular))
                                    .foregroundStyle(index == player.index ? Color.accentColor : Color.primary)
                                    .lineLimit(2)
                                Spacer(minLength: 0)
                                if index == player.index {
                                    Image(systemName: "speaker.wave.2.fill").font(.vz(.caption2)).foregroundStyle(Color.accentColor)
                                }
                            }
                        }
                    }
                }
            }
            if !player.isLive {
                Section(header: WatchHeader(text: "سرعت")) {
                    Picker("سرعت پخش", selection: Binding(get: { player.rate }, set: { player.setRate($0) })) {
                        ForEach(Player.speeds, id: \.self) { speed in
                            Text(Format.fa(String(format: "%g", speed)).replacingOccurrences(of: ".", with: "٫") + "×").tag(speed)
                        }
                    }
                }
            }
            Section(header: WatchHeader(text: "زمان‌سنج خواب")) {
                if let until = player.sleepAt {
                    Button("۱۵ دقیقهٔ دیگر") {
                        Haptics.success()
                        player.extendSleep(by: 15)
                    }
                    Button("لغو (" + Format.clockTime(until) + ")") { player.sleep(afterMinutes: nil) }
                } else if player.sleepAtEndOfTrack {
                    Button("لغو (پایان همین بخش)") { player.sleep(afterMinutes: nil) }
                } else {
                    if !player.isLive {
                        Button("پایان همین بخش") {
                            Haptics.tap()
                            player.sleepAtTrackEnd()
                        }
                    }
                    ForEach([15, 30, 45, 60], id: \.self) { minutes in
                        Button(Format.fa(minutes) + " دقیقه") {
                            Haptics.tap()
                            player.sleep(afterMinutes: minutes)
                        }
                    }
                }
            }
            Section {
                Button("پایان پخش", role: .destructive) {
                    player.stop()
                    nav.showPlayer = false
                }
            }
        }
    }
}

/// watchOS 11's double tap, on the one control that matters most.
private struct PrimaryDoubleTap: ViewModifier {
    func body(content: Content) -> some View {
        if #available(watchOS 11, *) {
            content.handGestureShortcut(.primaryAction)
        } else {
            content
        }
    }
}
