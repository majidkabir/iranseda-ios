import MediaPlayer
import SwiftUI

/// The mini player: in the tab bar's accessory slot on iOS 26, a floating capsule before that.
struct MiniPlayer: View {
    enum Style { case accessory, floating }
    let style: Style
    /// Shrunk beside the minimised tab bar (iOS 26): title and play only.
    var compact = false
    let open: () -> Void
    @EnvironmentObject private var player: Player
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass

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
                            .font(.vz(.subheadline, .semibold))
                            // The tab bar's accessory has a fixed height: one line there.
                            .lineLimit(style == .accessory || !typeSize.isAccessibilitySize ? 1 : 2)
                        // At the largest sizes (and beside the minimised tab bar) there is room for the title only.
                        if compact || (style == .accessory && typeSize.isAccessibilitySize) {
                            EmptyView()
                        } else if player.isLive {
                            // The programme is the title; the station goes beside the badge.
                            HStack(spacing: 4) {
                                LiveBadge(compact: true)
                                if !typeSize.isAccessibilitySize, let station = player.source?.title ?? player.album?.chTitle, !station.isEmpty {
                                    Text("، " + station).font(.vz(.caption)).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                        } else {
                            // Vibrant .secondary on the accessory's glass; 4.5:1 grey on the solid floating bar.
                            Text(player.subtitle).font(.vz(.caption))
                                .foregroundStyle(style == .floating ? AnyShapeStyle(Theme.secondaryText) : AnyShapeStyle(.secondary))
                                .lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            // Swipe up opens the player, like Apple Music: on the title only, so it never steals a press of ⏯.
            .simultaneousGesture(DragGesture(minimumDistance: 16).onEnded { value in
                if value.translation.height < -24 { open() }
            })
            .accessibilityLabel("پخش‌کننده: \(Format.dropLiveTag(player.title))")
            .accessibilityValue(miniValue)
            .accessibilityHint("پخش‌کننده را باز می‌کند")
            .accessibilityActions {
                if !player.isLive {
                    Button("۱۵ ثانیه عقب") { player.skip(-15) }
                    Button("۱۵ ثانیه جلو") { player.skip(15) }
                }
            }
            .accessibilityShowsLargeContentViewer {
                Label(Format.dropLiveTag(player.title), systemImage: player.isLive ? "dot.radiowaves.left.and.right" : "headphones")
            }

            // Skip and play read left to right, as in the full player: ↺۱۵ then ⏯.
            HStack(spacing: 10) {
            // ↺۱۵ before ⏯ (time runs left to right): in a book the quick need is to hear a
            // missed sentence again, as in Books and Overcast.
            if !player.isLive && !compact && !typeSize.isAccessibilitySize {
                Button {
                    player.skip(-15)
                } label: {
                    SkipGlyph(forward: false, size: 22)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("۱۵ ثانیه عقب")
                .accessibilityShowsLargeContentViewer { Label("۱۵ ثانیه عقب", systemImage: "gobackward.15") }
            }
            Button {
                Haptics.tap()
                player.toggle()
            } label: {
                ZStack {
                    // How far into the file: a thin ring around play/pause (clear of the title's descenders).
                    if !player.isLive {
                        ZStack {
                            Circle().stroke(Color.primary.opacity(0.18), lineWidth: 2.5)
                            Circle().trim(from: 0, to: max(0.01, player.progress))
                                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                        }
                        .frame(width: 36, height: 36)
                        // Clockwise, like a clock.
                        .environment(\.layoutDirection, .leftToRight)
                    }
                    if player.isBuffering {
                        ProgressView()
                    } else {
                        Image(systemName: player.isPlaying ? (player.isLive ? "stop.fill" : "pause.fill") : "play.fill")
                            .font(.system(size: 16, weight: .bold))
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? (player.isLive ? "توقف" : "مکث") : "پخش")
            .accessibilityAddTraits(.startsMediaSession)
            .accessibilityShowsLargeContentViewer {
                Label(player.isPlaying ? (player.isLive ? "توقف" : "مکث") : "پخش",
                      systemImage: player.isPlaying ? (player.isLive ? "stop.fill" : "pause.fill") : "play.fill")
            }

            }
            .environment(\.layoutDirection, .leftToRight)
        }
        // A comfortable width with the controls next to the title, also in iPad's wide accessory.
        .frame(maxWidth: style == .floating || sizeClass == .regular ? 620 : .infinity)
        .frame(maxWidth: .infinity)
        .padding(.leading, style == .accessory ? 10 : 8)
        .padding(.trailing, 4)
        .padding(.vertical, style == .accessory ? 0 : 6)
        .background {
            if style == .floating {
                // Solid, so rows scrolling under it never show through as ghost text.
                Capsule().fill(Color(.secondarySystemGroupedBackground)).shadow(color: .black.opacity(0.12), radius: 12, y: 4)
            }
        }
        // A bar this small grows only so far; long-press shows the large content viewer, and the player itself scales fully.
        // The accessory's height is the system's: there it stops at xxxLarge (long-press shows the
        // large content viewer); the floating bar can grow a little more.
        .dynamicTypeSize(...(style == .accessory ? DynamicTypeSize.xxxLarge : .accessibility2))
    }

    /// What VoiceOver adds after the title: the book or station, and how far along.
    private var miniValue: String {
        if player.isLive {
            return ["پخش زنده", player.source?.title ?? player.album?.chTitle ?? ""].filter { !$0.isEmpty }.joined(separator: "، ")
        }
        let heard = player.progress > 0.01 ? Format.percent(player.progress) + " شنیده‌شده" : ""
        return [player.subtitle, heard].filter { !$0.isEmpty }.joined(separator: "، ")
    }
}

/// A skip arrow with Persian "۱۵". Clockwise is forward, as on the lock screen, Control Center,
/// CarPlay and AirPods: transport controls are a universal sign and are never mirrored.
struct SkipGlyph: View {
    let forward: Bool
    var size: CGFloat = 34
    var body: some View {
        ZStack {
            Image(systemName: forward ? "goforward" : "gobackward")
                .font(.system(size: size, weight: .regular))
            Text("۱۵").font(.custom("Vazirmatn-Bold", fixedSize: size * 0.34)).offset(y: size * 0.02)
        }
        .accessibilityHidden(true)
    }
}

/// How much of a file is heard, under a row's subtitle: the same 3 pt line in every list.
struct RowProgress: View {
    let value: Double
    var body: some View {
        ProgressLine(value: value).frame(maxWidth: 120).frame(height: 3).padding(.top, 2)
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
    @EnvironmentObject private var nav: AppNav
    @State private var tint: Color = .clear
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .largeTitle) private var playSize: CGFloat = 76
    @ScaledMetric(relativeTo: .title2) private var skipSize: CGFloat = 34
    @ScaledMetric(relativeTo: .title3) private var optionSize: CGFloat = 22

    /// iPad: a bigger canvas gets bigger controls.
    private var regularScale: CGFloat { sizeClass == .regular ? 1.3 : 1 }
    private var playDiameter: CGFloat { min(playSize * regularScale, 120) }
    private var skipGlyphSize: CGFloat { min(skipSize * regularScale, 56) }

    private let sleepOptions = [15, 30, 45, 60]

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                // iPad (and big landscape phones): artwork beside the controls.
                let wide = geo.size.width >= 700 && geo.size.width > geo.size.height && !typeSize.isAccessibilitySize
                Group {
                    if wide {
                        HStack(spacing: 48) {
                            artwork(max: min(geo.size.height * 0.62, geo.size.width * 0.42, 520))
                                .frame(maxWidth: .infinity)
                            VStack(spacing: 0) {
                                Spacer()
                                controls
                                Spacer()
                            }
                            .frame(maxWidth: 520)
                        }
                        .padding(.horizontal, 48)
                    } else if typeSize.isAccessibilitySize {
                        // Very large text: the room goes to the title and controls; the picture steps aside.
                        ScrollView {
                            VStack(spacing: 20) {
                                controls
                            }
                            .padding(.horizontal, 20)
                            .padding(.vertical, 12)
                        }
                    } else {
                        let regular = sizeClass == .regular
                        let side = regular ? min(geo.size.width - 96, geo.size.height * 0.52, 640)
                                           : min(geo.size.width - 48, geo.size.height * (player.isLive ? 0.5 : 0.45), 380)
                        VStack(spacing: 0) {
                            Spacer(minLength: 8).frame(maxHeight: 24)
                            artwork(max: side)
                            if regular { Spacer().frame(height: 32) } else { Spacer(minLength: 20) }
                            controls.padding(.horizontal, 24).padding(.bottom, 10)
                            Spacer(minLength: 0).frame(maxHeight: 24)
                        }
                        .frame(maxWidth: sizeClass == .regular ? 640 : .infinity)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .background { background.ignoresSafeArea() }
            .modifier(SwipeDownToClose(close: { dismiss() }))
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { moreMenu }
                // At the largest text sizes the heart joins the top bar instead of floating beside a long title.
                if typeSize.isAccessibilitySize, let source = player.source {
                    ToolbarItem(placement: .topBarTrailing) { FavoriteButton(item: source) }
                }
                // Full screen has no sheet grabber: a close button (swiping down also closes it).
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: {
                        Image(systemName: "chevron.down").font(.body.weight(.semibold))
                            .frame(width: 44, height: 44)
                            .modifier(GlassCircle(inToolbar: true))
                    }
                    .tint(.primary)
                    .keyboardShortcut(.escape, modifiers: [])
                    .accessibilityLabel("بستن پخش‌کننده")
                }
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

    /// Colour from the artwork, fading into the page, over the app's girih lattice.
    private var background: some View {
        ZStack {
            Color(.systemBackground)
            // The artwork's colour all the way down (lighter below), so the controls never sit on blank white.
            LinearGradient(colors: [tint.opacity(0.55), tint.opacity(0.22), tint.opacity(0.12)], startPoint: .top, endPoint: .bottom)
            DriftingGirih(color: tint, moving: player.isPlaying && !reduceMotion)
                // The lattice stays behind the artwork and fades out before the text and controls.
                .mask(LinearGradient(colors: [.black, .black.opacity(0.35), .clear], startPoint: .top, endPoint: .center))
        }
        .animation(.easeInOut(duration: 0.6), value: tint)
    }

    private func artwork(max side: CGFloat) -> some View {
        Artwork(link: player.album?.cover ?? "", title: "",
                symbol: player.isLive ? "dot.radiowaves.left.and.right" : "headphones")
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .shadow(color: .black.opacity(0.25), radius: 24, y: 14)
            .scaleEffect(player.isPlaying || reduceMotion ? 1 : 0.9)
            .animation(reduceMotion ? nil : .spring(duration: 0.45, bounce: 0.25), value: player.isPlaying)
    }

    private var controls: some View {
        VStack(spacing: 0) {
            header
            if player.isLive {
                LiveNowNext().padding(.top, 16)
            } else {
                scrubber.padding(.top, 12)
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
        // The heart sits beside the title, top-aligned; at the largest sizes it moves to the top bar.
        return HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                // The title is a heading only; the line under it, with its chevron, opens the page.
                Text(Format.dropLiveTag(player.title))
                    .font(.display(.title3))
                    .lineLimit(big ? 4 : 2)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                    .accessibilityAddTraits(.isHeader)
                let from = player.isLive ? (player.source?.title ?? player.subtitle) : player.subtitle
                if player.source != nil {
                    Button { openSource() } label: {
                        HStack(spacing: 4) {
                            Text(from).lineLimit(big ? 2 : 1)
                            Image(systemName: "chevron.forward").font(.vz(.caption2, .bold))
                                .accessibilityHidden(true)
                        }
                        .font(.vz(.subheadline))
                        .foregroundStyle(.primary.opacity(0.75))
                        .frame(minHeight: 32, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("صفحهٔ آن را باز می‌کند")
                } else {
                    Text(from).lineLimit(big ? 2 : 1)
                        .font(.vz(.subheadline))
                        .foregroundStyle(.primary.opacity(0.75))
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if let source = player.source, !big {
                // The heart on the same glass disc as the top bar's buttons, level with the title.
                FavoriteButton(item: source)
                    .font(.title3)
                    .frame(width: 44, height: 44)
                    .modifier(GlassCircle())
                    .contentShape(Circle())
            }
        }
    }

    @ViewBuilder private var scrubber: some View {
        let shown = dragValue ?? player.position
        VStack(spacing: 4) {
            // A slim bar that thickens under the finger, as in Music and Podcasts. No knob to lose
            // against a pale artwork tint; the whole width is the target.
            Scrubber(value: shown, total: max(player.duration, 1),
                     onDrag: { dragValue = $0 },
                     onEnd: { value in
                         player.seek(to: value)
                         dragValue = nil
                     },
                     onCancel: { dragValue = nil })
            .accessibilityElement()
            .accessibilityLabel("موقعیت پخش")
            .accessibilityValue(Format.spoken(shown) + " از " + Format.spoken(player.duration)
                                + ((player.album?.items.count ?? 0) > 1 ? "، بخش " + Format.fa(player.index + 1) + " از " + Format.fa(player.album?.items.count ?? 0) : "")
                                + "، " + Format.spoken(max(player.duration - shown, 0) / Double(player.rate)) + " مانده"
                                + (player.rate != 1 ? " با سرعت " + Self.speedLabel(player.rate, sign: false) + " برابر" : ""))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: player.skip(15)
                case .decrement: player.skip(-15)
                @unknown default: break
                }
            }
            // Elapsed on the left, remaining on the right: one timeline with the transport row below.
            HStack {
                // A hidden widest time keeps each label's width steady (tabular Persian digits look gappy).
                ZStack(alignment: .leading) {
                    Text(Self.widest(Format.clock(shown))).hidden()
                    Text(Format.clock(shown))
                }
                Spacer()
                if let count = player.album?.items.count, count > 1 {
                    Text("بخش " + Format.fa(player.index + 1) + " از " + Format.fa(count))
                        .foregroundStyle(.primary.opacity(0.8))
                    if player.rate != 1 { Text(Self.speedLabel(player.rate)).foregroundStyle(.primary) }
                    Spacer()
                } else if player.rate != 1 {
                    Text(Self.speedLabel(player.rate)).foregroundStyle(.primary)
                    Spacer()
                }
                let left = "−" + Format.clock(max(player.duration - shown, 0) / Double(player.rate))
                ZStack(alignment: .trailing) {
                    Text(Self.widest(left)).hidden()
                    Text(left)
                }
            }
            .font(.vz(.footnote, .medium))
            .foregroundStyle(.primary.opacity(0.8))
            // Already in the scrubber's spoken value.
            .accessibilityHidden(true)
        }
        // The timeline runs left to right like the transport row, the lock screen and CarPlay:
        // ↺۱۵ moves the knob left, ↻۱۵ moves it right.
        .environment(\.layoutDirection, .leftToRight)
    }

    private var transport: some View {
        // Media transport is a universal sign: the row reads ⏮ ↺۱۵ ⏯ ↻۱۵ ⏭ in every language,
        // matching the lock screen, Control Center, CarPlay and AirPods. The numbers stay Persian.
        HStack(spacing: 0) {
            if !player.isLive {
                control("backward.end.fill", label: "بخش قبلی", size: .title2, enabled: player.hasPrevious) { player.previous() }
                skipControl(forward: false)
            } else {
                // Live: step through your stations, as the lock screen, car and AirPods do.
                control("backward.end.fill", label: "شبکهٔ قبلی", size: .title2, enabled: true) { Task { await player.switchStation(by: -1) } }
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
                            .font(.system(size: playDiameter * 0.4, weight: .bold))
                            .foregroundStyle(Color(.systemBackground))
                            .contentTransition(.symbolEffect(.replace))
                    }
                }
                .frame(width: playDiameter, height: playDiameter)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(player.isPlaying ? (player.isLive ? "توقف" : "مکث") : "پخش")
            .accessibilityAddTraits(.startsMediaSession)
            if !player.isLive {
                skipControl(forward: true)
                control("forward.end.fill", label: "بخش بعدی", size: .title2, enabled: player.hasNext) { player.next() }
            } else {
                control("forward.end.fill", label: "شبکهٔ بعدی", size: .title2, enabled: true) { Task { await player.switchStation(by: 1) } }
            }
        }
        .buttonStyle(.plain)
        .environment(\.layoutDirection, .leftToRight)
    }

    private func skipControl(forward: Bool) -> some View {
        Button {
            Haptics.tap()
            player.skip(forward ? 15 : -15)
        } label: {
            SkipGlyph(forward: forward, size: skipGlyphSize)
                .frame(maxWidth: .infinity, minHeight: 60)
            .contentShape(Rectangle())
        }
        .accessibilityLabel(forward ? "۱۵ ثانیه جلو" : "۱۵ ثانیه عقب")
    }

    private func control(_ symbol: String, label: String, size: Font, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            guard enabled else { return }
            Haptics.tap()
            action()
        } label: {
            Image(systemName: symbol)
                .font(.system(size: skipGlyphSize * 0.78))
                .frame(maxWidth: .infinity, minHeight: 60)
                .contentShape(Rectangle())
        }
        // Not .disabled: VoiceOver would say "dimmed" in English. The state is said in Persian.
        .allowsHitTesting(enabled)
        .opacity(enabled ? 1 : 0.3)
        .accessibilityLabel(label)
        .accessibilityValue(enabled ? "" : "در دسترس نیست")
    }

    /// Four options in a row; at the largest text sizes, two rows of two.
    private var options: some View {
        // Two rows of two from xLarge on, before "زمان‌سنج خواب" would be cut.
        let layout = typeSize >= .xLarge
            ? AnyLayout(GridLayoutTwoColumns())
            : AnyLayout(HStackLayout(spacing: 0))
        return layout {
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
                .accessibilityValue(Self.speedLabel(player.rate, sign: false) + " برابر")
            }

            Menu {
                if player.sleepAt != nil {
                    // Running out mid-sentence: add a little more.
                    Button { Haptics.success(); player.extendSleep(by: 15) } label: {
                        Label("۱۵ دقیقهٔ دیگر", systemImage: "plus.circle")
                    }
                    Divider()
                }
                if !player.isLive {
                    Button { Haptics.success(); player.sleepAtTrackEnd() } label: {
                        if player.sleepAtEndOfTrack {
                            Label("پایان همین بخش", systemImage: "checkmark")
                        } else {
                            Text("پایان همین بخش")
                        }
                    }
                }
                ForEach(sleepOptions, id: \.self) { minutes in
                    Button { Haptics.success(); player.sleep(afterMinutes: minutes) } label: {
                        if player.sleepMinutes == minutes && player.sleepAt != nil {
                            Label(Format.fa(minutes) + " دقیقه", systemImage: "checkmark")
                        } else {
                            Text(Format.fa(minutes) + " دقیقه")
                        }
                    }
                }
                if player.sleepAt != nil || player.sleepAtEndOfTrack {
                    Button("خاموش کردن زمان‌سنج", role: .destructive) { player.sleep(afterMinutes: nil) }
                }
            } label: {
                SleepOption(option: option)
            }
            .accessibilityLabel("زمان‌سنج خواب")
            .accessibilityValue(player.sleepAt.map { "تا " + Format.clockTime($0) } ?? (player.sleepAtEndOfTrack ? "تا پایان همین بخش" : "خاموش"))

            VStack(spacing: 4) {
                // The system draws its glyph at about three quarters of the view: sized up to match the other options.
                RoutePicker().frame(width: min(optionSize, 34) * 1.35, height: min(optionSize, 34) * 1.35)
                    .frame(height: min(optionSize, 34) + 6)
                Text("خروجی صدا").font(.vz(.footnote)).foregroundStyle(.primary.opacity(0.7))
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1).multilineTextAlignment(.center)
                    // The picker itself carries the Persian name: one stop for VoiceOver.
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 52)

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
                Button { openSource() } label: {
                    Label(SavedCard.pageLabel(source.kind), systemImage: "arrow.up.forward.square")
                }
                let fav = library.isFavorite(source)
                Button { library.toggleFavorite(source) } label: {
                    Label(fav ? "حذف از علاقه‌مندی‌ها" : "افزودن به علاقه‌مندی‌ها", systemImage: fav ? "heart.slash" : "heart")
                }
            }
            if let track = player.track, let album = player.album, !player.isLive,
               downloads.canDownload(track), !downloads.isDownloaded(track), downloads.fraction(for: track) == nil {
                Button { downloads.download(track, from: album, source: player.source) } label: {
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
                .font(.vz(.body, .semibold))
                .foregroundStyle(.primary)
                .frame(width: 44, height: 44)
                .modifier(GlassCircle(inToolbar: true))
        }
        .tint(.primary)
        .accessibilityLabel("گزینه‌های بیشتر")
    }

    /// The book or station page opens in its own tab, not inside the player sheet.
    private func openSource() {
        guard let source = player.source else { return }
        // Pushed in the tab once the player has finished closing (the cover's onDismiss).
        nav.afterPlayerCloses = source
        dismiss()
    }

    private func option(symbol: String? = nil, text: String? = nil, caption: String) -> some View {
        VStack(spacing: 4) {
            Group {
                if let symbol {
                    Image(systemName: symbol).font(.system(size: min(optionSize, 34)))
                } else {
                    // Already scaled by @ScaledMetric: a fixed size, not scaled twice.
                    Text(text ?? "").font(.custom("Vazirmatn-SemiBold", fixedSize: min(optionSize, 34) * 0.86))
                }
            }
            .frame(height: min(optionSize, 34) + 6)
            Text(caption).font(.vz(sizeClass == .regular ? .subheadline : .footnote)).foregroundStyle(.primary.opacity(0.7))
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 52)
        .contentShape(Rectangle())
    }

    /// The same time shape with the widest digit in every place, for a steady label width.
    static func widest(_ time: String) -> String {
        String(time.map { ("۰"..."۹").contains(String($0)) ? "۸" : $0 })
    }

    /// "۱٫۲۵×", with the Persian decimal separator.
    static func speedLabel(_ speed: Float, sign: Bool = true) -> String {
        let text = speed == speed.rounded() ? String(format: "%.0f", speed) : String(format: "%g", speed)
        return Format.fa(text).replacingOccurrences(of: ".", with: "٫") + (sign ? "×" : "")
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
            option("moon", nil, "زمان‌سنج خواب")
        }
    }
}


/// Live radio: how far into the programme we are, until when, and what comes next.
/// When a programme ends the schedule is read again, so the line never sits full and stale.
private struct LiveNowNext: View {
    @EnvironmentObject private var player: Player
    @State private var now: ScheduleRecord?
    @State private var next: ScheduleRecord?
    @State private var reloads = 0

    var body: some View {
        VStack(spacing: 10) {
            LiveBadge(filled: true)
            if let now, let next, let from = Double(now.start), let to = Double(next.start), to > from {
                // Start on the left, end on the right: time runs left to right, as on the station page.
                TimelineView(.periodic(from: .now, by: 30)) { context in
                    let done = (context.date.timeIntervalSince1970 * 1000 - from) / (to - from)
                    HStack(spacing: 10) {
                        Text(Format.time(epochMs: now.start))
                        if (0...1).contains(done) {
                            // Neutral, thin and without a knob: a measure of the programme, not a scrubber.
                            ProgressLine(value: done, fill: .primary.opacity(0.8)).frame(height: 3)
                        } else {
                            Spacer().task { if done > 1 { reloads += 1 } }
                        }
                        Text(Format.time(epochMs: next.start))
                    }
                    .font(.vz(.footnote, .medium))
                    .foregroundStyle(.primary.opacity(0.8))
                    .environment(\.layoutDirection, .leftToRight)
                    .accessibilityElement()
                    .accessibilityLabel("پیشرفت برنامه")
                    .accessibilityValue("از " + Format.time(epochMs: now.start) + " تا " + Format.time(epochMs: next.start) + "، "
                                        + Format.percent(min(max(done, 0), 1)))
                }
            } else if let now {
                // On air now, with no "next" in the schedule: say since when.
                Text("از ساعت " + Format.time(epochMs: now.start))
                    .font(.vz(.subheadline))
                    .foregroundStyle(.primary.opacity(0.8))
                    .multilineTextAlignment(.center)
            }
            if now == nil, let about = [player.album?.abstract, player.album?.desc,
                                        player.source.map { "پخش زنده از " + $0.title }].compactMap({ $0 }).first(where: { !$0.isEmpty }) {
                // No schedule: say what the station plays instead of leaving a gap.
                Text(about)
                    .font(.vz(.subheadline))
                    .foregroundStyle(.primary.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
            }
            if let next {
                // What comes next, as a quiet line under the timeline.
                // Its start time is already at the end of the line above.
                (Text("بعدی: ").foregroundStyle(.primary.opacity(0.75)) + Text(Format.dropLiveTag(next.programname)).font(.vz(.subheadline, .semibold)))
                    .font(.vz(.subheadline))
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity)
        .task(id: "\(player.source?.ref ?? "")|\(reloads)") { await load() }
    }

    private func load() async {
        guard let id = player.source?.ref, player.source?.kind == .channel,
              let list = try? await API.get(RadioList.self, API.radioPath),
              let channel = list.channels.first(where: { $0.id == id }),
              let tab = channel.tabs.first(where: { $0.type == "2" && !$0.feedAddress.isEmpty }),
              let schedule = try? await API.get(Schedule.self, tab.feedAddress) else { return }
        let records = schedule.EPGRecords
        let ms = Date().timeIntervalSince1970 * 1000
        // The programme on air by the clock, falling back to the server's "live" mark.
        let i = records.lastIndex(where: { (Double($0.start) ?? .infinity) <= ms })
            ?? records.firstIndex(where: { $0.status == "live" })
        if let i {
            now = records[i]
            next = records.indices.contains(i + 1) ? records[i + 1] : nil
        } else {
            now = nil; next = nil
        }
    }
}

/// The system volume slider, as in Apple Podcasts.
private struct VolumeSlider: View {
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "speaker.fill").font(.vz(.caption)).foregroundStyle(Theme.secondaryText)
                .accessibilityHidden(true)
            SystemVolume()
            Image(systemName: "speaker.wave.3.fill").font(.vz(.caption)).foregroundStyle(Theme.secondaryText)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .contain)
        // Left to right like the scrubber above it: one direction for every slider in the player.
        .environment(\.layoutDirection, .leftToRight)
    }
}

private struct SystemVolume: UIViewRepresentable {
    func makeUIView(context: Context) -> MPVolumeView {
        let view = MPVolumeView(frame: .zero)
        view.semanticContentAttribute = .forceLeftToRight
        // The system slider's own name is English ("Volume").
        for case let slider as UISlider in view.subviews { slider.accessibilityLabel = "بلندی صدا" }
        // Neutral like the scrubber: the player is coloured by its artwork only.
        view.tintColor = .label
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

/// The files of the item that is playing, opened at the part you are on.
private struct QueueView: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var downloads: DownloadStore
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                List {
                    if let album = player.album {
                        ForEach(Array(album.items.enumerated()), id: \.offset) { index, track in
                            row(index: index, track: track).id(index)
                        }
                    }
                }
                .onAppear { proxy.scrollTo(player.index, anchor: .center) }
            }
            .navigationTitle("بخش‌ها")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { QueueCloseButton { dismiss() } }
            }
        }
        .environment(\.layoutDirection, .rightToLeft)
    }

    private func row(index: Int, track: Track) -> some View {
        let current = index == player.index
        let total = (Double(track.duration) ?? 0) / 1000
        let heard = current ? nil : player.resumePosition(for: track).flatMap { $0 > 5 ? $0 : nil }
        // Length, or what is left of a part already started.
        let length = total > 0 && heard != nil ? Format.length(seconds: max(total - (heard ?? 0), 0)) + " مانده" : Format.duration(ms: track.duration)
        return Button {
            Haptics.tap()
            player.jump(to: index)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: current ? "waveform" : "play.fill")
                    .accessibilityHidden(true)
                    .waving(current && player.isPlaying)
                    .font(.vz(.footnote))
                    .foregroundStyle(current ? Color.accentColor : Color.secondary)
                    .frame(width: 24)
                VStack(alignment: .leading, spacing: 3) {
                    Text(track.name.isEmpty ? "بخش " + Format.fa(index + 1) : track.name)
                        .font(.vz(.body, current ? .semibold : .regular))
                        .foregroundStyle(current ? Color.accentColor : Color.primary)
                    if let heard, total > 0 { RowProgress(value: heard / total) }
                }
                Spacer(minLength: 0)
                if downloads.isDownloaded(track) {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.vz(.caption))
                        .foregroundStyle(Theme.secondaryText)
                        .accessibilityHidden(true)
                }
                Text(length)
                    .font(.vz(.caption))
                    .foregroundStyle(Theme.secondaryText)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityValue(current ? (player.isPlaying ? "در حال پخش" : "مکث‌شده")
                            : [length, downloads.isDownloaded(track) ? "دانلودشده" : ""].filter { !$0.isEmpty }.joined(separator: "، "))
    }
}

