import SwiftUI

/// First screen: continue listening, live radio, and the collections.
/// "Continue listening" comes from the device itself, so it is there even with no connection.
struct HomeView: View {
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var nav: AppNav
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var openItem: SavedItem?
    @State private var openChannel: String?
    @State private var hubs: [Hub]?
    @State private var channels: [Channel]?
    @State private var failed = false
    @Environment(\.dynamicTypeSize) private var homeTypeSize

    var body: some View {
        // Only things you can go on with: books and episodes you started and did not finish.
        let resumable = library.recents.filter { item in
            // Started and not finished: something to go on with, not just something opened once.
            let done = Player.progress(for: item) ?? 0
            return item.kind != .channel && done < 0.99 && (Player.resumeIndex(for: item) != nil || done > 0.01)
        }
        let national = (channels ?? []).filter { $0.typeTitle == (channels?.first?.typeTitle ?? "") }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 30) {
                if !resumable.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "ادامهٔ شنیدن")
                        shelf(Array(resumable.prefix(10))) { item in
                            SavedCard(item: item) { openItem = item }
                        }
                    }
                }

                if channels == nil && hubs == nil && !failed {
                    SkeletonShelf()
                } else if failed && channels == nil && hubs == nil {
                    ContentUnavailableView {
                        Label("اتصال برقرار نشد", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text(resumable.isEmpty ? "اینترنت را بررسی کنید." : "بخش‌های بالا بدون اینترنت هم کار می‌کنند؛ دانلودها در کتابخانه‌اند.")
                    } actions: {
                        Button("تلاش دوباره") { Task { await load(fresh: true) } }
                            .buttonStyle(ProminentButtonStyle())
                    }
                }

                if !national.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        // "All" goes to the Radio tab rather than a second station list inside Home.
                        SectionHeader(title: "رادیو زنده", more: "همه", action: { nav.tab = .radio }, hint: "به زبانهٔ رادیو می‌رود") { EmptyView() }
                        if homeTypeSize.isAccessibilitySize {
                            // Largest text: names in full, as rows (circles would cut them to "…").
                            VStack(spacing: 0) {
                                ForEach(Array(national.prefix(5).enumerated()), id: \.element.id) { i, channel in
                                    if i > 0 { Divider() }
                                    StationRow(channel: channel) { openChannel = channel.id }
                                        .padding(.vertical, 6)
                                }
                            }
                            .padding(.horizontal, 16)
                            .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: Theme.corner))
                            .padding(.horizontal, Theme.gutter)
                        } else {
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack(alignment: .top, spacing: 16) {
                                ForEach(national) { channel in
                                    StationBubble(channel: channel, size: sizeClass == .regular ? 112 : 72) { openChannel = channel.id }
                                }
                            }
                            .padding(.horizontal, Theme.gutter)
                            .padding(.vertical, 2)
                        }
                        }
                    }
                }

                if let hubs, !hubs.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "کتاب، پادکست و بیشتر")
                        HubGrid(hubs: hubs)
                    }
                }
            }
            .padding(.vertical, 12)
        }
        .readableWidth(1100)
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .refreshable { await load(fresh: true) }
        .task { if hubs == nil && channels == nil { await load(fresh: false) } }
        .navigationDestination(item: $openItem) { SavedItemDestination(item: $0) }
        .navigationDestination(item: $openChannel) { id in
            if let channel = channels?.first(where: { $0.id == id }) { ChannelView(channel: channel) }
        }
        .navigationTitle("خانه")
        .modifier(SoftBottomEdge())
        .adaptiveLargeTitle()
    }

    private func load(fresh: Bool) async {
        failed = false
        await API.$wantsFresh.withValue(fresh) {
            async let config = try? API.get(InitConfig.self, API.initPath)
            async let radio = try? API.get(RadioList.self, API.radioPath)
            let (c, r) = await (config, radio)
            if let c { hubs = c.Base.filter { $0.isCollection } }
            if let r { channels = r.channels }
            failed = c == nil && r == nil
        }
    }

    private func shelf<Item: Identifiable, Card: View>(_ items: [Item], @ViewBuilder card: @escaping (Item) -> Card) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 14) {
                ForEach(items) { card($0) }
            }
            .padding(.horizontal, Theme.gutter)
        }
    }
}

