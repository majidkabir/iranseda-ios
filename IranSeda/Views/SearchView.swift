import SwiftUI

struct SearchView: View {
    @StateObject private var model = SearchModel()
    @EnvironmentObject private var player: Player
    @State private var query: String
    @AppStorage("search.recent") private var recentText = ""
    @State private var hubs: [Hub] = []
    @State private var pageFor: String?
    @State private var submitted = false
    @Environment(\.horizontalSizeClass) private var sizeClass
    private let preview = 5

    private var recent: [String] { recentText.split(separator: "\n").map(String.init) }

    init(initialQuery: String = "") {
        _query = State(initialValue: initialQuery)
    }

    var body: some View {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let stations = model.matchingChannels(trimmed)
        let found = model.hubs.filter { !$0.boxes.isEmpty }
        let failed = model.hubs.filter(\.failed)
        Group {
            if trimmed.count < 2 {
                // Before typing: recent searches, then the collections to browse.
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        if !recent.isEmpty {
                            VStack(alignment: .leading, spacing: 8) {
                                SectionHeader(title: "جست‌وجوهای اخیر")
                                VStack(spacing: 0) {
                                    ForEach(recent, id: \.self) { text in
                                        HStack {
                                            Button { query = text } label: {
                                                Label(text, systemImage: "clock.arrow.circlepath")
                                                    .foregroundStyle(.primary)
                                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                                    .contentShape(Rectangle())
                                            }
                                            .buttonStyle(.plain)
                                            Button { recentText = recent.filter { $0 != text }.joined(separator: "\n") } label: {
                                                Image(systemName: "xmark").font(.vz(.caption, .bold)).foregroundStyle(Theme.secondaryText)
                                                    .frame(width: 44, height: 44)
                                            }
                                            .buttonStyle(.plain)
                                            .accessibilityLabel("حذف «" + text + "»")
                                        }
                                        .padding(.horizontal, Theme.gutter)
                                    }
                                }
                            }
                        }
                        if !hubs.isEmpty {
                            VStack(alignment: .leading, spacing: 12) {
                                SectionHeader(title: "مرور")
                                HubGrid(hubs: hubs)
                            }
                        }
                    }
                    .padding(.vertical, 12)
                }
                .readableWidth(1000)
                .background(Color(.systemGroupedBackground).ignoresSafeArea())
            } else if stations.isEmpty && found.isEmpty && !model.isSearching && model.searched == trimmed {
                if failed.isEmpty {
                    NoResults(text: trimmed)
                } else {
                    ContentUnavailableView {
                        Label("اتصال برقرار نشد", systemImage: "wifi.exclamationmark")
                    } description: {
                        Text("جست‌وجو کامل نشد؛ دوباره تلاش کنید.")
                    } actions: {
                        Button("تلاش دوباره") { retry(trimmed) }.buttonStyle(ProminentButtonStyle())
                    }
                }
            } else {
                List {
                    if !stations.isEmpty {
                        Section(header: ListHeader(text: "شبکه‌های رادیویی")) {
                            // A few stations, then a link: books and programmes should not be pushed off the screen.
                            ForEach(stations.prefix(3)) { channel in
                                StationRow(channel: channel) { pageFor = channel.id }
                            }
                            if stations.count > 3 {
                                NavigationLink {
                                    List {
                                        ForEach(stations) { channel in StationRow(channel: channel) { pageFor = channel.id } }
                                    }
                                    .listStyle(.insetGrouped)
            .modifier(SoftBottomEdge())
                                    .navigationTitle("شبکه‌ها")
                                    .navigationBarTitleDisplayMode(.inline)
                                } label: {
                                    Label("همهٔ " + Format.fa(stations.count) + " شبکه", systemImage: "list.bullet")
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                    ForEach(found) { hub in
                        Section(header: ListHeader(text: hub.title)) {
                            ForEach(Array(hub.boxes.prefix(preview).enumerated()), id: \.offset) { _, box in
                                NavigationLink {
                                    // Opening a result counts as using the search: remember it then.
                                    LinkDestination(urlType: box.URLType, url: box.URL, title: box.title)
                                        .onAppear { remember(trimmed) }
                                } label: {
                                    row(image: box.image, title: box.title, subtitle: box.subtitle, symbol: "headphones",
                                        urlType: box.URLType, link: box.URL)
                                }
                                .favoriteSwipe(box)
                            }
                            if hub.boxes.count > preview || hub.hasMore {
                                NavigationLink {
                                    FeedScreen(url: hub.link, title: "«\(trimmed)» در \(hub.title)", asList: true)
                                } label: {
                                    Label(hub.hasMore ? "همهٔ نتایج" : "همهٔ \(Format.fa(hub.boxes.count)) نتیجه", systemImage: "list.bullet")
                                        .foregroundStyle(.tint)
                                }
                            }
                        }
                    }
                    if model.isSearching || model.searched != trimmed {
                        Section {
                            HStack(spacing: 10) {
                                ProgressView()
                                Text(progressText).foregroundStyle(Theme.secondaryText)
                            }
                            .frame(maxWidth: .infinity, alignment: .center)
                            .listRowBackground(Color.clear)
                        }
                    }
                }
                .listStyle(.insetGrouped)
            .modifier(SoftBottomEdge())
                .readableWidth()
            }
        }
        .modifier(SearchField(text: $query, regular: sizeClass == .regular))
        .autocorrectionDisabled()
        .onSubmit(of: .search) { submitted = true; model.search(query) }
        // Playing a station from the results also counts as using the search.
        .onChange(of: player.source?.ref) { _, ref in
            let text = query.trimmingCharacters(in: .whitespaces)
            if let ref, text.count >= 2, model.matchingChannels(text).contains(where: { $0.id == ref }) { remember(text) }
        }
        .navigationTitle("جست‌وجو")
        .adaptiveLargeTitle()
        .task { await model.prepare() }
        .task {
            if hubs.isEmpty, let config = try? await API.get(InitConfig.self, API.initPath) {
                hubs = config.Base.filter { $0.isCollection }
            }
        }
        .navigationDestination(item: $pageFor) { id in
            if let channel = model.matchingChannels(trimmed).first(where: { $0.id == id }) { ChannelView(channel: channel) }
        }
        // Search a moment after typing stops, so each keystroke is not a request.
        .task(id: query) {
            try? await Task.sleep(nanoseconds: 350_000_000)
            if !Task.isCancelled { model.search(query) }
        }
        .onChange(of: model.isSearching) { _, searching in
            guard !searching, model.searched == trimmed, trimmed.count >= 2 else { return }
            let count = stations.count + found.reduce(0) { $0 + $1.boxes.count }
            // VoiceOver hears when results arrive.
            AccessibilityNotification.Announcement(count == 0 ? "نتیجه‌ای پیدا نشد" : Format.fa(count) + " نتیجه").post()
            if submitted && count > 0 { remember(trimmed) }
            submitted = false
        }
    }

    /// Keeps searches you sent or used, and only those that found something; newest first.
    private func remember(_ text: String) {
        let t = text.trimmingCharacters(in: .whitespaces)
        guard t.count >= 2, !Demo.isOn else { return }
        var list = recent.filter { $0 != t }
        list.insert(t, at: 0)
        recentText = list.prefix(8).joined(separator: "\n")
    }

    private var progressText: String {
        if let hub = model.hubs.first(where: \.isLoading) { return "در حال جست‌وجو در \(hub.title)…" }
        return "در حال جست‌وجو…"
    }

    private func retry(_ text: String) {
        model.search("")
        model.search(text)
    }

    private func row(image: String, title: String, subtitle: String, symbol: String,
                     urlType: String = "", link: String = "", fit: Bool = false) -> some View {
        HStack(spacing: 12) {
            Artwork(link: image, title: "", symbol: symbol, fit: fit)
                .frame(width: 48, height: 48)
                .clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.vz(.body, .medium)).lineLimit(2)
                if !subtitle.isEmpty {
                    Text(subtitle).font(.vz(.caption)).foregroundStyle(Theme.secondaryText).lineLimit(1)
                }
                VoiceLine(urlType: urlType, link: link)
            }
        }
    }
}

/// iPad keeps the query on screen (the toolbar search collapses it to a magnifier there).
private struct SearchField: ViewModifier {
    @Binding var text: String
    let regular: Bool
    func body(content: Content) -> some View {
        if regular {
            content.searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: "کتاب، راوی، برنامه، شبکه…")
        } else {
            content.searchable(text: $text, prompt: "کتاب، راوی، برنامه، شبکه…")
        }
    }
}
