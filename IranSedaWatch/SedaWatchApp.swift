import SwiftUI

/// Seda+ on Apple Watch. It runs on its own: it talks to the service over the watch's Wi-Fi
/// or cellular connection and plays through Bluetooth headphones or the watch speaker.
@main
struct SedaWatchApp: App {
    @StateObject private var player = Player.shared
    @StateObject private var downloads = DownloadStore.shared
    @StateObject private var library = Library.shared
    @StateObject private var nav = WatchNav()

    init() {
        URLCache.shared = URLCache(memoryCapacity: 8 << 20, diskCapacity: 32 << 20)
        Task.detached(priority: .background) { await ImageStore.shared.prune() }
    }

    var body: some Scene {
        WindowGroup {
            BoldTextReader {
                WatchRoot()
                    .font(.vz(.body))
            }
                .environmentObject(player)
                .environmentObject(downloads)
                .environmentObject(library)
                .environmentObject(nav)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "fa"))
        }
    }
}

/// App-wide navigation state: the player opens by itself whenever something starts.
@MainActor
final class WatchNav: ObservableObject {
    @Published var showPlayer = false

    /// Runs a "play" action, then shows the player.
    func play(_ work: () async throws -> Void) async throws {
        try await work()
        showPlayer = true
    }
}

struct WatchRoot: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var nav: WatchNav

    var body: some View {
        NavigationStack {
            demoRoot ?? AnyView(WatchHome())
        }
        .sheet(isPresented: $nav.showPlayer) {
            // A sheet starts a new environment on the watch: set the direction again.
            PlayerScreen()
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "fa"))
        }
        .alert("پخش نشد", isPresented: Binding(
            get: { player.failure != nil },
            set: { if !$0 { player.failure = nil } })) {
            Button("باشه", role: .cancel) {}
        } message: {
            Text(player.failure ?? "")
        }
        .task { await prepareDemo() }
        // Complication taps arrive as sedaplus://open?id=<saved item id>.
        .onOpenURL { url in
            guard let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "id" })?.value,
                  let item = Library.shared.item(withID: id), item.kind != .home else { return }
            Task { try? await nav.play { try await Playback.play(saved: item) } }
        }
    }

    /// Screenshots open a screen directly with `-screen <name>`.
    private var demoRoot: AnyView? {
        switch Demo.screen {
        case "radio": return AnyView(StationsScreen())
        case "channel": return AnyView(ChannelLoader(id: "12"))
        case "hubs": return AnyView(HubsScreen())
        case "hub": return AnyView(HubLoader())
        case "detail": return AnyView(DetailScreen(url: Demo.isOn ? "/book/Details/?g=1" : "/book/Details/?VALID=TRUE&g=730197"))
        case "serial": return AnyView(SeriesScreen(url: "/book/serialhome/?p=1", title: "قصه‌های جزیره"))
        case "search": return AnyView(SearchScreen(initialQuery: UserDefaults.standard.string(forKey: "query") ?? "رادیو"))
        case "library": return AnyView(SavedScreen(part: .favorites))
        case "recents": return AnyView(SavedScreen(part: .recents))
        case "downloads": return AnyView(DownloadsScreen())
        case "settings": return AnyView(WatchSettings())
        default: return nil
        }
    }

    @MainActor private func prepareDemo() async {
        guard Demo.isOn, Demo.screen != "empty" else { return }
        let live = Demo.screen == "playerlive"
        try? await Playback.play(link: live ? "/radio/liveplayer/?CH=12" : "/book/Details/?g=1")
        if !live { player.jump(to: 1) }
        if Demo.screen.hasPrefix("player") { nav.showPlayer = true }
    }
}

