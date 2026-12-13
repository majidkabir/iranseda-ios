import SwiftUI

// MARK: - Shared rows

/// Picture, title and a small second line: the row used in every list on the watch.
struct ItemRow: View {
    let image: String
    let title: String
    var subtitle: String = ""
    var symbol: String = "headphones"
    var round = false

    var body: some View {
        HStack(spacing: 10) {
            Artwork(link: image, title: title, symbol: symbol, fit: round)
                .frame(width: 40, height: 40)
                .clipShape(round ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 8)))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.vz(.footnote, .medium)).lineLimit(2)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.vz(.caption2)).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 2)
    }
}

/// Opens whatever a server link points at.
struct WatchLink: View {
    let urlType: String
    let url: String
    let title: String

    var body: some View {
        switch urlType {
        case "9": DetailScreen(url: url)
        case "7": SeriesScreen(url: url, title: title)
        default: FeedScreen(url: url, title: title)
        }
    }
}

/// Opens a favourite or recent item's own page.
struct SavedDestination: View {
    let item: SavedItem

    var body: some View {
        switch item.kind {
        case .channel: ChannelLoader(id: item.ref)
        case .home: SeriesScreen(url: item.url, title: item.title)
        case .detail, .play: DetailScreen(url: item.url)
        }
    }
}

/// Plays a recent item right away, with how far you got.
struct PlaySavedButton: View {
    let item: SavedItem
    @EnvironmentObject private var nav: WatchNav
    @EnvironmentObject private var player: Player

    var body: some View {
        AsyncButton {
            try await nav.play { try await Playback.play(saved: item) }
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    ItemRow(image: item.image, title: item.title, subtitle: item.subtitle,
                            symbol: item.artSymbol)
                    // A play cue: this row plays on tap, unlike rows that open a list.
                    let on = player.isOn(item)
                    Image(systemName: on ? "waveform" : "play.fill")
                        .font(.system(size: on ? 15 : 13, weight: .bold))
                        .waving(on && player.isPlaying)
                        .foregroundStyle(Theme.accentText)
                        .accessibilityHidden(true)
                }
                if let done = Player.progress(for: item), done > 0, done < 0.99 {
                    ProgressLine(value: done).frame(height: 3)
                }
            }
        }
    }
}

/// A heart button row for the end of a page.
struct FavoriteRow: View {
    let item: SavedItem
    @EnvironmentObject private var library: Library

    var body: some View {
        let on = library.isFavorite(item)
        Button {
            Haptics.tap()
            library.toggleFavorite(item)
        } label: {
            Label(on ? "حذف از علاقه‌مندی‌ها" : "افزودن به علاقه‌مندی‌ها", systemImage: on ? "heart.fill" : "heart")
                .foregroundStyle(on ? Color.pink : Color.primary)
        }
    }
}

// MARK: - Radio

struct StationsScreen: View {
    @EnvironmentObject private var library: Library
    @State private var pageFor: String?

    var body: some View {
        Loader(load: { try await API.get(RadioList.self, API.radioPath) }) { list in
            let favorites = list.channels.filter { library.isFavorite(Self.saved($0)) }
            List {
                if !favorites.isEmpty {
                    Section(header: WatchHeader(text: "شبکه‌های من")) {
                        ForEach(favorites) { channel in StationRow(channel: channel) { pageFor = channel.id } }
                    }
                }
                ForEach(grouped(list.channels), id: \.name) { group in
                    Section(header: WatchHeader(text: group.name)) {
                        ForEach(group.channels) { channel in StationRow(channel: channel) { pageFor = channel.id } }
                    }
                }
            }
            .navigationDestination(item: $pageFor) { id in
                if let channel = list.channels.first(where: { $0.id == id }) { ChannelScreen(channel: channel) }
            }
        }
        .navigationTitle("رادیو")
        .nowPlayingButton()
    }

    static func saved(_ channel: Channel) -> SavedItem {
        SavedItem(kind: .channel, url: API.radioPath, ref: channel.id, title: channel.title, subtitle: channel.typeTitle, image: channel.logo)
    }

    private func grouped(_ channels: [Channel]) -> [(name: String, channels: [Channel])] {
        var order: [String] = []
        var map: [String: [Channel]] = [:]
        for channel in channels {
            if map[channel.typeTitle] == nil { order.append(channel.typeTitle) }
            map[channel.typeTitle, default: []].append(channel)
        }
        return order.map { (name: $0, channels: map[$0] ?? []) }
    }
}

/// Tap plays the station live; swipe for its page or to keep it as a favourite.
struct StationRow: View {
    let channel: Channel
    let openPage: () -> Void
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var nav: WatchNav

