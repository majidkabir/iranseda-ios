import CarPlay
import Combine
import UIKit

/// CarPlay audio app: favourites, stations and recently played, plus the system Now Playing screen.
///
/// CarPlay only shows the app once Apple has granted the CarPlay audio entitlement and it is
/// added to the app; see docs/CARPLAY.md. Until then this code is never called.
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
    private var interfaceController: CPInterfaceController?
    private var favoritesTemplate: CPListTemplate?
    private var recentsTemplate: CPListTemplate?
    private var libraryWatch: Any?
    private var playerWatch: Any?
    private var stationsTemplate: CPListTemplate?
    private var channels: [Channel] = []

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didConnect interfaceController: CPInterfaceController) {
        self.interfaceController = interfaceController
        Task { @MainActor in await showRoot() }
    }

    func templateApplicationScene(_ templateApplicationScene: CPTemplateApplicationScene,
                                  didDisconnectInterfaceController interfaceController: CPInterfaceController) {
        self.interfaceController = nil
    }

    @MainActor
    private func showRoot() async {
        let stations = CPListTemplate(title: "رادیو", sections: [])
        stations.tabImage = UIImage(systemName: "dot.radiowaves.left.and.right")
        let favorites = CPListTemplate(title: "علاقه‌مندی‌ها", sections: [savedSection(Library.shared.favorites)])
        favorites.tabImage = UIImage(systemName: "heart.fill")
        favorites.emptyViewTitleVariants = ["هنوز چیزی اضافه نکرده‌اید"]
        let recents = CPListTemplate(title: "تاریخچه", sections: [savedSection(Library.shared.recents)])
        recents.tabImage = UIImage(systemName: "clock")
        recents.emptyViewTitleVariants = ["هنوز چیزی نشنیده‌اید"]

        let tabs = CPTabBarTemplate(templates: [favorites, stations, recents])
        _ = try? await interfaceController?.setRootTemplate(tabs, animated: false)
        favoritesTemplate = favorites
        recentsTemplate = recents
        // Favourites and history stay current while the car is connected.
        libraryWatch = Library.shared.objectWillChange.sink { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        // The playing mark follows the player (a station changed from the wheel, a book finished).
        playerWatch = Player.shared.$source.combineLatest(Player.shared.$isPlaying).dropFirst().sink { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        stationsTemplate = stations

        if let list = try? await API.get(RadioList.self, API.radioPath) {
            channels = list.channels
            refresh()
        } else {
            stations.emptyViewTitleVariants = ["فهرست شبکه‌ها بار نشد"]
        }
    }

    @MainActor
    private func refresh() {
        favoritesTemplate?.updateSections([savedSection(Library.shared.favorites)])
        recentsTemplate?.updateSections([savedSection(Library.shared.recents)])
        guard !channels.isEmpty else { return }
        let items = channels.prefix(CPListTemplate.maximumItemCount).map { channel in
            item(title: channel.title, detail: Format.dropLiveTag(channel.name), image: channel.logo,
                 symbol: "dot.radiowaves.left.and.right", isOn: Player.shared.isOn(channel: channel.id)) { try await Playback.playLive(channel) }
        }
        stationsTemplate?.updateSections([CPListSection(items: Array(items))])
    }

    @MainActor
    private func savedSection(_ saved: [SavedItem]) -> CPListSection {
        let items = saved.prefix(CPListTemplate.maximumItemCount).map { entry in
            item(title: entry.title, detail: entry.subtitle, image: entry.image, symbol: entry.artSymbol,
                 isOn: Player.shared.isOn(entry)) { try await Playback.play(saved: entry) }
        }
        return CPListSection(items: Array(items))
    }

    /// A row that starts playback and then shows the Now Playing screen.
    @MainActor
    private func item(title: String, detail: String, image: String, symbol: String, isOn: Bool,
                      play: @escaping () async throws -> Void) -> CPListItem {
        // The cover when the app has it at hand, else the kind's symbol; and the system's playing mark.
        let picture = API.resolve(image).flatMap(ImageStore.cached) ?? UIImage(systemName: symbol)
        let row = CPListItem(text: title, detailText: detail.isEmpty ? nil : detail, image: picture)
        row.isPlaying = isOn
        row.playingIndicatorLocation = .trailing
        row.handler = { [weak self] _, completion in
            Task { @MainActor in
                do {
                    try await play()
                    _ = try? await self?.interfaceController?.pushTemplate(CPNowPlayingTemplate.shared, animated: true)
                } catch {
                    // Say so, in Persian, rather than leaving a row that silently stopped spinning.
                    let alert = CPAlertTemplate(titleVariants: ["پخش نشد"], actions: [
                        CPAlertAction(title: "باشه", style: .cancel) { [weak self] _ in
                            Task { @MainActor in _ = try? await self?.interfaceController?.dismissTemplate(animated: true) }
                        }])
                    _ = try? await self?.interfaceController?.presentTemplate(alert, animated: true)
                }
                completion()
            }
        }
        return row
    }
}
