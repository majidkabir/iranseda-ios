import MediaPlayer
import SwiftUI

/// The mini player: in the tab bar's accessory slot on iOS 26, a floating capsule before that.
struct MiniPlayer: View {
    enum Style { case accessory, floating }
    let style: Style
    let open: () -> Void
    @EnvironmentObject private var player: Player

    var body: some View {
        HStack(spacing: 10) {
            Button(action: open) {
                HStack(spacing: 10) {
                    Artwork(link: player.album?.cover ?? "", title: player.album?.displayTitle ?? "",
                            symbol: player.isLive ? "dot.radiowaves.left.and.right" : "headphones")
                        .frame(width: style == .accessory ? 32 : 40, height: style == .accessory ? 32 : 40)
                        .clipShape(RoundedRectangle(cornerRadius: style == .accessory ? 7 : 9))
                    VStack(alignment: .leading, spacing: 1) {
                        Text(Format.dropLiveTag(player.title))
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        if player.isLive {
                            LiveBadge(compact: true)
                        } else {
                            Text(player.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("پخش‌کننده: \(Format.dropLiveTag(player.title))")
            .accessibilityHint("برای باز کردن پخش‌کننده بزنید")

            Button {
                Haptics.tap()
                player.toggle()
            } label: {
                ZStack {
                    if player.isBuffering {
                        ProgressView()
                    } else {
                        Image(systemName: player.isPlaying ? (player.isLive ? "stop.fill" : "pause.fill") : "play.fill")
                            .font(.title3)
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? (player.isLive ? "توقف" : "مکث") : "پخش")

            if !player.isLive {
                Button {
                    Haptics.tap()
                    player.skip(15)
                } label: {
                    SkipGlyph(forward: true, size: 22)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("۱۵ ثانیه جلو")
            }
        }
        .frame(maxWidth: 620)
        .frame(maxWidth: .infinity)
        .padding(.leading, style == .accessory ? 10 : 8)
        .padding(.trailing, 4)
        .padding(.vertical, style == .accessory ? 0 : 6)
        .background {
            if style == .floating {
                Capsule().fill(.regularMaterial).shadow(color: .black.opacity(0.12), radius: 12, y: 4)
            }
        }
        .overlay(alignment: .bottom) {
            // How far into the file: a hairline along the bottom, filling from the right as Persian reads.
            if !player.isLive && style == .floating {
                ProgressLine(value: player.progress)
                    .frame(height: 2)
                    .padding(.horizontal, 22)
                    .padding(.bottom, 2)
            }
        }
        // Swipe up opens the player, like Apple Music.
        .gesture(DragGesture(minimumDistance: 16).onEnded { value in
            if value.translation.height < -24 { open() }
        })
        // A bar this small cannot grow with the largest text sizes; the player itself does.
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
    }
}

/// A skip arrow with Persian "۱۵". Clockwise means forward everywhere, like a clock, so the
/// arrows themselves are not mirrored; their places in the row follow the reading direction.
struct SkipGlyph: View {
    let forward: Bool
    var size: CGFloat = 34
    var body: some View {
        ZStack {
            Image(systemName: forward ? "goforward" : "gobackward")
                .font(.system(size: size, weight: .regular))
            Text("۱۵").font(.system(size: size * 0.33, weight: .bold)).offset(y: size * 0.03)
        }
        .accessibilityHidden(true)
    }
}

/// A thin progress bar that fills in the reading direction.
struct ProgressLine: View {
    let value: Double
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(Color.accentColor).frame(width: max(2, geo.size.width * min(max(value, 0), 1)))
            }
        }
        .accessibilityHidden(true)
    }
}

/// "● زنده" with a gently pulsing dot.
struct LiveBadge: View {
    var compact = false
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "circle.fill")
                .font(.system(size: compact ? 7 : 8))
                .pulsing()
            Text("زنده")
        }
        .font((compact ? Font.caption : .subheadline).weight(.bold))
        .foregroundStyle(Theme.live)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("پخش زنده")
    }
}

struct NowPlayingView: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: DownloadStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragValue: Double?
    @State private var showQueue = false
    @State private var openSource = false
    @State private var tint: Color = .clear
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .title3) private var routeSize: CGFloat = 24

