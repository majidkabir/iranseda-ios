import SwiftUI
#if os(watchOS)
import WatchKit
#endif

// Views and helpers shared by the iPhone app and the Apple Watch app.

enum Theme {
    static let corner: CGFloat = 14
    static let gutter: CGFloat = 16

    private static let palette: [(Color, Color)] = [
        (Color(red: 0.05, green: 0.58, blue: 0.42), Color(red: 0.02, green: 0.31, blue: 0.32)),
        (Color(red: 0.20, green: 0.45, blue: 0.85), Color(red: 0.10, green: 0.22, blue: 0.52)),
        (Color(red: 0.85, green: 0.45, blue: 0.20), Color(red: 0.55, green: 0.20, blue: 0.15)),
        (Color(red: 0.60, green: 0.35, blue: 0.80), Color(red: 0.30, green: 0.15, blue: 0.50)),
        (Color(red: 0.85, green: 0.30, blue: 0.45), Color(red: 0.50, green: 0.12, blue: 0.30)),
        (Color(red: 0.25, green: 0.62, blue: 0.70), Color(red: 0.08, green: 0.30, blue: 0.42)),
    ]

    /// One colour per kind of content, so placeholders say what they are: radio crimson,
    /// books purple, podcasts blue, music teal, children orange, series indigo.
    private static func kindColors(_ symbol: String) -> (Color, Color)? {
        switch symbol {
        case "dot.radiowaves.left.and.right": return (Color(red: 0.78, green: 0.22, blue: 0.36), Color(red: 0.45, green: 0.09, blue: 0.22))
        case "headphones", "book.fill": return (Color(red: 0.47, green: 0.33, blue: 0.82), Color(red: 0.25, green: 0.15, blue: 0.52))
        case "mic.fill": return (Color(red: 0.20, green: 0.45, blue: 0.86), Color(red: 0.09, green: 0.22, blue: 0.53))
        case "music.note": return (Color(red: 0.14, green: 0.58, blue: 0.64), Color(red: 0.05, green: 0.30, blue: 0.38))
        case "teddybear.fill": return (Color(red: 0.90, green: 0.50, blue: 0.20), Color(red: 0.62, green: 0.24, blue: 0.10))
        // Each collection keeps its own hue: Quran emerald, talks slate, prayers night indigo,
        // oral history sepia, so no two tiles in the grid share a colour.
        case "book.closed.fill": return (Color(red: 0.09, green: 0.52, blue: 0.40), Color(red: 0.03, green: 0.28, blue: 0.24))
        case "person.wave.2.fill": return (Color(red: 0.38, green: 0.45, blue: 0.56), Color(red: 0.17, green: 0.21, blue: 0.30))
        case "moon.stars.fill": return (Color(red: 0.22, green: 0.24, blue: 0.56), Color(red: 0.08, green: 0.08, blue: 0.28))
        case "clock.arrow.circlepath": return (Color(red: 0.62, green: 0.42, blue: 0.27), Color(red: 0.35, green: 0.21, blue: 0.11))
        case "rectangle.stack.fill", "square.stack.3d.up.fill": return (Color(red: 0.30, green: 0.35, blue: 0.75), Color(red: 0.14, green: 0.16, blue: 0.45))
        default: return nil
        }
    }

