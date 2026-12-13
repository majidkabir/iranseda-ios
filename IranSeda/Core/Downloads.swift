import Foundation
import SwiftUI

/// Offline files. Each track's `download` list carries a direct file link;
/// the file is saved in Documents/Downloads and indexed in downloads.json.
struct DownloadedItem: Codable, Identifiable {
    var id: String          // track key
    var title: String
    var album: String
    var image: String
    var fileName: String
    var durationMs: String
    var bytes: Int64?
    /// The book or programme it came from, so playing a download keeps its page and heart.
    var source: SavedItem? = nil
    /// Its place in the book, so downloads list and play in book order (not the order they finished).
    var trackIndex: Int? = nil
}

@MainActor
final class DownloadStore: ObservableObject {
    static let shared = DownloadStore()

    @Published private(set) var items: [DownloadedItem] = []
    /// Fraction done (0...1) for every download in flight, by track key.
    @Published private(set) var progress: [String: Double] = [:]
    /// What each download in flight is, for the "downloading" list.
    @Published private(set) var active: [String: DownloadedItem] = [:]
    @Published var lastError: String?

    static let wifiOnlyKey = "downloads.wifiOnly"
    private let folder: URL
    private let indexFile: URL
    private var tasks: [String: URLSessionDownloadTask] = [:]

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        folder = docs.appendingPathComponent("Downloads", isDirectory: true)
        indexFile = docs.appendingPathComponent("downloads.json")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // Downloads can be fetched again; do not fill the user's iCloud backup with them.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var backupFolder = folder
        try? backupFolder.setResourceValues(values)
        if Demo.isOn {
            items = Demo.downloads
            if Demo.screen == "downloads", var first = Demo.downloads.first {
                first.id = "demo-active"
                first.title = "فصل ششم: من، درخت"
                active[first.id] = first
                progress[first.id] = 0.42
            }
        } else if let data = try? Data(contentsOf: indexFile),
                  let saved = try? JSONDecoder().decode([DownloadedItem].self, from: data) {
            items = saved
        }
        if !Demo.isOn { restoreRunning() }
    }

    static func key(for track: Track) -> String {
        if !track.FileID.isEmpty { return track.FileID }
        if !track.FileKey.isEmpty { return track.FileKey }
        return String(track.playUrl.unicodeScalars.reduce(UInt64(5381)) { ($0 &* 33) &+ UInt64($1.value) })
    }

    var totalBytes: Int64 { items.reduce(0) { $0 + ($1.bytes ?? 0) } }

    func canDownload(_ track: Track) -> Bool { track.download.contains { !$0.downloadUrl.isEmpty } }
    func isDownloaded(_ track: Track) -> Bool { items.contains { $0.id == Self.key(for: track) } }
    func fraction(for track: Track) -> Double? { progress[Self.key(for: track)] }

    func localFile(for track: Track) -> URL? {
        guard let item = items.first(where: { $0.id == Self.key(for: track) }) else { return nil }
        let url = folder.appendingPathComponent(item.fileName)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func fileURL(for item: DownloadedItem) -> URL { folder.appendingPathComponent(item.fileName) }

    func downloadAll(of album: PlayerDetail, source: SavedItem? = nil) {
        for track in album.items where canDownload(track) { download(track, from: album, source: source) }
    }

    func download(_ track: Track, from album: PlayerDetail, source: SavedItem? = nil) {
        let key = Self.key(for: track)
        guard progress[key] == nil, !isDownloaded(track), !Demo.isOn,
              let option = track.download.first(where: { !$0.downloadUrl.isEmpty }),
              let url = API.resolve(option.downloadUrl) else { return }
        let ext = option.`extension`.isEmpty ? "mp4" : option.`extension`
        let name = "\(key).\(ext)"
        let target = folder.appendingPathComponent(name)
        let entry = DownloadedItem(
            id: key,
            title: track.name.isEmpty ? album.displayTitle : track.name,
            album: album.displayTitle,
            image: album.cover,
            fileName: name,
            durationMs: track.duration,
            bytes: nil,
            source: source,
            trackIndex: album.items.firstIndex { Self.key(for: $0) == key })

        progress[key] = 0
        active[key] = entry
        var request = URLRequest(url: url)
        // A setting can keep big files off the phone's data plan.
        request.allowsCellularAccess = !UserDefaults.standard.bool(forKey: Self.wifiOnlyKey)
        request.allowsExpensiveNetworkAccess = request.allowsCellularAccess
        // A background session: "download all" goes on when the app is closed or the phone locks.
        let task = Self.session.downloadTask(with: request)
        task.taskDescription = (try? JSONEncoder().encode(entry)).flatMap { String(data: $0, encoding: .utf8) }
        tasks[key] = task
        task.resume()
    }

    // MARK: Background session

    nonisolated static let sessionID = (Bundle.main.bundleIdentifier ?? "com.majidkabir.iranseda") + ".downloads"
    nonisolated(unsafe) static let session: URLSession = {
        let config = URLSessionConfiguration.background(withIdentifier: sessionID)
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        // The session keeps its delegate alive.
        return URLSession(configuration: config, delegate: DownloadDelegate(), delegateQueue: nil)
    }()
    /// Set by the app delegate when the system wakes the app for finished downloads.
    static var backgroundCompletion: (() -> Void)?

    /// Downloads still running from an earlier launch show again, with their progress.
    func restoreRunning() {
        Self.session.getAllTasks { tasks in
            let found: [(String, DownloadedItem, URLSessionTask)] = tasks.compactMap { task in
                guard task.state == .running || task.state == .suspended,
                      let text = task.taskDescription, let data = text.data(using: .utf8),
                      let entry = try? JSONDecoder().decode(DownloadedItem.self, from: data) else { return nil }
                return (entry.id, entry, task)
            }
            Task { @MainActor in
                for (key, entry, task) in found where self.active[key] == nil {
                    self.active[key] = entry
                    self.progress[key] = task.progress.fractionCompleted
                    if let download = task as? URLSessionDownloadTask { self.tasks[key] = download }
                }
            }
        }
    }

    fileprivate func updateProgress(key: String, fraction: Double) {
        if progress[key] != nil { progress[key] = fraction }
    }

    fileprivate func completed(entry: DownloadedItem, bytes: Int64?, failure: String?) {
        finish(key: entry.id, entry: entry, bytes: bytes, failure: failure)
    }

    nonisolated fileprivate static func target(for entry: DownloadedItem) -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        return docs.appendingPathComponent("Downloads", isDirectory: true).appendingPathComponent(entry.fileName)
    }

    func cancel(_ track: Track) {
        tasks[Self.key(for: track)]?.cancel()
    }

    func cancel(key: String) {
        tasks[key]?.cancel()
        if Demo.isOn { progress[key] = nil; active[key] = nil }
    }

    private func finish(key: String, entry: DownloadedItem, bytes: Int64?, failure: String?) {
        progress[key] = nil
        active[key] = nil
        tasks[key] = nil
        if let failure {
            if !failure.isEmpty { lastError = failure }   // empty = cancelled by the user
            return
        }
        var done = entry
        done.bytes = bytes
        items.removeAll { $0.id == key }
        items.append(done)
        save()
        // Felt even when the book page is not on screen; the last one of a batch is the one that counts.
    }

    func delete(_ item: DownloadedItem) {
        try? FileManager.default.removeItem(at: fileURL(for: item))
        items.removeAll { $0.id == item.id }
        save()
    }

    func deleteAll() {
        for item in items { try? FileManager.default.removeItem(at: fileURL(for: item)) }
        items = []
        save()
    }

    private func save() {
        guard !Demo.isOn else { return }
        if let data = try? JSONEncoder().encode(items) { try? data.write(to: indexFile, options: .atomic) }
    }
}

