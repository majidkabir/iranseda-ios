import SwiftUI

/// All radio stations, grouped as the server groups them, with a search filter.
struct RadioView: View {
    @EnvironmentObject private var library: Library
    @State private var query = ""
    @State private var pageFor: String?

    var body: some View {
        Loader(load: { try await API.get(RadioList.self, API.radioPath) }) { list in
            let needle = query.trimmingCharacters(in: .whitespaces)
            let shown = needle.isEmpty ? list.channels : list.channels.filter { $0.title.contains(needle) || $0.name.contains(needle) }
            let favorites = shown.filter { library.isFavorite(Self.saved($0)) }
            List {
                if !favorites.isEmpty {
                    Section("شبکه‌های من") {
                        ForEach(favorites) { channel in StationRow(channel: channel) { pageFor = channel.id } }
                    }
                }
                // A favourite is listed once, under "my stations".
                ForEach(grouped(shown.filter { !library.isFavorite(Self.saved($0)) }), id: \.name) { group in
                    Section(group.name) {
                        ForEach(group.channels) { channel in StationRow(channel: channel) { pageFor = channel.id } }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .readableWidth()
            .overlay {
                if shown.isEmpty { NoResults(text: needle) }
            }
            .navigationDestination(item: $pageFor) { id in
                if let channel = list.channels.first(where: { $0.id == id }) { ChannelView(channel: channel) }
            }
        }
        .searchable(text: $query, prompt: "جست‌وجوی شبکه")
        .navigationTitle("رادیو")
        .toolbarTitleDisplayMode(.inlineLarge)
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

/// Tap plays the station live (or stops it when it is on); the (i) button opens its page.
/// The same row is used in Radio and in Search.
struct StationRow: View {
    let channel: Channel
    let openPage: () -> Void
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library

    var body: some View {
        let on = player.isOn(channel: channel.id)
        HStack(spacing: 12) {
            AsyncButton {
                if on { player.toggle() } else { try await Playback.playLive(channel) }
            } label: {
                HStack(spacing: 12) {
                    Artwork(link: channel.logo, title: "", symbol: "dot.radiowaves.left.and.right", fit: true)
                        .frame(width: 48, height: 48)
                        .clipShape(Circle())
                        .overlay(Circle().strokeBorder(.black.opacity(0.08)))
                        .overlay(alignment: .bottomTrailing) {
                            if on {
                                Image(systemName: player.isPlaying ? "waveform" : "play.fill")
                                    .font(.system(size: 10, weight: .bold))
                                    .waving(player.isPlaying)
                                    .foregroundStyle(.white)
                                    .frame(width: 22, height: 22)
                                    .background(Color.accentColor, in: Circle())
                                    .offset(x: 5, y: 5)
                            }
                        }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(channel.title)
                            .font(.body.weight(.semibold))
                            .foregroundStyle(on ? Color.accentColor : Color.primary)
                        if !channel.name.isEmpty {
                            Text(Format.dropLiveTag(channel.name)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(channel.title)
            .accessibilityValue(on ? (player.isPlaying ? "در حال پخش" : "متوقف") : Format.dropLiveTag(channel.name))
            .accessibilityHint(on ? "برای توقف بزنید" : "برای پخش زنده بزنید")

            Button(action: openPage) {
                Image(systemName: "info.circle")
                    .font(.title3)
                    .foregroundStyle(Color.accentColor)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("صفحهٔ " + channel.title)
        }
        .frame(minHeight: 52)
        .contextMenu {
            Button(action: openPage) { Label("صفحهٔ شبکه", systemImage: "info.circle") }
            let saved = RadioView.saved(channel)
            let fav = library.isFavorite(saved)
            Button { library.toggleFavorite(saved) } label: {
                Label(fav ? "حذف از علاقه‌مندی‌ها" : "افزودن به علاقه‌مندی‌ها", systemImage: fav ? "heart.slash" : "heart")
            }
        }
    }
}

/// Finds a station by id in the station list (for favourites and history).
struct ChannelLoader: View {
    let id: String

    var body: some View {
        Loader(load: { try await API.get(RadioList.self, API.radioPath) }) { list in
            if let channel = list.channels.first(where: { $0.id == id }) {
                ChannelView(channel: channel)
            } else {
                ContentUnavailableView("این شبکه پیدا نشد", systemImage: "dot.radiowaves.left.and.right")
            }
        }
    }
}

/// One station. Tab types from the server: 1 live, 2 schedule, 3 programmes, 4 time archive.
struct ChannelView: View {
    let channel: Channel
    @State private var selected: String?

    var body: some View {
        let tabs = channel.tabs.filter { !$0.feedAddress.isEmpty }
        let current = tabs.first { $0.id == selected } ?? tabs.first
        VStack(spacing: 0) {
            if tabs.count > 1 {
                Picker("بخش", selection: Binding(get: { current?.id ?? "" }, set: { selected = $0 })) {
                    ForEach(tabs) { tab in Text(tab.type == "1" ? "اکنون" : tab.title).tag(tab.id) }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, Theme.gutter)
                .padding(.vertical, 8)
                .readableFrame(600)
            }
            if let current {
                Group {
                    switch current.type {
                    case "1": LiveTab(url: current.feedAddress, channel: channel)
                    case "2": ScheduleTab(url: current.feedAddress)
                    case "3": ProgramsTab(url: current.feedAddress)
                    case "4": TimeArchiveTab(url: current.feedAddress)
                    default: FeedView(url: current.feedAddress)
                    }
                }
                .id(current.id)
            } else {
                ContentUnavailableView("چیزی برای نمایش نیست", systemImage: "tray")
            }
        }
        .navigationTitle(channel.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) { FavoriteButton(item: RadioView.saved(channel)) }
        }
    }
}

/// What is on air now, what comes next, and one button for the live stream.
struct LiveTab: View {
    let url: String
    var channel: Channel?
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var nav: AppNav
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var next: ScheduleRecord?

    var body: some View {
        Loader(load: { try await API.get(LiveInfo.self, url) }) { info in
            let on = channel.map { player.isOn(channel: $0.id) } ?? false
            let side: CGFloat = sizeClass == .regular ? 300 : 210
            ScrollView {
                VStack(spacing: 18) {
                    Artwork(link: info.image, title: "", symbol: "dot.radiowaves.left.and.right")
                        .frame(width: side, height: side)
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                        .shadow(color: .black.opacity(0.22), radius: 18, y: 10)
                        .padding(.top, 8)

                    VStack(spacing: 8) {
                        LiveBadge()
                        Text(Format.dropLiveTag(info.name)).font(.display(.title2)).multilineTextAlignment(.center)
                        if !info.desc2.isEmpty {
                            Text(info.desc2).font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }
                        if let next {
                            Text("بعدی: " + Format.dropLiveTag(next.programname) + "، " + Format.time(epochMs: next.start))
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 12).padding(.vertical, 6)
                                .background(.quaternary.opacity(0.6), in: Capsule())
                        }
                    }

                    AsyncButton {
                        if on {
                            player.toggle()
                        } else {
                            let source = channel.map { SavedItem(kind: .channel, url: API.radioPath, ref: $0.id, title: $0.title, subtitle: info.name, image: $0.logo) }
                            try await Playback.play(link: info.PlayURL, source: source)
                            nav.showPlayer = true
                        }
                    } label: {
                        Label(on && player.isPlaying ? "توقف" : "پخش زنده",
                              systemImage: on && player.isPlaying ? "stop.fill" : "play.fill")
                            .labelStyle(.titleAndIcon)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(ProminentButtonStyle())
                    .disabled(info.PlayURL.isEmpty)

                    if !info.programHome.isEmpty {
                        NavigationLink { HomeInfoView(url: info.programHome, title: info.name) } label: {
                            Label("صفحهٔ برنامه", systemImage: "info.circle")
                                .labelStyle(.titleAndIcon)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(SoftButtonStyle())
                        }
                }
                .padding(Theme.gutter)
                .readableFrame(640)
            }
            .task { await loadNext() }
        }
    }

    private func loadNext() async {
        guard let tab = channel?.tabs.first(where: { $0.type == "2" && !$0.feedAddress.isEmpty }),
              let schedule = try? await API.get(Schedule.self, tab.feedAddress) else { return }
        let records = schedule.EPGRecords
        if let i = records.firstIndex(where: { $0.status == "live" }), records.indices.contains(i + 1) {
            next = records[i + 1]
        }
    }
}

private struct ScheduleTab: View {
    let url: String

    var body: some View {
        Loader(load: { try await API.get(Schedule.self, url) }) { schedule in
            if schedule.EPGRecords.isEmpty {
                ContentUnavailableView("جدول پخش خالی است", systemImage: "calendar")
            } else {
                ScrollViewReader { proxy in
                List {
                    ForEach(Array(schedule.EPGRecords.enumerated()), id: \.offset) { index, record in
                        let live = record.status == "live"
                        AsyncButton {
                            let saved = SavedItem(kind: .play, url: record.epgDesc, title: Format.dropLiveTag(record.programname),
                                                  subtitle: "جدول پخش", image: record.image)
                            try await Playback.play(link: record.epgDesc, source: saved)
                        } label: {
                            HStack(spacing: 12) {
                                Text(Format.time(epochMs: record.start))
                                    .font(.callout.monospacedDigit().weight(live ? .bold : .regular))
                                    .foregroundStyle(live ? Theme.live : Color.secondary)
                                    .frame(width: 52, alignment: .leading)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(Format.dropLiveTag(record.programname)).font(.body.weight(live ? .semibold : .regular))
                                    if !record.programdesc1.isEmpty {
                                        Text(record.programdesc1).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                                if live {
                                    LiveBadge(compact: true)
                                } else if !record.epgDesc.isEmpty {
                                    PlayGlyph()
                                }
                            }
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(record.epgDesc.isEmpty)
                        .id(index)
                    }
                }
                .listStyle(.insetGrouped)
                .readableWidth()
                .onAppear {
                    // Open at what is on now, not at midnight.
                    if let live = schedule.EPGRecords.firstIndex(where: { $0.status == "live" }) {
                        proxy.scrollTo(live, anchor: .center)
                    }
                }
                }
            }
        }
    }
}

private struct ProgramsTab: View {
    let url: String

    var body: some View {
        Loader(load: { try await API.get(LossyList<ProgramItem>.self, url).wrappedValue }) { programs in
            if programs.isEmpty {
                ContentUnavailableView("برنامه‌ای پیدا نشد", systemImage: "list.bullet")
            } else {
                List {
                    ForEach(Array(programs.enumerated()), id: \.offset) { _, program in
                        NavigationLink {
                            HomeInfoView(url: program.programHome, title: program.title)
                        } label: {
                            HStack(spacing: 12) {
                                Artwork(link: program.imageUrl, title: program.title, symbol: "mic.fill")
                                    .frame(width: 48, height: 48)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                Text(program.title)
                            }
                        }
                        .disabled(program.programHome.isEmpty)
                    }
                }
                .listStyle(.insetGrouped)
                .readableWidth()
            }
        }
    }
}

private struct TimeArchiveTab: View {
    let url: String

    var body: some View {
        Loader(load: { try await API.get(TimeArchive.self, url) }) { archive in
            if archive.items.isEmpty {
                ContentUnavailableView("آرشیوی موجود نیست", systemImage: "clock")
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(archive.dateStr).font(.headline).padding(.horizontal, Theme.gutter)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 10)], spacing: 10) {
                            ForEach(Array(archive.items.enumerated()), id: \.offset) { _, slot in
                                NavigationLink {
                                    ArchivePartView(url: slot.TimeArchivePart, title: slot.timeStr)
                                } label: {
                                    Text(slot.timeStr)
                                        .font(.body.monospacedDigit().weight(.medium))
                                        .frame(maxWidth: .infinity, minHeight: 48)
                                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("ساعت \(slot.timeStr)")
                            }
                        }
                        .padding(.horizontal, Theme.gutter)
                    }
                    .padding(.vertical, 12)
                }
            }
        }
    }
}

/// One slot of a station's archive: the programmes aired then.
private struct ArchivePartView: View {
    let url: String
    let title: String

    var body: some View {
        Loader(load: { try await API.get(TimeArchivePart.self, url) }) { part in
            List {
                if !part.PlayUrlByTime.isEmpty {
                    Section {
                        AsyncButton {
                            try await Playback.play(link: part.PlayUrlByTime,
                                                    source: SavedItem(kind: .play, url: part.PlayUrlByTime, title: "آرشیو " + Format.fa(part.timeStr), subtitle: Format.fa(part.dateStr)))
                        } label: {
                            Label("پخش از ساعت " + Format.fa(part.timeStr), systemImage: "play.circle.fill")
                        }
                    }
                }
                Section("برنامه‌های این ساعت") {
                    ForEach(Array(part.programs.enumerated()), id: \.offset) { _, program in
                        AsyncButton {
                            try await Playback.play(link: program.PlayUrl,
                                                    source: SavedItem(kind: .play, url: program.PlayUrl, title: program.progName, subtitle: "آرشیو", image: program.progCoverUrl))
                        } label: {
                            HStack(spacing: 12) {
                                Artwork(link: program.progCoverUrl, title: program.progName, symbol: "mic.fill")
                                    .frame(width: 48, height: 48)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(program.progName)
                                    Text("\(program.progStart)، \(program.progDuration)")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                                PlayGlyph()
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(program.PlayUrl.isEmpty)
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
