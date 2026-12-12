import SwiftUI

@main
struct IranSedaApp: App {
    @StateObject private var player = Player.shared
    @StateObject private var downloads = DownloadStore.shared
    @StateObject private var library = Library.shared

    init() {
        URLCache.shared = URLCache(memoryCapacity: 16 << 20, diskCapacity: 64 << 20)
        Typography.apply()
        Task.detached(priority: .background) { await ImageStore.shared.prune() }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(player)
                .environmentObject(downloads)
                .environmentObject(library)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "fa"))
        }
    }
}

enum RootTab: Hashable {
    case home, radio, library, search
    case hub(String)
}

/// App-wide navigation requests (open the player, jump to a tab).
@MainActor
final class AppNav: ObservableObject {
    @Published var showPlayer = false
    @Published var tab: RootTab = .home
}

struct RootView: View {
    @EnvironmentObject private var player: Player
    @Environment(\.horizontalSizeClass) private var sizeClass
    @StateObject private var nav = AppNav()
    @State private var linkFailure: String?
    @State private var hubs: [Hub] = []
    @Namespace private var playerZoom

    init() {}

    var body: some View {
        tabs
            .environmentObject(nav)
            // The tab-based TabView does not pass the asset accent on to its pages: set it here.
            .tint(Self.accent)
            .accentColor(Self.accent)
            .sheet(isPresented: $nav.showPlayer) {
                NowPlayingView()
                    .environmentObject(nav)
                    .tint(Self.accent)
                    .accentColor(Self.accent)
                    .presentationDragIndicator(.visible)
                    .modifier(PlayerPresentation(namespace: playerZoom))
            }
            .task {
                switch Demo.screen {
                case "radio": nav.tab = .radio
                case "library", "downloads", "recents", "settings": nav.tab = .library
                case "search": nav.tab = .search
                default: break
                }
                await prepareDemo()
            }
            .task {
                if let config = try? await API.get(InitConfig.self, API.initPath) {
                    hubs = config.Base.filter { $0.UrlType == "base" && !$0.tabs.isEmpty }
                }
            }
            .onOpenURL { url in open(url) }
            .alert("پخش نشد", isPresented: Binding(
                get: { linkFailure != nil || player.failure != nil },
                set: { if !$0 { linkFailure = nil; player.failure = nil } })) {
                Button("باشه", role: .cancel) {}
            } message: {
                Text(linkFailure ?? player.failure ?? "")
            }
    }

    static let accent = Color("AccentColor")