/// iOS 17 has no zoom transition (whose swipe down closes the player): the same gesture, by hand.
private struct SwipeDownToClose: ViewModifier {
    let close: () -> Void
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content
        } else {
            content.gesture(DragGesture(minimumDistance: 30).onEnded { value in
                if value.translation.height > 120 || value.predictedEndTranslation.height > 400,
                   abs(value.translation.width) < value.translation.height { close() }
            })
        }
    }
}

/// A round control background: system glass on iOS 26 (which draws it already), material before.
struct GlassCircle: ViewModifier {
    /// Toolbar items already sit on the system's glass; draw nothing more there.
    var inToolbar = false
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            if inToolbar { content } else { content.glassEffect(.regular.interactive(), in: Circle()) }
        } else {
            content.background(.thinMaterial, in: Circle())
        }
    }
}

/// The girih lattice behind the player: faint, tinted by the artwork, drifting slowly while sound plays.
private struct DriftingGirih: View {
    let color: Color
    let moving: Bool
    private let cell: CGFloat = 36

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 20, paused: !moving)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let shift = CGFloat(t.truncatingRemainder(dividingBy: 40) / 40) * cell
            GirihPattern(cell: cell, color: color)
                .opacity(0.4)
                .offset(x: shift - cell, y: shift / 2 - cell)
                .padding(-cell)
        }
        .opacity(0.6)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Two equal columns, rows as needed: the player's options at accessibility text sizes.
