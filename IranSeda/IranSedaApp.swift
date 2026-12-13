import SwiftUI

@main
struct IranSedaApp: App {
    @UIApplicationDelegateAdaptor(SedaAppDelegate.self) private var appDelegate
    @StateObject private var player = Player.shared
    @StateObject private var downloads = DownloadStore.shared
    @StateObject private var library = Library.shared
    @State private var boldText = UIAccessibility.isBoldTextEnabled

    init() {
        URLCache.shared = URLCache(memoryCapacity: 16 << 20, diskCapacity: 64 << 20)
        Typography.apply()
        // Control Center, Lock Screen and widget buttons land here.
        ControlActions.resume = {
            // Something already loaded: carry on with it rather than reloading.
            if Player.shared.album != nil {
                if !Player.shared.isPlaying { Player.shared.toggle() }
            } else if let item = Library.shared.recents.first(where: { $0.kind != .home }) {
                try await Playback.play(saved: item)
            }
        }
        ControlActions.toggle = {
            if Player.shared.album != nil { Player.shared.toggle() }
            else if let item = Library.shared.recents.first(where: { $0.kind != .home }) { try await Playback.play(saved: item) }
        }
        ControlActions.setPlaying = { play in
            if play == Player.shared.isPlaying { return }
            if Player.shared.album != nil { Player.shared.toggle() }
            else if play, let item = Library.shared.recents.first(where: { $0.kind != .home }) { try await Playback.play(saved: item) }
        }
        ControlActions.playItem = { id in
            let library = Library.shared
            guard let item = (library.favorites + library.recents).first(where: { $0.id == id }) else { return }
            if Player.shared.isOn(item) { Player.shared.toggle() } else { try await Playback.play(saved: item) }
        }
        Task.detached(priority: .background) { await ImageStore.shared.prune() }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                // Vazirmatn for any text that does not name a font itself.
                .font(.vz(.body))
                // Bold Text changes which Vazirmatn faces are used: draw everything again.
                .id(boldText)
                // VoiceOver reads every label with a Persian voice (iOS has no Persian interface language to infer it from).
                .onAppear { UIApplication.shared.accessibilityLanguage = "fa-IR" }
                // Navigation titles and system controls take the new text size too.
                .onReceive(NotificationCenter.default.publisher(for: UIContentSizeCategory.didChangeNotification)) { _ in
                    Typography.apply()
                }
                .onReceive(NotificationCenter.default.publisher(for: UIAccessibility.boldTextStatusDidChangeNotification)) { _ in
                    Typography.apply()
                    boldText = UIAccessibility.isBoldTextEnabled
                }
                .environmentObject(player)
                .environmentObject(downloads)
                .environmentObject(library)
                .environment(\.layoutDirection, .rightToLeft)
                .environment(\.locale, Locale(identifier: "fa"))
        }
        .commands { PlaybackCommands(player: player) }
    }
}

