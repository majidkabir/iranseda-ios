import SwiftUI

private struct HomeData {
    var config: InitConfig
    var channels: [Channel]
}

/// First screen: continue listening, live radio, and the collections.
struct HomeView: View {
    @EnvironmentObject private var library: Library
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var openItem: SavedItem?
    @State private var openChannel: String?

    var body: some View {
        Loader(load: load) { data in
            let hubs = data.config.Base.filter { $0.UrlType == "base" && !$0.tabs.isEmpty }
            let national = data.channels.filter { $0.typeTitle == (data.channels.first?.typeTitle ?? "") }
            // Only things you can go on with: books and episodes you started and did not finish.
            let resumable = library.recents.filter { item in
                item.kind != .channel && (Player.progress(for: item) ?? 0) < 0.99
            }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 30) {
                    if !resumable.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "ادامه شنیدن")
                            shelf(Array(resumable.prefix(10))) { item in
                                SavedCard(item: item, size: sizeClass == .regular ? 176 : 136) { openItem = item }
                            }
                        }
                    }

                    if !national.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            SectionHeader(title: "رادیو زنده", more: "همه") { RadioView() }
                            ScrollView(.horizontal, showsIndicators: false) {
                                LazyHStack(alignment: .top, spacing: 16) {
                                    ForEach(national) { channel in
                                        StationBubble(channel: channel, size: sizeClass == .regular ? 92 : 72) { openChannel = channel.id }
                                    }
                                }
                                .padding(.horizontal, Theme.gutter)
                                .padding(.vertical, 2)
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 12) {
                        SectionHeader(title: "کتاب، پادکست و بیشتر")
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: sizeClass == .regular ? 220 : 150), spacing: 12)], spacing: 12) {
                            ForEach(hubs) { hub in
                                NavigationLink { HubView(hub: hub) } label: { HubTile(hub: hub) }
                                    .buttonStyle(.plain)
                            }
                        }
                        .padding(.horizontal, Theme.gutter)
                    }
                }
                .padding(.vertical, 12)
            }
            .background(Color(.systemGroupedBackground))
            .navigationDestination(item: $openItem) { SavedItemDestination(item: $0) }
            .navigationDestination(item: $openChannel) { id in
                if let channel = data.channels.first(where: { $0.id == id }) { ChannelView(channel: channel) }
            }
        }
        .navigationTitle("خانه")
    }

    private func load() async throws -> HomeData {
        async let config = API.get(InitConfig.self, API.initPath)
        async let radio = try? API.get(RadioList.self, API.radioPath)
        let loadedConfig = try await config
        let loadedRadio = await radio
        return HomeData(config: loadedConfig, channels: loadedRadio?.channels ?? [])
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

/// A book you started: one tap goes on where you stopped; long-press opens its page.
struct SavedCard: View {
    let item: SavedItem
    var size: CGFloat = 136
    let openPage: () -> Void
    @EnvironmentObject private var nav: AppNav
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library

    var body: some View {
        let done = Player.progress(for: item)
        let on = player.isOn(item)
        AsyncButton {
            if item.kind == .home { openPage(); return }
            if on { player.toggle() } else { try await Playback.play(saved: item) }
            nav.showPlayer = true
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                // No title on the tile itself: it is printed right below, and the play bar sits on the tile.
                Artwork(link: item.image, title: "", symbol: item.kind == .home ? "square.stack.fill" : "headphones")
                    .frame(width: size, height: size)
                    .overlay(alignment: .bottom) {
                        ZStack(alignment: .bottom) {
                            LinearGradient(colors: [.clear, .black.opacity(0.45)], startPoint: .center, endPoint: .bottom)
                            HStack(spacing: 8) {
                                Image(systemName: on && player.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.black)
                                    .frame(width: 26, height: 26)
                                    .background(.white, in: Circle())
                                if let done {
                                    ProgressLine(value: done).frame(height: 4)
                                        .environment(\.colorScheme, .dark)
                                }
                            }
                            .padding(10)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: Theme.corner))
                    .overlay(RoundedRectangle(cornerRadius: Theme.corner).strokeBorder(.black.opacity(0.06)))
                Text(item.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                Text(caption).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            .frame(width: size, alignment: .leading)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(action: openPage) { Label("رفتن به صفحه", systemImage: "arrow.up.forward.square") }
            let fav = library.isFavorite(item)
            Button { library.toggleFavorite(item) } label: {
                Label(fav ? "حذف از علاقه‌مندی‌ها" : "افزودن به علاقه‌مندی‌ها", systemImage: fav ? "heart.slash" : "heart")
            }
            Button(role: .destructive) { library.removeRecent(item) } label: {
                Label("حذف از ادامه شنیدن", systemImage: "minus.circle")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.title)
        .accessibilityValue(caption)
        .accessibilityHint("برای ادامه پخش بزنید")
    }

    private var caption: String {
        if let index = Player.resumeIndex(for: item) { return "ادامه از بخش " + Format.fa(index + 1) }
        if let done = Player.progress(for: item) { return Format.fa(Int(done * 100)) + "٪ شنیده‌شده" }
        return item.subtitle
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
        AsyncButton {
            if on { player.toggle() } else { try await Playback.playLive(channel) }
        } label: {
            VStack(spacing: 8) {
                Artwork(link: channel.logo, title: channel.title, symbol: "dot.radiowaves.left.and.right", fit: true)
                    .frame(width: size, height: size)
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(.black.opacity(0.08)))
                    .padding(4)
                    .overlay {
                        Circle().strokeBorder(on ? Color.accentColor : .clear, lineWidth: 3)
                    }
                    .overlay(alignment: .bottomTrailing) {
                        if on {
                            Image(systemName: player.isPlaying ? "waveform" : "pause.fill")
                                .font(.caption2.weight(.bold))
                                .symbolEffect(.variableColor.iterative, isActive: player.isPlaying)
                                .foregroundStyle(.white)
                                .frame(width: 26, height: 26)
                                .background(Color.accentColor, in: Circle())
                                .overlay(Circle().strokeBorder(Color(.systemGroupedBackground), lineWidth: 2))
                        }
                    }
                Text(channel.title.replacingOccurrences(of: "رادیو ", with: ""))
                    .font(.footnote.weight(.semibold))
                    .lineLimit(1)
            }
            .frame(width: size + 12)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(action: openPage) { Label("صفحه شبکه", systemImage: "info.circle") }
            let saved = RadioView.saved(channel)
            let fav = library.isFavorite(saved)
            Button { library.toggleFavorite(saved) } label: {
                Label(fav ? "حذف از علاقه‌مندی‌ها" : "افزودن به علاقه‌مندی‌ها", systemImage: fav ? "heart.slash" : "heart")
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(channel.title)
        .accessibilityValue(on ? (player.isPlaying ? "در حال پخش" : "متوقف") : "")
        .accessibilityHint(on ? "برای توقف بزنید" : "برای پخش زنده بزنید")
    }
}

private struct HubTile: View {
    let hub: Hub

    var body: some View {
        HStack(spacing: 12) {
            if let symbol = hub.symbol {
                Image(systemName: symbol)
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
                    .background(Theme.gradient(for: hub.title, symbol: symbol), in: RoundedRectangle(cornerRadius: 12))
            } else {
                // Collections the app has no symbol for (station sites and the like) show the service's own logo.
                Artwork(link: hub.LogoImage, title: hub.title, symbol: "square.stack.fill", fit: true)
                    .frame(width: 44, height: 44)
                    .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            Text(hub.title)
                .font(.body.weight(.semibold))
                .lineLimit(2)
                .minimumScaleFactor(0.85)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 68, alignment: .leading)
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
            } else {
                ContentUnavailableView("چیزی برای نمایش نیست", systemImage: "tray")
            }
        }
        .navigationTitle(hub.title)
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The service calls each collection's first tab "خانه", which would clash with the Home tab.
    private func label(_ tab: HubTab) -> String {
        tab.Title.trimmingCharacters(in: .whitespaces) == "خانه" ? "برگزیده" : tab.Title
    }

    private func tabRow(current: HubTab) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 8) {
                ForEach(tabs) { tab in
                    let on = tab.id == current.id
                    Button {
                        Haptics.tap()
                        selected = tab.id
                    } label: {
                        Text(label(tab))
                            .font(.subheadline.weight(on ? .semibold : .medium))
                            .padding(.horizontal, 16)
                            .padding(.vertical, 9)
                            .background(on ? Color.accentColor : Color(.secondarySystemFill), in: Capsule())
                            .foregroundStyle(on ? Color.white : Color.primary)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .padding(.horizontal, Theme.gutter)
        }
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
        Loader(load: { try await API.get(FeedPage.self, url) }) { page in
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
                            .buttonStyle(.bordered)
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
                    Text("پایان فهرست · " + Format.fa(only.boxes.count) + " مورد")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
            }
            .padding(.vertical, 12)
            .readableWidth(960)
        }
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

    var body: some View {
        NavigationLink {
            LinkDestination(urlType: box.URLType, url: box.URL, title: box.title)
        } label: {
            label()
        }
        .buttonStyle(.plain)
        .disabled(box.URL.isEmpty)
    }
}

private struct BoxCard: View {
    let box: FeedBox
    let circle: Bool
    var banner = false

    var body: some View {
        let size: CGFloat = banner ? 288 : (circle ? 96 : 132)
        VStack(alignment: circle ? .center : .leading, spacing: 6) {
            Artwork(link: box.image, title: box.title, symbol: circle ? "person.fill" : (box.URLType == "9" ? "headphones" : "square.stack.fill"))
                .frame(width: size, height: banner ? 150 : size)
                .clipShape(circle ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: Theme.corner)))
            if !box.title.isEmpty {
                Text(box.title)
                    .font(.subheadline.weight(.medium))
                    .lineLimit(2)
                    .multilineTextAlignment(circle ? .center : .leading)
            }
            if !box.subtitle.isEmpty {
                Text(box.subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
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
            Artwork(link: box.image, title: box.title, symbol: "headphones")
                .frame(width: 64, height: 64)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 4) {
                Text(box.title).font(.body.weight(.medium)).lineLimit(2)
                let meta = [box.subtitle, Format.duration(ms: box.duration)].filter { !$0.isEmpty }.joined(separator: " · ")
                if !meta.isEmpty {
                    Text(meta).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                VoiceLine(urlType: box.URLType, link: box.URL)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.forward").font(.caption.bold()).foregroundStyle(.tertiary)
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}