    private let sleepOptions = [15, 30, 45, 60]

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let wide = geo.size.width > 640 && geo.size.width > geo.size.height * 0.9
                Group {
                    if wide {
                        HStack(spacing: 48) {
                            artwork(max: min(geo.size.height * 0.62, 460))
                                .frame(maxWidth: .infinity)
                            VStack(spacing: 0) {
                                Spacer()
                                controls
                                Spacer()
                            }
                            .frame(maxWidth: 440)
                        }
                        .padding(.horizontal, 48)
                    } else if typeSize.isAccessibilitySize {
                        // Very large text: everything scrolls, with a smaller picture.
                        ScrollView {
                            VStack(spacing: 20) {
                                artwork(max: 160)
                                controls
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 12)
                        }
                    } else {
                        let side = sizeClass == .regular ? min(geo.size.width - 96, geo.size.height * 0.5)
                                                         : min(geo.size.width - 64, geo.size.height * 0.42, 340)
                        VStack(spacing: 0) {
                            Spacer(minLength: 8)
                            artwork(max: side)
                            Spacer(minLength: 16)
                            controls.padding(.horizontal, 24).padding(.bottom, 10)
                        }
                        .frame(maxWidth: sizeClass == .regular ? 560 : .infinity)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .background { background.ignoresSafeArea() }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { moreMenu }
            }
            .navigationDestination(isPresented: $openSource) {
                if let source = player.source { SavedItemDestination(item: source) }
            }
            .sheet(isPresented: $showQueue) { QueueView().presentationDetents([.medium, .large]) }
            .onChange(of: player.album == nil) { _, stopped in if stopped { dismiss() } }
            .task(id: player.album?.cover) { tint = await ArtworkTint.color(link: player.album?.cover ?? "", title: player.album?.displayTitle ?? "",
                                          symbol: player.isLive ? "dot.radiowaves.left.and.right" : "headphones") }
            .alert("پخش نشد", isPresented: Binding(get: { player.failure != nil }, set: { if !$0 { player.failure = nil } })) {
                Button("باشه", role: .cancel) {}
            } message: {
                Text(player.failure ?? "")
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    /// Colour from the artwork, fading into the page.
    private var background: some View {
        ZStack {
            Color(.systemBackground)
            LinearGradient(colors: [tint.opacity(0.55), tint.opacity(0.18), .clear], startPoint: .top, endPoint: .bottom)
        }
        .animation(.easeInOut(duration: 0.6), value: tint)
    }

    private func artwork(max side: CGFloat) -> some View {
        Artwork(link: player.album?.cover ?? "", title: "",
                symbol: player.isLive ? "dot.radiowaves.left.and.right" : "headphones")
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .shadow(color: .black.opacity(0.25), radius: 24, y: 14)
            .scaleEffect(player.isPlaying || player.isLive || reduceMotion ? 1 : 0.9)
            .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.25), value: player.isPlaying)
    }

    private var controls: some View {
        VStack(spacing: 0) {
            header
            if player.isLive {
                LiveNowNext().padding(.top, 14)
            } else {
                scrubber.padding(.top, 16)
            }
            transport.padding(.top, 6)
            // The system volume slider draws nothing in the simulator, so demo screenshots leave it out.
            if !Demo.isOn {
                VolumeSlider().frame(height: 34).padding(.top, 4)
            }
            options.padding(.top, 10)
        }
    }

