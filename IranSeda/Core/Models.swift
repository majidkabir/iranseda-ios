import Foundation

// MARK: - Lenient decoding helpers
// The API sends almost everything as strings, sometimes as numbers, and often
// omits keys. These wrappers make every field optional-with-default.

@propertyWrapper
struct Lossy: Decodable, Hashable {
    var wrappedValue: String
    init(wrappedValue: String = "") { self.wrappedValue = wrappedValue }
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        if let s = try? c.decode(String.self) { wrappedValue = s }
        else if let i = try? c.decode(Int.self) { wrappedValue = String(i) }
        else if let d = try? c.decode(Double.self) { wrappedValue = String(d) }
        else if let b = try? c.decode(Bool.self) { wrappedValue = b ? "1" : "0" }
        else { wrappedValue = "" }
    }
}

private struct Skip: Decodable { init(from decoder: Decoder) throws {} }

@propertyWrapper
struct LossyList<T: Decodable>: Decodable {
    var wrappedValue: [T]
    init(wrappedValue: [T] = []) { self.wrappedValue = wrappedValue }
    init(from decoder: Decoder) throws {
        var out: [T] = []
        if var c = try? decoder.unkeyedContainer() {
            while !c.isAtEnd {
                if let v = try? c.decode(T.self) { out.append(v) } else { _ = try? c.decode(Skip.self) }
            }
        }
        wrappedValue = out
    }
}

extension KeyedDecodingContainer {
    func decode(_ type: Lossy.Type, forKey key: Key) throws -> Lossy {
        (try? decodeIfPresent(type, forKey: key)) ?? Lossy()
    }
    func decode<T: Decodable>(_ type: LossyList<T>.Type, forKey key: Key) throws -> LossyList<T> {
        (try? decodeIfPresent(type, forKey: key)) ?? LossyList()
    }
}

// MARK: - initv8: the list of hubs (book, podcast, music, ...)

struct InitConfig: Decodable {
    @LossyList var Base: [Hub]
}

struct Hub: Decodable, Identifiable {
    @Lossy var Id: String
    @Lossy var headerTitle: String
    @Lossy var LogoTitle: String
    @Lossy var LogoImage: String
    @Lossy var UrlType: String      // "base" = content hub, "radio" = radio list, "web"/"external" = links
    @Lossy var UrlAddress: String
    @LossyList var tabs: [HubTab]
    var id: String { Id }
    var title: String { LogoTitle.isEmpty ? headerTitle : LogoTitle }
}

struct HubTab: Decodable, Identifiable {
    @Lossy var tabID: String
    @Lossy var Title: String
    @Lossy var FeedAddress: String
    @Lossy var TabEnabled: String
    var id: String { tabID + FeedAddress }

    enum CodingKeys: String, CodingKey {
        case tabID = "ID"
        case Title, FeedAddress, TabEnabled
    }
}

// MARK: - Feed page: containers of boxes (used by every hub tab and list)

struct FeedPage: Decodable {
    @Lossy var ServerTime: String
    @Lossy var Infinity: String     // "true" or "1" when more pages exist (next page: add pn=2, pn=3, ...)
    @Lossy var containerInfinity: String   // "1" when the containers themselves continue on later pages
    @Lossy var PageTitle: String
    @LossyList var Containers: [FeedContainer]

    var hasMore: Bool { ["true", "1"].contains(Infinity.lowercased()) || containerInfinity == "1" }
}

struct FeedContainer: Decodable {
    @Lossy var Title: String
    @Lossy var MoreTitle: String
    @Lossy var MoreLink: String
    @Lossy var isHorizontal: String
    @Lossy var isCircle: String
    @Lossy var kind: String         // "41" = wide banners
    @LossyList var boxes: [FeedBox]

    enum CodingKeys: String, CodingKey {
        case Title, MoreTitle, MoreLink, isHorizontal, isCircle, boxes
        case kind = "Type"
    }

    var isBanner: Bool { kind == "41" }
}

struct FeedBox: Decodable {
    @Lossy var ItemID: String
    @Lossy var image: String
    @Lossy var URL: String
    @Lossy var URLType: String      // 9 = playable item, 7 = serial/programme home, 8 = another list
    @Lossy var title: String
    @Lossy var duration: String     // milliseconds
    @LossyList var tags: [Tag]
    /// "author" for unnamed tags, "تعداد: ۱۶۲" for named ones.
    var subtitle: String {
        tags.compactMap { tag -> String? in
            if tag.tagvalue.isEmpty { return nil }
            return tag.tagname.isEmpty ? tag.tagvalue : Format.fa(tag.tagname + " " + tag.tagvalue)
        }
        .joined(separator: "، ")
    }
}