/// The collections as tiles (Home, and Search before you type).
struct HubGrid: View {
    let hubs: [Hub]
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // One column at the largest text sizes, so tiles keep one height and names stay whole.
        let columns = typeSize.isAccessibilitySize ? [GridItem(.flexible())]
            : [GridItem(.adaptive(minimum: sizeClass == .regular ? 220 : 150), spacing: 12)]
        // On a phone, an odd last tile spans the row instead of sitting alone beside a gap.
        let odd = sizeClass != .regular && !typeSize.isAccessibilitySize && hubs.count % 2 == 1
        VStack(spacing: 12) {
            LazyVGrid(columns: columns, spacing: 12) {
                ForEach(odd ? Array(hubs.dropLast()) : hubs) { hub in
                    NavigationLink { HubView(hub: hub) } label: { HubTile(hub: hub) }
                        .buttonStyle(.plain)
                }
            }
            if odd, let last = hubs.last {
                NavigationLink { HubView(hub: last) } label: { HubTile(hub: last) }
                    .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, Theme.gutter)
    }
}

/// Grey placeholders in the shape of the content while it loads.
struct SkeletonShelf: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            RoundedRectangle(cornerRadius: 6).fill(.quaternary).frame(width: 120, height: 22)
                .padding(.horizontal, Theme.gutter)
            HStack(spacing: 16) {
                ForEach(0..<4, id: \.self) { _ in
                    VStack(spacing: 8) {
                        Circle().fill(.quaternary).frame(width: 72, height: 72)
                        RoundedRectangle(cornerRadius: 4).fill(.quaternary).frame(width: 50, height: 12)
                    }
                }
            }
            .padding(.horizontal, Theme.gutter)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 12)], spacing: 12) {
                ForEach(0..<6, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: Theme.corner).fill(.quaternary).frame(height: 68)
                }
            }
            .padding(.horizontal, Theme.gutter)
        }
        .accessibilityLabel("در حال بارگذاری")
    }
}

/// A book you started: one tap goes on where you stopped; long-press opens its page.
struct SavedCard: View {
    let item: SavedItem
    let openPage: () -> Void
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    @ScaledMetric(relativeTo: .subheadline) private var scaled: CGFloat = 136

    private var size: CGFloat { sizeClass == .regular ? min(max(scaled * 1.6, 220), 280) : min(scaled, 220) }

