import SwiftUI

/// Favourites, downloads and listening history.
struct LibraryView: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    private enum Part: String, CaseIterable {
        case favorites = "علاقه‌مندی‌ها"
        case downloads = "دانلودها"
        case recents = "تاریخچه"
    }

    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: DownloadStore
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var nav: AppNav
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var part: Part
    @State private var showSettings = Demo.screen == "settings"
    @State private var editMode: EditMode = .inactive
    @State private var confirmClear = false
    @State private var confirmDeleteAll = false
    @State private var pendingDelete: DownloadedItem?
    /// A station page opened from a favourite's (i): pushed from the list, not from inside a row.
    @State private var openSaved: SavedItem?

    init() {
        let start: Part
        switch Demo.screen {
        case "downloads": start = .downloads
        case "recents": start = .recents
        default: start = .favorites
        }
        _part = State(initialValue: start)
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("نمای کتابخانه", selection: $part) {
                                ForEach(Part.allCases, id: \.self) { part in
                    // Plain names: the "در حال دانلود" section below says what is arriving.
                    Text(part.rawValue)
                        .accessibilityLabel(part == .downloads && !downloads.active.isEmpty
                                            ? part.rawValue + "، " + Format.fa(downloads.active.count) + " فایل در حال دانلود" : part.rawValue)
                        .tag(part)
                }
            }
            .modifier(SegmentedOrMenu())
            .padding(.horizontal, Theme.gutter)
            .padding(.vertical, 8)
            .readableFrame(600)

            switch part {
            case .favorites: favorites
            case .downloads: downloadList
            case .recents: recents
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("کتابخانه")
        .toolbar {
            if editMode.isEditing {
                ToolbarItem(placement: .topBarLeading) {
                    Button("تمام") { withAnimation { editMode = .inactive } }
                        .fontWeight(.semibold)
                }
            } else {
                // One quiet "…" in the same place on every segment, grouped with the gear on one glass.
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        // Only what can be done now: no greyed items.
                        switch part {
                        case .favorites:
                            if library.favorites.count > 1 {
                                Button { withAnimation { editMode = .active } } label: {
                                    Label("ویرایش ترتیب", systemImage: "arrow.up.arrow.down")
                                }
                            }
                        case .downloads:
                            if !downloads.items.isEmpty {
                                Button(role: .destructive) { confirmDeleteAll = true } label: {
                                    Label("حذف همهٔ دانلودها", systemImage: "trash")
                                }
                            }
                        case .recents:
                            if !library.recents.isEmpty {
                                Button(role: .destructive) { confirmClear = true } label: {
                                    Label("پاک کردن تاریخچهٔ شنیدن", systemImage: "trash")
                                }
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis")
                    }
                    .tint(.primary)
                    .accessibilityLabel("گزینه‌های " + part.rawValue)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
                    .tint(.primary)
                    .accessibilityLabel("تنظیمات")
            }
        }
        .adaptiveLargeTitle()
        // iPhone pushes Settings; iPad shows it as a form sheet, as system apps do.
        .navigationDestination(isPresented: Binding(get: { showSettings && sizeClass != .regular }, set: { showSettings = $0 })) { SettingsView() }
        .navigationDestination(item: $openSaved) { SavedItemDestination(item: $0) }
        .sheet(isPresented: Binding(get: { showSettings && sizeClass == .regular }, set: { showSettings = $0 })) {
            NavigationStack {
                SettingsView()
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("تمام") { showSettings = false } }
                    }
            }
            .environment(\.layoutDirection, .rightToLeft)
            .font(.vz(.body))
            // Tall enough that the whole form shows without a cut-off footer.
            .modifier(PageSizedSheet())
        }
        .confirmationDialog("این فایل از دستگاه حذف شود؟", isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } }),
                            titleVisibility: .visible, presenting: pendingDelete) { item in
            Button("حذف", role: .destructive) { downloads.delete(item) }
            Button("انصراف", role: .cancel) {}
        }
        .confirmationDialog("همهٔ فایل‌های دانلودشده حذف شوند؟", isPresented: $confirmDeleteAll, titleVisibility: .visible) {
            Button("حذف همه", role: .destructive) { downloads.deleteAll() }
            Button("انصراف", role: .cancel) {}
        }
        .confirmationDialog("تاریخچهٔ شنیدن پاک شود؟", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("پاک کردن", role: .destructive) { library.clearRecents() }
            Button("انصراف", role: .cancel) {}
        }
    }

    /// Moves within one section, translated to places in the whole favourites list.
    private func move(_ subset: [SavedItem], from source: IndexSet, to destination: Int) {
        let all = library.favorites
        let global = source.compactMap { i in all.firstIndex { $0.id == subset[i].id } }
        let target: Int
        if destination < subset.count {
            target = all.firstIndex { $0.id == subset[destination].id } ?? all.count
        } else {
            target = (subset.last.flatMap { last in all.firstIndex { $0.id == last.id } } ?? all.count - 1) + 1
        }
        library.moveFavorites(from: IndexSet(global), to: target)
    }

    @ViewBuilder private var favorites: some View {
        if library.favorites.isEmpty {
            ContentUnavailableView("هنوز چیزی اضافه نکرده‌اید", systemImage: "heart",
                                   description: Text("در صفحهٔ هر شبکه یا کتاب، قلب را بزنید تا اینجا بماند."))
        } else {
            // Stations (tap plays) and books and series (tap opens) in their own sections.
            let stations = library.favorites.filter { $0.kind == .channel }
            let others = library.favorites.filter { $0.kind != .channel }
            List {
                ForEach([FavoriteGroup(title: "شبکه‌ها", items: stations), FavoriteGroup(title: "کتاب‌ها و سریال‌ها", items: others)], id: \.title) { group in
                    if !group.items.isEmpty {
                        Section {
                            ForEach(group.items) { item in
                                SavedRow(item: item, openPage: { openSaved = item })
                                    // No full swipe: in a list you reorder, a favourite should not vanish by accident.
                                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                        // Leaves favourites only; nothing is deleted.
                                        Button { library.toggleFavorite(item) } label: { Label("برداشتن", systemImage: "heart.slash") }
                                            .tint(.gray)
                                            .accessibilityLabel("حذف از علاقه‌مندی‌ها")
                                    }
                            }
                            .onMove { move(group.items, from: $0, to: $1) }
                        } header: {
                            ListHeader(text: group.title)
                        } footer: {
                            if editMode.isEditing {
                                FooterText("برای جابه‌جا کردن، دستگیرهٔ کنار هر ردیف را بکشید.")
                            }
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .modifier(SoftBottomEdge())
            .environment(\.editMode, $editMode)
            .readableWidth()
        }
    }

    @ViewBuilder private var recents: some View {
        if library.recents.isEmpty {
            ContentUnavailableView("هنوز چیزی نشنیده‌اید", systemImage: "clock",
                                   description: Text("هرچه پخش کنید اینجا می‌ماند تا از همان‌جا ادامه دهید."))
        } else {
            List {
                Section {
                    ForEach(library.recents) { item in
                        HistoryRow(item: item)
                            .deleteSwipe { library.removeRecent(item) }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .modifier(SoftBottomEdge())
            .readableWidth()
        }
    }

    @ViewBuilder private var downloadList: some View {
        let active = downloads.active.values.sorted { $0.title < $1.title }
        if downloads.items.isEmpty && active.isEmpty {
            ContentUnavailableView("دانلودی ندارید", systemImage: "arrow.down.circle",
                                   description: Text("در صفحهٔ هر کتاب یا برنامه، دکمهٔ دانلود کنار هر بخش را بزنید تا بدون اینترنت گوش کنید."))
        } else {
            // Each book's files in book order.
            let albums = Dictionary(grouping: downloads.items, by: \.album).mapValues { $0.sorted { ($0.trackIndex ?? .max) < ($1.trackIndex ?? .max) } }
            let order = downloads.items.map(\.album).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            List {
                if !active.isEmpty {
                    Section(header: ListHeader(text: "در حال دانلود (" + Format.fa(active.count) + ")")) {
                        ForEach(active) { item in
                            let fraction = downloads.progress[item.id] ?? 0
                            HStack(spacing: 12) {
                                HStack(spacing: 12) {
                                    Artwork(link: item.image, title: "", symbol: item.source?.artSymbol ?? "headphones")
                                        .frame(width: 48, height: 48)
                                        .clipShape(RoundedRectangle(cornerRadius: 10))
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(item.title).font(.vz(.body, .medium)).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                                        Text(Format.percent(fraction)).font(.vz(.caption)).foregroundStyle(Theme.secondaryText)
                                    }
                                    Spacer(minLength: 0)
                                }
                                // Said once: the title, then the state.
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(item.title)
                                .accessibilityValue("در حال دانلود، " + Format.fa(Int(fraction * 100)) + " درصد")
                                .accessibilityAction(named: "لغو دانلود") { downloads.cancel(key: item.id) }
                                // The same ring and stop square as on the book page.
                                DownloadRing(fraction: fraction, title: item.title) { downloads.cancel(key: item.id) }
                            }
                            .frame(minHeight: 52)
                        }
                    }
                }
                ForEach(order, id: \.self) { album in
                    Section {
                        ForEach(albums[album] ?? []) { item in
                            Button { play(item) } label: { DownloadRow(item: item) }
                                .buttonStyle(.plain)
                                // A file is gone for good: no full swipe, and a question first.
                                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                    Button(role: .destructive) { pendingDelete = item } label: { Label("حذف", systemImage: "trash") }
                                }
                        }
                    } header: {
                        ListHeader(text: album)
                    }
                }
                Section {
                } footer: {
                    FooterText(Format.fa(downloads.items.count) + " فایل، " + Format.bytes(downloads.totalBytes))
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .listStyle(.insetGrouped)
            .modifier(SoftBottomEdge())
            .readableWidth()
        }
    }

    /// Plays a saved file, with the other downloaded files of the same album queued around it.
    @MainActor private func play(_ item: DownloadedItem) {
        Haptics.tap()
        let album = downloads.items.filter { $0.album == item.album }.sorted { ($0.trackIndex ?? .max) < ($1.trackIndex ?? .max) }
        let tracks: [[String: String]] = album.map {
            ["name": $0.title, "duration": $0.durationMs, "FileID": $0.id, "playUrl": downloads.fileURL(for: $0).absoluteString]
        }
        let json: [String: Any] = [
            "itemid": "download-" + item.album,
            "title": item.album,
            "chTitle": "دانلودها",
            "type": "aod",
            "image": item.image,
            "items": tracks,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: json),
              let detail = try? JSONDecoder().decode(PlayerDetail.self, from: data) else { return }
        player.play(detail, at: album.firstIndex { $0.id == item.id } ?? 0, source: item.source)
    }
}

private struct DownloadRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let item: DownloadedItem
    @EnvironmentObject private var player: Player

    var body: some View {
        // The same file, whether it plays from here or from its book page.
        let current = player.track.map { DownloadStore.key(for: $0) == item.id } ?? false
        let meta = [Format.length(seconds: (Double(item.durationMs) ?? 0) / 1000), item.bytes.map(Format.bytes) ?? ""].filter { !$0.isEmpty }.joined(separator: "، ")
        HStack(spacing: 12) {
            Artwork(link: item.image, title: "", symbol: item.source?.artSymbol ?? "headphones")
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.vz(.body, current ? .semibold : .regular)).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                    .foregroundStyle(current ? Color.accentColor : Color.primary)
                Text(meta).font(.vz(.caption)).foregroundStyle(Theme.secondaryText).lineLimit(1)
            }
            Spacer(minLength: 0)
            PlayGlyph(playing: player.isPlaying, active: current)
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityValue(current ? (player.isPlaying ? "در حال پخش" : "مکث‌شده") : meta)
        .accessibilityAddTraits(.startsMediaSession)
    }
}

/// A favourite: opens its page.
private struct SavedRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let item: SavedItem
    @EnvironmentObject private var player: Player
    let openPage: () -> Void
    /// For a station: what is on air now, as in Radio and Search (the section already says "stations").
    @State private var onAir = ""

    private var kindLabel: String {
        switch item.kind {
        case .channel: return onAir
        case .home: return "سریال"
        case .detail, .play: return item.subtitle
        }
    }

    var body: some View {
        if item.kind == .channel {
            // A station plays on tap here too, as in Radio, Search and Home; (i) opens its page.
            let on = player.isOn(item)
            HStack(spacing: 16) {
                AsyncButton {
                    if on { player.toggle() } else { try await Playback.play(saved: item) }
                } label: {
                    HStack(spacing: 12) {
                        rowContent
                        Spacer(minLength: 0)
                        PlayGlyph(playing: player.isPlaying, active: on, live: true)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityValue(on ? (player.isPlaying ? "در حال پخش" : "متوقف") : kindLabel)
                .accessibilityHint(on && player.isPlaying ? "پخش را متوقف می‌کند" : "پخش زنده را شروع می‌کند")
                .accessibilityAddTraits(.startsMediaSession)
                .accessibilityAction(named: "صفحهٔ شبکه", openPage)

                Button(action: openPage) {
                    Image(systemName: "info.circle").font(.title3).foregroundStyle(Theme.secondaryText)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .tint(Theme.secondaryText)
                .accessibilityLabel("صفحهٔ " + item.title)
            }
            .contextMenu {
                Button(action: openPage) { Label("صفحهٔ شبکه", systemImage: "info.circle") }
            }
            .task { onAir = await OnAir.name(for: item) }
        } else {
            NavigationLink { SavedItemDestination(item: item) } label: { rowContent }
        }
    }

    private var rowContent: some View {
        HStack(spacing: 12) {
            Artwork(link: item.image, title: "", symbol: item.artSymbol, fit: item.kind == .channel)
                .frame(width: 48, height: 48)
                .clipShape(item.kind == .channel ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 10)))
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.vz(.body, .medium)).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                if !kindLabel.isEmpty {
                    Text(kindLabel).font(.vz(.caption)).foregroundStyle(Theme.secondaryText).lineLimit(1)
                }
            }
        }
        .frame(minHeight: 48)
    }

    static func symbol(_ kind: SavedItem.Kind) -> String {
        switch kind {
        case .channel: return "dot.radiowaves.left.and.right"
        case .home: return "square.stack.3d.up.fill"
        case .detail, .play: return "headphones"
        }
    }
}

/// What a saved station has on air now (from the cached station list), for Library rows.
enum OnAir {
    static func name(for item: SavedItem) async -> String {
        guard item.kind == .channel,
              let list = try? await API.get(RadioList.self, API.radioPath),
              let channel = list.channels.first(where: { $0.id == item.ref }) else { return "" }
        return Format.dropLiveTag(channel.name)
    }
}

/// Something you listened to: one tap goes on from where you stopped.
private struct HistoryRow: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    let item: SavedItem
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var nav: AppNav
    @State private var onAir = ""

    var body: some View {
        let done = Player.progress(for: item)
        let when = library.lastPlayed(item).map(Format.ago) ?? ""
        let meta = [item.kind == .channel ? onAir : item.subtitle, when].filter { !$0.isEmpty }.joined(separator: "، ")
        Group {
            if item.kind == .home {
                NavigationLink { SavedItemDestination(item: item) } label: { content(done: done, meta: meta) }
            } else {
                AsyncButton {
                    if player.isOn(item) { player.toggle() } else { try await Playback.play(saved: item) }
                } label: {
                    content(done: done, meta: meta)
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityValue(a11yValue(done: done, meta: meta))
        .accessibilityHint(item.kind == .home ? "" : (player.isOn(item) && player.isPlaying ? "مکث می‌کند" : "پخش را از همان‌جا ادامه می‌دهد"))
        .accessibilityAddTraits(item.kind == .home ? [] : .startsMediaSession)
        .task { if item.kind == .channel { onAir = await OnAir.name(for: item) } }
    }

    private func a11yValue(done: Double?, meta: String) -> String {
        // A station stops; a book or episode pauses.
        if player.isOn(item) { return player.isPlaying ? "در حال پخش" : (item.kind == .channel ? "متوقف" : "مکث‌شده") }
        let heard: String
        if let done, done >= 0.99 { heard = "شنیده‌شده" }
        else if let done, done > 0 { heard = Format.percent(done) + " شنیده‌شده" }
        else { heard = "" }
        return [meta, heard].filter { !$0.isEmpty }.joined(separator: "، ")
    }

    /// The row every Library list shares: picture first, title and details, then the play state.
    private func content(done: Double?, meta: String) -> some View {
        HStack(spacing: 12) {
            Artwork(link: item.image, title: "", symbol: item.artSymbol, fit: item.kind == .channel)
                .frame(width: 48, height: 48)
                .clipShape(item.kind == .channel ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 10)))
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.vz(.body, .medium)).lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                HStack(spacing: 4) {
                    if let done, done >= 0.99 {
                        Image(systemName: "checkmark.circle.fill").font(.vz(.caption)).foregroundStyle(Color.accentColor)
                            .accessibilityHidden(true)
                    }
                    Text(meta).font(.vz(.caption)).foregroundStyle(Theme.secondaryText).lineLimit(1)
                }
                if let done, done > 0, done < 0.99 {
                    RowProgress(value: done)
                }
            }
            Spacer(minLength: 0)
            if item.kind != .home {
                PlayGlyph(playing: player.isPlaying, active: player.isOn(item), live: item.kind == .channel)
            }
        }
        .frame(minHeight: 52)
        .contentShape(Rectangle())
    }
}

