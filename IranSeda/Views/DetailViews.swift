import SwiftUI

/// A playable item (audiobook, podcast episode, album, ...) with its parts.
struct DetailView: View {
    let url: String
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var downloads: DownloadStore
    @EnvironmentObject private var nav: AppNav
    @State private var expanded = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var titleShown = false

    var body: some View {
        Loader(load: {
            let detail = try await API.get(PlayerDetail.self, url)
            await CreditStore.shared.learn(detail, link: url)
            return detail
        }) { detail in
            let saved = SavedItem(kind: .detail, url: url, title: detail.displayTitle, subtitle: detail.chTitle, image: detail.cover)
            let downloadable = detail.items.filter { downloads.canDownload($0) && !downloads.isDownloaded($0) }
            let hero = HeroBlock(detail: detail, saved: saved, downloadable: downloadable, expanded: $expanded,
                                 actions: { actions(detail: detail, saved: saved, downloadable: downloadable) })
            let wide = sizeClass == .regular
            HStack(alignment: .top, spacing: 0) {
                if wide {
                    // iPad: the book on one side, its parts on the other, as in Apple Podcasts.
                    ScrollView { hero.padding(24) }
                        .frame(width: 400)
                        .background(Color(.systemGroupedBackground))
                }
            List {
                if !wide {
                    Section {
                        hero
                            .listRowBackground(Color.clear)
                            .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))
                    }
                }

                Section {
                    ForEach(Array(detail.items.enumerated()), id: \.offset) { index, track in
                        TrackRow(detail: detail, index: index, track: track, source: saved)
                    }
                } header: {
                    ListHeader(text: Format.fa(detail.items.count) + " بخش")
                }

                if !detail.related.isEmpty {
                    Section(header: ListHeader(text: "مرتبط")) {
                        ForEach(Array(detail.related.enumerated()), id: \.offset) { _, item in
                            NavigationLink {
                                LinkDestination(urlType: item.urlType.isEmpty ? "9" : item.urlType, url: item.URL, title: item.title)
                            } label: {
                                HStack(spacing: 12) {
                                    Artwork(link: item.image, title: "", symbol: "headphones")
                                        .frame(width: 48, height: 48)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                    Text(item.title).lineLimit(2)
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .modifier(SoftBottomEdge())
            .contentMargins(.top, 4, for: .scrollContent)
            .modifier(TitleOnScroll(shown: $titleShown, threshold: wide ? -1 : 300))
            }
            .navigationTitle(titleShown || wide ? detail.displayTitle : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { FavoriteButton(item: saved) }
            }
        }
        .alert("دانلود ناموفق بود", isPresented: Binding(get: { downloads.lastError != nil }, set: { if !$0 { downloads.lastError = nil } })) {
            Button("باشه", role: .cancel) {}
        } message: {
            Text(downloads.lastError ?? "")
        }
    }

    /// Play / resume / pause, plus "download all". Resuming starts at the part and second you stopped.
    @ViewBuilder private func actions(detail: PlayerDetail, saved: SavedItem, downloadable: [Track]) -> some View {
        let on = player.isOn(saved)
        let resumeAt = Player.resumeIndex(for: saved).flatMap { detail.items.indices.contains($0) ? $0 : nil }
        let finished = (Player.progress(for: saved) ?? 0) >= 0.99
        let start = Self.firstPart(of: detail)
        let row = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
        VStack(spacing: 8) {
            row {
                Button {
                    Haptics.tap()
                    if on {
                        player.toggle()
                    } else {
                        player.play(detail, at: finished ? start : (resumeAt ?? start), source: saved)
                    }
                } label: {
                    // The button names what a tap will do: pause while playing, otherwise resume or play.
                    let label = on ? (player.isPlaying ? "مکث" : "ادامه") : (resumeAt != nil && !finished ? "ادامه" : "پخش")
                    if on && player.isBuffering {
                        // Waiting for the stream: say so instead of a pause button that seems to do nothing.
                        Label { Text("در حال اتصال…") } icon: { ProgressView().tint(.white) }
                            .labelStyle(.titleAndIcon)
                            .frame(maxWidth: .infinity)
                    } else {
                        Label(label, systemImage: on && player.isPlaying ? "pause.fill" : "play.fill")
                            .labelStyle(.titleAndIcon)
                            .contentTransition(.symbolEffect(.replace))
                            .frame(maxWidth: .infinity)
                    }
                }
                .buttonStyle(ProminentButtonStyle())
                .accessibilityAddTraits(.startsMediaSession)
                .inactive(detail.items.isEmpty)
                .contextMenu {
                    Button { player.play(detail, at: start, source: saved) } label: {
                        Label("پخش از ابتدا", systemImage: "backward.end")
                    }
                }

                let running = detail.items.filter { downloads.fraction(for: $0) != nil }.count
                if running > 0 {
                    let done = detail.items.filter { downloads.isDownloaded($0) }.count
                    // A running batch can be stopped from here.
                    Button {
                        for track in detail.items where downloads.fraction(for: track) != nil { downloads.cancel(track) }
                    } label: {
                        Label("لغو دانلود (" + Format.fa(done + 1) + " از " + Format.fa(done + running) + ")", systemImage: "stop.circle")
                            .labelStyle(.titleAndIcon)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SoftButtonStyle())
                } else if !downloadable.isEmpty {
                    Button {
                        Haptics.tap()
                        downloads.downloadAll(of: detail, source: saved)
                    } label: {
                        Label(downloadable.count == detail.items.count ? "دانلود همه" : "دانلود " + Format.fa(downloadable.count) + " بخش",
                              systemImage: "arrow.down.circle")
                            .labelStyle(.titleAndIcon)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(SoftButtonStyle())
                    .accessibilityHint(Format.fa(downloadable.count) + " بخش برای شنیدن بدون اینترنت")
                }
            }
            if on, let track = player.track {
                // Playing: where you are, so the page still says it.
                Text("در حال پخش: «" + (track.name.isEmpty ? detail.displayTitle : track.name) + "»")
                    .font(.vz(.footnote))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(typeSize.isAccessibilitySize ? nil : 1)
                    .fixedSize(horizontal: false, vertical: true)
                    .layoutPriority(1)
            } else if let resumeAt, !finished, detail.items.indices.contains(resumeAt) {
                let track = detail.items[resumeAt]
                let resumeRow = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading, spacing: 4)) : AnyLayout(HStackLayout(spacing: 10))
                resumeRow {
                    Text("ادامه از «" + (track.name.isEmpty ? Format.fa(resumeAt + 1) : track.name) + "»" + remaining(track))
                        .font(.vz(.footnote))
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                    // Starting over, in plain sight rather than only in a long-press menu.
                    Button("از ابتدا") {
                        Haptics.tap()
                        player.play(detail, at: start, source: saved)
                    }
                    .font(.vz(.footnote, .semibold))
                    .buttonStyle(.borderless)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                    .accessibilityLabel("پخش از ابتدا")
                }
            }
        }
    }

    private func remaining(_ track: Track) -> String {
        let total = (Double(track.duration) ?? 0) / 1000
        guard total > 0, let heard = player.resumePosition(for: track) else { return "" }
        return "، " + Format.length(seconds: max(total - heard, 0)) + " مانده"
    }

    /// Where "play" starts: the first real part, skipping a sample clip at the top.
    static func firstPart(of detail: PlayerDetail) -> Int {
        if detail.items.count > 1, detail.items[0].name.contains("نمونه") { return 1 }
        return 0
    }
}

private struct TrackRow: View {
    let detail: PlayerDetail
    let index: Int
    let track: Track
    let source: SavedItem
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var downloads: DownloadStore

    private var isCurrent: Bool {
        player.album?.itemid == detail.itemid && player.index == index && !detail.itemid.isEmpty
    }

    var body: some View {
        let total = (Double(track.duration) ?? 0) / 1000
        let heard = isCurrent ? nil : player.resumePosition(for: track).flatMap { $0 > 5 ? $0 : nil }
        HStack(spacing: 12) {
            Button {
                Haptics.tap()
                if isCurrent { player.toggle() } else { player.play(detail, at: index, source: source) }
            } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(track.name.isEmpty ? detail.displayTitle : track.name)
                            .font(.vz(.body, isCurrent ? .semibold : .regular))
                            .foregroundStyle(isCurrent ? Color.accentColor : Color.primary)
                            .lineLimit(2)
                        if total > 0, let heard {
                            // Started earlier: what is left, with the thin bar every list uses.
                            Text(Format.length(seconds: max(total - heard, 0)) + " مانده")
                                .font(.vz(.caption))
                                .foregroundStyle(Theme.secondaryText)
                            RowProgress(value: heard / total)
                        } else {
                            Text(Format.length(seconds: (Double(track.duration) ?? 0) / 1000))
                                .font(.vz(.caption))
                                .foregroundStyle(Theme.secondaryText)
                        }
                    }
                    Spacer(minLength: 0)
                    // The play control on the trailing edge, as in every list of the app.
                    PlayGlyph(playing: player.isPlaying, active: isCurrent)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(track.name.isEmpty ? detail.displayTitle : track.name)
            .accessibilityValue(a11yValue(total: total, heard: heard))
            .accessibilityAddTraits(.startsMediaSession)

            downloadControl
        }
        .frame(minHeight: 48)
        .contextMenu {
            Button {
                if isCurrent { player.toggle() } else { player.play(detail, at: index, source: source) }
            } label: {
                Label(isCurrent && player.isPlaying ? "مکث" : "پخش", systemImage: isCurrent && player.isPlaying ? "pause" : "play")
            }
            if downloads.canDownload(track), !downloads.isDownloaded(track), downloads.fraction(for: track) == nil {
                Button { downloads.download(track, from: detail, source: source) } label: {
                    Label("دانلود این بخش", systemImage: "arrow.down.circle")
                }
            }
        }
    }

    private func a11yValue(total: Double, heard: Double?) -> String {
        if isCurrent { return player.isPlaying ? "در حال پخش" : "مکث‌شده" }
        if let heard, total > 0 { return Format.spoken(max(total - heard, 0)) + " مانده" }
        return total > 0 ? Format.spoken(total) : ""
    }

    @MainActor @ViewBuilder private var downloadControl: some View {
        if downloads.isDownloaded(track) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(Color.accentColor)
                .frame(width: 44, height: 44)
                .accessibilityLabel((track.name.isEmpty ? detail.displayTitle : track.name) + "، دانلودشده")
        } else if let fraction = downloads.fraction(for: track) {
            DownloadRing(fraction: fraction, title: (track.name.isEmpty ? detail.displayTitle : track.name)) { downloads.cancel(track) }
        } else if downloads.canDownload(track) {
            Button {
                Haptics.tap()
                downloads.download(track, from: detail, source: source)
            } label: {
                // Quiet grey, like the (i) buttons: the green disc beside it is the row's one action.
                Image(systemName: "arrow.down.circle").font(.vz(.title3)).foregroundStyle(Theme.secondaryText)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("دانلود " + (track.name.isEmpty ? detail.displayTitle : track.name))
        }
    }
}

/// Home of a serial (audiobook series) or a radio programme: a header, the newest episodes right
/// there, and links to everything else.
struct HomeInfoView: View {
    let url: String
    let title: String
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var titleShown = false
    /// An episode's own page, opened from its (i): pushed from the list, not from inside a row.
    @State private var episodePage: EpisodePage?

    var body: some View {
        Loader(load: { try await API.get(HomeInfo.self, url) }) { info in
            let name = info.title.isEmpty ? title : info.title
            // 7 = on air now, 1 = past episodes, 6 = a feed. Comments, contests and staff are not supported.
            let tabs = info.tabs.filter { !$0.feedAddress.isEmpty && ["7", "1", "6"].contains($0.type) }
            let episodesTab = tabs.first { $0.type == "1" } ?? tabs.first { $0.type == "6" && !Self.isAbout($0) }
            let saved = SavedItem(kind: .home, url: url, title: name, subtitle: info.radioName, image: info.imageurl)
            List {
                Section {
                    VStack(spacing: 12) {
                        // Same hero art as a book's page: one size, radius and shadow for every page header.
                        Artwork(link: info.imageurl, title: "", symbol: "square.stack.3d.up.fill")
                            // Smaller at the largest text sizes, so the play button stays in view.
                            .frame(width: typeSize.isAccessibilitySize ? 96 : 200, height: typeSize.isAccessibilitySize ? 96 : 200)
                            .clipShape(RoundedRectangle(cornerRadius: 20))
                            .shadow(color: .black.opacity(0.2), radius: 18, y: 10)
                        Text(name).font(.display(.title2)).multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                        if !info.radioName.isEmpty {
                            Text(info.radioName).font(.vz(.subheadline)).foregroundStyle(Theme.secondaryText)
                        }
                        if !info.abstract.isEmpty {
                            Text(info.abstract).font(.vz(.callout)).foregroundStyle(.primary.opacity(0.85))
                                .multilineTextAlignment(.center).lineLimit(4)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                }

                if let episodesTab {
                    LatestEpisodes(tab: episodesTab, seriesName: name) { episodePage = $0 }
                }

                let others = tabs.filter { $0.id != episodesTab?.id }
                if !others.isEmpty {
                    Section {
                        ForEach(others) { tab in
                            NavigationLink {
                                switch tab.type {
                                case "7": LiveTab(url: tab.feedAddress).navigationTitle(tab.title)
                                case "1": EpisodesView(url: tab.feedAddress, title: tab.title)
                                default: FeedScreen(url: tab.feedAddress, title: tab.title, asList: true)
                                }
                            } label: {
                                Label(tab.title, systemImage: Self.symbol(tab))
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .modifier(SoftBottomEdge())
            .readableWidth()
            .contentMargins(.top, 4, for: .scrollContent)
            .modifier(TitleOnScroll(shown: $titleShown, threshold: 240))
            .navigationDestination(item: $episodePage) { page in
                LinkDestination(urlType: page.urlType, url: page.url, title: page.title)
            }
            .navigationTitle(titleShown ? name : "")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { FavoriteButton(item: saved) }
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }

    static func isAbout(_ tab: LinkTab) -> Bool {
        ["مشخصات", "درباره", "معرفی"].contains { tab.title.contains($0) }
    }

    static func symbol(_ tab: LinkTab) -> String {
        if tab.type == "7" { return "dot.radiowaves.left.and.right" }
        if tab.type == "1" { return "clock.arrow.circlepath" }
        if isAbout(tab) { return "info.circle" }
        return "list.bullet"
    }
}

/// The first few episodes of a series, with a link to all of them.
/// An episode page to push from a series.
struct EpisodePage: Hashable, Identifiable {
    var urlType: String
    var url: String
    var title: String
    var id: String { url }
}

private struct LatestEpisodes: View {
    let tab: LinkTab
    let seriesName: String
    let openPage: (EpisodePage) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @EnvironmentObject private var nav: AppNav
    @EnvironmentObject private var player: Player
    private struct Row {
        var title: String
        var subtitle: String
        var urlType: String
        var link: String
        var play: Bool
        var image: String = ""
    }
    @State private var rows: [Row] = []
    @State private var total = 0
    @State private var more = false
    @State private var loaded = false

    var body: some View {
        if let first = rows.first, !first.link.isEmpty {
            // The series' one obvious action, right under its introduction: go on with an episode you
            // started, otherwise play the newest (or first) one.
            let started = rows.first { row in
                let item = SavedItem(kind: row.play ? .play : .detail, url: row.link, title: row.title, subtitle: seriesName, image: "")
                return (Player.progress(for: item) ?? 0) > 0 && (Player.progress(for: item) ?? 0) < 0.99
            }
            let target = started ?? first
            let targetItem = SavedItem(kind: target.play ? .play : .detail, url: target.link, title: target.title, subtitle: seriesName, image: "")
            // Already loaded in the player: the button pauses or resumes it instead of reloading.
            let on = player.isOn(targetItem)
            Section {
                AsyncButton {
                    if on { player.toggle() } else { try await Playback.play(saved: targetItem) }
                } label: {
                    // Says what it does; which episode is named in the line under it.
                    Label(on ? (player.isPlaying ? "مکث" : "ادامه") : (started != nil ? "ادامه" : (tab.type == "1" ? "پخش تازه‌ترین قسمت" : "شروع شنیدن")),
                          systemImage: on && player.isPlaying ? "pause.fill" : "play.fill")
                        .labelStyle(.titleAndIcon)
                        .contentTransition(.symbolEffect(.replace))
                        .lineLimit(1)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(ProminentButtonStyle())
                .accessibilityValue(target.title + (started != nil && !on ? "، " + Format.percent(Player.progress(for: targetItem) ?? 0) + " شنیده‌شده" : ""))
                .accessibilityAddTraits(.startsMediaSession)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                // The same wording as a book's page: "ادامه از «…»"، and how much is heard.
                Text((on ? "در حال پخش: «" : (started != nil ? "ادامه از «" : (tab.type == "1" ? "تازه‌ترین قسمت: «" : "نخستین قسمت: «"))) + target.title + "»"
                     + (started != nil && !on ? "، " + Format.percent(Player.progress(for: targetItem) ?? 0) + " شنیده‌شده" : ""))
                    .font(.vz(.footnote))
                    .foregroundStyle(Theme.secondaryText)
                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 2)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 0, trailing: 0))
                    .accessibilityHidden(true)
            }
            .listSectionSpacing(.compact)
        }
        Section {
            if !loaded {
                ProgressView().frame(maxWidth: .infinity, minHeight: 60)
            }
            ForEach(Array(rows.prefix(5).enumerated()), id: \.offset) { _, row in
                if row.play {
                    EpisodeRow(title: row.title, subtitle: row.subtitle, link: row.link)
                } else {
                    // An episode plays on tap, as every episode list does; its page is behind (i) and the menu.
                    let item = SavedItem(kind: .detail, url: row.link, title: row.title, subtitle: seriesName, image: row.image)
                    let done = Player.progress(for: item)
                    let playing = player.isOn(item)
                    let page = EpisodePage(urlType: row.urlType, url: row.link, title: row.title)
                    HStack(spacing: 12) {
                        AsyncButton {
                            if playing { player.toggle() } else { try await Playback.play(saved: item) }
                        } label: {
                            HStack(spacing: 12) {
                                Artwork(link: row.image, title: "", symbol: "headphones")
                                    .frame(width: 48, height: 48)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                VStack(alignment: .leading, spacing: 3) {
                                    // "قسمت ۱: فانوس دریایی" → a small "قسمت ۱" over the name, never broken at the colon.
                                    let parts = Format.splitTitle(row.title)
                                    if let number = parts.number {
                                        Text(number).font(.vz(.caption, .medium)).foregroundStyle(Theme.secondaryText)
                                    }
                                    Text(parts.name).font(.vz(.body, playing ? .semibold : .medium)).lineLimit(2)
                                        .foregroundStyle(playing ? Color.accentColor : Color.primary)
                                    if let done, done >= 0.99 {
                                        Label("شنیده‌شده", systemImage: "checkmark.circle.fill")
                                            .font(.vz(.caption)).foregroundStyle(Theme.secondaryText)
                                    } else if !row.subtitle.isEmpty {
                                        Text(row.subtitle).font(.vz(.caption)).foregroundStyle(Theme.secondaryText).lineLimit(1)
                                    }
                                    if let done, done > 0.01, done < 0.99 {
                                        RowProgress(value: done)
                                    }
                                }
                                Spacer(minLength: 0)
                                PlayGlyph(playing: player.isPlaying, active: playing)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(row.title)
                        .accessibilityValue(playing ? (player.isPlaying ? "در حال پخش" : "مکث‌شده")
                                            : (done.map { $0 >= 0.99 ? "شنیده‌شده" : Format.percent($0) + " شنیده‌شده" } ?? ""))
                        .accessibilityAddTraits(.startsMediaSession)
                        .accessibilityAction(named: "صفحهٔ قسمت") { openPage(page) }

                        Button { openPage(page) } label: {
                            Image(systemName: "info.circle")
                                .font(.title3)
                                .foregroundStyle(Theme.secondaryText)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("صفحهٔ " + row.title)
                    }
                    .frame(minHeight: 52)
                    .contextMenu {
                        Button { openPage(page) } label: { Label("صفحهٔ قسمت", systemImage: "info.circle") }
                    }
                }
            }
            if loaded && (rows.count > 5 || more) {
                NavigationLink {
                    if tab.type == "1" {
                        EpisodesView(url: tab.feedAddress, title: seriesName)
                    } else {
                        FeedScreen(url: tab.feedAddress, title: tab.title, asList: true)
                    }
                } label: {
                    Text("همهٔ " + tab.title + (total > 0 ? " (" + Format.fa(total) + ")" : ""))
                        .font(.vz(.body, .semibold))
                        .foregroundStyle(Color.accentColor)
                }
            }
        } header: {
            ListHeader(text: tab.title)
        }
        .task {
            guard !loaded else { return }
            if tab.type == "1", let list = try? await API.get(ProgramEpisodes.self, tab.feedAddress) {
                rows = list.episodes.map { Row(title: $0.dateTitle, subtitle: $0.timeAndLength, urlType: "9", link: $0.PlayURL, play: true) }
                total = list.episodes.count
            } else if let page = try? await API.get(FeedPage.self, tab.feedAddress) {
                let boxes = page.Containers.flatMap(\.boxes).filter { !$0.URL.isEmpty }
                rows = boxes.map { Row(title: $0.title, subtitle: $0.subtitle, urlType: $0.URLType, link: $0.URL, play: false, image: $0.image) }
                more = page.hasMore
                total = page.hasMore ? 0 : boxes.count
            }
            loaded = true
        }
    }
}

/// One past episode: tap plays it; shows when it is playing and how much is left.
private struct EpisodeRow: View {
    let title: String
    let subtitle: String
    let link: String
    /// Length in seconds, when the list knows it: shown as "۲ ساعت", or as what is left once started.
    var length: Double = 0
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var nav: AppNav

    var body: some View {
        let saved = SavedItem(kind: .play, url: link, title: title, subtitle: subtitle, image: "")
        let on = player.isOn(saved)
        let done = Player.progress(for: saved)
        AsyncButton {
            if on { player.toggle() } else { try await Playback.play(link: link, source: saved) }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.vz(.body, on ? .semibold : .medium))
                        .foregroundStyle(on ? Color.accentColor : Color.primary)
                        // Not heard yet: a small dot in the margin, as in Podcasts; titles keep one edge.
                        .overlay(alignment: .leading) {
                            if done == nil && !on {
                                Circle().fill(Color.accentColor).frame(width: 7, height: 7)
                                    .offset(x: -13)
                                    .accessibilityHidden(true)
                            }
                        }
                    let started = (done ?? 0) > 0 && (done ?? 0) < 0.99
                    let caption = started && length > 0
                        ? Format.length(seconds: length * (1 - (done ?? 0))) + " مانده"
                        : (subtitle.isEmpty && length > 0 ? Format.length(seconds: length) : subtitle)
                    if !caption.isEmpty {
                        Text(caption).font(.vz(.caption)).foregroundStyle(Theme.secondaryText).lineLimit(1)
                    }
                    if let done, started {
                        RowProgress(value: done)
                    }
                }
                Spacer(minLength: 0)
                if let done, done >= 0.99 {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentColor)
                        .accessibilityHidden(true)
                }
                PlayGlyph(playing: player.isPlaying, active: on)
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .inactive(link.isEmpty)
        .accessibilityValue(on ? (player.isPlaying ? "در حال پخش" : "مکث‌شده")
                            : (done.map { $0 >= 0.99 ? "شنیده‌شده" : ($0 > 0 ? Format.percent($0) + " شنیده‌شده" : "") } ?? "شنیده‌نشده"))
        .accessibilityAddTraits(.startsMediaSession)
        .contextMenu {
            Button {
                Task { if on { player.toggle() } else { try? await Playback.play(link: link, source: saved) } }
            } label: {
                Label(on && player.isPlaying ? "مکث" : "پخش", systemImage: on && player.isPlaying ? "pause" : "play")
            }
        }
    }
}

/// Past episodes of a radio programme; tapping one plays it.
struct EpisodesView: View {
    let url: String
    let title: String

    var body: some View {
        Loader(load: { try await API.get(ProgramEpisodes.self, url) }) { list in
            if list.episodes.isEmpty {
                ContentUnavailableView("قسمتی پیدا نشد", systemImage: "clock.arrow.circlepath")
            } else {
                // A line every episode shares ("خبر، موسیقی و ترافیک") is said once, above the list.
                let shared = Set(list.episodes.map { $0.description1.trimmingCharacters(in: .whitespaces) })
                let common = shared.count == 1 ? (shared.first ?? "") : ""
                let times = Set(list.episodes.map(\.timeAndLength))
                let commonTime = times.count == 1 && list.episodes.count > 1 ? (times.first ?? "") : ""
                List {
                    Section {
                        ForEach(Array(list.episodes.enumerated()), id: \.offset) { _, episode in
                            let extra = common.isEmpty ? episode.description1.trimmingCharacters(in: .whitespaces) : ""
                            EpisodeRow(title: episode.dateTitle,
                                       subtitle: [commonTime.isEmpty ? episode.timeAndLength : "", extra].filter { !$0.isEmpty }.joined(separator: "، "),
                                       link: episode.PlayURL,
                                       length: Double(episode.duration) ?? 0)
                        }
                    } header: {
                        // "پخش ساعت ۲۲:۰۰ به مدت ۲ ساعت" rather than two bare times in a row.
                        // No-break spaces keep "ساعت ۲۲:۰۰" and "به مدت ۲ ساعت" whole when the line wraps.
                        let when = commonTime.isEmpty ? "" : ("پخش ساعت " + commonTime.replacingOccurrences(of: "، ", with: " به مدت "))
                            .replacingOccurrences(of: "ساعت ", with: "ساعت\u{00A0}")
                            .replacingOccurrences(of: "به مدت ", with: "به\u{00A0}مدت\u{00A0}")
                        let head = [common, when].filter { !$0.isEmpty }.joined(separator: "؛ ")
                        if !head.isEmpty { ListHeader(text: head) }
                    } footer: {
                        Text(Format.fa(list.episodes.count) + " قسمت")
                            .font(.vz(.footnote))
                            .foregroundStyle(Theme.secondaryText)
                    }
                }
                .listStyle(.insetGrouped)
            .modifier(SoftBottomEdge())
                .readableWidth()
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// The book's picture, title, people, actions and description.
private struct HeroBlock<Actions: View>: View {
    let detail: PlayerDetail
    let saved: SavedItem
    let downloadable: [Track]
    @Binding var expanded: Bool
    @ViewBuilder let actions: () -> Actions
    @Environment(\.horizontalSizeClass) private var sizeClass
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var fullHeight: CGFloat = 0
    @State private var shownHeight: CGFloat = 0

    var body: some View {
        VStack(spacing: 16) {
            Artwork(link: detail.cover, title: "", symbol: "headphones")
                // Smaller at the largest text sizes, so the play button stays on the first screen.
                .frame(width: typeSize.isAccessibilitySize ? 96 : (sizeClass == .regular ? 300 : 200),
                       height: typeSize.isAccessibilitySize ? 96 : (sizeClass == .regular ? 300 : 200))
                .clipShape(RoundedRectangle(cornerRadius: 20))
                .shadow(color: .black.opacity(0.2), radius: 18, y: 10)
            VStack(spacing: 6) {
                Text(detail.displayTitle).font(.display(.title2)).multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                // Writer, narrator, translator: the role small and grey, the name clear.
                ForEach(detail.creditPairs, id: \.self) { credit in
                    (Text(credit.role + ": ").foregroundStyle(Theme.secondaryText) + Text(credit.names).foregroundStyle(.primary).font(.vz(.subheadline, .medium)))
                        .font(.vz(.subheadline))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            actions()
            let full = [detail.abstract, detail.desc].filter { !$0.isEmpty }.joined(separator: "\n\n")
            // Collapsed, paragraphs run on so three lines say more; expanded, they get their breaks back.
            let about = expanded ? full : full.replacingOccurrences(of: "\n\n", with: " ").replacingOccurrences(of: "\n", with: " ")
            if !about.isEmpty {
                VStack(alignment: .leading, spacing: 0) {
                    Text(about)
                        .font(.vz(.callout))
                        .foregroundStyle(.primary.opacity(0.85))
                        .lineSpacing(3)
                        .lineLimit(expanded ? nil : 3)
                        // "More" only when the text is actually cut.
                        .background {
                            Text(about).font(.vz(.callout)).lineSpacing(3)
                                .fixedSize(horizontal: false, vertical: true)
                                .hidden()
                                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { fullHeight = $0 }
                        }
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { shownHeight = $0 }
                    if expanded || fullHeight > shownHeight + 2 {
                        Button(expanded ? "کمتر" : "بیشتر") { withAnimation(.snappy) { expanded.toggle() } }
                            .font(.vz(.subheadline, .semibold))
                            .buttonStyle(.borderless)
                            // Sits right under the text; the 44 pt target reaches into the space around it.
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                            .padding(.vertical, -10)
                            .accessibilityHint(expanded ? "توضیحات کوتاه می‌شود" : "همهٔ توضیحات نشان داده می‌شود")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// Shows the navigation title only once the page's own big title has scrolled away.
struct TitleOnScroll: ViewModifier {
    @Binding var shown: Bool
    let threshold: CGFloat
    func body(content: Content) -> some View {
        if #available(iOS 18, *), threshold > 0 {
            content.onScrollGeometryChange(for: Bool.self) { geo in
                geo.contentOffset.y + geo.contentInsets.top > threshold
            } action: { _, now in
                withAnimation(.easeInOut(duration: 0.2)) { shown = now }
            }
        } else {
            content.onAppear { shown = true }
        }
    }
}
