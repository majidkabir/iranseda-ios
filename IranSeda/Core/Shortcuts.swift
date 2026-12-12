import AppIntents
import Foundation

/// "Continue listening": the last book or station, from where you stopped.
/// Works from Shortcuts, Spotlight, the Action button and Siri.
struct ResumeListeningIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "ادامهٔ شنیدن"
    static let description = IntentDescription("آخرین کتاب یا شبکه را از همان‌جا که مانده بود پخش می‌کند.")

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let item = Library.shared.recents.first(where: { $0.kind != .home }) else {
            throw ShortcutFailure.nothingYet
        }
        try await Playback.play(saved: item)
        return .result()
    }
}

/// Plays one radio station live.
struct PlayStationIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "پخش رادیو"
    static let description = IntentDescription("یک شبکهٔ رادیویی را زنده پخش می‌کند.")

    @Parameter(title: "شبکه")
    var station: StationEntity

    init() {}
    init(station: StationEntity) { self.station = station }

    @MainActor
    func perform() async throws -> some IntentResult {
        let list = try await API.get(RadioList.self, API.radioPath)
        guard let channel = list.channels.first(where: { $0.id == station.id }) else { throw ShortcutFailure.noStation }
        try await Playback.playLive(channel)
        return .result()
    }
}

enum ShortcutFailure: Error, CustomLocalizedStringResourceConvertible {
    case nothingYet, noStation
    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .nothingYet: return "هنوز چیزی گوش نکرده‌اید."
        case .noStation: return "این شبکه پیدا نشد."
        }
    }
}

struct StationEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "شبکهٔ رادیویی"
    static let defaultQuery = StationQuery()

    let id: String
    let title: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(title)") }
}

struct StationQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [StationEntity] {
        try await all().filter { identifiers.contains($0.id) }
    }

    /// Favourite stations first, then the rest.
    func suggestedEntities() async throws -> [StationEntity] {
        try await all()
    }

    @MainActor
    private func all() async throws -> [StationEntity] {
        let list = try await API.get(RadioList.self, API.radioPath)
        let favourites = Set(Library.shared.favorites.filter { $0.kind == .channel }.map(\.ref))
        let entities = list.channels.map { StationEntity(id: $0.id, title: $0.title) }
        return entities.filter { favourites.contains($0.id) } + entities.filter { !favourites.contains($0.id) }
    }
}

struct SedaShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ResumeListeningIntent(),
                    phrases: ["ادامهٔ شنیدن در \(.applicationName)", "Resume \(.applicationName)"],
                    shortTitle: "ادامهٔ شنیدن",
                    systemImageName: "play.fill")
        AppShortcut(intent: PlayStationIntent(),
                    phrases: ["پخش \(\.$station) در \(.applicationName)", "Play \(\.$station) in \(.applicationName)"],
                    shortTitle: "پخش رادیو",
                    systemImageName: "dot.radiowaves.left.and.right")
    }
}
