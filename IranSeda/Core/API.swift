import Foundation

/// Client for the Iran Seda app API (apisec.iranseda.ir).
/// The API is server-driven: every screen is reached by following a URL the
/// previous response handed out, so URLs are never built by hand here.
enum API {
    static let base = "https://apisec.iranseda.ir"
    static let initPath = "/initv8/?VALID=TRUE"
    static let radioPath = "/radio/"

    enum Failure: LocalizedError {
        case badURL(String)
        case http(Int)
        case empty

        var errorDescription: String? {
            switch self {
            case .badURL: return "نشانی نامعتبر است"
            case .http(let code): return "خطای سرور (" + Format.fa(code) + ")؛ کمی بعد دوباره تلاش کنید."
            case .empty: return "چیزی پیدا نشد"
            }
        }
    }

    /// Turns any link found in a response into a loadable URL.
    /// - `http://api.iranseda.ir/...` is the same API over plain HTTP; use the HTTPS host.
    /// - links starting with `/` are relative to the API host.
    static func resolve(_ raw: String) -> URL? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if s.hasPrefix("http://api.iranseda.ir") {
            s = base + s.dropFirst("http://api.iranseda.ir".count)
        } else if s.hasPrefix("/") {
            s = base + s
        } else if !s.contains("://") {
            s = base + "/" + s
        }
        if let url = URL(string: s) { return url }
        let allowed = CharacterSet.urlQueryAllowed.union(.urlPathAllowed).union(CharacterSet(charactersIn: "#%"))
        return s.addingPercentEncoding(withAllowedCharacters: allowed).flatMap(URL.init(string:))
    }

    /// The server sends JSON with raw tabs/newlines inside strings and the odd
    /// trailing comma, which `JSONDecoder` rejects. Clean both before decoding.
    static func sanitize(_ data: Data) -> Data {
        guard var text = String(data: data, encoding: .utf8) else { return data }
        text = String(String.UnicodeScalarView(text.unicodeScalars.map { $0.value < 0x20 ? " " : $0 }))
        text = text.replacingOccurrences(of: ",(\\s*[\\]}])", with: "$1", options: .regularExpression)
        return Data(text.utf8)
    }

    /// Server text is typed by many hands: Latin digits inside Persian titles and plain spaces where
    /// Persian needs a half-space (ZWNJ) — "برنامه ها", "می شود". Fix both in every string that
    /// holds Persian letters and is not a link, so every screen reads the same.
    static func tidy(_ data: Data) -> Data {
        guard let root = try? JSONSerialization.jsonObject(with: data, options: [.mutableContainers, .fragmentsAllowed]) else { return data }
        let fixed = tidyValue(root)
        return (try? JSONSerialization.data(withJSONObject: fixed, options: [.fragmentsAllowed])) ?? data
    }

    private static func tidyValue(_ value: Any) -> Any {
        switch value {
        case let dict as NSMutableDictionary:
            for key in dict.allKeys { if let v = dict[key] { dict[key] = tidyValue(v) } }
            return dict
        case let array as NSMutableArray:
            for i in 0..<array.count { array[i] = tidyValue(array[i]) }
            return array
        case let text as String:
            return tidyText(text)
        default:
            return value
        }
    }

    private static let joins: [(String, String)] = [
        // word + plural / comparative suffix
        // "ترین" always joins; "تر" only before "از" ("شفاف تر از"), since "شعر تر" alone is two words.
        ("(\\p{Arabic}{2,}) (ترین)(?=$|[^\\p{Arabic}])", "$1\u{200C}$2"),
        ("(\\p{Arabic}{2,}) (تر)(?= از )", "$1\u{200C}$2"),
        ("(\\p{Arabic}) (ها|های|هایی|هایم|هایت|هایش|هایمان|هایتان|هایشان)(?=$|[^\\p{Arabic}])", "$1\u{200C}$2"),
        // compound halves written apart: دسته بندی، سرمایه گذاری، حسن زاده، احمدی نژاد
        ("(\\p{Arabic}) (بندی|بندها|گذاری|گذار|نژاد|زاده|پذیر|ناپذیر|پذیری)(?=$|[^\\p{Arabic}])", "$1\u{200C}$2"),
        // verb prefixes
        // only before a word with a verb ending, so "می خور" (wine, in poetry) stays as written
        ("(^|[^\\p{Arabic}])(ن?می) (?=\\p{Arabic}+(?:م|ی|د|یم|ید|ند)(?:$|[^\\p{Arabic}]))", "$1$2\u{200C}"),
        // "کلام(سنتی" → "کلام (سنتی", "(تکرار)صبح" → "(تکرار) صبح"
        ("(\\p{Arabic})\\(", "$1 ("),
        ("\\)(\\p{Arabic})", ") $1"),
        // "بی کلام" → "بی‌کلام" (only before a word of three letters or more, so "بی تو" stays)
        ("(^|[^\\p{Arabic}])(بی) (?=\\p{Arabic}{3,})", "$1$2\u{200C}"),
        // runs of spaces → one
        ("[ ]{2,}", " "),
        // ezafe written as "ه‌ی" → "هٔ", the app's own style
        ("ه\u{200C}ی(?=$|[^\\p{Arabic}])", "هٔ"),
    ]

    static func tidyText(_ text: String) -> String {
        guard text.unicodeScalars.contains(where: { (0x0600...0x06FF).contains($0.value) }),
              !text.contains("://"), !text.hasPrefix("/") else { return text }
        // Arabic letter forms the service sometimes uses → Persian ones.
        var out = Format.fa(text)
            .replacingOccurrences(of: "ي", with: "ی")
            .replacingOccurrences(of: "ى", with: "ی")
            .replacingOccurrences(of: "ك", with: "ک")
        for (pattern, template) in joins {
            out = out.replacingOccurrences(of: pattern, with: template, options: .regularExpression)
        }
        return out
    }

    /// No cookies: with a session cookie the server answers one request at a time.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.timeoutIntervalForRequest = 25
        return URLSession(configuration: config)
    }()

    /// Set while the user pulls to refresh: skip the short-lived cache.
    @TaskLocal static var wantsFresh = false

    /// Links whose answer changes by the minute or carries a stream address: never served from cache.
    private static func isVolatile(_ link: String) -> Bool {
        let l = link.lowercased()
        return ["liveplayer", "playby", "currentprogdata", "programlastepisode", "epgarchivelist"].contains { l.contains($0) }
    }

    static func get<T: Decodable>(_ type: T.Type, _ link: String) async throws -> T {
        if Demo.isOn {
            return try JSONDecoder().decode(T.self, from: tidy(sanitize(Demo.data(for: link))))
        }
        guard let url = resolve(link) else { throw Failure.badURL(link) }
        let key = url.absoluteString
        let volatile = isVolatile(link)

        if !volatile, !wantsFresh, let data = await ResponseCache.shared.recent(key),
           let value = try? JSONDecoder().decode(T.self, from: data) {
            return value
        }
        do {
            var (raw, response) = try await session.data(from: url)
            if raw.isEmpty {
                // The server now and then answers with nothing; a second try usually works.
                try await Task.sleep(nanoseconds: 700_000_000)
                (raw, response) = try await session.data(from: url)
            }
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw Failure.http(http.statusCode)
            }
            guard !raw.isEmpty else { throw Failure.empty }
            let data = tidy(sanitize(raw))
            let value = try JSONDecoder().decode(T.self, from: data)
            if !volatile { await ResponseCache.shared.store(data, for: key) }
            return value
        } catch {
            // Offline or the server is down: show the last good answer rather than an error.
            let cancelled = error is CancellationError || (error as? URLError)?.code == .cancelled
            if !cancelled, !volatile, let data = await ResponseCache.shared.any(key),
               let value = try? JSONDecoder().decode(T.self, from: data) {
                return value
            }
            throw error
        }
    }
}

/// Answers kept for two minutes in memory (so going back and forth is instant) and on disk
/// as a fallback for when the network fails.
actor ResponseCache {
    static let shared = ResponseCache()

    private var memory: [String: (data: Data, at: Date)] = [:]
    private let folder: URL
    private let lifetime: TimeInterval = 120

    private init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        folder = caches.appendingPathComponent("API", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    func recent(_ key: String) -> Data? {
        guard let hit = memory[key], Date().timeIntervalSince(hit.at) < lifetime else { return nil }
        return hit.data
    }

    func any(_ key: String) -> Data? {
        memory[key]?.data ?? (try? Data(contentsOf: file(for: key)))
    }

    func store(_ data: Data, for key: String) {
        if memory.count > 80 { memory.removeAll() }
        memory[key] = (data, Date())
        if data.count < 3_000_000 { try? data.write(to: file(for: key), options: .atomic) }
    }

    private func file(for key: String) -> URL {
        let hash = key.unicodeScalars.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1.value)) &* 1099511628211 }
        return folder.appendingPathComponent(String(hash, radix: 16) + ".json")
    }
}