    /// Title and where it comes from. Tapping either opens that book or station.
    private var header: some View {
        let big = typeSize.isAccessibilitySize
        let layout = big ? AnyLayout(VStackLayout(alignment: .leading, spacing: 10)) : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
        return layout {
            Button {
                if player.source != nil { openSource = true }
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    Text(Format.dropLiveTag(player.title))
                        .font(.display(.title3))
                        .lineLimit(big ? 4 : 2)
                        .fixedSize(horizontal: false, vertical: true)
                        .multilineTextAlignment(.leading)
                    HStack(spacing: 4) {
                        Text(player.isLive ? (player.source?.title ?? player.subtitle) : player.subtitle)
                            .lineLimit(big ? 2 : 1)
                        if player.source != nil {
                            Image(systemName: "chevron.forward").font(.caption2.bold())
                        }
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(player.source == nil)
            .accessibilityHint(player.source == nil ? "" : "برای رفتن به صفحهٔ آن بزنید")

            if let source = player.source {
                FavoriteButton(item: source)
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .background(.thinMaterial, in: Circle())
            }
        }
    }

    @ViewBuilder private var scrubber: some View {
        let shown = dragValue ?? player.position
        VStack(spacing: 4) {
            Slider(
                value: Binding(get: { shown }, set: { dragValue = $0 }),
                in: 0...max(player.duration, 1),
                onEditingChanged: { editing in
                    if !editing, let value = dragValue {
                        player.seek(to: value)
                        dragValue = nil
                    }
                }
            )
            .tint(.accentColor)
            .accessibilityLabel("موقعیت پخش")
            .accessibilityValue(Format.spoken(shown) + " از " + Format.spoken(player.duration))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: player.skip(15)
                case .decrement: player.skip(-15)
                @unknown default: break
                }
            }
            // Elapsed time on the right, where the bar starts in a right-to-left layout.
            HStack {
                Text(Format.clock(shown))
                Spacer()
                if let count = player.album?.items.count, count > 1 {
                    Text("بخش " + Format.fa(player.index + 1) + " از " + Format.fa(count))
                        .foregroundStyle(.primary.opacity(0.7))
                    if player.rate != 1 { Text(Self.speedLabel(player.rate)).foregroundStyle(Color.accentColor) }
                    Spacer()
                } else if player.rate != 1 {
                    Text(Self.speedLabel(player.rate)).foregroundStyle(Color.accentColor)
                    Spacer()
                }
                Text("−" + Format.clock(max(player.duration - shown, 0) / Double(player.rate)))
            }
            .font(.caption.monospacedDigit().weight(.medium))
            .foregroundStyle(.secondary)
        }
    }