struct Tag: Decodable {
    @Lossy var tagname: String
    @Lossy var tagvalue: String
}

// MARK: - Player detail: one playable item with its tracks
// Returned by .../Details, .../SerialDetails, /radio/liveplayer, /radio/playbyepgid, /radio/playbytime

struct PlayerDetail: Decodable {
    @Lossy var itemid: String
    @Lossy var title: String
    @Lossy var PlaylistTitle: String
    @Lossy var chTitle: String
    @Lossy var type: String         // "aod" or "live"
    @Lossy var image: String
    @Lossy var imageCover: String
    @Lossy var abstract: String
    @Lossy var desc: String
    @LossyList var mainTags: [Tag]
    @LossyList var items: [Track]
    @LossyList var related: [RelatedItem]

    enum CodingKeys: String, CodingKey {
        case itemid, title, PlaylistTitle, chTitle, type, image, abstract, desc, mainTags, items, related
        case imageCover = "image-cover"
    }

    var displayTitle: String { title.isEmpty ? PlaylistTitle : title }
    var isLive: Bool { type == "live" }
    var cover: String { imageCover.isEmpty ? image : imageCover }
}

struct Track: Decodable {
    @Lossy var name: String
    @Lossy var duration: String     // milliseconds
    @Lossy var candownload: String
    @Lossy var FileID: String
    @Lossy var FileKey: String
    @Lossy var playUrl: String      // HLS playlist
    @LossyList var download: [DownloadOption]
}

struct DownloadOption: Decodable {
    @Lossy var downloadUrl: String
    @Lossy var fileSize: String
    @Lossy var bitRate: String
    @Lossy var `extension`: String
}

struct RelatedItem: Decodable {
    @Lossy var ItemID: String
    @Lossy var image: String
    @Lossy var URL: String
    @Lossy var title: String
    @Lossy var urlType: String
}

// MARK: - Serial home / radio programme home

struct HomeInfo: Decodable {
    @Lossy var serialName: String
    @Lossy var programName: String
    @Lossy var radioName: String
    @Lossy var imageurl: String
    @Lossy var abstract: String
    @Lossy var description: String
    @LossyList var tabs: [LinkTab]
    var title: String { serialName.isEmpty ? programName : serialName }
}

struct LinkTab: Decodable, Identifiable {
    @Lossy var title: String
    @Lossy var feedAddress: String
    @Lossy var type: String
    var id: String { type + feedAddress }
}

// MARK: - Radio

struct RadioList: Decodable {
    @LossyList var channels: [Channel]
}

struct Channel: Decodable, Identifiable {
    @Lossy var id: String
    @Lossy var title: String
    @Lossy var typeTitle: String    // سراسری (national) / استانی (provincial)
    @Lossy var logo: String
    @Lossy var name: String         // programme on air now
    @LossyList var tabs: [LinkTab]  // 1 live, 2 schedule, 3 programmes, 4 time archive
    var liveTab: LinkTab? { tabs.first { $0.type == "1" && !$0.feedAddress.isEmpty } }
}

struct LiveInfo: Decodable {
    @Lossy var name: String
    @Lossy var image: String
    @Lossy var PlayURL: String
    @Lossy var desc1: String
    @Lossy var desc2: String
    @Lossy var programHome: String
}

struct Schedule: Decodable {
    @LossyList var EPGRecords: [ScheduleRecord]
}

struct ScheduleRecord: Decodable {
    @Lossy var epgid: String
    @Lossy var programname: String
    @Lossy var programdesc1: String
    @Lossy var start: String        // epoch milliseconds
    @Lossy var status: String       // "live" for the current programme
    @Lossy var image: String
    @Lossy var epgDesc: String      // link to a player detail
}

struct ProgramItem: Decodable {
    @Lossy var groupID: String
    @Lossy var title: String
    @Lossy var imageUrl: String
    @Lossy var programHome: String
}

/// Past episodes of a radio programme.
struct ProgramEpisodes: Decodable {
    @LossyList var episodes: [Episode]
}

struct Episode: Decodable {
    @Lossy var itemid: String
    @Lossy var day: String
    @Lossy var month: String
    @Lossy var year: String         // e.g. "1405-ساعت 02:00"
    @Lossy var description1: String
    @Lossy var duration: String     // seconds
    @Lossy var PlayURL: String