    var body: some View {
        let on = player.isOn(channel: channel.id)
        let saved = StationsScreen.saved(channel)
        AsyncButton {
            if on { nav.showPlayer = true } else { try await nav.play { try await Playback.playLive(channel) } }
        } label: {
            HStack(spacing: 6) {
                ItemRow(image: channel.logo, title: channel.title, subtitle: Format.dropLiveTag(channel.name),
                        symbol: "dot.radiowaves.left.and.right", round: true)
                // A play cue says "tap plays"; it becomes the waveform once on air.
                Image(systemName: on ? "waveform" : "play.fill")
                    .font(.system(size: on ? 15 : 13, weight: .bold))
                    .waving(on && player.isPlaying)
                    .foregroundStyle(Theme.accentText)
                    .accessibilityLabel(on ? "در حال پخش" : "")
            }
        }
        .swipeActions(edge: .trailing) {
            Button { openPage() } label: { Label("صفحهٔ شبکه", systemImage: "info.circle") }
                .tint(Theme.accentFill)
            Button {
                Haptics.tap()
                library.toggleFavorite(saved)
            } label: {
                Label(library.isFavorite(saved) ? "برداشتن" : "علاقه‌مندی", systemImage: library.isFavorite(saved) ? "heart.slash" : "heart")
            }
            .tint(.red)
            .accessibilityLabel(library.isFavorite(saved) ? "حذف از علاقه‌مندی‌ها" : "افزودن به علاقه‌مندی‌ها")
        }
        .accessibilityHint(on ? "پخش‌کننده را باز می‌کند" : "پخش زنده را شروع می‌کند")
    }
}

/// Finds a station by id (favourites, history).
struct ChannelLoader: View {
    let id: String

    var body: some View {
        Loader(load: { try await API.get(RadioList.self, API.radioPath) }) { list in
            if let channel = list.channels.first(where: { $0.id == id }) {
                ChannelScreen(channel: channel)
            } else {
                ContentUnavailableView("این شبکه پیدا نشد", systemImage: "dot.radiowaves.left.and.right")
            }
        }
    }
}

/// One station: what is on air with a play button, then its schedule, programmes and archive.
struct ChannelScreen: View {
    let channel: Channel
    @EnvironmentObject private var nav: WatchNav
    @EnvironmentObject private var player: Player

    var body: some View {
        let tabs = channel.tabs.filter { !$0.feedAddress.isEmpty }
        List {
            if let live = channel.liveTab {
                Section {
                    Loader(load: { try await API.get(LiveInfo.self, live.feedAddress) }) { info in
                        VStack(alignment: .leading, spacing: 6) {
                            LiveBadge(compact: true)
                            Text(Format.dropLiveTag(info.name)).font(.vz(.headline)).lineLimit(3)
                            if !info.desc2.isEmpty {
                                Text(info.desc2).font(.vz(.caption2)).foregroundStyle(.secondary).lineLimit(2)
                            }
                        }
                    }
                    .padding(.vertical, 4)
                    .frame(minHeight: 44)
                    // Already on air: open the player instead of reconnecting the stream.
                    let on = player.isOn(channel: channel.id)
                    AsyncButton {
                        if on { nav.showPlayer = true } else { try await nav.play { try await Playback.playLive(channel) } }
                    } label: {
                        Label(on ? "در حال پخش" : "پخش زنده", systemImage: on ? "waveform" : "play.fill").font(.vz(.headline))
                    }
                    .listItemTint(Theme.accentFill)
                }
            }
            Section {
                ForEach(tabs.filter { $0.type != "1" }) { tab in
                    NavigationLink {
                        switch tab.type {
                        case "2": ScheduleScreen(url: tab.feedAddress, title: tab.title)
                        case "3": ProgramsScreen(url: tab.feedAddress, title: tab.title)
                        case "4": ArchiveScreen(url: tab.feedAddress, title: tab.title)
                        default: FeedScreen(url: tab.feedAddress, title: tab.title)
                        }
                    } label: {
                        Label(tab.title, systemImage: symbol(for: tab.type))
                    }
                }
                FavoriteRow(item: StationsScreen.saved(channel))
            }
        }
        .watchTitle(channel.title)
    }

    private func symbol(for type: String) -> String {
        switch type {
        case "2": return "calendar"
        case "3": return "mic.fill"
        case "4": return "clock.arrow.circlepath"
        default: return "list.bullet"
        }
    }
}

struct ScheduleScreen: View {
    let url: String
    let title: String
    @EnvironmentObject private var nav: WatchNav

    var body: some View {
        Loader(load: { try await API.get(Schedule.self, url) }) { schedule in
            if schedule.EPGRecords.isEmpty {
                ContentUnavailableView("جدول پخش خالی است", systemImage: "calendar")
            } else {
                List {
                    ForEach(Array(schedule.EPGRecords.enumerated()), id: \.offset) { _, record in
                        let live = record.status == "live"
                        AsyncButton {
                            try await nav.play { try await Playback.play(link: record.epgDesc) }
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(live ? "اکنون" : Format.time(epochMs: record.start))
                                    .font(.vz(.caption2, .semibold))
                                    .foregroundStyle(live ? Color.red : Color.secondary)
                                Text(record.programname).font(.vz(.footnote, live ? .semibold : .regular)).lineLimit(2)
                            }
                        }
                        .inactive(record.epgDesc.isEmpty)
                    }
                }
            }
        }
        .watchTitle(title)
    }
}

struct ProgramsScreen: View {
    let url: String
    let title: String