    /// A stable gradient for an item with no picture: by kind when known, else by title.
    static func gradient(for text: String, symbol: String = "") -> LinearGradient {
        let pair = kindColors(symbol) ?? pairFor(text)
        return LinearGradient(colors: [pair.0, pair.1], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func tint(for text: String, symbol: String = "") -> Color { (kindColors(symbol) ?? pairFor(text)).0 }

    private static func pairFor(_ text: String) -> (Color, Color) {
        let hash = text.unicodeScalars.reduce(UInt32(2166136261)) { ($0 ^ $1.value) &* 16777619 }
        return palette[Int((hash >> 8) % UInt32(palette.count))]
    }

    /// "Live" red that stays readable on white (systemRed is too light for small text there).
    /// Fill for primary buttons: dark enough for white text in both modes (5:1 or better).
    static let accentFill = Color(red: 0.043, green: 0.478, blue: 0.341)
    /// Button text in the app's Persian face.
    static var buttonFont: Font { .vz(.headline) }

    #if os(iOS)
    static let live = Color(UIColor { $0.userInterfaceStyle == .dark ? .systemRed : UIColor(red: 0.84, green: 0.0, blue: 0.08, alpha: 1) })
    /// Secondary text that keeps 4.5:1 on grouped backgrounds in light mode (systemGray is about 3.3:1).
    static let secondaryText = Color(UIColor { traits in
        // Increase Contrast: nearly full-strength text.
        if traits.accessibilityContrast == .high { return UIColor.label.withAlphaComponent(0.85) }
        return traits.userInterfaceStyle == .dark ? .secondaryLabel : UIColor(red: 0.424, green: 0.424, blue: 0.439, alpha: 1)
    })
    /// Green text and glyphs on light accent fills: deep green in light mode, bright mint in dark,
    /// so a play glyph on its soft disc keeps 4.5:1 or better.
    static let accentText = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.24, green: 0.86, blue: 0.59, alpha: 1) : UIColor(red: 0.043, green: 0.478, blue: 0.341, alpha: 1) })
    /// The soft disc behind a green glyph: a little stronger in dark mode.
    static let accentSoft = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 0.20, green: 0.78, blue: 0.55, alpha: 0.26) : UIColor(red: 0.20, green: 0.70, blue: 0.48, alpha: 0.15) })
    /// Behind white text: deep enough for 4.5:1 in both modes.
    static let liveFill = Color(red: 0.80, green: 0.0, blue: 0.08)
    #else
    static let live = Color.red
    static let accentText = Color(red: 0.24, green: 0.86, blue: 0.59)
    static let accentSoft = Color(red: 0.20, green: 0.78, blue: 0.55).opacity(0.26)
    static let liveFill = Color(red: 0.80, green: 0.0, blue: 0.08)
    #endif
}

/// Haptics for moments that matter only. Ordinary taps stay silent, as in Music and Podcasts;
/// `tap()` is kept as a no-op so call sites read as intent without buzzing.
enum Haptics {
    #if os(watchOS)
    /// Ordinary taps stay silent on the wrist too, as system controls do; only transport clicks.
    static func tap() {}
    /// Play, pause and skip: a click you feel, since the screen may be out of sight.
    static func transport() { WKInterfaceDevice.current().play(.click) }
    static func success() { WKInterfaceDevice.current().play(.success) }
    static func selection() { WKInterfaceDevice.current().play(.click) }
    #else
    static func tap() {}
    static func transport() {}
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func selection() { UISelectionFeedbackGenerator().selectionChanged() }
    #endif
}

/// A picture from the server, with a titled gradient tile while loading or when missing.
struct Artwork: View {
    let link: String
    var title: String = ""
    var symbol: String = "waveform"
    /// Logos: show the whole picture on a white tile instead of filling and cropping.
    var fit = false
    @State private var loaded: UIImage?

    private var url: URL? { Demo.isOn ? nil : API.resolve(link) }

    var body: some View {
        // An image already in memory shows at once, with no placeholder flash.
        let image = loaded ?? url.flatMap(ImageStore.cached)
        GeometryReader { geo in
            ZStack {
                if let image, fit {
                    Color.white
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .padding(min(geo.size.width, geo.size.height) * 0.12)
                        .transition(.opacity)
                } else if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .clipped()
                        .transition(.opacity)
                } else {
                    let side = min(geo.size.width, geo.size.height)
                    Theme.gradient(for: title, symbol: symbol)
                    if side >= 60 { GirihPattern().opacity(0.16) }
                    if side >= 110 && !title.isEmpty {
                        // A big tile names what it is, like a book cover.
                        VStack(alignment: .leading, spacing: 6) {
                            Image(systemName: symbol)
                                .font(.custom("Vazirmatn-SemiBold", fixedSize: side * 0.16))
                            Spacer(minLength: 0)
                            Text(title)
                                .font(.custom("Vazirmatn-Bold", fixedSize: max(13, side * 0.11)))
                                .lineLimit(3)
                                .minimumScaleFactor(0.8)
                        }
                        .foregroundStyle(.white.opacity(0.95))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                        .padding(side * 0.1)
                    } else {
                        Image(systemName: symbol)
                            .font(.system(size: max(12, side * 0.36), weight: .semibold))
                            .foregroundStyle(.white.opacity(0.9))
                    }
                }
            }
        }
        .task(id: link) {
            guard let url else { loaded = nil; return }
            if let hit = ImageStore.cached(url) { loaded = hit; return }
            loaded = nil
            let fetched = await ImageStore.shared.image(for: url)
            guard !Task.isCancelled else { return }
            withAnimation(.easeOut(duration: 0.2)) { loaded = fetched }
        }
        .accessibilityHidden(true)
    }
}

