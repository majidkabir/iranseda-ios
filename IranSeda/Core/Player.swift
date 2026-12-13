import AVFoundation
import MediaPlayer
import SwiftUI

/// One audio player for the whole app: queue, background audio, lock-screen
/// controls, resume positions, playback speed, sleep timer.
@MainActor
final class Player: ObservableObject {
    static let shared = Player()
    static let speeds: [Float] = [0.75, 1, 1.1, 1.2, 1.25, 1.5, 1.75, 2]

    @Published private(set) var album: PlayerDetail?
    /// What was opened to start this playback (a book, a station…), for "now playing" marks in lists.
    @Published private(set) var source: SavedItem?
    @Published private(set) var index = 0
    @Published private(set) var isPlaying = false {
        // The widget and Control Center show whether sound is playing.
        didSet { if oldValue != isPlaying { Library.shared.updateWidget() } }
    }
    @Published private(set) var position: Double = 0
    @Published private(set) var duration: Double = 0
    @Published private(set) var sleepAt: Date?
    /// Pause when the file that is playing ends, instead of at a set time.
    @Published private(set) var sleepAtEndOfTrack = false
    @Published private(set) var rate: Float = 1
    /// True while the player is waiting for data, so the UI can show a spinner instead of "playing".
    @Published private(set) var isBuffering = false
    /// Live radio: the programme on air now, kept current from the station's schedule.
    @Published private(set) var liveTitle: String?
    private var liveTask: Task<Void, Never>?
    /// Set when a file or stream cannot be played; the UI shows it once.
    @Published var failure: String?

    private var av = AVPlayer()
    /// When playback was last paused, to step back a little on a late resume.
    private var pausedAt: Date?
    /// The sleep timer's length, so the menu can mark it.
    @Published private(set) var sleepMinutes: Int?
    private var timeObserver: Any?
    private var statusObservation: NSKeyValueObservation?
    private var itemObservation: NSKeyValueObservation?
    private var observers: [NSObjectProtocol] = []
    private var sleepTask: Task<Void, Never>?
    private var artwork: MPMediaItemArtwork?
    private var lastSaved: Double = 0
    #if os(watchOS)
    /// The watch needs its audio route picked (headphones or speaker) before anything can play.
    private var sessionReady = false
    /// Play through the watch's own speaker instead of Bluetooth headphones.
    static var useWatchSpeaker: Bool {
        get { UserDefaults.standard.bool(forKey: "watch.speaker") }
        set { UserDefaults.standard.set(newValue, forKey: "watch.speaker") }
    }
    #endif

    var track: Track? {
        guard let album, album.items.indices.contains(index) else { return nil }
        return album.items[index]
    }
    var isLive: Bool { album?.isLive ?? false }
    var title: String {
        if isLive, let liveTitle, !liveTitle.isEmpty { return liveTitle }
        return track.map { $0.name.isEmpty ? (album?.displayTitle ?? "") : $0.name } ?? ""
    }
    var subtitle: String {
        guard let album else { return "" }
        return album.displayTitle == title ? album.chTitle : album.displayTitle
    }
    var hasNext: Bool { (album?.items.count ?? 0) > index + 1 }
    /// "Previous" restarts the part after its first seconds, as in Music and Podcasts.
    var hasPrevious: Bool { index > 0 || (!isLive && position > 3) }
    var progress: Double { duration > 0 ? min(max(position / duration, 0), 1) : 0 }