struct SettingsView: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var downloads: DownloadStore
    @EnvironmentObject private var library: Library
    @State private var confirmDownloads = false
    @State private var confirmHistory = false
    @State private var confirmPositions = false
    @State private var imageBytes: Int64 = 0
    @AppStorage(DownloadStore.wifiOnlyKey) private var wifiOnly = false
    @State private var cacheShown = false

    var body: some View {
        Form {
            Section {
                Picker("سرعت پخش", selection: Binding(get: { player.rate }, set: { player.setRate($0) })) {
                    ForEach(Player.speeds, id: \.self) { Text(NowPlayingView.speedLabel($0)).tag($0) }
                }
            } header: {
                ListHeader(text: "پخش")
            } footer: {
                FooterText("سرعت پیش‌فرض کتاب‌ها و برنامه‌ها؛ در پخش‌کننده هم می‌توانید آن را عوض کنید.")
            }

            Section {
                Toggle("دانلود فقط با وای‌فای", isOn: $wifiOnly)
                LabeledContent("فضای دانلودها", value: Format.bytes(downloads.totalBytes))
            } header: {
                ListHeader(text: "دانلود")
            } footer: {
                FooterText(wifiOnly ? "دانلودها فقط با وای‌فای انجام می‌شوند؛ پخش آنلاین با هر اینترنتی کار می‌کند."
                              : "دانلودها با اینترنت همراه هم انجام می‌شوند.")
            }

            // Once shown, the rows stay after clearing (showing ۰), rather than vanishing under the finger.
            if imageBytes > 0 || cacheShown {
                Section {
                    LabeledContent("حافظهٔ موقت تصاویر", value: Format.bytes(imageBytes))
                    Button("پاک کردن حافظهٔ موقت تصاویر") {
                        Task {
                            await ImageStore.shared.clear()
                            imageBytes = await ImageStore.shared.diskBytes()
                            Haptics.success()
                        }
                    }
                } header: {
                    ListHeader(text: "فضای دستگاه")
                }
            }

            Section {
                // Red deep enough for 4.5:1 text (system red is about 3.6:1 on white).
                // Grey when there is nothing to clear, so a dead button does not look live.
                Button("حذف همهٔ دانلودها", role: .destructive) { confirmDownloads = true }
                    .inactive(downloads.items.isEmpty)
                    .foregroundStyle(downloads.items.isEmpty ? Theme.secondaryText : Theme.live)
                Button("پاک کردن تاریخچهٔ شنیدن", role: .destructive) { confirmHistory = true }
                    .inactive(library.recents.isEmpty)
                    .foregroundStyle(library.recents.isEmpty ? Theme.secondaryText : Theme.live)
                Button("پاک کردن محل توقف پخش", role: .destructive) { confirmPositions = true }
                    .foregroundStyle(Theme.live)
            } header: {
                ListHeader(text: "داده‌های ذخیره‌شده")
            } footer: {
                FooterText("علاقه‌مندی‌ها، تاریخچه و محل توقف پخش از راه iCloud میان آیفون، آی‌پد و اپل واچ شما همگام می‌شوند. دانلودها فقط روی همین دستگاه‌اند.")
            }

            Section {
                // Version numbers stay in Latin digits, left to right: Persian zero is a dot and would read wrong.
                LabeledContent("نسخه", value: "\u{2066}" + (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-") + "\u{2069}")
                Link(destination: URL(string: "https://github.com/majidkabir/iranseda-ios")!) {
                    Label("کد برنامه در گیت‌هاب", systemImage: "chevron.left.forwardslash.chevron.right")
                }
            } header: {
                ListHeader(text: "درباره")
            } footer: {
                FooterText("این برنامه (\u{2068}Seda+\u{2069}) غیررسمی و متن‌باز است. صداها و تصویرها از سرویس عمومی ایران‌صدا می‌آیند و از آنِ صاحبانشان‌اند.")
            }
        }
        .readableWidth()
        .modifier(SoftBottomEdge())
        .navigationTitle("تنظیمات")
        .adaptiveLargeTitle()
        .task {
            imageBytes = await ImageStore.shared.diskBytes()
            cacheShown = imageBytes > 0
        }
        .confirmationDialog("همهٔ فایل‌های دانلودشده حذف شوند؟", isPresented: $confirmDownloads, titleVisibility: .visible) {
            Button("حذف همه", role: .destructive) { downloads.deleteAll() }
            Button("انصراف", role: .cancel) {}
        }
        .confirmationDialog("تاریخچهٔ شنیدن پاک شود؟", isPresented: $confirmHistory, titleVisibility: .visible) {
            Button("پاک کردن", role: .destructive) { library.clearRecents() }
            Button("انصراف", role: .cancel) {}
        }
        .confirmationDialog("محل توقف همهٔ کتاب‌ها و برنامه‌ها پاک شود؟", isPresented: $confirmPositions, titleVisibility: .visible) {
            Button("پاک کردن", role: .destructive) {
                Player.clearResumePositions()
                Haptics.success()
            }
            Button("انصراف", role: .cancel) {}
        }
    }
}

/// iOS 18+: a page-sized sheet, so a long form is not cut off.
private struct PageSizedSheet: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.presentationSizing(.page)
        } else {
            content
        }
    }
}

private struct FavoriteGroup {
    let title: String
    let items: [SavedItem]
}