/// Loads a value once and shows a spinner, an error with retry, or the content.
/// Pull to refresh reloads it.
struct Loader<T, Content: View>: View {
    private let load: () async throws -> T
    private let content: (T) -> Content
    /// Stays on screen above the spinner or error (a hub's tab row), so it never blinks away.
    private let header: AnyView?
    @State private var value: T?
    @State private var failure: String?

    init(load: @escaping () async throws -> T, header: AnyView? = nil, @ViewBuilder content: @escaping (T) -> Content) {
        self.load = load
        self.header = header
        self.content = content
    }

    var body: some View {
        Group {
            if let value {
                content(value)
            } else if let header {
                ScrollView {
                    VStack(spacing: 0) {
                        header
                        waiting.frame(minHeight: 320)
                    }
                }
            } else {
                waiting
            }
        }
        .task { if value == nil { await run() } }
        #if os(iOS)
        .refreshable { await API.$wantsFresh.withValue(true) { await run() } }
        #endif
    }

    @ViewBuilder private var waiting: some View {
        if let failure {
            // Network trouble says so; anything else is "something went wrong".
            let network = failure.contains("اینترنت") || failure.contains("سرور") || failure.contains("اتصال")
            ContentUnavailableView {
                Label(network ? "اتصال برقرار نشد" : "مشکلی پیش آمد", systemImage: network ? "wifi.exclamationmark" : "exclamationmark.triangle")
            } description: {
                Text(failure)
            } actions: {
                Button("تلاش دوباره") { Task { await run() } }
                    .buttonStyle(ProminentButtonStyle())
            }
        } else {
            ProgressView()
                #if os(iOS)
                .controlSize(.large)
                #endif
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .accessibilityLabel("در حال بارگذاری")
        }
    }

    private func run() async {
        failure = nil
        do { value = try await load() } catch is CancellationError {
        } catch { if value == nil { failure = Format.message(for: error) } }
    }
}

/// A button that runs async work, shows a spinner meanwhile and an alert on failure.
/// Set while an AsyncButton's action runs, so a PlayGlyph inside can turn into a spinner.
private struct AsyncBusyKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    var asyncBusy: Bool {
        get { self[AsyncBusyKey.self] }
        set { self[AsyncBusyKey.self] = newValue }
    }
}

/// A PlayGlyph in the label reports itself, so the button need not cover the text with a spinner.
private struct HasGlyphKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

struct AsyncButton<Label: View>: View {
    private let action: () async throws -> Void
    private let label: Label
    @State private var busy = false
    @State private var hasGlyph = false
    @State private var failure: String?

    init(action: @escaping () async throws -> Void, @ViewBuilder label: () -> Label) {
        self.action = action
        self.label = label()
    }

    var body: some View {
        Button {
            guard !busy else { return }
            Haptics.tap()
            busy = true
            Task {
                // A slow start (a live stream can take seconds) is announced to VoiceOver.
                let announce = Task {
                    try? await Task.sleep(for: .milliseconds(600))
                    if !Task.isCancelled { AccessibilityNotification.Announcement("در حال اتصال…").post() }
                }
                do { try await action() } catch { failure = Format.message(for: error) }
                announce.cancel()
                busy = false
            }
        } label: {
            // The row stays readable while it starts; the play glyph (or a small spinner) shows the wait.
            label
                .environment(\.asyncBusy, busy)
                .onPreferenceChange(HasGlyphKey.self) { hasGlyph = $0 }
                .opacity(busy && !hasGlyph ? 0.6 : 1)
                .overlay { if busy && !hasGlyph { ProgressView() } }
        }
        .alert("پخش نشد", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("باشه", role: .cancel) {}
        } message: {
            Text(failure ?? "")
        }
    }
}