    var body: some View {
        let done = Player.progress(for: item)
        let on = player.isOn(item)
        // The picture goes on listening (the shelf's job); the title below opens the book.
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .bottomLeading) {
                AsyncButton {
                    if item.kind == .home { openPage() } else { try await play(on: on) }
                } label: {
                    Artwork(link: item.image, title: "", symbol: item.artSymbol)
                        .frame(width: size, height: size)
                        .overlay {
                            LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .center, endPoint: .bottom)
                        }
                        .clipShape(RoundedRectangle(cornerRadius: Theme.corner))
                        .overlay(RoundedRectangle(cornerRadius: Theme.corner).strokeBorder(.black.opacity(0.06)))
                }
                .buttonStyle(.plain)
                HStack(spacing: 2) {
                    if item.kind != .home {
                        // Only a sign: the picture under it is the one play target.
                        Group {
                            Image(systemName: on && player.isPlaying ? "pause.fill" : "play.fill")
                                .font(.vz(.caption, .bold))
                                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                                .foregroundStyle(.black)
                                .contentTransition(.symbolEffect(.replace))
                                .frame(width: 30, height: 30)
                                .background(.white, in: Circle())
                                .frame(width: 44, height: 44)
                        }
                        .allowsHitTesting(false)
                    }
                    if let done {
                        ProgressLine(value: done).frame(height: 4)
                            .environment(\.colorScheme, .dark)
                            .padding(.trailing, 10)
                            .allowsHitTesting(false)
                    }
                }
                .padding(4)
            }
            .frame(width: size, height: size)
            Button(action: openPage) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.vz(.subheadline, .semibold)).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                    Text(caption).font(.vz(.caption)).foregroundStyle(Theme.secondaryText).lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                }
                .frame(width: size, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(width: size, alignment: .leading)
        .hoverEffect(.lift)
        .contextMenu {
            Button(action: openPage) { Label(Self.pageLabel(item.kind), systemImage: "arrow.up.forward.square") }
            let fav = library.isFavorite(item)
            Button { library.toggleFavorite(item) } label: {
                Label(fav ? "حذف از علاقه‌مندی‌ها" : "افزودن به علاقه‌مندی‌ها", systemImage: fav ? "heart.slash" : "heart")
            }
            Button(role: .destructive) { library.removeRecent(item) } label: {
                Label("حذف از ادامهٔ شنیدن", systemImage: "minus.circle")
            }
        }
        // VoiceOver: one element; the default action plays, the page and removal are named actions.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityValue(on ? (player.isPlaying ? "در حال پخش" : "مکث‌شده") : caption)
        .accessibilityHint(item.kind == .home ? "صفحه را باز می‌کند" : (on && player.isPlaying ? "مکث می‌کند" : "پخش را از همان‌جا ادامه می‌دهد"))
        .accessibilityAddTraits(item.kind == .home ? .isButton : [.isButton, .startsMediaSession])
        .accessibilityAction {
            if item.kind == .home { openPage() } else { runPlayback { try await play(on: on) } }
        }
        .accessibilityAction(named: Self.pageLabel(item.kind), openPage)
        .accessibilityAction(named: "حذف از ادامهٔ شنیدن") { library.removeRecent(item) }
    }

    static func pageLabel(_ kind: SavedItem.Kind) -> String {
        switch kind {
        case .channel: return "صفحهٔ شبکه"
        case .home: return "صفحهٔ سریال"
        case .detail, .play: return "صفحهٔ کتاب"
        }
    }

    private func play(on: Bool) async throws {
        if on { player.toggle() } else { try await Playback.play(saved: item) }
    }

    private var caption: String {
        // One format on every card (the shelf title already says "continue"): part, then how much is heard.
        let heard = Player.progress(for: item).flatMap { $0 > 0.01 ? Format.percent($0) + " شنیده‌شده" : nil }
        if let index = Player.resumeIndex(for: item), index > 0 {
            return ["بخش " + Format.fa(index + 1), heard].compactMap { $0 }.joined(separator: "، ")
        }
        return heard ?? item.subtitle
    }
}

/// A live station: one tap plays it (or pauses it when it is on); long-press opens its page.
private struct StationBubble: View {
    let channel: Channel
    var size: CGFloat = 72
    let openPage: () -> Void
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library

    var body: some View {
        let on = player.isOn(channel: channel.id)
        // The circle plays; the name under it opens the station page (as continue cards do).
        VStack(spacing: 8) {
            AsyncButton {
                if on { player.toggle() } else { try await Playback.playLive(channel) }
            } label: {
                Artwork(link: channel.logo, title: "", symbol: "dot.radiowaves.left.and.right", fit: true)
                    .frame(width: size, height: size)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(.black.opacity(0.08)))
                    .padding(4)
                    .overlay {
                        // On air: a ring that breathes while the station plays.
                        OnAirRing(active: on, playing: on && player.isPlaying)
                    }
                    .overlay(alignment: .bottomLeading) {
                        // A play badge on every station says "tap plays"; it turns into the waveform when on.
                        // Same corner as the continue cards' play disc.
                        // One badge that changes in place: play when off, a moving waveform when on air.
                        Image(systemName: on && player.isPlaying ? "waveform" : "play.fill")
                            .font(.system(size: 11, weight: .bold))
                            .waving(on && player.isPlaying)
                            .foregroundStyle(.white)
                            .contentTransition(.symbolEffect(.replace))
                            .frame(width: 26, height: 26)
                            .background(Theme.accentFill, in: Circle())
                            .overlay(Circle().strokeBorder(Color(.systemGroupedBackground), lineWidth: 2))
                            .offset(x: 4, y: -4)
                    }
            }
            .buttonStyle(.plain)
            Button(action: openPage) {
                Text(channel.title.replacingOccurrences(of: "رادیو ", with: ""))
                    .font(.vz(.footnote, .semibold))
                    .lineLimit(1)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .frame(width: size + 12)
        .hoverEffect(.lift)
        .contextMenu {
            Button(action: openPage) { Label("صفحهٔ شبکه", systemImage: "info.circle") }
            let saved = RadioView.saved(channel)
            let fav = library.isFavorite(saved)
            Button { library.toggleFavorite(saved) } label: {
                Label(fav ? "حذف از علاقه‌مندی‌ها" : "افزودن به علاقه‌مندی‌ها", systemImage: fav ? "heart.slash" : "heart")
            }
        }
        // VoiceOver: one element; its default action plays, the page is a named action.
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityAction {
            runPlayback { if on { player.toggle() } else { try await Playback.playLive(channel) } }
        }
        .accessibilityLabel(channel.title)
        .accessibilityValue(on ? (player.isPlaying ? "در حال پخش" : "متوقف") : Format.dropLiveTag(channel.name))
        .accessibilityHint(on ? (player.isPlaying ? "پخش را متوقف می‌کند" : "پخش را ادامه می‌دهد") : "پخش زنده را شروع می‌کند")
        .accessibilityAddTraits(.startsMediaSession)
        .accessibilityAction(named: "صفحهٔ شبکه", openPage)
    }
}

/// The ring around a station that is on: steady when paused; while on air, an eight-pointed girih
/// star turns slowly around the logo, the app's own "on air" sign. Still under Reduce Motion.
struct OnAirRing: View {
    let active: Bool
    let playing: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var turn = false