/// iPad keyboard: space plays and pauses, arrows skip, as in Apple Podcasts.
private struct PlaybackCommands: Commands {
    @ObservedObject var player: Player
    var body: some Commands {
        CommandMenu("پخش") {
            Button(player.isPlaying ? "مکث" : "پخش") { player.toggle() }
                .keyboardShortcut(.space, modifiers: [])
                .disabled(player.album == nil)
            Button("۱۵ ثانیه عقب") { player.skip(-15) }
                .keyboardShortcut(.leftArrow, modifiers: .command)
                .disabled(player.album == nil || player.isLive)
            Button("۱۵ ثانیه جلو") { player.skip(15) }
                .keyboardShortcut(.rightArrow, modifiers: .command)
                .disabled(player.album == nil || player.isLive)
            Divider()
            Button("بخش قبلی") { player.previous() }
                .keyboardShortcut(.leftArrow, modifiers: [.command, .shift])
                .disabled(!player.hasPrevious)
            Button("بخش بعدی") { player.next() }
                .keyboardShortcut(.rightArrow, modifiers: [.command, .shift])
                .disabled(!player.hasNext)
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
    /// A page to open in the current tab (from the player's "go to book").
    @Published var pendingPage: SavedItem?
    /// A page to open once the player has finished closing (set by the player, then dismissed).
    var afterPlayerCloses: SavedItem?
}

/// Opens `AppNav.pendingPage` in the tab that is showing.
private struct PendingPageHost: ViewModifier {
    let tab: RootTab
    @EnvironmentObject private var nav: AppNav
    @State private var page: SavedItem?

    func body(content: Content) -> some View {
        content
            .navigationDestination(item: $page) { SavedItemDestination(item: $0) }
            .onChange(of: nav.pendingPage) { _, new in
                guard let new, nav.tab == tab else { return }
                page = new
                nav.pendingPage = nil
            }
    }
}

struct RootView: View {
    @EnvironmentObject private var player: Player
    @EnvironmentObject private var downloads: DownloadStore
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
            // Two-finger double tap plays and pauses from anywhere, as VoiceOver users expect.
            .accessibilityAction(.magicTap) { if player.album != nil { player.toggle() } }
            // The player takes the whole screen and grows out of the mini player, as in Music and
            // Podcasts on iOS 26; swiping down or the chevron closes it.
            .fullScreenCover(isPresented: $nav.showPlayer, onDismiss: {
                // "Go to book" from the player: push once the cover is gone, not on a guessed delay.
                if let page = nav.afterPlayerCloses {
                    nav.afterPlayerCloses = nil
                    nav.pendingPage = page
                }
            }) {
                playerScreen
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
                    hubs = config.Base.filter { $0.isCollection }
                }
                // Siri and Spotlight learn the station names for "Play <station> in Seda+".
                SedaShortcuts.updateAppShortcutParameters()
            }
            .onOpenURL { url in open(url) }
            // The player shows its own alert while it is open.
            .alert("پخش نشد", isPresented: Binding(
                get: { linkFailure != nil || (player.failure != nil && !nav.showPlayer) },
                set: { if !$0 { linkFailure = nil; player.failure = nil } })) {
                Button("باشه", role: .cancel) {}
            } message: {
                Text(linkFailure ?? player.failure ?? "")
            }
    }

    static let accent = Color("AccentColor")

    /// iOS 26.2+: one mini player in the tab bar's accessory. Before: one floating bar per tab.
    static func zoomSourceID(_ tab: RootTab) -> String {
        if #available(iOS 26.2, *) { return "player" }
        return "player-\(tab)"
    }

    private var playerScreen: some View {
        NowPlayingView()
            .font(.vz(.body))
            .environmentObject(nav)
            .tint(Self.accent)
            .accentColor(Self.accent)
            .modifier(PlayerPresentation(namespace: playerZoom, sourceID: Self.zoomSourceID(nav.tab)))
    }