    var body: some View {
        Loader(load: { try await API.get(LossyList<ProgramItem>.self, url).wrappedValue }) { programs in
            if programs.isEmpty {
                ContentUnavailableView("برنامه‌ای پیدا نشد", systemImage: "mic")
            } else {
                List {
                    ForEach(Array(programs.enumerated()), id: \.offset) { _, program in
                        NavigationLink {
                            SeriesScreen(url: program.programHome, title: program.title)
                        } label: {
                            ItemRow(image: program.imageUrl, title: program.title, symbol: "mic.fill")
                        }
                        .inactive(program.programHome.isEmpty)
                    }
                }
            }
        }
        .watchTitle(title)
    }
}

struct ArchiveScreen: View {
    let url: String
    let title: String

    var body: some View {
        Loader(load: { try await API.get(TimeArchive.self, url) }) { archive in
            if archive.items.isEmpty {
                ContentUnavailableView("آرشیوی موجود نیست", systemImage: "clock")
            } else {
                List {
                    Section(archive.dateStr) {
                        ForEach(Array(archive.items.enumerated()), id: \.offset) { _, slot in
                            NavigationLink {
                                ArchivePartScreen(url: slot.TimeArchivePart, title: slot.timeStr)
                            } label: {
                                Text(slot.timeStr).font(.vz(.body))
                            }
                        }
                    }
                }
            }
        }
        .watchTitle(title)
    }
}

private struct ArchivePartScreen: View {
    let url: String
    let title: String
    @EnvironmentObject private var nav: WatchNav

    var body: some View {
        Loader(load: { try await API.get(TimeArchivePart.self, url) }) { part in
            List {
                if !part.PlayUrlByTime.isEmpty {
                    AsyncButton {
                        try await nav.play { try await Playback.play(link: part.PlayUrlByTime) }
                    } label: {
                        Label("پخش از ساعت " + Format.fa(part.timeStr), systemImage: "play.fill")
                    }
                    .listItemTint(Theme.accentFill)
                }
                ForEach(Array(part.programs.enumerated()), id: \.offset) { _, program in
                    AsyncButton {
                        try await nav.play { try await Playback.play(link: program.PlayUrl) }
                    } label: {
                        ItemRow(image: program.progCoverUrl, title: program.progName,
                                subtitle: Format.fa(program.progStart), symbol: "mic.fill")
                    }
                    .inactive(program.PlayUrl.isEmpty)
                }
            }
        }
        .watchTitle(title)
    }
}

// MARK: - Hubs and feeds

struct HubsScreen: View {
    var body: some View {
        Loader(load: { try await API.get(InitConfig.self, API.initPath) }) { config in
            List {
                ForEach(config.Base.filter { $0.isCollection }) { hub in
                    NavigationLink { HubScreen(hub: hub) } label: { HubRow(hub: hub) }
                }
            }
        }
        .navigationTitle("مجموعه‌ها")
        .nowPlayingButton()
        .nowPlayingButton()
    }
}

private struct HubRow: View {
    let hub: Hub

