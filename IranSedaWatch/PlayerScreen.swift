import SwiftUI
import WatchKit

/// The player, as pages you swipe up and down: controls, the system volume/output view,
/// and options (files, speed, sleep timer).
struct PlayerScreen: View {
    @EnvironmentObject private var player: Player

    var body: some View {
        TabView {
            if !Demo.isOn {
                // First: the system's own Now Playing view, so the Digital Crown sets the volume
                // and the output can be picked straight away.
                NowPlayingView()
            }
            PlayerControls()
                // The item's own colour behind the controls, not whatever screen is underneath.
                .containerBackground(Theme.tint(for: player.album?.displayTitle ?? "",
                                                symbol: player.isLive ? "dot.radiowaves.left.and.right" : "headphones").gradient,
                                     for: .tabView)
            PlayerOptions()
        }
        .tabViewStyle(.verticalPage)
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
            } else {
                VStack(spacing: 3) {
                    ProgressLine(value: player.progress).frame(height: 4)
                        .accessibilityHidden(false)
                        .accessibilityElement()
                        .accessibilityLabel("موقعیت پخش")
                        .accessibilityValue(Format.spoken(player.position) + " از " + Format.spoken(player.duration))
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
                        Text("−" + Format.clock(max(player.duration - player.position, 0)))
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
        .padding(.top, 28)
        // Clear of the page dots on the right edge (leading in right-to-left).
        .padding(.leading, 12)
        .padding(.trailing, 4)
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
            if let album = player.album, album.items.count > 1 {
                Section("بخش‌ها") {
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
                Section("سرعت") {
                    Picker("سرعت پخش", selection: Binding(get: { player.rate }, set: { player.setRate($0) })) {
                        ForEach(Player.speeds, id: \.self) { speed in
                            Text(Format.fa(String(format: "%g", speed)).replacingOccurrences(of: ".", with: "٫") + "×").tag(speed)
                        }
                    }
                }
            }
            Section("زمان‌سنج خواب") {
                if let until = player.sleepAt {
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