    private var transport: some View {
        // Ordered controls follow the reading direction (Apple's RTL guidance): "previous" sits on the
        // right and points right, "next" on the left. The numbers stay Persian.
        HStack(spacing: 0) {
            if !player.isLive {
                control("backward.end.fill", label: "بخش قبلی", size: .title2, enabled: player.hasPrevious) { player.previous() }
                skipControl(forward: false)
            }
            Button {
                Haptics.tap()
                player.toggle()
            } label: {
                ZStack {
                    Circle().fill(Color.primary)
                    if player.isBuffering {
                        ProgressView().tint(Color(.systemBackground))
                    } else {
                        Image(systemName: player.isPlaying ? (player.isLive ? "stop.fill" : "pause.fill") : "play.fill")
                            .font(.system(size: 30, weight: .bold))
                            .foregroundStyle(Color(.systemBackground))
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .frame(width: 76, height: 76)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? (player.isLive ? "توقف" : "مکث") : "پخش")
            if !player.isLive {
                skipControl(forward: true)
                control("forward.end.fill", label: "بخش بعدی", size: .title2, enabled: player.hasNext) { player.next() }
            }
        }
        .buttonStyle(.plain)
    }

    private func skipControl(forward: Bool) -> some View {
        Button {
            Haptics.tap()
            player.skip(forward ? 15 : -15)
        } label: {
            SkipGlyph(forward: forward)
                .frame(maxWidth: .infinity, minHeight: 60)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(forward ? "۱۵ ثانیه جلو" : "۱۵ ثانیه عقب")
    }

    private func control(_ symbol: String, label: String, size: Font, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            Haptics.tap()
            action()
        } label: {
            Image(systemName: symbol)
                .font(size)
                .flipsForRightToLeftLayoutDirection(true)
                .frame(maxWidth: .infinity, minHeight: 60)
                .contentShape(Rectangle())
        }
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(label)
    }

    private var options: some View {
        HStack(spacing: 0) {
            if !player.isLive {
                Menu {
                    Picker("سرعت پخش", selection: Binding(get: { player.rate }, set: { player.setRate($0) })) {
                        ForEach(Player.speeds, id: \.self) { speed in
                            Text(Self.speedLabel(speed)).tag(speed)
                        }
                    }
                } label: {
                    option(text: Self.speedLabel(player.rate), caption: "سرعت")
                }
                .accessibilityLabel("سرعت پخش")
                .accessibilityValue(Format.fa(String(format: "%g", player.rate)) + " برابر")
            }

            Menu {
                if !player.isLive {
                    Button { player.sleepAtTrackEnd() } label: {
                        Label("پایان همین بخش", systemImage: "text.badge.checkmark")
                    }
                }
                ForEach(sleepOptions, id: \.self) { minutes in
                    Button(Format.fa(minutes) + " دقیقه") { player.sleep(afterMinutes: minutes) }
                }
                if player.sleepAt != nil || player.sleepAtEndOfTrack {
                    Button("خاموش کردن زمان‌سنج", role: .destructive) { player.sleep(afterMinutes: nil) }
                }
            } label: {
                SleepOption(option: option)
            }
            .accessibilityLabel("زمان‌سنج خواب")
            .accessibilityValue(player.sleepAt.map { "تا " + Format.fa($0.formatted(date: .omitted, time: .shortened)) } ?? (player.sleepAtEndOfTrack ? "تا پایان همین بخش" : "خاموش"))

            VStack(spacing: 4) {
                RoutePicker().frame(width: routeSize, height: routeSize).frame(minHeight: 28)
                Text("خروجی").font(.caption).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, minHeight: 52)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("انتخاب خروجی صدا")

            if (player.album?.items.count ?? 0) > 1 {
                Button { showQueue = true } label: {
                    option(symbol: "list.bullet", caption: "بخش‌ها")
                }
                .accessibilityLabel("فهرست بخش‌ها")
            }
        }
        .buttonStyle(.plain)
    }

    private var moreMenu: some View {
        Menu {
            if let source = player.source {
                Button { openSource = true } label: {
                    Label(source.kind == .channel ? "رفتن به صفحهٔ شبکه" : "رفتن به صفحهٔ کتاب", systemImage: "arrow.up.forward.square")
                }
                let fav = library.isFavorite(source)
                Button { library.toggleFavorite(source) } label: {
                    Label(fav ? "حذف از علاقه‌مندی‌ها" : "افزودن به علاقه‌مندی‌ها", systemImage: fav ? "heart.slash" : "heart")
                }
            }
            if let track = player.track, let album = player.album, !player.isLive,
               downloads.canDownload(track), !downloads.isDownloaded(track), downloads.fraction(for: track) == nil {
                Button { downloads.download(track, from: album) } label: {
                    Label("دانلود همین بخش", systemImage: "arrow.down.circle")
                }
            }
            Divider()
            Button(role: .destructive) {
                player.stop()
                dismiss()
            } label: {
                Label("پایان پخش", systemImage: "stop.circle")
            }
        } label: {
            Image(systemName: "ellipsis")
                .font(.body.weight(.semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .background(.thinMaterial, in: Circle())
        }
        .accessibilityLabel("گزینه‌های بیشتر")
    }

    private func option(symbol: String? = nil, text: String? = nil, caption: String) -> some View {
        VStack(spacing: 4) {
            Group {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: 22))
                } else {
                    Text(text ?? "").font(.system(size: 19, weight: .semibold).monospacedDigit())
                }
            }
            .frame(minHeight: 28)
            Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(1)
        }
        .frame(maxWidth: .infinity, minHeight: 52)
        .contentShape(Rectangle())
    }

    static func speedLabel(_ speed: Float) -> String {
        let text = speed == speed.rounded() ? String(format: "%.0f", speed) : String(format: "%g", speed)
        return Format.fa(text) + "×"
    }
}

/// The moon, with a live countdown while the sleep timer runs.
private struct SleepOption<Option: View>: View {
    let option: (String?, String?, String) -> Option
    @EnvironmentObject private var player: Player

    var body: some View {
        if let until = player.sleepAt {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                option("moon.fill", nil, Format.clock(max(until.timeIntervalSince(context.date), 0)))
            }
        } else if player.sleepAtEndOfTrack {
            option("moon.fill", nil, "پایان بخش")
        } else {
            option("moon", nil, "خواب")
        }
    }
}