    @ViewBuilder private var tabs: some View {
        if #available(iOS 18, *) {
            TabView(selection: $nav.tab) {
                Tab("خانه", systemImage: "house.fill", value: RootTab.home) {
                    page { demoRoot ?? AnyView(HomeView()) }
                }
                Tab("رادیو", systemImage: "dot.radiowaves.left.and.right", value: RootTab.radio) {
                    page { RadioView() }
                }
                Tab("کتابخانه", systemImage: "books.vertical.fill", value: RootTab.library) {
                    page { LibraryView() }
                }
                // On iPad the sidebar lists every collection; on iPhone they stay on Home.
                if !hubs.isEmpty && sizeClass == .regular {
                    TabSection("کتاب، پادکست و بیشتر") {
                        ForEach(hubs) { hub in
                            Tab(hub.title, systemImage: hub.symbol ?? "rectangle.stack.fill", value: RootTab.hub(hub.Id)) {
                                page { HubView(hub: hub) }
                            }
                            .defaultVisibility(.hidden, for: .tabBar)
                        }
                    }
                }
                Tab("جست‌وجو", systemImage: "magnifyingglass", value: RootTab.search, role: .search) {
                    page { SearchView(initialQuery: Demo.screen == "search" ? (UserDefaults.standard.string(forKey: "query") ?? "رادیو") : "") }
                }
            }
            .tabViewStyle(.sidebarAdaptable)
            .modifier(MiniPlayerHost(namespace: playerZoom))
        } else {
            TabView(selection: $nav.tab) {
                page { demoRoot ?? AnyView(HomeView()) }
                    .tabItem { Label("خانه", systemImage: "house.fill") }
                    .tag(RootTab.home)
                page { RadioView() }
                    .tabItem { Label("رادیو", systemImage: "dot.radiowaves.left.and.right") }
                    .tag(RootTab.radio)
                page { LibraryView() }
                    .tabItem { Label("کتابخانه", systemImage: "books.vertical.fill") }
                    .tag(RootTab.library)
                page { SearchView() }
                    .tabItem { Label("جست‌وجو", systemImage: "magnifyingglass") }
                    .tag(RootTab.search)
            }
        }
    }

    /// Widget taps arrive as sedaplus://open?id=<saved item id>: play that item and show the player.
    @MainActor private func open(_ url: URL) {
        guard url.scheme == WidgetSnapshot.scheme,
              let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "id" })?.value,
              let item = Library.shared.item(withID: id) else { return }
        if item.kind == .home { nav.tab = .library; return }
        Task {
            do {
                try await Playback.play(saved: item)
                nav.showPlayer = true
            } catch {
                linkFailure = Format.message(for: error)
            }
        }
    }

    private func page<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        NavigationStack { content() }
            .modifier(LegacyMiniPlayer(namespace: playerZoom))
    }

    /// Deep screens chosen by launch argument (`-screen channel`), with or without `-demo YES`.
    private var demoRoot: AnyView? {
        switch Demo.screen {
        case "channel": return AnyView(ChannelLoader(id: "12"))
        case "hub": return AnyView(HubLoader())
        case "detail": return AnyView(DetailView(url: Demo.isOn ? "/book/Details/?g=1" : "/book/Details/?VALID=TRUE&g=730197"))
        case "serial": return AnyView(HomeInfoView(url: "/book/serialhome/?p=1", title: "قصه‌های جزیره"))
        case "episodes": return AnyView(EpisodesView(url: "/radio/programArchiveList/?ch=12", title: "قسمت‌ها"))
        default: return nil
        }
    }

    @MainActor private func prepareDemo() async {
        guard Demo.isOn, Demo.screen != "empty" else { return }
        let live = Demo.screen == "playerlive"
        if live {
            if let list = try? await API.get(RadioList.self, API.radioPath), let channel = list.channels.first(where: { $0.id == "12" }) {
                try? await Playback.playLive(channel)
            }
        } else {
            let saved = SavedItem(kind: .detail, url: "/book/Details/?g=1", title: "نام من سرخ", subtitle: "کتاب گویا", image: "")
            try? await Playback.play(link: "/book/Details/?g=1", source: saved)
            player.jump(to: 1)
        }
        if Demo.screen.hasPrefix("player") { nav.showPlayer = true }
    }
}

/// iOS 26: the mini player lives in the tab bar's own accessory slot, as in Apple Music.
private struct MiniPlayerHost: ViewModifier {
    let namespace: Namespace.ID
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var nav: AppNav

    func body(content: Content) -> some View {
        if #available(iOS 26.2, *) {
            content
                .tabViewBottomAccessory(isEnabled: player.album != nil) {
                    MiniPlayer(style: .accessory) { nav.showPlayer = true }
                        .matchedTransitionSource(id: "player", in: namespace)
                }
                .tabBarMinimizeBehavior(.onScrollDown)
        } else {
            content
        }
    }
}

/// Before iOS 26: the mini player as a floating bar above the tab bar of each page.
private struct LegacyMiniPlayer: ViewModifier {
    let namespace: Namespace.ID
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var nav: AppNav
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if #available(iOS 26.2, *) {
            content
        } else {
            content
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    if player.album != nil {
                        MiniPlayer(style: .floating) { nav.showPlayer = true }
                            .modifier(ZoomSource(namespace: namespace))
                            .padding(.horizontal, 10)
                            .padding(.bottom, 6)
                            .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .animation(.snappy, value: player.album != nil)
        }
    }
}

private struct ZoomSource: ViewModifier {
    let namespace: Namespace.ID
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.matchedTransitionSource(id: "player", in: namespace)
        } else {
            content
        }
    }
}

/// The player grows out of the mini player; on iPad it takes a page-sized sheet.
private struct PlayerPresentation: ViewModifier {
    let namespace: Namespace.ID
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content
                .navigationTransition(.zoom(sourceID: "player", in: namespace))
                .presentationSizing(.page)
        } else {
            content
        }
    }
}