    var body: some View {
        ZStack {
            Circle().strokeBorder(active ? Color.accentColor : .clear, lineWidth: 3)
            if playing {
                KhatamStar()
                    .stroke(Color.accentColor.opacity(0.55), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
                    .scaleEffect(1.16)
                    .rotationEffect(.degrees(turn ? 45 : 0))
                    .onAppear {
                        guard !reduceMotion else { return }
                        withAnimation(.linear(duration: 12).repeatForever(autoreverses: false)) { turn = true }
                    }
                    .onDisappear { turn = false }
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.3), value: playing)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The eight-pointed khatam star: two overlapping squares.
struct KhatamStar: Shape {
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        let r = min(rect.width, rect.height) / 2
        let inner = r * 0.765
        var p = Path()
        for k in 0..<16 {
            let angle = Double(k) * .pi / 8 - .pi / 2
            let radius = k.isMultiple(of: 2) ? r : inner
            let point = CGPoint(x: c.x + radius * CGFloat(cos(angle)), y: c.y + radius * CGFloat(sin(angle)))
            if k == 0 { p.move(to: point) } else { p.addLine(to: point) }
        }
        p.closeSubpath()
        return p
    }
}

struct HubTile: View {
    let hub: Hub
    /// Room for a two-line name at the current text size.
    @ScaledMetric(relativeTo: .body) private var tileHeight: CGFloat = 80
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 12) {
            if let symbol = hub.symbol {
                Image(systemName: symbol)
                    .accessibilityHidden(true)
                    .font(.vz(.title3))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Theme.gradient(for: hub.title, symbol: symbol), in: RoundedRectangle(cornerRadius: 12))
            } else {
                // Collections the app has no symbol for (station sites and the like) show the service's own logo.
                Artwork(link: hub.LogoImage, title: hub.title, symbol: hub.title.contains("رادیو") ? "dot.radiowaves.left.and.right" : "square.stack.3d.up.fill", fit: true)
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            // Up to two lines, never shrunk or cut; every tile has the two-line height, so rows match.
            Text(hub.title)
                .font(.vz(.body, .semibold))
                .lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: typeSize.isAccessibilitySize ? 68 : tileHeight, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: Theme.corner))
        .contentShape(RoundedRectangle(cornerRadius: Theme.corner))
    }
}

/// Opens the first hub; only used for screenshots.
struct HubLoader: View {
    var body: some View {
        Loader(load: { try await API.get(InitConfig.self, API.initPath) }) { config in
            if let hub = config.Base.first(where: { $0.UrlType == "base" }) {
                HubView(hub: hub)
            }
        }
    }
}

/// One hub (audiobooks, podcasts, ...): a row of tabs, each a feed.
struct HubView: View {
    let hub: Hub
    @State private var selected: String?