/// Receives the background session's events (on its own queue) and hands them to the store.
private final class DownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    /// Outcome of the file move, kept until the task reports completion.
    private var moved: [Int: (bytes: Int64?, failure: String?)] = [:]
    private let lock = NSLock()

    private func entry(of task: URLSessionTask) -> DownloadedItem? {
        guard let text = task.taskDescription, let data = text.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(DownloadedItem.self, from: data)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        guard let entry = entry(of: downloadTask), totalBytesExpectedToWrite > 0 else { return }
        let fraction = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
        Task { @MainActor in DownloadStore.shared.updateProgress(key: entry.id, fraction: fraction) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        // The temporary file disappears when this method returns, so move it here.
        guard let entry = entry(of: downloadTask) else { return }
        var failure: String?
        var size: Int64?
        if let http = downloadTask.response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            failure = "خطای سرور (" + Format.fa(http.statusCode) + ")؛ کمی بعد دوباره تلاش کنید."
        } else if downloadTask.response?.mimeType?.hasPrefix("text/") == true {
            // An error page instead of audio.
            failure = "این فایل برای دانلود در دسترس نیست"
        } else {
            let target = DownloadStore.target(for: entry)
            do {
                try? FileManager.default.removeItem(at: target)
                try FileManager.default.moveItem(at: location, to: target)
                size = (try? FileManager.default.attributesOfItem(atPath: target.path)[.size] as? NSNumber)?.int64Value
            } catch {
                failure = "ذخیرهٔ فایل ممکن نشد؛ فضای دستگاه را بررسی کنید."
            }
        }
        lock.lock(); moved[downloadTask.taskIdentifier] = (size, failure); lock.unlock()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let entry = entry(of: task) else { return }
        lock.lock(); let outcome = moved.removeValue(forKey: task.taskIdentifier); lock.unlock()
        var failure = outcome?.failure
        if let error {
            // An empty message marks a download the user cancelled; others in Persian, not the system's English.
            failure = (error as NSError).code == NSURLErrorCancelled ? "" : Format.message(for: error)
        } else if outcome == nil {
            failure = "دانلود ناموفق بود"
        }
        let bytes = outcome?.bytes
        let result = failure
        Task { @MainActor in DownloadStore.shared.completed(entry: entry, bytes: bytes, failure: result) }
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        Task { @MainActor in
            DownloadStore.backgroundCompletion?()
            DownloadStore.backgroundCompletion = nil
        }
    }
}
