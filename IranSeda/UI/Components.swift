import AVKit
import SwiftUI

/// Vazirmatn, an open-source Persian face, for headings only; body text stays in the system font.
extension Font {
    static func display(_ style: Font.TextStyle, heavy: Bool = false) -> Font {
        let size: CGFloat
        switch style {
        case .largeTitle: size = 34
        case .title: size = 28
        case .title2: size = 23
        case .title3: size = 21
        case .headline: size = 18
        default: size = 17
        }
        return .custom(heavy ? "Vazirmatn-ExtraBold" : "Vazirmatn-Bold", size: size, relativeTo: style)
    }

    /// Body text in Vazirmatn, the same face as the headings, scaling with Dynamic Type.
    /// One Persian typeface across the app instead of Vazirmatn headings over SF Arabic text.
    static func vz(_ style: Font.TextStyle, _ weight: Font.Weight? = nil) -> Font {
        let size: CGFloat
        var w = weight
        switch style {
        case .largeTitle: size = 34
        case .title: size = 28
        case .title2: size = 22
        case .title3: size = 20
        case .headline: size = 17; w = w ?? .semibold
        case .subheadline: size = 15
        case .callout: size = 16
        // Persian at 11–12 pt is hard to read: the small styles are a point larger than SF's.
        case .footnote: size = 14
        case .caption: size = 13
        case .caption2: size = 12
        default: size = 17
        }
        let face: String
        switch w ?? .regular {
        case .medium: face = "Vazirmatn-Medium"
        case .semibold: face = "Vazirmatn-SemiBold"
        case .bold: face = "Vazirmatn-Bold"
        case .heavy, .black: face = "Vazirmatn-ExtraBold"
        default: face = "Vazirmatn-Regular"
        }
        return .custom(face, size: size, relativeTo: style)
    }
}

enum Typography {
    /// Navigation bar titles in Vazirmatn, scaled with the user's text size.
    static func apply() {
        if let large = UIFont(name: "Vazirmatn-Black", size: 34) {
            UINavigationBar.appearance().largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: large)]
        }
        if let inline = UIFont(name: "Vazirmatn-Bold", size: 17) {
            UINavigationBar.appearance().titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: inline)]
        }
    }
}

/// On iPad, keep reading columns to a comfortable width in the middle of a scrolling list,
/// while the list's background still runs edge to edge.
struct ReadableWidth: ViewModifier {
    var max: CGFloat = 720
    @Environment(\.horizontalSizeClass) private var sizeClass
    @State private var width: CGFloat = 0
    func body(content: Content) -> some View {
        if sizeClass == .regular {
            content
                .contentMargins(.horizontal, Swift.max(0, (width - max) / 2), for: .scrollContent)
                .onGeometryChange(for: CGFloat.self) { proxy in proxy.size.width } action: { width = $0 }
        } else {
            content
        }
    }
}

/// The same column for a view that does not scroll by itself.
struct ReadableFrame: ViewModifier {
    var max: CGFloat = 720
    @Environment(\.horizontalSizeClass) private var sizeClass
    func body(content: Content) -> some View {
        if sizeClass == .regular {
            content.frame(maxWidth: max).frame(maxWidth: .infinity)
        } else {
            content
        }
    }
}

extension View {
    func readableWidth(_ max: CGFloat = 720) -> some View { modifier(ReadableWidth(max: max)) }
    func readableFrame(_ max: CGFloat = 720) -> some View { modifier(ReadableFrame(max: max)) }
}

/// "No results" in Persian (the system version is English-only, as iOS has no Persian interface).
struct NoResults: View {
    let text: String
    var body: some View {
        ContentUnavailableView("نتیجه‌ای برای «\(text)» پیدا نشد", systemImage: "magnifyingglass",
                               description: Text("املای واژه را بررسی کنید یا واژهٔ دیگری بنویسید."))
    }
}

extension View {
    /// Swipe to delete with a Persian label.
    func deleteSwipe(_ action: @escaping () -> Void) -> some View {
        swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(role: .destructive, action: action) { Label("حذف", systemImage: "trash") }
        }
    }

}

struct SectionHeader<Destination: View>: View {
    let title: String
    var more: String = ""
    /// When set, "more" runs this (for example, switching tabs) instead of pushing `destination`.
    var action: (() -> Void)? = nil
    @ViewBuilder var destination: () -> Destination
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.display(sizeClass == .regular ? .title2 : .title3)).accessibilityAddTraits(.isHeader)
            Spacer()
            if !more.isEmpty {
                Group {
                    if let action {
                        Button(action: action) { moreLabel }
                    } else {
                        NavigationLink(destination: destination) { moreLabel }
                    }
                }
                .accessibilityLabel(more + "، " + title)
            }
        }
        .padding(.horizontal, Theme.gutter)
    }
}

extension SectionHeader {
    fileprivate var moreLabel: some View {
        HStack(spacing: 3) {
            Text(more)
            Image(systemName: "chevron.forward").font(.vz(.caption, .bold))
        }
        .font(.vz(.subheadline, .semibold))
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

extension SectionHeader where Destination == EmptyView {
    init(title: String) {
        self.init(title: title, more: "", destination: { EmptyView() })
    }
}

/// The system AirPlay / output picker.
struct RoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let view = AVRoutePickerView()
        view.prioritizesVideoDevices = false
        view.tintColor = .label
        view.activeTintColor = UIColor(named: "AccentColor")
        return view
    }
    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {}
}