    private var tabs: [HubTab] {
        let usable = hub.tabs.filter { !$0.FeedAddress.isEmpty }
        let enabled = usable.filter { $0.TabEnabled == "1" }
        return enabled.isEmpty ? usable : enabled
    }

    var body: some View {
        let current = tabs.first { $0.id == selected } ?? tabs.first
        Group {
            if let current {
                // The tab row travels inside the feed's own scroll view, as its first row. A separate
                // horizontal scroll view directly under the navigation bar came out blank on iOS 26
                // whenever the tabs were wide enough to scroll.
                FeedView(url: current.FeedAddress, header: tabs.count > 1 ? AnyView(tabRow(current: current)) : nil)
                    .id(current.id)
                    .transition(.opacity)
            } else {
                ContentUnavailableView("چیزی برای نمایش نیست", systemImage: "tray")
            }
        }
        // A soft crossfade between tabs, and a selection tick.
        .animation(.easeInOut(duration: 0.2), value: selected)
        .sensoryFeedback(.selection, trigger: selected)
        .navigationTitle(hub.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The service calls each collection's first tab "خانه", which would clash with the Home tab.
    private func label(_ tab: HubTab) -> String {
        tab.Title.trimmingCharacters(in: .whitespaces) == "خانه" ? "برگزیده" : tab.Title
    }

    private func tabRow(current: HubTab) -> some View {
        // The row is rebuilt with each tab's feed: it opens scrolled to the chosen tab, so the pill stays in sight.
        ScrollViewReader { proxy in
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(tabs) { tab in
                    let on = tab.id == current.id
                    Button {
                        Haptics.tap()
                        selected = tab.id
                    } label: {
                        Text(label(tab))
                            .font(.vz(.subheadline, on ? .semibold : .medium))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(on ? Theme.accentFill : Color(.secondarySystemFill), in: Capsule())
                            .foregroundStyle(on ? Color.white : Color.primary)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityValue(on ? "انتخاب‌شده" : "")
                    .id(tab.id)
                }
            }
            .padding(.horizontal, Theme.gutter)
        }
        .onAppear { proxy.scrollTo(current.id, anchor: .center) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(hub.title)
    }
}

struct FeedScreen: View {
    let url: String
    let title: String
    var asList = false
    var body: some View {
        FeedView(url: url, asList: asList)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
    }
}

/// A server feed: titled containers, each a horizontal shelf or a vertical list of boxes.
struct FeedView: View {
    let url: String
    /// Show every container as a vertical list (search results), whatever the server says.
    var asList = false
    /// Shown as the first row of the scrolling content (a hub's tab row).
    var header: AnyView?

    var body: some View {
        Loader(load: { try await API.get(FeedPage.self, url) }, header: header) { page in
            FeedContent(url: url, first: page, asList: asList, header: header).id(page.ServerTime)
        }
    }
}

/// The containers of a feed, loading further pages (`pn=2`, `pn=3`, ...) as the end comes into view.
private struct FeedContent: View {
    let url: String
    let asList: Bool
    let header: AnyView?
    @State private var containers: [FeedContainer]
    @State private var page = 1
    @State private var hasMore: Bool
    @State private var loadFailed = false
    @State private var isLoading = false
    @State private var spinnerVisible = false
    @State private var bannerReady: [Int: Set<Int>] = [:]
    @State private var seen: Set<String>

    init(url: String, first: FeedPage, asList: Bool, header: AnyView?) {
        self.url = url
        self.asList = asList
        self.header = header
        let shown = first.Containers.filter { !$0.boxes.isEmpty }
        _containers = State(initialValue: shown)
        _hasMore = State(initialValue: first.hasMore && !shown.isEmpty)
        _seen = State(initialValue: Set(shown.flatMap { $0.boxes.map(\.URL) }))
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 28) {
                if let header { header }
                if containers.isEmpty {
                    ContentUnavailableView("چیزی برای نمایش نیست", systemImage: "tray",
                                           description: Text("این بخش هنوز در برنامه پشتیبانی نمی‌شود یا خالی است."))
                        .frame(maxWidth: .infinity)
                        .padding(.top, 60)
                }
                ForEach(Array(containers.enumerated()), id: \.offset) { index, container in
                    if !container.isBanner {
                        ContainerView(container: container, asList: asList)
                    } else if let ready = bannerReady[index], !ready.isEmpty {
                        // A banner is only a picture. It joins the page once that picture has loaded,
                        // so a broken one never flashes an empty tile first.
                        ContainerView(container: container, asList: asList, only: ready)
                            .transition(.opacity)
                    }
                }
                if hasMore {
                    if loadFailed {
                        Button("تلاش دوباره") { loadFailed = false }
                            .buttonStyle(SoftButtonStyle())
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                    } else {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .onAppear { spinnerVisible = true; loadWhileVisible() }
                            .onDisappear { spinnerVisible = false }
                    }
                } else if containers.count == 1, let only = containers.first, only.boxes.count > 5 {
                    // The end of a plain list: say so, with the count, so it is clear nothing is missing.
                    Text("پایان فهرست، " + Format.fa(only.boxes.count) + " مورد")
                        .font(.vz(.footnote))
                        .foregroundStyle(Theme.secondaryText)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
            }
            .padding(.vertical, 12)
            .readableFrame(960)
        }
        // The same grouped grey as Home and the other pages.
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .modifier(SoftBottomEdge())
        .swipeHost()
        .task(id: containers.count) { await preloadBanners() }
    }

    /// Fetches banner pictures before their shelves are shown.
    private func preloadBanners() async {
        guard !Demo.isOn else { return }
        for (index, container) in containers.enumerated() where container.isBanner && bannerReady[index] == nil {
            var ready = Set<Int>()
            for (position, box) in container.boxes.enumerated() {
                guard let url = API.resolve(box.image) else { continue }
                if await ImageStore.shared.image(for: url) != nil { ready.insert(position) }
                if Task.isCancelled { return }
            }
            withAnimation(.easeOut(duration: 0.25)) { bannerReady[index] = ready }
        }
    }

    /// Loads page after page for as long as the spinner at the end of the list is on screen.
    /// The work runs in its own task, so the spinner scrolling away never cancels a request.
    private func loadWhileVisible() {
        guard !isLoading else { return }
        isLoading = true
        Task { @MainActor in
            defer { isLoading = false }
            var pages = 0
            repeat {
                await loadMore()
                pages += 1
            } while hasMore && !loadFailed && spinnerVisible && pages < 50
        }
    }

    private func loadMore() async {
        let next = page + 1
        let link = url + (url.contains("?") ? "&" : "?") + "pn=\(next)"
        let more: FeedPage
        do {
            more = try await API.get(FeedPage.self, link)
        } catch {
            loadFailed = true
            return
        }
        var added = false
        for var container in more.Containers {
            // A page that repeats what is already shown means the list has ended.
            container.boxes = container.boxes.filter { !$0.URL.isEmpty && !seen.contains($0.URL) }
            guard !container.boxes.isEmpty else { continue }
            added = true
            seen.formUnion(container.boxes.map(\.URL))
            if let last = containers.indices.last,
               containers[last].Title == container.Title, containers[last].isHorizontal == container.isHorizontal {
                containers[last].boxes += container.boxes
            } else {
                containers.append(container)
            }
        }
        if added { page = next } else { hasMore = false }
    }
}

private struct ContainerView: View {
    let container: FeedContainer
    var asList = false
    /// For banner shelves: the boxes whose picture is known to load. Nil shows every box.
    var only: Set<Int>?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !container.Title.isEmpty {
                SectionHeader(title: container.Title, more: container.MoreLink.isEmpty ? "" : "همه") {
                    FeedScreen(url: container.MoreLink, title: container.Title)
                }
            }
            if container.isHorizontal == "1" && !asList {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(Array(container.boxes.enumerated()), id: \.offset) { index, box in
                            if only?.contains(index) ?? true {
                                BoxLink(box: box) {
                                    BoxCard(box: box, circle: container.isCircle == "1", banner: container.isBanner)
                                }
                            }
                        }
                    }
                    .padding(.horizontal, Theme.gutter)
                }
            } else {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(container.boxes.enumerated()), id: \.offset) { index, box in
                        BoxLink(box: box) { BoxRow(box: box) }
                            .favoriteSwipe(box)
                        if index < container.boxes.count - 1 { Divider().padding(.leading, 76) }
                    }
                }
                .padding(.horizontal, Theme.gutter)
            }
        }
    }
}

