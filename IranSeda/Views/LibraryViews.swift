import SwiftUI

/// Favourites, downloads and listening history.
struct LibraryView: View {
    private enum Part: String, CaseIterable {
        case favorites = "علاقه‌مندی‌ها"
        case downloads = "دانلودها"
        case recents = "تاریخچه"
    }

    @EnvironmentObject private var library: Library
    @EnvironmentObject private var downloads: DownloadStore
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var nav: AppNav
    @State private var part: Part
    @State private var showSettings = Demo.screen == "settings"
    @State private var editMode: EditMode = .inactive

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
            Picker("بخش", selection: $part) {
                ForEach(Part.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, Theme.gutter)
            .padding(.vertical, 8)
            .readableWidth()

            switch part {
            case .favorites: favorites
            case .downloads: downloadList
            case .recents: recents
            }
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("کتابخانه")
        .toolbar {
            if part == .favorites && library.favorites.count > 1 {
                ToolbarItem(placement: .topBarLeading) {
                    Button(editMode.isEditing ? "تمام" : "ترتیب") {
                        withAnimation { editMode = editMode.isEditing ? .inactive : .active }
                    }
                    .fontWeight(editMode.isEditing ? .semibold : .regular)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { showSettings = true } label: { Image(systemName: "gearshape") }
                    .accessibilityLabel("تنظیمات")
            }
        }
        .navigationDestination(isPresented: $showSettings) { SettingsView() }
    }

    @ViewBuilder private var favorites: some View {
        if library.favorites.isEmpty {
            ContentUnavailableView("هنوز چیزی اضافه نکرده‌اید", systemImage: "heart",
                                   description: Text("در صفحهٔ هر شبکه یا کتاب، قلب را بزنید تا اینجا بماند."))
        } else {
            List {
                Section {
                    ForEach(library.favorites) { item in
                        SavedRow(item: item)
                            .deleteSwipe { library.toggleFavorite(item) }
                    }
                    .onMove { library.moveFavorites(from: $0, to: $1) }
                } footer: {
                    Text(Format.fa(library.favorites.count) + " مورد · برای تغییر ترتیب، «ترتیب» را بزنید")
                }
            }
            .listStyle(.insetGrouped)
            .environment(\.editMode, $editMode)
            .readableWidth()
        }
    }

    @ViewBuilder private var recents: some View {
        if library.recents.isEmpty {
            ContentUnavailableView("هنوز چیزی گوش نکرده‌اید", systemImage: "clock",
                                   description: Text("هر چه پخش کنید اینجا می‌ماند تا از همان‌جا ادامه دهید."))
        } else {
            List {
                Section {
                    ForEach(library.recents) { item in
                        HistoryRow(item: item)
                            .deleteSwipe { library.removeRecent(item) }
                    }
                } footer: {
                    Text("برای حذف، ردیف را بکشید.")
                }
            }
            .listStyle(.insetGrouped)
            .readableWidth()
        }
    }

    @ViewBuilder private var downloadList: some View {
        let active = downloads.active.values.sorted { $0.title < $1.title }
        if downloads.items.isEmpty && active.isEmpty {
            ContentUnavailableView("دانلودی ندارید", systemImage: "arrow.down.circle",
                                   description: Text("در صفحهٔ هر کتاب یا برنامه، دکمهٔ دانلود کنار هر بخش را بزنید تا بدون اینترنت گوش کنید."))
        } else {
            let albums = Dictionary(grouping: downloads.items, by: \.album)
            let order = downloads.items.map(\.album).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
            List {
                if !active.isEmpty {
                    Section("در حال دانلود") {
                        ForEach(active) { item in
                            HStack(spacing: 12) {
                                Artwork(link: item.image, title: item.album, symbol: "headphones")
                                    .frame(width: 44, height: 44)
                                    .clipShape(RoundedRectangle(cornerRadius: 9))
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(item.title).font(.body.weight(.medium)).lineLimit(1)
                                    ProgressView(value: downloads.progress[item.id] ?? 0).tint(.accentColor)
                                }
                                Button { downloads.cancel(key: item.id) } label: {
                                    Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary)
                                        .frame(width: 44, height: 44)
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("لغو دانلود")
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityValue(Format.fa(Int((downloads.progress[item.id] ?? 0) * 100)) + " درصد")
                        }
                    }
                }
                ForEach(order, id: \.self) { album in
                    Section {
                        ForEach(albums[album] ?? []) { item in
                            Button { play(item) } label: { DownloadRow(item: item) }
                                .buttonStyle(.plain)
                                .deleteSwipe { downloads.delete(item) }
                        }
                    } header: {
                        Text(album)
                    }
                }
                Section {
                } footer: {
                    Text(Format.fa(downloads.items.count) + " بخش · " + Format.bytes(downloads.totalBytes))
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .listStyle(.insetGrouped)
            .readableWidth()
        }
    }

    /// Plays a saved file, with the other downloaded files of the same album queued around it.
    @MainActor private func play(_ item: DownloadedItem) {
        Haptics.tap()
        let album = downloads.items.filter { $0.album == item.album }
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
        player.play(detail, at: album.firstIndex { $0.id == item.id } ?? 0)
        nav.showPlayer = true
    }
}

private struct DownloadRow: View {
    let item: DownloadedItem
    @EnvironmentObject private var player: Player

    var body: some View {
        let current = player.album?.itemid == "download-" + item.album && player.track?.FileID == item.id
        HStack(spacing: 12) {
            PlayGlyph(playing: player.isPlaying, active: current)
            VStack(alignment: .leading, spacing: 2) {
                Text(item.title).font(.body.weight(current ? .semibold : .regular)).lineLimit(1)
                    .foregroundStyle(current ? Color.accentColor : Color.primary)
                Text([Format.duration(ms: item.durationMs), item.bytes.map(Format.bytes) ?? ""]
                    .filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption.monospacedDigit()).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 0)
        }
        .frame(minHeight: 48)
        .contentShape(Rectangle())
    }
}

/// A favourite: opens its page.
private struct SavedRow: View {
    let item: SavedItem

    private var kindLabel: String {
        switch item.kind {
        case .channel: return "شبکهٔ رادیویی"
        case .home: return "سریال"
        case .detail, .play: return item.subtitle
        }
    }

    var body: some View {
        NavigationLink { SavedItemDestination(item: item) } label: {
            HStack(spacing: 12) {
                Artwork(link: item.image, title: item.title, symbol: Self.symbol(item.kind), fit: item.kind == .channel)
                    .frame(width: 48, height: 48)
                    .clipShape(item.kind == .channel ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 10)))
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title).font(.body.weight(.medium)).lineLimit(1)
                    if !kindLabel.isEmpty {
                        Text(kindLabel).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
            }
            .frame(minHeight: 48)
        }
    }

    static func symbol(_ kind: SavedItem.Kind) -> String {
        switch kind {
        case .channel: return "dot.radiowaves.left.and.right"
        case .home: return "square.stack.fill"
        case .detail, .play: return "headphones"
        }
    }
}

/// Something you listened to: one tap goes on from where you stopped.
private struct HistoryRow: View {
    let item: SavedItem
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var nav: AppNav