/// Live radio: how far into the programme we are, until when, and what comes next.
private struct LiveNowNext: View {
    @EnvironmentObject private var player: Player
    @State private var now: ScheduleRecord?
    @State private var next: ScheduleRecord?

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                LiveBadge()
                if let now, let next, let from = Double(now.start), let to = Double(next.start), to > from {
                    TimelineView(.periodic(from: .now, by: 30)) { context in
                        let done = (context.date.timeIntervalSince1970 * 1000 - from) / (to - from)
                        ProgressLine(value: done).frame(height: 4)
                    }
                    Text("تا " + Format.time(epochMs: next.start))
                        .font(.subheadline.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            if let next {
                (Text("بعدی: ").foregroundStyle(.secondary) + Text(Format.dropLiveTag(next.programname)).fontWeight(.semibold)
                 + Text("، " + Format.time(epochMs: next.start)).foregroundStyle(.secondary))
                    .font(.subheadline)
                    .lineLimit(1)
                    .padding(.horizontal, 14).padding(.vertical, 7)
                    .background(.thinMaterial, in: Capsule())
            }
        }
        .frame(maxWidth: .infinity)
        .frame(minHeight: 64, alignment: .top)
        .task(id: player.source?.ref) { await load() }
    }

    private func load() async {
        guard let id = player.source?.ref, player.source?.kind == .channel,
              let list = try? await API.get(RadioList.self, API.radioPath),
              let channel = list.channels.first(where: { $0.id == id }),
              let tab = channel.tabs.first(where: { $0.type == "2" && !$0.feedAddress.isEmpty }),
              let schedule = try? await API.get(Schedule.self, tab.feedAddress) else { return }
        let records = schedule.EPGRecords
        if let i = records.firstIndex(where: { $0.status == "live" }) {
            now = records[i]
            next = records.indices.contains(i + 1) ? records[i + 1] : nil
        }
    }
}

/// The system volume slider, as in Apple Podcasts.
private struct VolumeSlider: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "speaker.fill").font(.caption).foregroundStyle(.secondary)
                .flipsForRightToLeftLayoutDirection(true)
            SystemVolume()
            Image(systemName: "speaker.wave.3.fill").font(.caption).foregroundStyle(.secondary)
                .flipsForRightToLeftLayoutDirection(true)
        }
        .accessibilityElement(children: .contain)
    }
}

private struct SystemVolume: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        view.semanticContentAttribute = .forceRightToLeft
        view.tintColor = UIColor(named: "AccentColor")
        return view
    }
    func updateUIView(_ uiView: MPVolumeView, context: Context) {}
}

/// Average colour of a picture, for tinting the player. Falls back to the title's own colour.
enum ArtworkTint {
    @MainActor
    static func color(link: String, title: String, symbol: String) async -> Color {
        if let url = Demo.isOn ? nil : API.resolve(link),
           let image = await ImageStore.shared.image(for: url),
           let average = image.averageColor {
            return Color(average)
        }
        return Theme.tint(for: title, symbol: symbol)
    }
}

private extension UIImage {
    var averageColor: UIColor? {
        guard let cg = cgImage else { return nil }
        var pixel = [UInt8](repeating: 0, count: 4)
        guard let context = CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .medium
        context.draw(cg, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return UIColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
    }
}

/// The files of the item that is playing.
private struct QueueView: View {
    @EnvironmentObject private var player: Player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if let album = player.album {
                    ForEach(Array(album.items.enumerated()), id: \.offset) { index, track in
                        let current = index == player.index
                        Button {
                            Haptics.tap()
                            player.jump(to: index)
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: current ? "waveform" : "play.fill")
                                    .waving(current && player.isPlaying)
                                    .font(.footnote)
                                    .foregroundStyle(current ? Color.accentColor : Color.secondary)
                                    .frame(width: 24)
                                Text(track.name.isEmpty ? Format.fa(index + 1) : track.name)
                                    .fontWeight(current ? .semibold : .regular)
                                    .foregroundStyle(current ? Color.accentColor : Color.primary)
                                Spacer(minLength: 0)
                                Text(Format.duration(ms: track.duration))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(current ? .isSelected : [])
                    }
                }
            }
            .navigationTitle("بخش‌ها")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("بستن") { dismiss() } }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }
}