    @ViewBuilder private var tabs: some View {
        if #available(iOS 18, *) {
            TabView(selection: $nav.tab) {
                Tab("خانه", systemImage: "house.fill", value: RootTab.home) {
                    page(.home) { demoRoot ?? AnyView(HomeView()) }
                }
                Tab("رادیو", systemImage: "dot.radiowaves.left.and.right", value: RootTab.radio) {
                    page(.radio) { RadioView() }
                }
                Tab("کتابخانه", systemImage: "books.vertical.fill", value: RootTab.library) {
                    page(.library) { LibraryView() }
                }

                // On iPad the sidebar lists every collection; on iPhone they stay on Home.
                if !hubs.isEmpty && sizeClass == .regular {
                    TabSection("کتاب، پادکست و بیشتر") {
                        ForEach(hubs) { hub in
                            Tab(hub.title, systemImage: hub.symbol ?? "rectangle.stack.fill", value: RootTab.hub(hub.Id)) {
                                page(.hub(hub.Id)) { HubView(hub: hub) }
                            }
                            .defaultVisibility(.hidden, for: .tabBar)
                        }
                    }
                    .defaultVisibility(.hidden, for: .tabBar)
                }
                Tab("جست‌وجو", systemImage: "magnifyingglass", value: RootTab.search, role: .search) {
                    page(.search) { SearchView(initialQuery: Demo.screen == "search" ? (UserDefaults.standard.string(forKey: "query") ?? "رادیو") : "") }
                }
            }
            .tabViewStyle(.sidebarAdaptable)
            .modifier(MiniPlayerHost(namespace: playerZoom))
        } else {
            TabView(selection: $nav.tab) {
                page(.home) { demoRoot ?? AnyView(HomeView()) }
                    .tabItem { Label("خانه", systemImage: "house.fill") }
                    .tag(RootTab.home)
                page(.radio) { RadioView() }
                    .tabItem { Label("رادیو", systemImage: "dot.radiowaves.left.and.right") }
                    .tag(RootTab.radio)
                page(.library) { LibraryView() }
                    .tabItem { Label("کتابخانه", systemImage: "books.vertical.fill") }
                    .tag(RootTab.library)
                page(.search) { SearchView() }
                    .tabItem { Label("جست‌وجو", systemImage: "magnifyingglass") }
                    .tag(RootTab.search)
            }
        }
    }

    /// Widget taps arrive as sedaplus://open?id=<saved item id>. A tap on the widget's body opens
    /// that item (its player if it is the one loaded, otherwise its page) and never starts sound
    /// by itself: only the widget's play button does that.
    @MainActor private func open(_ url: URL) {
        guard url.scheme == WidgetSnapshot.scheme,
              let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "id" })?.value,
              let item = Library.shared.item(withID: id) else { return }
        if player.isOn(item) { nav.showPlayer = true; return }
        nav.pendingPage = item
    }

    private func page<Content: View>(_ tab: RootTab, @ViewBuilder _ content: () -> Content) -> some View {
        NavigationStack {
            content()
                .modifier(PendingPageHost(tab: tab))
        }
        // On the stack, so pushed pages (Settings, a book, a station) get them too: a soft edge,
        // and room under the last row so nothing rests under the mini player.
        .modifier(SoftBottomEdge())
        .contentMargins(.bottom, player.album == nil ? 16 : 72, for: .scrollContent)
            .modifier(LegacyMiniPlayer(namespace: playerZoom, tab: tab))
    }

    /// Deep screens chosen by launch argument (`-screen channel`), with or without `-demo YES`.
    private var demoRoot: AnyView? {
        switch Demo.screen {
        case "channel": return AnyView(ChannelLoader(id: "12"))
        case "hub": return AnyView(HubLoader())
        case "detail": return AnyView(DetailView(url: Demo.isOn ? "/book/Details/?g=1" : "/book/Details/?VALID=TRUE&g=730197"))
        case "serial": return AnyView(HomeInfoView(url: "/book/serialhome/?p=1", title: "قصه‌های جزیره"))
        case "episodes": return AnyView(EpisodesView(url: "/radio/programArchiveList/?ch=12", title: "شب‌های تهران"))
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
                    AccessoryMiniPlayer { nav.showPlayer = true }
                        .matchedTransitionSource(id: "player", in: namespace)
                }
                .tabBarMinimizeBehavior(.onScrollDown)
        } else {
            content
        }
    }
}

/// Reads where the accessory sits: full width above the tab bar, or inline beside the minimised bar.
@available(iOS 26.2, *)
private struct AccessoryMiniPlayer: View {
    let open: () -> Void
    @Environment(\.tabViewBottomAccessoryPlacement) private var placement
    var body: some View {
        MiniPlayer(style: .accessory, compact: placement == .inline, open: open)
            // A light wash under the glass, so rows scrolling behind never read through the title.
            .background(Capsule().fill(Color(.systemBackground).opacity(0.5)))
    }
}

/// Before iOS 26: the mini player as a floating bar above the tab bar of each page.
private struct LegacyMiniPlayer: ViewModifier {
    let namespace: Namespace.ID
    /// Each tab's bar is its own zoom source, so the player grows from the one in sight.
    let tab: RootTab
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
                            .modifier(ZoomSource(namespace: namespace, id: "player-\(tab)"))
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
    let id: String
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content.matchedTransitionSource(id: id, in: namespace)
        } else {
            content
        }
    }
}

/// The player grows out of the mini player.
private struct PlayerPresentation: ViewModifier {
    let namespace: Namespace.ID
    let sourceID: String
    func body(content: Content) -> some View {
        if #available(iOS 18, *) {
            content
                .navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else {
            content
        }
    }
}

/// Wakes for downloads that finished while the app was closed, so they are saved and listed.
final class SedaAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
                     completionHandler: @escaping () -> Void) {
        guard identifier == DownloadStore.sessionID else { completionHandler(); return }
        Task { @MainActor in
            DownloadStore.backgroundCompletion = completionHandler
            _ = DownloadStore.shared
            _ = DownloadStore.session
        }
    }
}