    private init() {
        let saved = UserDefaults.standard.float(forKey: "player.rate")
        rate = Player.speeds.contains(saved) ? saved : 1
        #if os(watchOS)
        configureWatchSession()
        #else
        // Long-form spoken audio, as Podcasts and Books: AirPlay and route sharing follow the user.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, policy: .longFormAudio)
        #endif
        observePlayer()
        let center = NotificationCenter.default
        // A media-services reset leaves the old player dead: build a new one and carry on paused.
        observers.append(center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.mediaServicesReset() }
        })
        observers.append(center.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            let item = note.object as? AVPlayerItem
            Task { @MainActor in
                // Only the item playing now moves the queue on, never one replaced a moment ago.
                guard let self, item == nil || item === self.av.currentItem else { return }
                self.trackEnded()
            }
        })
        observers.append(center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let typeValue = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionValue = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            Task { @MainActor in self?.interrupted(typeValue: typeValue, optionValue: optionValue) }
        })
        observers.append(center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor in
                // Headphones unplugged: pause instead of blasting the speaker.
                if reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue {
                    self?.pause()
                    #if os(watchOS)
                    self?.sessionReady = false
                    #endif
                }
            }
        })
        observers.append(center.addObserver(forName: .AVPlayerItemFailedToPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            let message = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? Error)?.localizedDescription
            Task { @MainActor in self?.itemFailed(message) }
        })
        setUpRemoteCommands()
    }

    private func observePlayer() {
        timeObserver = av.addPeriodicTimeObserver(forInterval: CMTime(seconds: 1, preferredTimescale: 2), queue: .main) { [weak self] time in
            Task { @MainActor in self?.tick(time.seconds) }
        }
        statusObservation = av.observe(\.timeControlStatus) { [weak self] player, _ in
            let waiting = player.timeControlStatus == .waitingToPlayAtSpecifiedRate
            Task { @MainActor in
                guard let self else { return }
                let buffering = waiting && self.isPlaying
                if buffering != self.isBuffering {
                    self.isBuffering = buffering
                    self.updateNowPlaying()
                }
            }
        }
    }

    private func mediaServicesReset() {
        if let timeObserver { av.removeTimeObserver(timeObserver) }
        statusObservation = nil
        av = AVPlayer()
        observePlayer()
        #if os(watchOS)
        sessionReady = false
        configureWatchSession()
        #else
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio, policy: .longFormAudio)
        #endif
        // Remote command targets live on the shared command center and survive the reset.
        let wasPlaying = isPlaying
        isPlaying = false
        isBuffering = false
        guard album != nil else { updateNowPlaying(); return }
        start(index: index)
        if !wasPlaying { pause() }
    }

    private func itemFailed(_ message: String?) {
        guard album != nil else { return }
        isPlaying = false
        isBuffering = false
        failure = isLive ? "پخش زنده این شبکه در دسترس نیست." : "پخش این فایل ممکن نشد."
        // The system's own error text is English (iOS has no Persian), so it is not shown.
        _ = message
        updateNowPlaying()
    }

    // MARK: Playback

    func play(_ detail: PlayerDetail, at first: Int = 0, source: SavedItem? = nil) {
        guard detail.items.indices.contains(first) else { return }
        saveResume()
        position = 0
        album = detail
        self.source = source
        // The girih tile at once, then the real cover: the lock screen never shows a blank square.
        if !Demo.isOn, let tile = placeholderArt() { artwork = MPMediaItemArtwork(boundsSize: tile.size) { _ in tile } } else { artwork = nil }
        loadArtwork(detail.cover)
        if let source { Library.shared.addRecent(source) }
        start(index: first)
        followLiveSchedule()
    }

    /// Loads a part and plays it; with `autoplay` false it waits, ready, at the part's start.
    private func start(index newIndex: Int, autoplay: Bool = true) {
        guard let album, album.items.indices.contains(newIndex) else { return }
        saveResume()
        index = newIndex
        let track = album.items[newIndex]
        duration = (Double(track.duration) ?? 0) / 1000
        position = 0
        guard !Demo.isOn else { isPlaying = true; position = duration * 0.37; return }
        guard let url = DownloadStore.shared.localFile(for: track) ?? API.resolve(track.playUrl) else { return }
        #if os(watchOS)
        guard sessionReady else {
            activateWatchSession { [weak self] in self?.start(index: newIndex) }
            return
        }
        #else
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
        let item = AVPlayerItem(url: url)
        itemObservation = item.observe(\.status) { [weak self] item, _ in
            guard item.status == .failed else { return }
            let message = item.error?.localizedDescription
            Task { @MainActor in self?.itemFailed(message) }
        }
        failure = nil
        av.replaceCurrentItem(with: item)
        if !album.isLive, let resume = resumePosition(for: track), resume > 5 {
            av.seek(to: CMTime(seconds: resume, preferredTimescale: 600))
            position = resume
        }
        if autoplay {
            resume()
        } else {
            isPlaying = false
            updateNowPlaying()
        }
    }

    private func resume() {
        #if os(watchOS)
        guard sessionReady || Demo.isOn else {
            activateWatchSession { [weak self] in self?.resume() }
            return
        }
        #endif
        // Back after a while: step back a little so the sentence makes sense again (as Books does).
        if !isLive, let pausedAt {
            let away = Date().timeIntervalSince(pausedAt)
            let back: Double = away > 3600 ? 15 : (away > 60 ? 5 : 0)
            if back > 0, position > back {
                position -= back
                av.seek(to: CMTime(seconds: position, preferredTimescale: 600))
            }
        }
        pausedAt = nil
        // Start at the chosen speed, with no blip at 1× first.
        av.defaultRate = isLive ? 1 : rate
        av.play()
        if !isLive { av.rate = rate }
        isPlaying = true
        updateNowPlaying()
    }

    func pause() {
        guard isPlaying else { return }
        av.pause()
        isPlaying = false
        pausedAt = Date()
        saveResume()
        updateNowPlaying()
    }

    func toggle() {
        guard album != nil else { return }
        if Demo.isOn { isPlaying.toggle(); return }
        guard av.currentItem != nil else { return }
        if isPlaying {
            pause()
        } else if isLive || av.currentItem?.status == .failed {
            // A paused live stream has fallen behind; reconnect to hear what is on air now.
            start(index: index)
        } else {
            resume()
        }
    }

    func next() { if hasNext { start(index: index + 1) } }
    func previous() {
        if !isLive && position > 3 { seek(to: 0) }
        else if index > 0 { start(index: index - 1) }
    }
    func jump(to newIndex: Int) { start(index: newIndex) }

    func seek(to seconds: Double) {
        guard !isLive else { return }
        let target = max(0, duration > 0 ? min(seconds, duration) : seconds)
        av.seek(to: CMTime(seconds: target, preferredTimescale: 600))
        position = target
        updateNowPlaying()
    }

    func skip(_ delta: Double) { seek(to: position + delta) }

    func setRate(_ newRate: Float) {
        if newRate != rate { Haptics.selection() }
        rate = newRate
        av.defaultRate = newRate
        UserDefaults.standard.set(newRate, forKey: "player.rate")
        if isPlaying, !isLive { av.rate = newRate }
        updateNowPlaying()
    }

    func stop() {
        saveResume()
        av.pause()
        av.replaceCurrentItem(with: nil)
        isPlaying = false
        isBuffering = false
        itemObservation = nil
        album = nil
        source = nil
        liveTask?.cancel()
        liveTitle = nil
        sleep(afterMinutes: nil)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        // Let music or a podcast that was playing before carry on.
        // On the watch too: the Bluetooth route is let go.
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #if os(watchOS)
        sessionReady = false
        #endif
    }

    private func tick(_ seconds: Double) {
        guard seconds.isFinite, album != nil else { return }
        position = seconds
        if let item = av.currentItem, item.duration.seconds.isFinite, item.duration.seconds > 0 {
            let changed = abs(duration - item.duration.seconds) > 1
            duration = item.duration.seconds
            // The stream's real length: the lock screen's scrubber follows.
            if changed { updateNowPlaying() }
        }
        if abs(seconds - lastSaved) > 10 { saveResume() }
    }

    private func trackEnded() {
        if let track { ResumeSync.remove(resumeKey(track)) }
        lastSaved = 0
        position = 0
        if sleepAtEndOfTrack {
            sleepAtEndOfTrack = false
            if hasNext {
                // Stop at the start of the next file, so it begins there next time (without a blip of sound).
                start(index: index + 1, autoplay: false)
                saveTrackIndex()
            } else {
                isPlaying = false
                updateNowPlaying()
            }
            return
        }
        if hasNext {
            start(index: index + 1)
        } else {
            if let source, !isLive, !Demo.isOn, !isPartialQueue { ResumeSync.set(1.0, forKey: Self.progressKey(source)) }
            isPlaying = false
            updateNowPlaying()
            // The end of a book is a moment: a soft beat and a word for VoiceOver.
            if !isLive {
                Haptics.success()
                #if os(iOS)
                UIAccessibility.post(notification: .announcement, argument: (album?.displayTitle ?? "") + " تمام شد")
                #endif
            }
        }
    }

    private func interrupted(typeValue: UInt?, optionValue: UInt) {
        guard let typeValue, let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
        switch type {
        case .began:
            if isPlaying { isPlaying = false; pausedAt = Date(); saveResume(); updateNowPlaying() }
        case .ended:
            if AVAudioSession.InterruptionOptions(rawValue: optionValue).contains(.shouldResume), album != nil {
                if isLive { start(index: index) } else { resume() }
            }
        @unknown default:
            break
        }
    }

    // MARK: Sleep timer

    func sleep(afterMinutes minutes: Int?) {
        sleepTask?.cancel()
        sleepAtEndOfTrack = false
        av.volume = 1
        sleepMinutes = minutes
        guard let minutes else { sleepAt = nil; return }
        sleepAt = Date().addingTimeInterval(Double(minutes) * 60)
        sleepTask = Task { [weak self] in
            let fade: Double = 8
            try? await Task.sleep(nanoseconds: UInt64(max(Double(minutes) * 60 - fade, 0) * 1_000_000_000))
            // Fade out over a few seconds rather than cutting off mid-sentence.
            for step in 1...16 {
                guard !Task.isCancelled, let self else { return }
                self.av.volume = Float(1 - Double(step) / 16)
                try? await Task.sleep(nanoseconds: UInt64(fade / 16 * 1_000_000_000))
            }
            guard !Task.isCancelled, let self else { return }
            self.pause()
            self.av.volume = 1
            self.sleepAt = nil
            self.sleepMinutes = nil
        }
    }

    /// "۱۵ دقیقهٔ دیگر": add time to a running timer.
    func extendSleep(by minutes: Int) {
        let left = sleepAt.map { max($0.timeIntervalSinceNow, 0) } ?? 0
        let total = Int((left / 60).rounded()) + minutes
        sleep(afterMinutes: total)
        sleepMinutes = nil
    }

    /// Pause when this file ends.
    func sleepAtTrackEnd() {
        sleep(afterMinutes: nil)
        sleepAtEndOfTrack = true
    }

    // MARK: Resume positions

    private func resumeKey(_ track: Track) -> String {
        "resume." + (track.FileID.isEmpty ? track.playUrl : track.FileID)
    }

    func resumePosition(for track: Track) -> Double? {
        if Demo.isOn { return track.FileID == "demo1" ? (Double(track.duration) ?? 0) / 1000 * 0.4 : nil }
        let v = UserDefaults.standard.double(forKey: resumeKey(track))
        return v > 0 ? v : nil
    }

    private func saveResume() {
        guard let track, !isLive, position > 0, !Demo.isOn else { return }
        ResumeSync.set(position, forKey: resumeKey(track))
        lastSaved = position
        if let source, let album, duration > 0, !album.items.isEmpty, !isPartialQueue {
            let done = (Double(index) + min(position / duration, 1)) / Double(album.items.count)
            ResumeSync.set(done, forKey: Self.progressKey(source))
        }
        saveTrackIndex()
    }

    /// Played from Downloads: only some parts of the book are queued, so part numbers and
    /// book progress would be wrong. Each file still keeps its own position.
    private var isPartialQueue: Bool { album?.itemid.hasPrefix("download-") ?? false }

    private func saveTrackIndex() {
        guard let source, !isLive, !Demo.isOn, !isPartialQueue else { return }
        ResumeSync.set(Double(index + 1), forKey: Self.trackKey(source))
    }

    private static func trackKey(_ item: SavedItem) -> String { "resume.track." + item.id }

    /// Which file of a book you were on, if you started it.
    static func resumeIndex(for item: SavedItem) -> Int? {
        if Demo.isOn { return progress(for: item) == nil ? nil : 1 }
        let v = Int(UserDefaults.standard.double(forKey: trackKey(item)))
        return v > 0 ? v - 1 : nil
    }

    /// True when this book (or episode) is the one loaded in the player.
    func isOn(_ item: SavedItem) -> Bool {
        album != nil && source?.id == item.id
    }

    private static func progressKey(_ item: SavedItem) -> String { "resume.progress." + item.id }

    /// How much of a book or episode has been heard, 0…1, or nil if never started.
    static func progress(for item: SavedItem) -> Double? {
        guard item.kind == .detail || item.kind == .play else { return nil }
        if Demo.isOn { return item.title.count % 3 == 0 ? nil : Double(item.title.count % 7 + 2) / 10 }
        let v = UserDefaults.standard.double(forKey: progressKey(item))
        return v > 0 ? v : nil
    }

    /// True when this station's live stream is the thing loaded in the player.
    func isOn(channel id: String) -> Bool {
        album != nil && source?.kind == .channel && source?.ref == id
    }

    static func clearResumePositions() {
        // Through ResumeSync, so the other device forgets them too.
        for key in UserDefaults.standard.dictionaryRepresentation().keys where key.hasPrefix("resume.") && key != "resume.sync" {
            ResumeSync.remove(key)
        }
    }

    // MARK: Lock screen / Control Centre

    private func setUpRemoteCommands() {
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in if self?.isPlaying == false { self?.toggle() } }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.pause() }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.toggle() }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in if self?.isLive == true { await self?.switchStation(by: 1) } else { self?.next() } }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in if self?.isLive == true { await self?.switchStation(by: -1) } else { self?.previous() } }
            return .success
        }
        center.skipForwardCommand.preferredIntervals = [15]
        center.skipForwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skip(15) }
            return .success
        }
        center.skipBackwardCommand.preferredIntervals = [15]
        center.skipBackwardCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.skip(-15) }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let target = event.positionTime
            Task { @MainActor in self?.seek(to: target) }
            return .success
        }
        // Live radio stops rather than pauses, as in the app: the lock screen shows the same stop symbol.
        center.stopCommand.addTarget { [weak self] _ in
            Task { @MainActor in if self?.isPlaying == true { self?.toggle() } }
            return .success
        }
        // Speed from the lock screen, CarPlay and the watch.
        center.changePlaybackRateCommand.supportedPlaybackRates = Player.speeds.map { NSNumber(value: $0) }
        center.changePlaybackRateCommand.addTarget { [weak self] event in
            guard let event = event as? MPChangePlaybackRateCommandEvent else { return .commandFailed }
            let rate = event.playbackRate
            Task { @MainActor in
                if let nearest = Player.speeds.min(by: { abs($0 - rate) < abs($1 - rate) }) { self?.setRate(nearest) }
            }
            return .success
        }
    }

    private func updateNowPlaying() {
        guard album != nil, !Demo.isOn else { return }
        // Lock-screen buttons follow what is possible: no seeking in a live stream.
        let center = MPRemoteCommandCenter.shared()
        center.skipForwardCommand.isEnabled = !isLive
        center.skipBackwardCommand.isEnabled = !isLive
        center.changePlaybackPositionCommand.isEnabled = !isLive
        // As in Podcasts: the lock screen and AirPods skip ±15 s rather than jumping a whole part.
        // On live radio, next/previous (steering wheel, CarPlay, AirPods) step through your stations.
        center.nextTrackCommand.isEnabled = isLive
        center.previousTrackCommand.isEnabled = isLive
        center.changePlaybackRateCommand.isEnabled = !isLive
        // Live shows stop on the lock screen, as in the app. "Siri, pause", car buttons and AirPods
        // still work through toggle play/pause and stop, which are always on.
        center.pauseCommand.isEnabled = !isLive
        center.togglePlayPauseCommand.isEnabled = true
        center.stopCommand.isEnabled = isLive
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyAlbumTitle: subtitle,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: position,
            // Zero while buffering, so the lock-screen clock does not run during a stall.
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying && !isBuffering ? Double(isLive ? 1 : rate) : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: Double(isLive ? 1 : rate),
            MPNowPlayingInfoPropertyIsLiveStream: isLive,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
        ]
        // The narrator (or the station) shows as the artist line.
        let artist = isLive ? (source?.title ?? album?.chTitle ?? "") : (source.flatMap { CreditStore.cachedVoiceLine($0.url) } ?? album?.chTitle ?? "")
        if !artist.isEmpty { info[MPMediaItemPropertyArtist] = artist }
        if let count = album?.items.count, count > 1 {
            info[MPNowPlayingInfoPropertyPlaybackQueueIndex] = index
            info[MPNowPlayingInfoPropertyPlaybackQueueCount] = count
        }
        if !isLive, duration > 0 { info[MPMediaItemPropertyPlaybackDuration] = duration }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    #if os(watchOS)
    /// Long-form audio goes to Bluetooth headphones; the system asks which ones if none are on.
    /// With the speaker setting on, it plays from the watch itself.
    func configureWatchSession() {
        let session = AVAudioSession.sharedInstance()
        // A new route needs the session off first, or the change can fail silently.
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        if Self.useWatchSpeaker {
            try? session.setCategory(.playback, mode: .spokenAudio)
        } else {
            try? session.setCategory(.playback, mode: .spokenAudio, policy: .longFormAudio)
        }
        sessionReady = false
    }

    private func activateWatchSession(then next: @escaping @MainActor () -> Void) {
        let session = AVAudioSession.sharedInstance()
        if Self.useWatchSpeaker {
            try? session.setActive(true)
            sessionReady = true
            next()
            return
        }
        isBuffering = true
        session.activate(options: []) { [weak self] ok, _ in
            Task { @MainActor in
                guard let self else { return }
                self.isBuffering = false
                if ok {
                    self.sessionReady = true
                    next()
                } else {
                    self.isPlaying = false
                    self.failure = "هدفون یا بلندگوی بلوتوثی انتخاب نشد."
                }
            }
        }
    }
    #endif

    /// While a station plays, the title follows its schedule, so the lock screen, CarPlay and the
    /// watch show what is on air now, not what was on when play was pressed.
    private func followLiveSchedule() {
        liveTask?.cancel()
        liveTitle = nil
        guard isLive, let source, source.kind == .channel, !Demo.isOn else { return }
        let id = source.ref
        liveTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let list = try? await API.get(RadioList.self, API.radioPath),
                      let channel = list.channels.first(where: { $0.id == id }),
                      let tab = channel.tabs.first(where: { $0.type == "2" && !$0.feedAddress.isEmpty }),
                      let schedule = try? await API.get(Schedule.self, tab.feedAddress) else { return }
                let records = schedule.EPGRecords
                let now = Date().timeIntervalSince1970 * 1000
                let i = records.lastIndex { (Double($0.start) ?? .infinity) <= now }
                if let i, let self, !Task.isCancelled {
                    self.liveTitle = Format.dropLiveTag(records[i].programname)
                    self.updateNowPlaying()
                }
                let next = i.flatMap { records.indices.contains($0 + 1) ? Double(records[$0 + 1].start) : nil }
                let wait = next.map { $0 / 1000 - Date().timeIntervalSince1970 + 5 } ?? 900
                try? await Task.sleep(for: .seconds(min(max(wait, 30), 3600)))
            }
        }
    }

    /// The cover for the lock screen, Control Center, CarPlay and the watch's own Now Playing.
    /// Live radio: the next or previous of your favourite stations (or of all stations, when you
    /// keep fewer than two), wrapping around.
    func switchStation(by step: Int) async {
        guard isLive, let list = try? await API.get(RadioList.self, API.radioPath) else { return }
        let favourites = Library.shared.favorites.filter { $0.kind == .channel }.compactMap { saved in
            list.channels.first { $0.id == saved.ref }
        }
        let ring = favourites.count >= 2 ? favourites : list.channels
        guard !ring.isEmpty else { return }
        let here = ring.firstIndex { $0.id == source?.ref } ?? -1
        let next = ring[((here + step) % ring.count + ring.count) % ring.count]
        do { try await Playback.playLive(next) } catch { failure = Format.message(for: error) }
    }

    private func loadArtwork(_ link: String) {
        guard !Demo.isOn else { return }
        Task { [weak self] in
            var image: UIImage?
            if let url = API.resolve(link) { image = await ImageStore.shared.image(for: url) }
            // No cover: the app's own girih tile, rather than a blank grey square on the lock screen.
            if image == nil { image = self?.placeholderArt() }
            guard let image else { return }
            self?.artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
            self?.updateNowPlaying()
        }
    }

    private func placeholderArt() -> UIImage? {
        let tile = Artwork(link: "", title: album?.displayTitle ?? "",
                           symbol: isLive ? "dot.radiowaves.left.and.right" : "headphones")
            .frame(width: 600, height: 600)
        let renderer = ImageRenderer(content: tile)
        renderer.scale = 1
        return renderer.uiImage
    }
}