struct GridLayoutTwoColumns: Layout {
    var spacing: CGFloat = 12
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        let column = (width - spacing) / 2
        var height: CGFloat = 0
        for row in stride(from: 0, to: subviews.count, by: 2) {
            let h = subviews[row..<min(row + 2, subviews.count)].map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }.max() ?? 0
            height += h + (row > 0 ? spacing : 0)
        }
        return CGSize(width: width, height: height)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let column = (bounds.width - spacing) / 2
        var y = bounds.minY
        for row in stride(from: 0, to: subviews.count, by: 2) {
            let pair = subviews[row..<min(row + 2, subviews.count)]
            let h = pair.map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }.max() ?? 0
            for (i, view) in pair.enumerated() {
                view.place(at: CGPoint(x: bounds.minX + CGFloat(i) * (column + spacing), y: y), anchor: .topLeading,
                           proposal: ProposedViewSize(width: column, height: h))
            }
            y += h + spacing
        }
    }
}

/// The player's timeline: 5 pt, growing to 11 pt while dragged, filling left to right.
private struct Scrubber: View {
    let value: Double
    let total: Double
    let onDrag: (Double) -> Void
    let onEnd: (Double) -> Void
    var onCancel: () -> Void = {}
    @State private var dragging = false
    @State private var current: Double = 0
    @State private var lastX: CGFloat = 0
    /// 1, ½ or ¼: sliding the finger down from the bar seeks more finely, as in Music.
    @State private var fine: Double = 1
    @State private var atEdge = false