    var title: String {
        let parts = year.components(separatedBy: "-")
        let date = [day, month, parts.first ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
        let time = parts.count > 1 ? parts[1].trimmingCharacters(in: .whitespaces) : ""
        return Format.fa(time.isEmpty ? date : date + "، " + time)
    }

    /// "شنبه ۲۳ آبان ۱۴۰۵": with the weekday, which is how people remember a broadcast.
    var dateTitle: String {
        let parts = year.components(separatedBy: "-")
        let date = Format.fa([day, month, parts.first ?? ""].filter { !$0.isEmpty }.joined(separator: " "))
        guard let weekday = Format.persianWeekday(day: day, month: month, year: parts.first ?? "") else { return date }
        return weekday + " " + date
    }

    /// "۲۲:۰۰، ۲ ساعت" (the server's own "ساعت" before the time is dropped: it would read twice).
    var timeAndLength: String {
        let parts = year.components(separatedBy: "-")
        let time = parts.count > 1 ? parts[1].replacingOccurrences(of: "ساعت", with: "").trimmingCharacters(in: .whitespaces) : ""
        return [Format.fa(time), Format.length(seconds: Double(duration) ?? 0)].filter { !$0.isEmpty }.joined(separator: "، ")
    }
}

struct TimeArchive: Decodable {
    @Lossy var dateStr: String
    @LossyList var items: [TimeSlot]
}

struct TimeSlot: Decodable {
    @Lossy var TimeArchivePart: String
    @Lossy var timeStr: String
}

struct TimeArchivePart: Decodable {
    @Lossy var dateStr: String
    @Lossy var timeStr: String
    @Lossy var PlayUrlByTime: String
    @LossyList var programs: [ArchivedProgram]
}

struct ArchivedProgram: Decodable {
    @Lossy var progName: String
    @Lossy var progDesc1: String
    @Lossy var progCoverUrl: String
    @Lossy var progStart: String
    @Lossy var progDuration: String
    @Lossy var PlayUrl: String
}

// MARK: - Formatting

enum Format {
    /// "12590000" (ms) -> "3:29:50"
    /// Western digits to Persian ones, so numbers match the rest of the text.
    static func fa(_ text: String) -> String {
        String(text.map { ch -> Character in
            guard let d = ch.wholeNumberValue, ch.isASCII, let scalar = Unicode.Scalar(0x06F0 + UInt32(d)) else { return ch }
            return Character(scalar)
        })
    }

    static func fa(_ number: Int) -> String { fa(String(number)) }

    static func duration(ms: String) -> String {
        guard let v = Double(ms), v > 0 else { return "" }
        return clock(v / 1000)
    }