private struct BoxLink<Label: View>: View {
    let box: FeedBox
    @ViewBuilder let label: () -> Label
    @EnvironmentObject private var library: Library

    var body: some View {
        NavigationLink {
            LinkDestination(urlType: box.URLType, url: box.URL, title: box.title)
        } label: {
            label()
        }
        .buttonStyle(.plain)
        .hoverEffect(.highlight)
        .inactive(box.URL.isEmpty)
        // Favourite from any list, on every iOS version (swipe works in lists only).
        .contextMenu {
            if let saved = box.saved {
                let fav = library.isFavorite(saved)
                Button { library.toggleFavorite(saved) } label: {
                    SwiftUI.Label(fav ? "حذف از علاقه‌مندی‌ها" : "افزودن به علاقه‌مندی‌ها", systemImage: fav ? "heart.slash" : "heart")
                }
            }
        }
        .modifier(FavoriteAction(item: box.saved))
    }
}

private struct BoxCard: View {
    let box: FeedBox
    let circle: Bool
    var banner = false
    @ScaledMetric(relativeTo: .subheadline) private var scale: CGFloat = 1

    var body: some View {
        // Cards grow with the text size (capped), so titles are not cut at large sizes.
        let size: CGFloat = banner ? 288 : min((circle ? 96 : 132) * scale, circle ? 160 : 220)
        VStack(alignment: circle ? .center : .leading, spacing: 6) {
            // The title is printed under the card, so the placeholder art does not repeat it.
            Artwork(link: box.image, title: "", symbol: circle ? "person.fill" : (box.URLType == "9" ? "headphones" : "square.stack.3d.up.fill"))
                .frame(width: size, height: banner ? 150 : size)
                .clipShape(circle ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: Theme.corner)))
            if !box.title.isEmpty {
                Text(box.title)
                    .font(.vz(.subheadline, .medium))
                    .lineLimit(2)
                    .multilineTextAlignment(circle ? .center : .leading)
            }
            if !box.subtitle.isEmpty {
                // The writer a step stronger than the voice line under it.
                Text(box.subtitle).font(.vz(.caption, .medium)).foregroundStyle(.primary.opacity(0.75)).lineLimit(1)
            }
            if !circle && !banner {
                VoiceLine(urlType: box.URLType, link: box.URL, reserveSpace: true)
                    .padding(.top, -3)
            }
        }
        .frame(width: size, alignment: circle ? .center : .leading)
        .accessibilityElement(children: .combine)
    }
}