    var body: some View {
        // The same symbol and colour as the iPhone's tile for this collection.
        if let symbol = hub.symbol {
            HStack(spacing: 10) {
                Image(systemName: symbol)
                    .accessibilityHidden(true)
                    .font(.vz(.body, .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background(Theme.gradient(for: hub.title, symbol: symbol), in: RoundedRectangle(cornerRadius: 8))
                Text(hub.title).font(.vz(.footnote, .medium)).lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(.vertical, 2)
        } else {
            ItemRow(image: hub.LogoImage, title: hub.title, symbol: "square.stack.3d.up.fill")
        }
    }
}

/// Opens the first hub; only used for screenshots.
struct HubLoader: View {
    var body: some View {
        Loader(load: { try await API.get(InitConfig.self, API.initPath) }) { config in
            if let hub = config.Base.first(where: { $0.UrlType == "base" }) {
                HubScreen(hub: hub)
            }
        }
    }
}

/// A hub's tabs (home, new, categories…). With one tab, its feed opens directly.
struct HubScreen: View {
    let hub: Hub

    private var tabs: [HubTab] {
        let usable = hub.tabs.filter { !$0.FeedAddress.isEmpty }
        let enabled = usable.filter { $0.TabEnabled == "1" }
        return enabled.isEmpty ? usable : enabled
    }

    var body: some View {
        if tabs.count == 1, let only = tabs.first {
            FeedScreen(url: only.FeedAddress, title: hub.title)
        } else {
            List {
                ForEach(tabs) { tab in
                    NavigationLink { FeedScreen(url: tab.FeedAddress, title: tab.Title) } label: {
                        Label(tab.Title.trimmingCharacters(in: .whitespaces) == "خانه" ? "برگزیده" : tab.Title,
                              systemImage: Self.tabSymbol(tab.Title))
                    }
                }
            }
            .watchTitle(hub.title)
        }
    }
}

extension HubScreen {
    /// A symbol for a collection's tab, by its name.
    static func tabSymbol(_ title: String) -> String {
        if title.contains("خانه") { return "star" }
        if title.contains("تازه") || title.contains("جدید") { return "sparkles" }
        if title.contains("پربازدید") || title.contains("محبوب") || title.contains("برتر") { return "chart.bar" }
        if title.contains("دسته") { return "square.grid.2x2" }
        if title.contains("شنیدنی") { return "headphones" }
        if title.contains("نمایش") { return "theatermasks" }
        if title.contains("پادکست") { return "mic" }
        return "list.bullet"
    }
}

/// A server feed as a list: one section per shelf, with further pages on request.
struct FeedScreen: View {
    let url: String
    let title: String

    var body: some View {
        Loader(load: { try await API.get(FeedPage.self, url) }) { page in
            FeedList(url: url, first: page)
        }
        .watchTitle(title)
    }
}

private struct FeedList: View {
    let url: String
    @State private var containers: [FeedContainer]
    @State private var page = 1
    @State private var hasMore: Bool
    @State private var loading = false
    @State private var failed = false
    @State private var seen: Set<String>

    init(url: String, first: FeedPage) {
        self.url = url
        // Banners are pictures only; on a watch they are just noise.
        let shown = first.Containers.filter { !$0.boxes.isEmpty && !$0.isBanner }
        _containers = State(initialValue: shown)
        _hasMore = State(initialValue: first.hasMore && !shown.isEmpty)
        _seen = State(initialValue: Set(shown.flatMap { $0.boxes.map(\.URL) }))
    }

    var body: some View {
        if containers.isEmpty {
            ContentUnavailableView("چیزی برای نمایش نیست", systemImage: "tray")
        } else {
            List {
                ForEach(Array(containers.enumerated()), id: \.offset) { _, container in
                    Section {
                        ForEach(Array(container.boxes.enumerated()), id: \.offset) { _, box in
                            NavigationLink {
                                WatchLink(urlType: box.URLType, url: box.URL, title: box.title)
                            } label: {
                                ItemRow(image: box.image, title: box.title, subtitle: box.subtitle,
                                        round: container.isCircle == "1")
                            }
                            .inactive(box.URL.isEmpty)
                        }
                        if !container.MoreLink.isEmpty {
                            NavigationLink {
                                FeedScreen(url: container.MoreLink, title: container.Title)
                            } label: {
                                Text(container.MoreTitle.isEmpty ? "همه" : container.MoreTitle)
                                    .foregroundStyle(Color.accentColor)
                            }
                        }
                    } header: {
                        if !container.Title.isEmpty { Text(container.Title) }
                    }
                }
                if hasMore {
                    Button {
                        Task { await loadMore() }
                    } label: {
                        HStack {
                            Spacer()
                            if loading { ProgressView() } else { Text(failed ? "تلاش دوباره" : "بیشتر") }
                            Spacer()
                        }
                    }
                    .disabled(loading)
                }
            }
        }
    }

    private func loadMore() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        let next = page + 1
        let link = url + (url.contains("?") ? "&" : "?") + "pn=\(next)"
        guard let more = try? await API.get(FeedPage.self, link) else { failed = true; return }
        failed = false
        var added = false
        for var container in more.Containers where !container.isBanner {
            container.boxes = container.boxes.filter { !$0.URL.isEmpty && !seen.contains($0.URL) }
            guard !container.boxes.isEmpty else { continue }
            added = true
            seen.formUnion(container.boxes.map(\.URL))
            if let last = containers.indices.last, containers[last].Title == container.Title {
                containers[last].boxes += container.boxes
            } else {
                containers.append(container)
            }
        }
        if added { page = next } else { hasMore = false }
    }
}

// MARK: - Items

/// A book, episode or album: credits, play, the files (each can be downloaded for offline).
struct DetailScreen: View {
    let url: String
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var downloads: DownloadStore
    @EnvironmentObject private var nav: WatchNav

    var body: some View {
        Loader(load: { try await API.get(PlayerDetail.self, url) }) { detail in
            let saved = SavedItem(kind: .detail, url: url, title: detail.displayTitle, subtitle: detail.chTitle, image: detail.cover)
            List {
                Section {
                    Artwork(link: detail.cover, title: "", symbol: "headphones")
                        // Small enough that the play button is on the first screen.
                        .frame(width: 56, height: 56)
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                    // The name under the cover, whole (no bar title to run into the clock).
                    Text(detail.displayTitle)
                        .font(.vz(.headline))
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity)
                        .listRowBackground(Color.clear)
                        .accessibilityAddTraits(.isHeader)

                    // Play straight under the title.
                    let resumeAt = Player.resumeIndex(for: saved).flatMap { detail.items.indices.contains($0) ? $0 : nil }
                    let finished = (Player.progress(for: saved) ?? 0) >= 0.99
                    // Already playing this book: open the player instead of loading it again.
                    let on = player.isOn(saved)
                    Button {
                        if on { nav.showPlayer = true; return }
                        let start = detail.items.count > 1 && detail.items[0].name.contains("نمونه") ? 1 : 0
                        player.play(detail, at: finished ? start : (resumeAt ?? start), source: saved)
                        nav.showPlayer = true
                    } label: {
                        Label(on ? "در حال پخش" : (resumeAt != nil && !finished ? "ادامه" : "پخش"),
                              systemImage: on ? "waveform" : "play.fill")
                            .font(.vz(.headline))
                    }
                    .listItemTint(Theme.accentFill)
                    .inactive(detail.items.isEmpty)

                    ForEach(detail.creditPairs, id: \.self) { credit in
                        (Text(credit.role + ": ").foregroundStyle(.secondary) + Text(credit.names))
                            .font(.vz(.caption2))
                            .listRowBackground(Color.clear)
                    }
                }

                Section(Format.fa(detail.items.count) + " بخش") {
                    ForEach(Array(detail.items.enumerated()), id: \.offset) { index, track in
                        WatchTrackRow(detail: detail, index: index, track: track, source: saved)
                    }
                }

                Section {
                    FavoriteRow(item: saved)
                    let left = detail.items.filter { downloads.canDownload($0) && !downloads.isDownloaded($0) }
                    if !left.isEmpty {
                        Button {
                            Haptics.tap()
                            downloads.downloadAll(of: detail, source: saved)
                        } label: {
                            Label("دانلود همه", systemImage: "arrow.down.circle")
                        }
                    }
                }

                if !detail.related.isEmpty {
                    Section(header: WatchHeader(text: "مرتبط")) {
                        ForEach(Array(detail.related.enumerated()), id: \.offset) { _, item in
                            NavigationLink {
                                WatchLink(urlType: item.urlType.isEmpty ? "9" : item.urlType, url: item.URL, title: item.title)
                            } label: {
                                ItemRow(image: item.image, title: item.title)
                            }
                        }
                    }
                }
            }
            // No bar title: the name is right under the cover, whole.
            .navigationTitle("")
            .nowPlayingButton()
            // The book's colour behind the page, as system apps tint their detail screens.
            .containerBackground(Theme.tint(for: detail.displayTitle, symbol: "headphones").gradient, for: .navigation)
        }
    }
}

/// One file: tap plays; swipe to download. Shows what is left of a started file.
private struct WatchTrackRow: View {
    let detail: PlayerDetail
    let index: Int
    let track: Track
    let source: SavedItem
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var downloads: DownloadStore
    @EnvironmentObject private var nav: WatchNav