/// Opens whatever a saved item points at.
struct SavedItemDestination: View {
    let item: SavedItem

    var body: some View {
        switch item.kind {
        case .detail, .play: DetailView(url: item.url)
        case .home: HomeInfoView(url: item.url, title: item.title)
        case .channel: ChannelLoader(id: item.ref)
        }
    }
}

/// Where a link leads, by the server's URL type.
/// 9 = playable item, 7 = serial or programme home, anything else = another list.
struct LinkDestination: View {
    let urlType: String
    let url: String
    let title: String

    var body: some View {
        switch urlType {
        case "9": DetailView(url: url)
        case "7": HomeInfoView(url: url, title: title)
        default: FeedScreen(url: url, title: title)
        }
    }
}

struct FavoriteButton: View {
    let item: SavedItem
    @EnvironmentObject private var library: Library

    var body: some View {
        let on = library.isFavorite(item)
        Button {
            Haptics.tap()
            withAnimation(.snappy) { library.toggleFavorite(item) }
        } label: {
            Image(systemName: on ? "heart.fill" : "heart")
                .foregroundStyle(on ? Color.red : Color.accentColor)
                .symbolEffect(.bounce, value: on)
        }
        .accessibilityLabel(on ? "حذف از علاقه‌مندی‌ها" : "افزودن به علاقه‌مندی‌ها")
    }
}

/// A small "راوی: …" line for a list item. The name comes from the item's own page, looked up
/// in the background the first time the item is on screen.
struct VoiceLine: View {
    let urlType: String
    let link: String
    /// Keep the line's height while the name is unknown, so a shelf does not jump when it arrives.
    var reserveSpace = false
    @State private var text: String?

    var body: some View {
        if CreditStore.applies(urlType: urlType, link: link) {
            let line = text ?? CreditStore.cachedVoiceLine(link) ?? ""
            // On narrow cards the role word goes: "با صدای رضا جهانی".
            let shown = reserveSpace ? Self.compact(line) : line
            Group {
                if !shown.isEmpty {
                    Text(shown)
                        .font(.vz(.caption))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                        .transition(.opacity)
                } else if reserveSpace {
                    Text(" ").font(.vz(.caption)).accessibilityHidden(true)
                }
            }
            .task(id: link) {
                if let hit = CreditStore.cachedVoiceLine(link) { text = hit; return }
                // Rows that are only scrolled past do not need a lookup.
                try? await Task.sleep(nanoseconds: 400_000_000)
                if Task.isCancelled { return }
                let found = await CreditStore.shared.voiceLine(for: link)
                if !Task.isCancelled { withAnimation(.easeOut(duration: 0.2)) { text = found } }
            }
        }
    }

    static func compact(_ line: String) -> String {
        guard let colon = line.range(of: ": ") else { return line }
        let names = String(line[colon.upperBound...])
        return names.isEmpty ? "" : "با صدای " + names
    }
}

/// Swipe a row to add it to favourites, or to take it out again.
private struct FavoriteSwipe: ViewModifier {
    let box: FeedBox
    @EnvironmentObject private var library: Library

    func body(content: Content) -> some View {
        if let item = box.saved {
            let on = library.isFavorite(item)
            content.swipeActions(edge: .trailing, allowsFullSwipe: true) {
                Button {
                    Haptics.tap()
                    library.toggleFavorite(item)
                } label: {
                    Label(on ? "حذف از علاقه‌مندی‌ها" : "علاقه‌مندی", systemImage: on ? "heart.slash" : "heart")
                }
                .tint(on ? .gray : .red)
            }
        } else {
            content
        }
    }
}

extension View {
    func favoriteSwipe(_ box: FeedBox) -> some View { modifier(FavoriteSwipe(box: box)) }

    /// Rows in a plain scroll view only answer swipes from iOS 27 on; lists always do.
    @ViewBuilder func swipeHost() -> some View {
        if #available(iOS 27, *) {
            swipeActionsContainer()
        } else {
            self
        }
    }
}

/// A download in progress: a ring that fills, with a stop square to cancel. Used on the book page and in the Library.
struct DownloadRing: View {
    let fraction: Double
    let title: String
    let cancel: () -> Void

    var body: some View {
        Button(action: cancel) {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 3)
                Circle().trim(from: 0, to: max(0.03, fraction))
                    .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Image(systemName: "stop.fill").font(.system(size: 9)).foregroundStyle(.tint)
            }
            .frame(width: 24, height: 24)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("لغو دانلود " + title)
        .accessibilityValue(Format.fa(Int(fraction * 100)) + " درصد")
    }
}

/// Tab roots: a large title (on iPad the floating tab bar hides an inline one).
struct AdaptiveLargeTitle: ViewModifier {
    func body(content: Content) -> some View {
        content.toolbarTitleDisplayMode(.inlineLarge)
    }
}

extension View {
    func adaptiveLargeTitle() -> some View { modifier(AdaptiveLargeTitle()) }
}
