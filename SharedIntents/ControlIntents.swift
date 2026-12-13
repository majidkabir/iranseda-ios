import AppIntents
import Foundation

/// What the Control Center buttons and widget buttons do. The app fills these in at launch;
/// the system runs audio intents in the app's process, so the widget extension never calls them.
enum ControlActions {
    @MainActor static var resume: (@MainActor () async throws -> Void)?
    @MainActor static var toggle: (@MainActor () async throws -> Void)?
    /// Play (true) or pause (false), for the Control Center toggle.
    @MainActor static var setPlaying: (@MainActor (Bool) async throws -> Void)?
    /// Play a station or book from the widget by its saved id (or stop it when it is on).
    @MainActor static var playItem: (@MainActor (String) async throws -> Void)?
}

/// Control Center, Lock Screen and Action button: carry on with the last book or station.
struct ResumeControlIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "ادامهٔ شنیدن"
    /// Only for the control and widget: Shortcuts already lists the app's own "ادامهٔ شنیدن".
    static let isDiscoverable = false
    static let description = IntentDescription("آخرین کتاب یا شبکه را از همان‌جا که مانده بود پخش می‌کند.")

    @MainActor
    func perform() async throws -> some IntentResult {
        try await ControlActions.resume?()
        return .result()
    }
}

/// Play or pause whatever is loaded (or carry on with the last item when nothing is). As a
/// value intent it drives the Control Center toggle, which shows whether sound is playing.
struct TogglePlaybackIntent: SetValueIntent, AudioPlaybackIntent {
    static let title: LocalizedStringResource = "پخش یا مکث"
    static let isDiscoverable = false

    @Parameter(title: "در حال پخش")
    var value: Bool

    init() {}

    @MainActor
    func perform() async throws -> some IntentResult {
        if let setPlaying = ControlActions.setPlaying {
            try await setPlaying(value)
        } else {
            try await ControlActions.toggle?()
        }
        return .result()
    }
}

/// A widget row: plays that station or book in place, without opening the app.
struct PlaySavedIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "پخش از ویجت"
    static let isDiscoverable = false

    @Parameter(title: "شناسه")
    var itemID: String

    init() {}
    init(itemID: String) { self.itemID = itemID }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await ControlActions.playItem?(itemID)
        return .result()
    }
}
