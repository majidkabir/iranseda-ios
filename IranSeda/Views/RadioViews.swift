import SwiftUI

/// All radio stations, grouped as the server groups them, with a search filter.
struct RadioView: View {
    @EnvironmentObject private var library: Library
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var query = ""
    @State private var pageFor: String?

    var body: some View {
        Loader(load: { try await API.get(RadioList.self, API.radioPath) }) { list in
            let needle = query.trimmingCharacters(in: .whitespaces)
            // Same matching as global search: Arabic ي/ك and half-spaces do not matter.
            let key = SearchModel.normalize(needle)
            let shown = key.isEmpty ? list.channels : list.channels.filter {
                SearchModel.normalize($0.title).contains(key) || SearchModel.normalize($0.name).contains(key)
            }
            let favorites = shown.filter { library.isFavorite(Self.saved($0)) }
            List {
                if !favorites.isEmpty {
                    Section(header: ListHeader(text: "شبکه‌های من")) {
                        ForEach(favorites) { channel in StationRow(channel: channel) { pageFor = channel.id } }
                    }
                }
                // A favourite is listed once, under "my stations".
                ForEach(grouped(shown.filter { !library.isFavorite(Self.saved($0)) }), id: \.name) { group in
                    Section(header: ListHeader(text: group.name)) {
                        ForEach(group.channels) { channel in StationRow(channel: channel) { pageFor = channel.id } }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .modifier(SoftBottomEdge())
            .readableWidth()
            .overlay {
                if shown.isEmpty { NoResults(text: needle) }
            }
            .navigationDestination(item: $pageFor) { id in
                if let channel = list.channels.first(where: { $0.id == id }) { ChannelView(channel: channel) }
            }
        }
        .searchable(text: $query, placement: sizeClass == .regular ? .navigationBarDrawer(displayMode: .always) : .automatic,
                    prompt: "جست‌وجوی شبکه")
        .navigationTitle("رادیو")
        .adaptiveLargeTitle()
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
/// Rule across the app: stations and episodes play on tap (live radio is instant); books and
/// series open their page; continue-listening cards resume.
/// The same row is used in Radio and in Search.
struct StationRow: View {
    let channel: Channel
    let openPage: () -> Void
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let on = player.isOn(channel: channel.id)
        let big = typeSize.isAccessibilitySize
        // At the largest text sizes the name gets the full width: no logo, and the station page
        // becomes a text link below the row.
        let outer = big ? AnyLayout(VStackLayout(alignment: .leading, spacing: 2)) : AnyLayout(HStackLayout(spacing: 16))
        outer {
            AsyncButton {
                if on { player.toggle() } else { try await Playback.playLive(channel) }
            } label: {
                HStack(spacing: 12) {
                    if !big {
                        Artwork(link: channel.logo, title: "", symbol: "dot.radiowaves.left.and.right", fit: true)
                            .frame(width: 48, height: 48)
                            .clipShape(Circle())
                            .overlay(Circle().strokeBorder(.black.opacity(0.08)))
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(channel.title)
                            .font(.vz(.body, .semibold))
                            .foregroundStyle(on ? Color.accentColor : Color.primary)
                        if !channel.name.isEmpty {
                            Text(Format.dropLiveTag(channel.name)).font(.vz(.caption)).foregroundStyle(Theme.secondaryText).lineLimit(big ? 2 : 1)
                        }
                    }
                    Spacer(minLength: 0)
                    // The row's action on its trailing edge, as in every list.
                    PlayGlyph(playing: player.isPlaying, active: on, live: true)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(channel.title)
            .accessibilityValue(on ? (player.isPlaying ? "در حال پخش" : "متوقف") : Format.dropLiveTag(channel.name))
            .accessibilityHint(on ? (player.isPlaying ? "پخش را متوقف می‌کند" : "پخش را ادامه می‌دهد") : "پخش زنده را شروع می‌کند")
            .accessibilityAddTraits(.startsMediaSession)
            .accessibilityAction(named: "صفحهٔ شبکه", openPage)

            // The station page (schedule, programmes, archive), in sight: a quiet grey (i), set apart
            // from the play disc; at the largest text sizes, a text link under the row.
            if big {
                Button(action: openPage) {
                    // chevron.forward mirrors itself: it points left, onward, in right-to-left.
                    HStack(spacing: 4) {
                        Text("صفحهٔ شبکه")
                        Image(systemName: "chevron.forward").font(.vz(.caption, .bold))
                    }
                        .font(.vz(.subheadline, .semibold))
                        .foregroundStyle(Theme.accentText)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("صفحهٔ " + channel.title)
            } else {
                Button(action: openPage) {
                    Image(systemName: "info.circle")
                        .font(.title3)
                        .foregroundStyle(Theme.secondaryText)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .tint(Theme.secondaryText)
                .accessibilityLabel("صفحهٔ " + channel.title)
            }
        }
        .frame(minHeight: 52)
        .hoverEffect(.highlight)
        // The station page: swipe from the leading edge, or long-press.
        .swipeActions(edge: .leading) {
            Button(action: openPage) { Label("صفحهٔ شبکه", systemImage: "info.circle") }
                .tint(Theme.accentFill)
        }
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
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        let all = channel.tabs.filter { !$0.feedAddress.isEmpty }
        // iPad: "now" and today's schedule side by side, so the schedule is not a separate tab.
        let schedule = all.first { $0.type == "2" }
        let split = sizeClass == .regular && schedule != nil && all.contains { $0.type == "1" }
        let tabs = split ? all.filter { $0.type != "2" } : all
        let current = tabs.first { $0.id == selected } ?? tabs.first
        VStack(spacing: 0) {
            if tabs.count > 1 {
                Picker("نمای شبکه", selection: Binding(get: { current?.id ?? "" }, set: { selected = $0 })) {
                    ForEach(tabs) { tab in Text(tab.type == "1" ? "اکنون" : tab.title).tag(tab.id) }
                }
                .modifier(SegmentedOrMenu())
                .padding(.horizontal, Theme.gutter)
                .padding(.vertical, 8)
                .readableFrame(600)
            }
            if let current {
                Group {
                    switch current.type {
                    case "1" where split:
                        HStack(spacing: 0) {
                            LiveTab(url: current.feedAddress, channel: channel)
                                .frame(width: 420)
                            Divider()
                            VStack(alignment: .leading, spacing: 0) {
                                Text("جدول پخش امروز").font(.display(.title3))
                                    .accessibilityAddTraits(.isHeader)
                                    .padding(.horizontal, 20).padding(.top, 12)
                                ScheduleTab(url: schedule?.feedAddress ?? "", channel: channel)
                            }
                        }
                    case "1": LiveTab(url: current.feedAddress, channel: channel)
                    case "2": ScheduleTab(url: current.feedAddress, channel: channel)
                    case "3": ProgramsTab(url: current.feedAddress)
                    case "4": TimeArchiveTab(url: current.feedAddress)
                    default: FeedView(url: current.feedAddress)
                    }
                }
                .id(current.id)
                .transition(.opacity)
            } else {
                ContentUnavailableView("چیزی برای نمایش نیست", systemImage: "tray")
            }
        }
        // A soft crossfade between the station's views, and a selection tick.
        .animation(.easeInOut(duration: 0.2), value: selected)
        .sensoryFeedback(.selection, trigger: selected)
        // One page colour across the app: the grouped grey, with cards on it.
        .background(Color(.systemGroupedBackground).ignoresSafeArea())
        .navigationTitle(channel.title)
        // iPad's floating tab bar hides inline titles.
        .navigationBarTitleDisplayMode(sizeClass == .regular ? .large : .inline)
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
    /// From the schedule, kept current by the clock: on air now, and the next few.
    @State private var now: ScheduleRecord?
    @State private var upcoming: [ScheduleRecord] = []
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Loader(load: { try await API.get(LiveInfo.self, url) }) { info in
            let on = channel.map { player.isOn(channel: $0.id) } ?? false
            // At the largest text sizes the picture steps back, so "پخش زنده" stays in view.
            let side: CGFloat = typeSize.isAccessibilitySize ? 96 : (sizeClass == .regular ? 300 : 180)
            // The schedule knows when a programme ends; the live info is read once.
            let title = Format.dropLiveTag(now?.programname ?? info.name)
            ScrollView {
                VStack(spacing: 18) {
                    Artwork(link: info.image, title: "", symbol: "dot.radiowaves.left.and.right")
                        .frame(width: side, height: side)
                        .clipShape(RoundedRectangle(cornerRadius: 20))
                        .shadow(color: .black.opacity(0.22), radius: 18, y: 10)
                        .padding(.top, 8)

                    VStack(spacing: 8) {
                        LiveBadge()
                        Text(title).font(.display(.title2)).multilineTextAlignment(.center)
                            .accessibilityAddTraits(.isHeader)
                        if now == nil || now?.programname == info.name, !info.desc2.isEmpty {
                            Text(info.desc2).font(.vz(.callout)).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center)
                        } else if let desc = now?.programdesc1, !desc.isEmpty {
                            Text(desc).font(.vz(.callout)).foregroundStyle(Theme.secondaryText).multilineTextAlignment(.center)
                        }
                        if let now, let next = upcoming.first, let from = Double(now.start), let to = Double(next.start), to > from {
                            // How far into the programme, filling left to right like every timeline.
                            TimelineView(.periodic(from: .now, by: 30)) { context in
                                let done = (context.date.timeIntervalSince1970 * 1000 - from) / (to - from)
                                HStack(spacing: 10) {
                                    Text(Format.time(epochMs: now.start))
                                    ProgressLine(value: done).frame(height: 4)
                                    Text(Format.time(epochMs: next.start))
                                }
                                .font(.vz(.footnote, .medium))
                                .foregroundStyle(Theme.secondaryText)
                                .environment(\.layoutDirection, .leftToRight)
                                .accessibilityElement()
                                .accessibilityLabel("پیشرفت برنامه")
                                .accessibilityValue("از " + Format.time(epochMs: now.start) + " تا " + Format.time(epochMs: next.start) + "، " + Format.percent(min(max(done, 0), 1)))
                            }
                            .frame(maxWidth: 320)
                            .padding(.top, 4)
                        }
                    }

                    AsyncButton {
                        if on {
                            player.toggle()
                        } else {
                            let source = channel.map { SavedItem(kind: .channel, url: API.radioPath, ref: $0.id, title: $0.title, subtitle: info.name, image: $0.logo) }
                            try await Playback.play(link: info.PlayURL, source: source)
                        }
                    } label: {
                        Label(on && player.isPlaying ? "توقف" : "پخش زنده",
                              systemImage: on && player.isPlaying ? "stop.fill" : "play.fill")
                            .labelStyle(.titleAndIcon)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(ProminentButtonStyle())
                    .accessibilityAddTraits(.startsMediaSession)
                    .inactive(info.PlayURL.isEmpty)

                    if !info.programHome.isEmpty {
                        NavigationLink { HomeInfoView(url: info.programHome, title: info.name) } label: {
                            Label("صفحهٔ برنامه", systemImage: "info.circle")
                                .labelStyle(.titleAndIcon)
                                .font(.vz(.subheadline, .semibold))
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.borderless)
                    }

                    if !upcoming.isEmpty {
                        // What comes next, right here: the rest is in the schedule tab.
                        VStack(alignment: .leading, spacing: 0) {
                            Text("برنامه‌های بعدی")
                                .font(.vz(.footnote, .semibold))
                                .foregroundStyle(Theme.secondaryText)
                                .padding(.bottom, 6)
                                .accessibilityAddTraits(.isHeader)
                            ForEach(Array(upcoming.prefix(3).enumerated()), id: \.offset) { i, record in
                                if i > 0 { Divider() }
                                HStack(spacing: 12) {
                                    Text(Format.time(epochMs: record.start))
                                        .font(.vz(.callout))
                                        .foregroundStyle(Theme.secondaryText)
                                        .frame(minWidth: 52, alignment: .leading)
                                        .fixedSize()
                                    Text(Format.dropLiveTag(record.programname))
                                        .font(.vz(.body))
                                    Spacer(minLength: 0)
                                }
                                .frame(minHeight: 44)
                                .accessibilityElement(children: .combine)
                            }
                        }
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: Theme.corner))
                    }
                }
                .padding(Theme.gutter)
                .readableFrame(640)
            }
            .modifier(SoftBottomEdge())
            .task {
                // Read the schedule again each time a programme starts.
                while !Task.isCancelled {
                    await loadSchedule()
                    let wait = upcoming.first.flatMap { Double($0.start) }.map { $0 / 1000 - Date().timeIntervalSince1970 } ?? 600
                    try? await Task.sleep(for: .seconds(min(max(wait + 5, 30), 1800)))
                }
            }
        }
    }

    private func loadSchedule() async {
        guard let tab = channel?.tabs.first(where: { $0.type == "2" && !$0.feedAddress.isEmpty }) else { return }
        let fetched: Schedule? = await API.$wantsFresh.withValue(true) { try? await API.get(Schedule.self, tab.feedAddress) }
        guard let schedule = fetched else { return }
        let ms = Date().timeIntervalSince1970 * 1000
        let records = schedule.EPGRecords
        let i = records.lastIndex { (Double($0.start) ?? .infinity) <= ms }
        withAnimation(.easeInOut(duration: 0.25)) {
            now = i.map { records[$0] }
            upcoming = Array(records.filter { (Double($0.start) ?? 0) > ms })
        }
    }
}

private struct ScheduleTab: View {
    let url: String
    var channel: Channel?
    @EnvironmentObject private var player: Player

    var body: some View {
        Loader(load: { try await API.get(Schedule.self, url) }) { schedule in
            if schedule.EPGRecords.isEmpty {
                ContentUnavailableView("جدول پخش خالی است", systemImage: "calendar")
            } else {
                ScrollViewReader { proxy in
                List {
                    ForEach(Array(schedule.EPGRecords.enumerated()), id: \.offset) { index, record in
                        let live = record.status == "live"
                        let saved = SavedItem(kind: .play, url: record.epgDesc, title: Format.dropLiveTag(record.programname),
                                              subtitle: "جدول پخش", image: record.image)
                        let on = player.isOn(saved)
                        let liveOn = live && channel.map { player.isOn(channel: $0.id) } == true
                        AsyncButton {
                            // The programme on air plays the live stream.
                            if live, let channel {
                                if liveOn { player.toggle() } else { try await Playback.playLive(channel) }
                            } else if on { player.toggle() } else { try await Playback.play(link: record.epgDesc, source: saved) }
                        } label: {
                            HStack(spacing: 12) {
                                Text(Format.time(epochMs: record.start))
                                    .font(.vz(.callout, live ? .bold : .regular))
                                    .foregroundStyle(live ? Theme.live : Theme.secondaryText)
                                    // Grows with the text instead of cutting "۲۲:۰۰" at large sizes.
                                    .frame(minWidth: 52, alignment: .leading)
                                    .fixedSize()
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(Format.dropLiveTag(record.programname)).font(.vz(.body, live ? .semibold : .regular))
                                    if !record.programdesc1.isEmpty {
                                        Text(record.programdesc1).font(.vz(.caption)).foregroundStyle(Theme.secondaryText).lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                                if live {
                                    LiveBadge(compact: true)
                                } else if !record.epgDesc.isEmpty {
                                    PlayGlyph(playing: player.isPlaying, active: on)
                                }
                            }
                            .frame(minHeight: 48)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .inactive(record.epgDesc.isEmpty && !(live && channel != nil))
                        .accessibilityValue(on ? (player.isPlaying ? "در حال پخش" : "مکث‌شده") : "")
                        .id(index)
                    }
                }
                .listStyle(.insetGrouped)
            .modifier(SoftBottomEdge())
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
                        .inactive(program.programHome.isEmpty)
                    }
                }
                .listStyle(.insetGrouped)
            .modifier(SoftBottomEdge())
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
                        Text(Format.fa(archive.dateStr)).font(.vz(.headline)).padding(.horizontal, Theme.gutter)
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 10)], spacing: 10) {
                            ForEach(Array(archive.items.enumerated()), id: \.offset) { _, slot in
                                NavigationLink {
                                    ArchivePartView(url: slot.TimeArchivePart, title: Format.fa(slot.timeStr))
                                } label: {
                                    Text(Format.fa(slot.timeStr))
                                        .font(.vz(.body, .medium))
                                        .frame(maxWidth: .infinity, minHeight: 48)
                                        .background(Color(.secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 12))
                                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("ساعت " + Format.fa(slot.timeStr))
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
    @EnvironmentObject private var player: Player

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
                Section(header: ListHeader(text: "برنامه‌های این ساعت")) {
                    ForEach(Array(part.programs.enumerated()), id: \.offset) { _, program in
                        let saved = SavedItem(kind: .play, url: program.PlayUrl, title: program.progName, subtitle: "آرشیو", image: program.progCoverUrl)
                        let on = player.isOn(saved)
                        AsyncButton {
                            if on { player.toggle() } else { try await Playback.play(link: program.PlayUrl, source: saved) }
                        } label: {
                            HStack(spacing: 12) {
                                Artwork(link: program.progCoverUrl, title: "", symbol: "mic.fill")
                                    .frame(width: 48, height: 48)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(program.progName)
                                        .foregroundStyle(on ? Color.accentColor : Color.primary)
                                    Text(Format.fa(program.progStart) + "، " + Format.fa(program.progDuration))
                                        .font(.vz(.caption)).foregroundStyle(Theme.secondaryText)
                                }
                                Spacer(minLength: 0)
                                PlayGlyph(playing: player.isPlaying, active: on)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .inactive(program.PlayUrl.isEmpty)
                        .accessibilityValue(on ? (player.isPlaying ? "در حال پخش" : "مکث‌شده") : "")
                        .accessibilityAddTraits(.startsMediaSession)
                    }
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}