    private var isCurrent: Bool {
        player.album?.itemid == detail.itemid && player.index == index && !detail.itemid.isEmpty
    }

    var body: some View {
        Button {
            Haptics.tap()
            if !isCurrent { player.play(detail, at: index, source: source) }
            nav.showPlayer = true
        } label: {
            HStack(spacing: 8) {
                Image(systemName: isCurrent && player.isPlaying ? "waveform" : "play.fill")
                    .font(.vz(.caption))
                    .accessibilityHidden(true)
                    .waving(isCurrent && player.isPlaying)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 18)
                VStack(alignment: .leading, spacing: 1) {
                    Text(track.name.isEmpty ? detail.displayTitle : track.name)
                        .font(.vz(.footnote, isCurrent ? .semibold : .regular))
                        .lineLimit(2)
                    Text(meta).font(.vz(.caption2)).foregroundStyle(.secondary)
                }
                Spacer(minLength: 0)
                status
            }
        }
        .swipeActions(edge: .trailing) {
            if downloads.fraction(for: track) != nil {
                Button(role: .destructive) { downloads.cancel(track) } label: { Label("لغو دانلود", systemImage: "stop.circle") }
            }
            if downloads.canDownload(track) && !downloads.isDownloaded(track) && downloads.fraction(for: track) == nil {
                Button {
                    Haptics.tap()
                    downloads.download(track, from: detail, source: source)
                } label: {
                    Label("دانلود", systemImage: "arrow.down.circle")
                }
                .tint(.green)
            }
        }
    }

    private var meta: String {
        let total = (Double(track.duration) ?? 0) / 1000
        if !isCurrent, total > 0, let heard = player.resumePosition(for: track), heard > 5 {
            return Format.length(seconds: max(total - heard, 0)) + " مانده"
        }
        return Format.length(seconds: (Double(track.duration) ?? 0) / 1000)
    }

    @ViewBuilder private var status: some View {
        if downloads.isDownloaded(track) {
            Image(systemName: "checkmark.circle.fill").font(.vz(.caption)).foregroundStyle(.green)
                .accessibilityLabel("دانلودشده")
        } else if let fraction = downloads.fraction(for: track) {
            ProgressView(value: fraction)
                .progressViewStyle(.circular)
                .frame(width: 18, height: 18)
                .accessibilityLabel("در حال دانلود")
                .accessibilityValue(Format.fa(Int(fraction * 100)) + " درصد")
        }
    }
}

/// A series or radio programme: its sections (episodes, on air, lists).
struct SeriesScreen: View {
    let url: String
    let title: String