private struct BoxRow: View {
    let box: FeedBox

    var body: some View {
        HStack(spacing: 12) {
            Artwork(link: box.image, title: "", symbol: "headphones")
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 4) {
                Text(box.title).font(.vz(.body, .medium)).lineLimit(2)
                let meta = [box.subtitle, Format.length(seconds: (Double(box.duration) ?? 0) / 1000)].filter { !$0.isEmpty }.joined(separator: "، ")
                if !meta.isEmpty {
                    Text(meta).font(.vz(.caption)).foregroundStyle(Theme.secondaryText).lineLimit(1)
                }
                VoiceLine(urlType: box.URLType, link: box.URL)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").font(.vz(.caption, .bold)).foregroundStyle(Theme.secondaryText)
                .accessibilityHidden(true)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// iOS 26: content fades out under the floating tab bar instead of showing through it.
struct SoftBottomEdge: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26, *) {
            content.scrollEdgeEffectStyle(.soft, for: .bottom)
        } else {
            content
        }
    }
}

/// A "favourite" VoiceOver action, only where there is something to favourite.
private struct FavoriteAction: ViewModifier {
    let item: SavedItem?
    @EnvironmentObject private var library: Library
    func body(content: Content) -> some View {
        if let item {
            content.accessibilityAction(named: library.isFavorite(item) ? "حذف از علاقه‌مندی‌ها" : "افزودن به علاقه‌مندی‌ها") {
                library.toggleFavorite(item)
            }
        } else {
            content
        }
    }
}