/// Shared ways to start playback from a link.
enum Playback {
    /// Fetches a player detail from a link and plays it.
    @MainActor
    static func play(link: String, source: SavedItem? = nil) async throws {
        let detail = try await API.get(PlayerDetail.self, link)
        guard !detail.items.isEmpty else { throw API.Failure.empty }
        Player.shared.play(detail, source: source)
    }

    /// Plays a favourite or recent item directly, as widget and CarPlay taps do.
    @MainActor
    static func play(saved item: SavedItem) async throws {
        switch item.kind {
        case .channel:
            let list = try await API.get(RadioList.self, API.radioPath)
            guard let channel = list.channels.first(where: { $0.id == item.ref }) else { throw API.Failure.empty }
            try await playLive(channel)
        case .detail, .play:
            // Go on with the part you were in (finished books start again at the first real part).
            let detail = try await API.get(PlayerDetail.self, item.url)
            guard !detail.items.isEmpty else { throw API.Failure.empty }
            let first = detail.items.count > 1 && detail.items[0].name.contains("نمونه") ? 1 : 0
            let finished = (Player.progress(for: item) ?? 0) >= 0.99
            let resume = Player.resumeIndex(for: item).flatMap { detail.items.indices.contains($0) ? $0 : nil }
            Player.shared.play(detail, at: finished ? first : (resume ?? first), source: item)
        case .home:
            throw API.Failure.empty   // a series has no single thing to play
        }
    }

    /// Starts a station's live stream: on-air info first, then its player link.
    @MainActor
    static func playLive(_ channel: Channel) async throws {
        guard let tab = channel.liveTab else { throw API.Failure.empty }
        let info = try await API.get(LiveInfo.self, tab.feedAddress)
        let source = SavedItem(kind: .channel, url: API.radioPath, ref: channel.id,
                               title: channel.title, subtitle: info.name, image: channel.logo)
        try await play(link: info.PlayURL, source: source)
    }
}