extension View {
    /// Not available right now, said in Persian. `.disabled` would make VoiceOver say "dimmed" in
    /// English inside a Persian sentence.
    func inactive(_ off: Bool) -> some View {
        self.allowsHitTesting(!off)
            .opacity(off ? 0.4 : 1)
            .accessibilityValue(off ? "در دسترس نیست" : "")
    }
}

/// The same start-up feedback as AsyncButton, for paths with no button of their own (a
/// VoiceOver default action): "connecting…" when slow, and the failure shown and spoken.
@MainActor
func runPlayback(_ action: @escaping @MainActor () async throws -> Void) {
    Task {
        let announce = Task {
            try? await Task.sleep(for: .milliseconds(600))
            if !Task.isCancelled { AccessibilityNotification.Announcement("در حال اتصال…").post() }
        }
        do { try await action() } catch {
            let message = Format.message(for: error)
            AccessibilityNotification.Announcement("پخش نشد. " + message).post()
            Player.shared.failure = message
        }
        announce.cancel()
    }
}

extension Hub {
    /// A content collection for the hubs grid. Station sites the service lists among its
    /// collections (رادیو جوان، رادیو تهران) stay out: stations live in the Radio tab.
    var isCollection: Bool {
        UrlType == "base" && !tabs.isEmpty && !(symbol == nil && title.hasPrefix("رادیو"))
    }

    /// A symbol for the service's main collections; nil for the rest (they show their own logo).
    var symbol: String? {
        switch Id {
        case "1021": return "book.fill"
        case "1027": return "mic.fill"
        case "1023": return "music.note"
        case "1026": return "teddybear.fill"
        case "1022": return "book.closed.fill"
        case "1024": return "person.wave.2.fill"
        case "1025": return "moon.stars.fill"
        case "1029": return "clock.arrow.circlepath"
        // The rest, station collections included (رادیو جوان، رادیو تهران), show their own logo.
        default: return nil
        }
    }
}

/// The one play control used in every list: a filled circle when this row is playing, a tinted one otherwise.
struct PlayGlyph: View {
    var playing = false
    var active = false
    /// Live radio stops rather than pauses, as in the players.
    var live = false
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 34
    @Environment(\.asyncBusy) private var busy
    @ObservedObject private var player = Player.shared

    var body: some View {
        Group {
            // A spinner while it starts, and while the active item waits for data.
            if busy || (active && player.isBuffering) {
                ProgressView()
                    .frame(width: size, height: size)
                    .background(Theme.accentSoft, in: Circle())
            } else {
                glyph
            }
        }
        .preference(key: HasGlyphKey.self, value: true)
        .accessibilityHidden(true)
    }

    private var glyph: some View {
        // The glyph names what a tap does: pause (or stop, for live) while playing, otherwise play.
        Image(systemName: active && playing ? (live ? "stop.fill" : "pause.fill") : "play.fill")
            .font(.system(size: size * 0.38, weight: .bold))
            .foregroundStyle(active ? Color.white : Theme.accentText)
            .frame(width: size, height: size)
            // The deep fill keeps the white glyph at 5:1 in dark mode too.
            .background(active ? Theme.accentFill : Theme.accentSoft, in: Circle())
            .contentTransition(.symbolEffect(.replace))
            .accessibilityHidden(true)
    }
}

/// A light eight-pointed-star lattice, after Persian girih tiles: the app's quiet signature on
/// placeholder art and the player.
struct GirihPattern: View {
    var cell: CGFloat = 28
    var color: Color = .white