    static func clock(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "–" }
        let t = Int(seconds)
        let h = t / 3600, m = (t % 3600) / 60, s = t % 60
        return fa(h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s))
    }

    static func bytes(_ count: Int64) -> String {
        let mb = Double(count) / 1_000_000
        if mb >= 1000 { return fa(String(format: "%.1f", mb / 1000)).replacingOccurrences(of: ".", with: "٫") + " گیگابایت" }
        if mb >= 10 { return fa(String(format: "%.0f", mb)) + " مگابایت" }
        return fa(String(format: "%.1f", mb)).replacingOccurrences(of: ".", with: "٫") + " مگابایت"
    }

    /// A plain Persian sentence for any failure: what happened, not the system's English.
    static func message(for error: Error) -> String {
        if let failure = error as? API.Failure { return failure.errorDescription ?? "" }
        if let url = error as? URLError {
            switch url.code {
            case .notConnectedToInternet, .networkConnectionLost, .dataNotAllowed:
                return "اینترنت وصل نیست. اتصال را بررسی کنید و دوباره امتحان کنید."
            case .timedOut:
                return "سرور ایران‌صدا جواب نداد. کمی بعد دوباره امتحان کنید."
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return "اتصال به سرور ایران‌صدا برقرار نشد."
            default:
                return "اتصال برقرار نشد."
            }
        }
        if error is DecodingError { return "پاسخ سرور قابل خواندن نبود." }
        // The system's own text is English (iOS has no Persian): a Persian sentence instead.
        return "خطایی پیش آمد؛ دوباره امتحان کنید."
    }

    /// Server titles of live programmes end in "(زنده)"; the screen already says it is live.
    static func dropLiveTag(_ text: String) -> String {
        text.replacingOccurrences(of: "\\s*[(（]زنده[)）]\\s*$", with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// "۲ ساعت" / "۴۵ دقیقه" / "۱ ساعت و ۱۰ دقیقه" for lengths where seconds do not matter.
    static func length(seconds: Double) -> String {
        guard seconds.isFinite, seconds > 0 else { return "" }
        let minutes = Int((seconds / 60).rounded())
        let h = minutes / 60, m = minutes % 60
        if h == 0 { return fa(max(m, 1)) + " دقیقه" }
        return m == 0 ? fa(h) + " ساعت" : fa(h) + " ساعت و " + fa(m) + " دقیقه"
    }

    /// "قسمت ۱: فانوس دریایی" → ("قسمت ۱", "فانوس دریایی"), so titles are not broken at the colon.
    /// A title with no short lead before a colon is left whole.
    static func splitTitle(_ title: String) -> (number: String?, name: String) {
        guard let colon = title.range(of: ": ") ?? title.range(of: ":") else { return (nil, title) }
        let lead = title[..<colon.lowerBound].trimmingCharacters(in: .whitespaces)
        let rest = title[colon.upperBound...].trimmingCharacters(in: .whitespaces)
        guard !lead.isEmpty, !rest.isEmpty, lead.count <= 14 else { return (nil, title) }
        return (lead, rest)
    }

    /// "۴۲٪", drawn the same way everywhere (isolated, so the sign never changes sides).
    static func percent(_ fraction: Double) -> String {
        "\u{2066}" + fa(Int((fraction * 100).rounded())) + "٪\u{2069}"
    }

    /// A length as VoiceOver should say it: "۳۰ دقیقه و ۳۶ ثانیه".
    static func spoken(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "" }
        let t = Int(seconds)
        let h = t / 3600, m = (t % 3600) / 60, s = t % 60
        var parts: [String] = []
        if h > 0 { parts.append(fa(h) + " ساعت") }
        if m > 0 { parts.append(fa(m) + " دقیقه") }
        if s > 0 || parts.isEmpty { parts.append(fa(s) + " ثانیه") }
        return parts.joined(separator: " و ")
    }

    private static let persianMonths = ["فروردین", "اردیبهشت", "خرداد", "تیر", "مرداد", "شهریور",
                                        "مهر", "آبان", "آذر", "دی", "بهمن", "اسفند"]

    /// Latin digits from any of Persian/Arabic/Latin ones, for parsing.
    static func latin(_ text: String) -> String {
        String(text.map { ch -> Character in
            if let v = ch.unicodeScalars.first?.value {
                if (0x06F0...0x06F9).contains(v) { return Character(String(v - 0x06F0)) }
                if (0x0660...0x0669).contains(v) { return Character(String(v - 0x0660)) }
            }
            return ch
        })
    }

    /// "شنبه" for a Persian (solar hijri) date, or nil if it does not parse.
    static func persianWeekday(day: String, month: String, year: String) -> String? {
        guard let d = Int(latin(day).trimmingCharacters(in: .whitespaces)),
              let y = Int(latin(year).trimmingCharacters(in: .whitespaces)),
              let m = persianMonths.firstIndex(where: { month.contains($0) }) else { return nil }
        var calendar = Calendar(identifier: .persian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tehran") ?? .current
        // Noon, and read back in the same zone: a listener west of Tehran must not get the day before.
        guard let date = calendar.date(from: DateComponents(year: y, month: m + 1, day: d, hour: 12)) else { return nil }
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.locale = Locale(identifier: "fa_IR")
        f.dateFormat = "EEEE"
        return f.string(from: date)
    }

    /// "امروز"، "دیروز"، "۳ روز پیش"…
    static func ago(_ date: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "امروز" }
        if cal.isDateInYesterday(date) { return "دیروز" }
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: date), to: cal.startOfDay(for: Date())).day ?? 0
        if days < 7 { return fa(days) + " روز پیش" }
        if days < 14 { return "هفتهٔ پیش" }
        if days < 30 { return fa(days / 7) + " هفته پیش" }
        if days < 60 { return "ماه پیش" }
        return fa(days / 30) + " ماه پیش"
    }

    static func time(epochMs: String) -> String {
        guard let v = Double(epochMs), v > 0 else { return "" }
        let f = DateFormatter()
        // Latin digits in, Persian digits out (an Arabic-region device would otherwise give ٢٢:٠٠).
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        // In the listener's own time zone: for someone abroad, Tehran times would read wrong.
        f.timeZone = .current
        return fa(f.string(from: Date(timeIntervalSince1970: v / 1000)))
    }

    /// A clock time as "۲۲:۳۰" (24-hour, Persian digits), never "10:30 PM".
    static func clockTime(_ date: Date) -> String {
        let f = DateFormatter()
        // Latin digits in, Persian digits out (an Arabic-region device would otherwise give ٢٢:٠٠).
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "HH:mm"
        return fa(f.string(from: date))
    }
}