/// First screen: what is playing, then the main sections.
struct WatchHome: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var library: Library
    @EnvironmentObject private var nav: WatchNav

    var body: some View {
        List {
            if player.album != nil {
                // Tinted with the item's own colour, as the player is, not a flat block of green.
                Button { nav.showPlayer = true } label: { NowPlayingRow() }
                    .listItemTint(Theme.tint(for: player.album?.displayTitle ?? "",
                                             symbol: player.isLive ? "dot.radiowaves.left.and.right" : "headphones").opacity(0.55))
            }
            if let last = library.recents.first, player.album == nil, last.kind != .home {
                Section(header: WatchHeader(text: "ادامهٔ شنیدن")) {
                    PlaySavedButton(item: last)
                }
            }
            // Favourite stations one tap away: playing "my station" is the main job on the wrist.
            let stations = library.favorites.filter { $0.kind == .channel }.prefix(3)
            if !stations.isEmpty {
                Section(header: WatchHeader(text: "شبکه‌های من")) {
                    ForEach(Array(stations)) { item in PlaySavedButton(item: item) }
                }
            }
            Section {
                NavigationLink { StationsScreen() } label: {
                    MenuLabel(title: "رادیو", symbol: "dot.radiowaves.left.and.right", color: .red)
                }
                NavigationLink { HubsScreen() } label: {
                    MenuLabel(title: "کتاب و پادکست", symbol: "books.vertical.fill", color: .purple)
                }
                NavigationLink { SearchScreen() } label: {
                    MenuLabel(title: "جست‌وجو", symbol: "magnifyingglass", color: .blue)
                }
            }
            Section {
                NavigationLink { SavedScreen(part: .favorites) } label: {
                    MenuLabel(title: "علاقه‌مندی‌ها", symbol: "heart.fill", color: .pink)
                }
                NavigationLink { SavedScreen(part: .recents) } label: {
                    MenuLabel(title: "تاریخچه", symbol: "clock.fill", color: .orange)
                }
                NavigationLink { DownloadsScreen() } label: {
                    MenuLabel(title: "دانلودها", symbol: "arrow.down.circle.fill", color: .green)
                }
                NavigationLink { WatchSettings() } label: {
                    MenuLabel(title: "تنظیمات", symbol: "gearshape.fill", color: .gray)
                }
            }
        }
        .navigationTitle("خانه")
        .accessibilityAction(.magicTap) { if player.album != nil { player.toggle() } }
    }
}

private struct MenuLabel: View {
    let title: String
    let symbol: String
    let color: Color

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: symbol)
                .accessibilityHidden(true)
                .font(.vz(.body, .semibold))
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(color.gradient, in: Circle())
            Text(title).lineLimit(2)
        }
        .padding(.vertical, 2)
    }
}

/// The "now playing" row at the top of Home.
struct NowPlayingRow: View {
    @EnvironmentObject private var player: Player

    var body: some View {
        HStack(spacing: 10) {
            Artwork(link: player.album?.cover ?? "", title: player.subtitle, symbol: player.isLive ? "dot.radiowaves.left.and.right" : "headphones")
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 8))
            // The book first, then the part: "نام من سرخ" over "فصل اول: من مرده‌ام".
            let book = player.isLive ? Format.dropLiveTag(player.title) : (player.album?.displayTitle ?? player.title)
            let part = player.isLive ? player.subtitle : (book == player.title ? player.subtitle : player.title)
            VStack(alignment: .leading, spacing: 1) {
                Text(book).font(.vz(.footnote, .semibold)).lineLimit(2)
                Text(part).font(.vz(.caption2)).foregroundStyle(.white.opacity(0.85)).lineLimit(1)
            }
            Spacer(minLength: 0)
            // A waveform while sound plays; a dim play sign when paused (not a pause button).
            Image(systemName: player.isPlaying ? "waveform" : "play.fill")
                .opacity(player.isPlaying ? 1 : 0.6)
                .waving(player.isPlaying)
                .foregroundStyle(.white)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel((player.isPlaying ? "در حال پخش: " : "متوقف: ") + player.title)
    }
}

/// Bold Text on the watch: Vazirmatn steps up one weight, and the screens draw again.
private struct BoldTextReader<Content: View>: View {
    @ViewBuilder let content: () -> Content
    @Environment(\.legibilityWeight) private var weight

    var body: some View {
        let bold = weight == .bold
        Font.boldText = bold
        return content().id(bold)
    }
}
