import AppIntents
import Foundation

/// What the Control Center buttons and widget buttons do. The app fills these in at launch;
/// the system runs audio intents in the app's process, so the widget extension never calls them.
enum ControlActions {
    @MainActor static var resume: (@MainActor () async throws -> Void)?
    @MainActor static var toggle: (@MainActor () async throws -> Void)?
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

/// Play or pause whatever is loaded (or carry on with the last item when nothing is).
struct TogglePlaybackIntent: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "پخش یا مکث"
    static let isDiscoverable = false

    @MainActor
    func perform() async throws -> some IntentResult {
        try await ControlActions.toggle?()
        return .result()
    }
}