    var body: some View {
        Loader(load: { try await API.get(HomeInfo.self, url) }) { info in
            let name = info.title.isEmpty ? title : info.title
            let tabs = info.tabs.filter { !$0.feedAddress.isEmpty && ["7", "1", "6"].contains($0.type) }
            List {
                Section {
                    VStack(spacing: 6) {
                        Artwork(link: info.imageurl, title: name, symbol: "square.stack.3d.up.fill")
                            .frame(width: 84, height: 84)
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        Text(name).font(.vz(.headline)).multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                        if !info.radioName.isEmpty {
                            Text(info.radioName).font(.vz(.caption2)).foregroundStyle(.secondary)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    // The series' one main action, as on iPhone: go on with a started episode, else the newest.
                    if let episodes = tabs.first(where: { $0.type == "1" }) ?? tabs.first(where: { $0.type == "6" }) {
                        WatchSeriesPlay(tab: episodes, seriesName: name)
                    }
                }
                Section {
                    ForEach(tabs) { tab in
                        NavigationLink {
                            switch tab.type {
                            case "1": EpisodesScreen(url: tab.feedAddress, title: tab.title)
                            case "7": OnAirScreen(url: tab.feedAddress, title: tab.title)
                            default: FeedScreen(url: tab.feedAddress, title: tab.title)
                            }
                        } label: {
                            Label(tab.title, systemImage: tab.type == "7" ? "dot.radiowaves.left.and.right" : (tab.type == "1" ? "clock.arrow.circlepath" : "list.bullet"))
                        }
                    }
                    FavoriteRow(item: SavedItem(kind: .home, url: url, title: name, subtitle: info.radioName, image: info.imageurl))
                }
            }
            .navigationTitle("")
            .nowPlayingButton()
        }
    }
}

/// A programme on air now (a series' "live" tab).
private struct OnAirScreen: View {
    let url: String
    let title: String
    @EnvironmentObject private var nav: WatchNav

    var body: some View {
        Loader(load: { try await API.get(LiveInfo.self, url) }) { info in
            List {
                VStack(alignment: .leading, spacing: 4) {
                    Text(Format.dropLiveTag(info.name)).font(.vz(.headline))
                    if !info.desc2.isEmpty { Text(info.desc2).font(.vz(.caption2)).foregroundStyle(.secondary) }
                }
                AsyncButton {
                    try await nav.play { try await Playback.play(link: info.PlayURL) }
                } label: {
                    Label("پخش زنده", systemImage: "play.fill")
                }
                .listItemTint(Theme.accentFill)
                .inactive(info.PlayURL.isEmpty)
            }
        }
        .watchTitle(title)
    }
}

struct EpisodesScreen: View {
    let url: String
    let title: String
    @EnvironmentObject private var nav: WatchNav

    var body: some View {
        Loader(load: { try await API.get(ProgramEpisodes.self, url) }) { list in
            if list.episodes.isEmpty {
                ContentUnavailableView("قسمتی پیدا نشد", systemImage: "clock.arrow.circlepath")
            } else {
                List {
                    ForEach(Array(list.episodes.enumerated()), id: \.offset) { _, episode in
                        AsyncButton {
                            try await nav.play { try await Playback.play(link: episode.PlayURL) }
                        } label: {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(episode.title).font(.vz(.footnote, .medium))
                                let seconds = Double(episode.duration) ?? 0
                                if seconds > 0 {
                                    Text(Format.length(seconds: seconds)).font(.vz(.caption2)).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
        }
        .watchTitle(title)
    }
}

// MARK: - Search

struct SearchScreen: View {
    @StateObject private var model = SearchModel()
    @State private var query: String
    @State private var stationPage: String?

    init(initialQuery: String = "") {
        _query = State(initialValue: initialQuery)
    }

    var body: some View {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let stations = model.matchingChannels(trimmed)
        let found = model.hubs.filter { !$0.boxes.isEmpty }
        List {
            // The query in the app's own Persian face, right to left, with the magnifier on the
            // reading side; tapping it opens the system's dictation and Scribble input.
            TextFieldLink(prompt: Text("کتاب، راوی، شبکه")) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    Text(query.isEmpty ? "جست‌وجو" : query)
                        .font(.vz(.body))
                        .foregroundStyle(query.isEmpty ? .secondary : .primary)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                }
            } onSubmit: { query = $0 }
            .accessibilityLabel(query.isEmpty ? "جست‌وجو" : "جست‌وجو: " + query)
            if trimmed.count < 2 {
                Text("نام کتاب، راوی، برنامه یا شبکه را بگویید یا بنویسید.")
                    .font(.vz(.footnote))
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
            if !stations.isEmpty {
                Section(header: WatchHeader(text: "شبکه‌ها")) {
                    // A station plays on tap here too, as in Radio; swipe for its page.
                    ForEach(stations) { channel in StationRow(channel: channel) { stationPage = channel.id } }
                }
            }
            ForEach(found) { hub in
                Section(header: WatchHeader(text: hub.title)) {
                    ForEach(Array(hub.boxes.prefix(8).enumerated()), id: \.offset) { _, box in
                        NavigationLink {
                            WatchLink(urlType: box.URLType, url: box.URL, title: box.title)
                        } label: {
                            ItemRow(image: box.image, title: box.title, subtitle: box.subtitle)
                        }
                    }
                    if hub.boxes.count > 8 || hub.hasMore {
                        NavigationLink {
                            FeedScreen(url: hub.link, title: hub.title)
                        } label: {
                            Text("همهٔ نتایج").foregroundStyle(Color.accentColor)
                        }
                    }
                }
            }
            if model.isSearching {
                HStack(spacing: 6) {
                    ProgressView().frame(width: 20, height: 20)
                    Text(model.hubs.first(where: \.isLoading).map { "در \($0.title)…" } ?? "در حال جست‌وجو…")
                        .font(.vz(.caption2))
                        .foregroundStyle(.secondary)
                }
                .listRowBackground(Color.clear)
            } else if trimmed.count >= 2, model.searched == trimmed, found.isEmpty, stations.isEmpty {
                ContentUnavailableView("نتیجه‌ای برای «" + trimmed + "» پیدا نشد", systemImage: "magnifyingglass")
            }
        }
        // The system search field: dictation and Scribble, drawn as one clean field.
        .navigationDestination(item: $stationPage) { id in
            if let channel = stations.first(where: { $0.id == id }) { ChannelScreen(channel: channel) }
        }
        .navigationTitle("جست‌وجو")
        .nowPlayingButton()
        .task { await model.prepare() }
        .task(id: query) {
            try? await Task.sleep(nanoseconds: 600_000_000)
            if !Task.isCancelled { model.search(query) }
        }
    }
}

// MARK: - Library

struct SavedScreen: View {
    enum Part { case favorites, recents }
    let part: Part
    @EnvironmentObject private var library: Library

    var body: some View {
        let items = part == .favorites ? library.favorites : library.recents
        Group {
            if items.isEmpty {
                ContentUnavailableView(part == .favorites ? "هنوز چیزی اضافه نکرده‌اید" : "هنوز چیزی نشنیده‌اید",
                                       systemImage: part == .favorites ? "heart" : "clock")
            } else {
                List {
                    if part == .favorites {
                        // Stations play on tap, as on Home and on iPhone; books and series open their page.
                        ForEach(items) { item in
                            if item.kind == .channel {
                                PlaySavedButton(item: item)
                            } else {
                                NavigationLink { SavedDestination(item: item) } label: {
                                    ItemRow(image: item.image, title: item.title, subtitle: item.subtitle,
                                            symbol: item.artSymbol)
                                }
                            }
                        }
                        .onDelete { library.removeFavorites(at: $0) }
                    } else {
                        ForEach(items) { item in
                            if item.kind == .home {
                                NavigationLink { SavedDestination(item: item) } label: {
                                    ItemRow(image: item.image, title: item.title, subtitle: item.subtitle, symbol: "square.stack.3d.up.fill")
                                }
                            } else {
                                PlaySavedButton(item: item)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle(part == .favorites ? "علاقه‌مندی‌ها" : "تاریخچه")
        .nowPlayingButton()
    }
}

struct DownloadsScreen: View {
    @EnvironmentObject private var downloads: DownloadStore
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var nav: WatchNav

    var body: some View {
        Group {
            if downloads.items.isEmpty {
                ContentUnavailableView("دانلودی ندارید", systemImage: "arrow.down.circle",
                                       description: Text("در صفحهٔ هر کتاب، بخش را به راست بکشید و «دانلود» را بزنید."))
            } else {
                List {
                    // One section per book, its files in book order, each with a play cue.
                    let order = downloads.items.map(\.album).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
                    ForEach(order, id: \.self) { album in
                        Section(header: WatchHeader(text: album)) {
                            ForEach(sorted(album)) { item in
                                let on = player.track.map { DownloadStore.key(for: $0) == item.id } ?? false
                                Button { play(item) } label: {
                                    HStack(spacing: 6) {
                                        ItemRow(image: item.image, title: item.title,
                                                subtitle: Format.length(seconds: (Double(item.durationMs) ?? 0) / 1000),
                                                symbol: item.source?.artSymbol ?? "headphones")
                                        Image(systemName: on ? "waveform" : "play.fill")
                                            .font(.system(size: on ? 15 : 13, weight: .bold))
                                            .waving(on && player.isPlaying)
                                            .foregroundStyle(Theme.accentText)
                                            .accessibilityHidden(true)
                                    }
                                }
                            }
                            .onDelete { offsets in
                                for item in offsets.map({ sorted(album)[$0] }) { downloads.delete(item) }
                            }
                        }
                    }
                    Section {
                    } footer: {
                        Text(Format.fa(downloads.items.count) + " فایل، " + Format.bytes(downloads.totalBytes))
                    }
                }
            }
        }
        .navigationTitle("دانلودها")
        .nowPlayingButton()
    }

    private func sorted(_ album: String) -> [DownloadedItem] {
        downloads.items.filter { $0.album == album }.sorted { ($0.trackIndex ?? .max) < ($1.trackIndex ?? .max) }
    }

    /// Plays a saved file with the other files of the same album queued around it, keeping its
    /// book (history, its page, its place).
    private func play(_ item: DownloadedItem) {
        let album = sorted(item.album)
        let tracks: [[String: String]] = album.map {
            ["name": $0.title, "duration": $0.durationMs, "FileID": $0.id, "playUrl": downloads.fileURL(for: $0).absoluteString]
        }
        let json: [String: Any] = ["itemid": "download-" + item.album, "title": item.album, "chTitle": "دانلودها", "items": tracks]
        guard let data = try? JSONSerialization.data(withJSONObject: json),
              let detail = try? JSONDecoder().decode(PlayerDetail.self, from: data) else { return }
        player.play(detail, at: album.firstIndex { $0.id == item.id } ?? 0, source: item.source)
        nav.showPlayer = true
    }
}

struct WatchSettings: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var downloads: DownloadStore
    @AppStorage("watch.speaker") private var speaker = false
    @State private var confirmDelete = false

    var body: some View {
        List {
            Section {
                Toggle("بلندگوی ساعت", isOn: $speaker)
                    .onChange(of: speaker) { _, _ in
                        // Switch the route without losing your place: pause, reconfigure, carry on.
                        let wasPlaying = player.isPlaying
                        if wasPlaying { player.pause() }
                        player.configureWatchSession()
                        if wasPlaying { player.toggle() }
                    }
            } footer: {
                Text(speaker ? "پخش از بلندگوی ساعت ممکن است با خاموش شدن صفحه قطع شود؛ برای شنیدن طولانی، هدفون بهتر است."
                             : "اگر خاموش باشد، صدا به هدفون یا بلندگوی بلوتوث می‌رود.")
            }
            Section {
                Picker("سرعت پخش", selection: Binding(get: { player.rate }, set: { player.setRate($0) })) {
                    ForEach(Player.speeds, id: \.self) { speed in
                        Text(Format.fa(speed == 1 ? "1" : String(format: "%g", speed)).replacingOccurrences(of: ".", with: "٫") + "×").tag(speed)
                    }
                }
            }
            Section {
                LabeledContent("فضای دانلودها", value: Format.bytes(downloads.totalBytes))
                if !downloads.items.isEmpty {
                    Button("حذف همهٔ دانلودها", role: .destructive) { confirmDelete = true }
                }
            }
            Section {
                Text("برنامه‌ای غیررسمی برای شنیدن ایران‌صدا. علاقه‌مندی‌ها، تاریخچه و محل توقف پخش از راه iCloud با آیفون همگام می‌شوند؛ دانلودها فقط روی همین ساعت‌اند.")
                    .font(.vz(.caption2))
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
            }
        }
        .navigationTitle("تنظیمات")
        .nowPlayingButton()
        .confirmationDialog("همهٔ دانلودهای این ساعت حذف شوند؟", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("حذف همه", role: .destructive) { downloads.deleteAll() }
            Button("انصراف", role: .cancel) {}
        }
    }
}

private extension View {
    static func shortTitle(_ title: String) -> String {
        var out = ""
        for word in title.split(separator: " ") {
            let next = out.isEmpty ? String(word) : out + " " + word
            if next.count > 11 { break }
            out = next
        }
        return out.isEmpty ? String(title.prefix(10)) + "…" : out + "…"
    }
}

extension View {
    /// Titles from the service can be long; on the watch a long one runs into the clock.
    func watchTitle(_ title: String) -> some View {
        // A long one is cut at a word, never mid-word.
        navigationTitle(title.count <= 11 ? title : Self.shortTitle(title))
            .nowPlayingButton()
    }

    /// A way back to the player from any screen, as in Music and Podcasts on the watch.
    func nowPlayingButton() -> some View { modifier(NowPlayingButton()) }
}


/// A section title that sits back from the rows, as on iPhone.
struct WatchHeader: View {
    let text: String
    var body: some View {
        Text(text).font(.vz(.footnote)).foregroundStyle(.secondary)
    }
}

/// A small "now playing" button in the corner of every screen while something is loaded.
private struct NowPlayingButton: ViewModifier {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var nav: WatchNav

    func body(content: Content) -> some View {
        content.toolbar {
            if player.album != nil {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { nav.showPlayer = true } label: {
                        Image(systemName: "waveform")
                            .waving(player.isPlaying)
                    }
                    .accessibilityLabel((player.isPlaying ? "در حال پخش: " : "متوقف: ") + Format.dropLiveTag(player.title))
                }
            }
        }
    }
}

/// A series' main button on the watch: carry on with an episode you started, otherwise play the
/// newest (or the first) one.
private struct WatchSeriesPlay: View {
    let tab: LinkTab
    let seriesName: String
    @EnvironmentObject private var nav: WatchNav
    @EnvironmentObject private var player: Player
    @State private var items: [SavedItem] = []
    @State private var loaded = false

    var body: some View {
        Group {
            if !loaded {
                // In place from the start, so the rows below do not jump when the episodes arrive.
                Label { Text("پخش").font(.vz(.headline)) } icon: { ProgressView() }
                    .foregroundStyle(.secondary)
            } else if !items.isEmpty {
                let started = items.first { (Player.progress(for: $0) ?? 0) > 0.01 && (Player.progress(for: $0) ?? 0) < 0.99 }
                let target = started ?? items[0]
                let on = player.isOn(target)
                AsyncButton {
                    if on { nav.showPlayer = true } else { try await nav.play { try await Playback.play(saved: target) } }
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Label(on ? "در حال پخش" : (started != nil ? "ادامه" : (tab.type == "1" ? "تازه‌ترین قسمت" : "شروع شنیدن")),
                              systemImage: on ? "waveform" : "play.fill")
                            .font(.vz(.headline))
                        Text(target.title).font(.vz(.caption2)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
                    }
                }
                .listItemTint(Theme.accentFill)
                .accessibilityAddTraits(.startsMediaSession)
            }
        }
        .task {
            guard items.isEmpty else { return }
            if tab.type == "1", let list = try? await API.get(ProgramEpisodes.self, tab.feedAddress) {
                items = list.episodes.prefix(10).map { SavedItem(kind: .play, url: $0.PlayURL, title: $0.dateTitle, subtitle: seriesName, image: "") }
            } else if let page = try? await API.get(FeedPage.self, tab.feedAddress) {
                items = page.Containers.flatMap(\.boxes).prefix(10).compactMap(\.saved).filter { $0.kind != .home }
            }
            loaded = true
        }
    }
}