    var body: some View {
        let done = Player.progress(for: item)
        let when = library.lastPlayed(item).map(Format.ago) ?? ""
        let meta = [item.kind == .channel ? "رادیو" : item.subtitle, when].filter { !$0.isEmpty }.joined(separator: " · ")
        Group {
            if item.kind == .home {
                NavigationLink { SavedItemDestination(item: item) } label: { content(done: done, meta: meta) }
            } else {
                AsyncButton {
                    if player.isOn(item) { player.toggle() } else { try await Playback.play(saved: item) }
                    nav.showPlayer = true
                } label: {
                    content(done: done, meta: meta)
                }
                .buttonStyle(.plain)
            }
        }
        .accessibilityHint(item.kind == .home ? "" : "برای ادامه پخش بزنید")
    }

    private func content(done: Double?, meta: String) -> some View {
        HStack(spacing: 12) {
            Artwork(link: item.image, title: item.title, symbol: SavedRow.symbol(item.kind), fit: item.kind == .channel)
                .frame(width: 48, height: 48)
                .clipShape(item.kind == .channel ? AnyShape(Circle()) : AnyShape(RoundedRectangle(cornerRadius: 10)))
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.body.weight(.medium)).lineLimit(1)
                HStack(spacing: 6) {
                    if let done, done < 0.99 {
                        ProgressLine(value: done).frame(width: 40, height: 4)
                    } else if let done, done >= 0.99 {
                        Image(systemName: "checkmark.circle.fill").font(.caption).foregroundStyle(Color.accentColor)
                    }
                    Text(meta).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
            Spacer(minLength: 0)
            if item.kind != .home {
                Image(systemName: "play.fill").font(.footnote).foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: 48)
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

    var body: some View {
        Form {
            Section("پخش") {
                Picker("سرعت پخش", selection: Binding(get: { player.rate }, set: { player.setRate($0) })) {
                    ForEach(Player.speeds, id: \.self) { Text(NowPlayingView.speedLabel($0)).tag($0) }
                }
            }

            Section {
                LabeledContent("دانلودها", value: Format.bytes(downloads.totalBytes))
                if imageBytes > 0 {
                    LabeledContent("حافظهٔ موقت تصاویر", value: Format.bytes(imageBytes))
                    Button("پاک کردن حافظهٔ موقت تصاویر") {
                        Task {
                            await ImageStore.shared.clear()
                            imageBytes = await ImageStore.shared.diskBytes()
                            Haptics.success()
                        }
                    }
                }
            } header: {
                Text("فضای دستگاه")
            }

            Section {
                Button("حذف همهٔ دانلودها", role: .destructive) { confirmDownloads = true }
                    .disabled(downloads.items.isEmpty)
                Button("پاک کردن تاریخچهٔ شنیدن", role: .destructive) { confirmHistory = true }
                    .disabled(library.recents.isEmpty)
                Button("پاک کردن جای توقف همهٔ فایل‌ها", role: .destructive) { confirmPositions = true }
            } footer: {
                Text("علاقه‌مندی‌ها، تاریخچه و جای توقف با iCloud میان آیفون و ساعت شما یکی می‌شوند. دانلودها فقط روی همین دستگاه‌اند.")
            }

            Section("درباره") {
                LabeledContent("نسخه", value: Format.fa(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-"))
                Link(destination: URL(string: "https://github.com/majidkabir/iranseda-ios")!) {
                    Label("کد برنامه در گیت‌هاب", systemImage: "chevron.left.forwardslash.chevron.right")
                }
                Text("Seda+ برنامه‌ای غیررسمی و متن‌باز است. صدا و تصویرها از سرویس عمومی ایران‌صدا می‌آیند و از آنِ صاحبانشان‌اند.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .readableWidth()
        .navigationTitle("تنظیمات")
        .task { imageBytes = await ImageStore.shared.diskBytes() }
        .confirmationDialog("همهٔ فایل‌های دانلودشده حذف شوند؟", isPresented: $confirmDownloads, titleVisibility: .visible) {
            Button("حذف همه", role: .destructive) { downloads.deleteAll() }
            Button("انصراف", role: .cancel) {}
        }
        .confirmationDialog("تاریخچهٔ شنیدن پاک شود؟", isPresented: $confirmHistory, titleVisibility: .visible) {
            Button("پاک کردن", role: .destructive) { library.clearRecents() }
            Button("انصراف", role: .cancel) {}
        }
        .confirmationDialog("جای توقف همهٔ فایل‌ها پاک شود؟ کتاب‌ها از اول پخش می‌شوند.", isPresented: $confirmPositions, titleVisibility: .visible) {
            Button("پاک کردن", role: .destructive) {
                Player.clearResumePositions()
                Haptics.success()
            }
            Button("انصراف", role: .cancel) {}
        }
    }
}