    var body: some View {
        Canvas { context, size in
            let r = cell * 0.42
            var y: CGFloat = 0
            while y < size.height + cell {
                var x: CGFloat = 0
                while x < size.width + cell {
                    let c = CGPoint(x: x, y: y)
                    var star = Path()
                    for k in 0..<16 {
                        let angle = Double(k) * .pi / 8 - .pi / 2
                        let radius = k.isMultiple(of: 2) ? r : r * 0.62
                        let p = CGPoint(x: c.x + radius * CGFloat(cos(angle)), y: c.y + radius * CGFloat(sin(angle)))
                        if k == 0 { star.move(to: p) } else { star.addLine(to: p) }
                    }
                    star.closeSubpath()
                    context.stroke(star, with: .color(color), lineWidth: 1)
                    x += cell
                }
                y += cell
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Repeating symbol animations that stand still when Reduce Motion is on.
private struct Waving: ViewModifier {
    let active: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.symbolEffect(.variableColor.iterative, isActive: active && !reduceMotion)
    }
}

private struct Pulsing: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func body(content: Content) -> some View {
        content.symbolEffect(.pulse, options: .repeating, isActive: !reduceMotion)
    }
}

extension View {
    /// The "playing" waveform; still under Reduce Motion.
    func waving(_ active: Bool) -> some View { modifier(Waving(active: active)) }
    func pulsing() -> some View { modifier(Pulsing()) }
}

/// Primary call to action: a filled capsule in the dark accent with white text.
struct ProminentButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.buttonFont)
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(minHeight: 50)
            .background(Theme.accentFill.opacity(enabled ? (configuration.isPressed ? 0.85 : 1) : 0.4), in: Capsule())
            .contentShape(Capsule())
            // A physical press, like system buttons.
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
    }
}

/// Secondary action: a neutral grey capsule, primary text and an accent icon.
struct SoftButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.buttonFont)
            .scaleEffect(configuration.isPressed ? 0.97 : 1)
            .animation(.spring(duration: 0.2), value: configuration.isPressed)
            // A tinted secondary button: accent text on a soft accent fill, visible on white and on grey.
            .foregroundStyle(Theme.accentText)
            .padding(.horizontal, 18)
            .frame(minHeight: 50)
            .background(Theme.accentSoft, in: Capsule())
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Capsule())
    }
}

/// A thin progress bar. Time runs left to right everywhere in the app, like the transport row,
/// the player's scrubber, the lock screen and CarPlay, so every timeline fills from the left.
struct ProgressLine: View {
    let value: Double
    var fill: Color = .accentColor
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                // A track that stays visible on white and on glass (quaternary is about 1.3:1).
                Capsule().fill(Color.primary.opacity(0.18))
                Capsule().fill(fill).frame(width: max(2, geo.size.width * min(max(value, 0), 1)))
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
    }
}


/// "● زنده" with a gently breathing dot (it never fades to nothing, also on black).
struct LiveBadge: View {
    var compact = false
    /// White on red, for tinted backgrounds where red text would not stand out.
    var filled = false
    @ScaledMetric(relativeTo: .caption) private var dot: CGFloat = 7
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dim = false

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .frame(width: compact ? dot : dot * 1.15, height: compact ? dot : dot * 1.15)
                .opacity(dim ? 0.45 : 1)
                .onAppear {
                    guard !reduceMotion else { return }
                    withAnimation(.easeInOut(duration: 1.1).repeatForever(autoreverses: true)) { dim = true }
                }
            Text("زنده")
        }
        .font(.vz(compact ? .caption : .subheadline, .bold))
        .foregroundStyle(filled ? Color.white : Theme.live)
        .padding(.horizontal, filled ? 8 : 0)
        .padding(.vertical, filled ? 3 : 0)
        .background { if filled { Capsule().fill(Theme.liveFill) } }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("پخش زنده")
    }
}

extension SavedItem {
    /// The placeholder symbol for this item's kind of content, so a podcast or a song does not
    /// borrow the audiobook's headphones (colour follows the symbol, as everywhere else).
    var artSymbol: String {
        switch kind {
        case .channel: return "dot.radiowaves.left.and.right"
        case .home: return "square.stack.3d.up.fill"
        case .detail, .play:
            let text = subtitle + " " + title
            if text.contains("پادکست") { return "mic.fill" }
            if text.contains("موسیقی") || text.contains("آهنگ") { return "music.note" }
            if text.contains("کودک") || text.contains("قصه") { return "teddybear.fill" }
            if text.contains("سخنرانی") { return "person.wave.2.fill" }
            return "headphones"
        }
    }
}