    var body: some View {
        GeometryReader { geo in
            let fraction = min(max(value / total, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.18))
                Capsule().fill(Color.primary.opacity(dragging ? 1 : 0.85))
                    .frame(width: max(dragging ? 11 : 5, geo.size.width * fraction))
            }
            .frame(height: dragging ? 11 : 5)
            .frame(maxHeight: .infinity)
            .overlay(alignment: .top) {
                if dragging && fine < 1 {
                    Text(fine == 0.5 ? "جابه‌جایی نیم‌سرعت" : "جابه‌جایی دقیق")
                        .font(.vz(.caption, .semibold))
                        .foregroundStyle(.primary.opacity(0.8))
                        .offset(y: -18)
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
            // Ahead of the cover's swipe-down, so fine scrubbing never closes the player.
            .highPriorityGesture(
                DragGesture(minimumDistance: 4)
                    .onChanged { drag in
                        if !dragging {
                            dragging = true
                            current = value
                            lastX = 0
                        }
                        let down = drag.translation.height
                        fine = down > 100 ? 0.25 : (down > 40 ? 0.5 : 1)
                        // Relative and incremental: grabbing anywhere does not jump, and the speed
                        // can change mid-drag without the knob leaping.
                        let dx = drag.translation.width - lastX
                        lastX = drag.translation.width
                        current = min(max(current + Double(dx / max(geo.size.width, 1)) * total * fine, 0), total)
                        let edge = current <= 0 || current >= total
                        if edge != atEdge { atEdge = edge }
                        onDrag(current)
                    }
                    .onEnded { drag in
                        // Drag only, as in Music and Podcasts: a tap or a brush never seeks.
                        dragging = false
                        fine = 1
                        guard abs(drag.translation.width) >= 3 else { onCancel(); return }
                        onEnd(current)
                    }
            )
            .animation(.spring(duration: 0.25), value: dragging)
            .animation(.easeInOut(duration: 0.15), value: fine)
        }
        // A 44 pt target around the slim bar.
        .frame(height: 44)
        .sensoryFeedback(.impact(weight: .light), trigger: dragging)
        // A tick at the start and the end of the file.
        .sensoryFeedback(.impact(weight: .medium), trigger: atEdge) { _, new in new }
        .environment(\.layoutDirection, .leftToRight)
    }
}

/// The system close button (a glass ✕ on iOS 26), "بستن" before.
private struct QueueCloseButton: View {
    let action: () -> Void
    var body: some View {
        if #available(iOS 26, *) {
            Button(role: .close, action: action)
                .accessibilityLabel("بستن")
        } else {
            Button("بستن", action: action)
        }
    }
}
