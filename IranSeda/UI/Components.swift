import AVKit
import SwiftUI

enum Typography {
    /// Navigation bar titles in Vazirmatn, scaled with the user's text size.
    /// Runs at launch and again when Bold Text changes: each face steps up one weight with it.
    static func apply() {
        func font(_ weight: Font.Weight, _ size: CGFloat) -> UIFont? { UIFont(name: Font.face(weight), size: size) }
        if let large = font(.heavy, 34) {
            UINavigationBar.appearance().largeTitleTextAttributes = [.font: UIFontMetrics(forTextStyle: .largeTitle).scaledFont(for: large)]
        }
        if let inline = font(.bold, 17) {
            UINavigationBar.appearance().titleTextAttributes = [.font: UIFontMetrics(forTextStyle: .headline).scaledFont(for: inline)]
        }
        // System controls that draw their own text: segmented pickers, tab bar, search field.
        if let normal = font(.medium, 14), let selected = font(.semibold, 14) {
            let metrics = UIFontMetrics(forTextStyle: .subheadline)
            UISegmentedControl.appearance().setTitleTextAttributes([.font: metrics.scaledFont(for: normal)], for: .normal)
            UISegmentedControl.appearance().setTitleTextAttributes([.font: metrics.scaledFont(for: selected)], for: .selected)
        }
        // 12 pt: the app's smallest size for Persian, so tab names are not cramped.
        if let tab = font(.semibold, 12) {
            UITabBarItem.appearance().setTitleTextAttributes([.font: tab], for: .normal)
            UITabBarItem.appearance().setTitleTextAttributes([.font: tab], for: .selected)
        }
        if let field = font(.regular, 17) {
            UISearchTextField.appearance().font = UIFontMetrics(forTextStyle: .body).scaledFont(for: field)
        }
    }
}

/// A list section title at 4.5:1 or better (the system's grey header is about 3.9:1 in light mode).
struct ListHeader: View {
    let text: String
    var body: some View {
        Text(text)
            .font(.vz(.subheadline, .medium))
            .foregroundStyle(Theme.secondaryText)
            .textCase(nil)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A list footer at 4.5:1, in the app's face.
struct FooterText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.vz(.footnote)).foregroundStyle(Theme.secondaryText)
    }
}

/// Segments at normal text sizes; a menu showing the current choice at the largest sizes, where
/// segment labels could only be cut off.
struct SegmentedOrMenu: ViewModifier {
    @Environment(\.dynamicTypeSize) private var typeSize
    func body(content: Content) -> some View {
        if typeSize.isAccessibilitySize {
            content.pickerStyle(.menu)
                .font(.vz(.body, .semibold))
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            content.pickerStyle(.segmented)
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
        swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button(role: .destructive, action: action) { Label("حذف", systemImage: "trash") }
        }
    }

}

struct SectionHeader<Destination: View>: View {
    let title: String
    var more: String = ""
    /// When set, "more" runs this (for example, switching tabs) instead of pushing `destination`.
    var action: (() -> Void)? = nil
    /// Says where "more" goes when it is not an ordinary push (for example, another tab).
    var hint: String = ""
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
                .accessibilityHint(hint)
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
        // The system's own label is English ("AirPlay").
        view.accessibilityLabel = "خروجی صدا"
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
            // A plain outline when off, a red heart when on (as in Music).
            Image(systemName: on ? "heart.fill" : "heart")
                .foregroundStyle(on ? Color.red : Color.primary)
                .symbolEffect(.bounce, value: on)
        }
        .sensoryFeedback(.impact(weight: .light), trigger: on)
        // State in Persian words: traits like "selected" are spoken in English (iOS has no Persian).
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
                        .foregroundStyle(Theme.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        // Full names for VoiceOver, not the shortened card line.
                        .accessibilityLabel(line)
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
        let rest = String(line[colon.upperBound...])
        if rest.isEmpty { return "" }
        // Several voices on a narrow card: the first, "and others" (the full list is on the book's
        // page and in the VoiceOver label). The line shrinks a little rather than cut a name.
        if let and = rest.range(of: " و ") ?? rest.range(of: "، ") {
            return "با صدای " + String(rest[..<and.lowerBound]) + " و دیگران"
        }
        return "با صدای " + rest
    }
}

/// Swipe a row to add it to favourites, or to take it out again.
private struct FavoriteSwipe: ViewModifier {
    let box: FeedBox
    @EnvironmentObject private var library: Library

    func body(content: Content) -> some View {
        if let item = box.saved {
            let on = library.isFavorite(item)
            // No full swipe (a favourite should not vanish by accident); a light tap when it changes.
            content.swipeActions(edge: .trailing, allowsFullSwipe: false) {
                Button {
                    Haptics.tap()
                    library.toggleFavorite(item)
                } label: {
                    Label(on ? "برداشتن" : "علاقه‌مندی", systemImage: on ? "heart.slash" : "heart")
                }
                .accessibilityLabel(on ? "حذف از علاقه‌مندی‌ها" : "افزودن به علاقه‌مندی‌ها")
                .tint(on ? .gray : .red)
            }
            .sensoryFeedback(.impact(weight: .light), trigger: on)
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
            // Fills clockwise, like a clock: time runs left to right.
            .environment(\.layoutDirection, .leftToRight)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.borderless)
        .accessibilityLabel("لغو دانلود " + title)
        .accessibilityValue(Format.fa(Int(fraction * 100)) + " درصد")
    }
}

/// Tab roots: a large title. On iPad the floating tab bar hides inline titles, so it is a full large title there.
struct AdaptiveLargeTitle: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass
    func body(content: Content) -> some View {
        content.toolbarTitleDisplayMode(sizeClass == .regular ? .large : .inlineLarge)
    }
}

extension View {
    func adaptiveLargeTitle() -> some View { modifier(AdaptiveLargeTitle()) }
}
