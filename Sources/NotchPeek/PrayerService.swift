import Foundation
import Combine

enum Prayer: String, CaseIterable, Identifiable {
    case fajr, dhuhr, asr, maghrib, isha

    var id: String { rawValue }
    /// Key in the Aladhan "timings" object ("Fajr", "Dhuhr", ...).
    var apiKey: String { rawValue.capitalized }

    var title: String {
        switch self {
        case .fajr:    return L10n.t("Subuh", "Fajr")
        case .dhuhr:   return L10n.t("Dzuhur", "Dhuhr")
        case .asr:     return L10n.t("Ashar", "Asr")
        case .maghrib: return "Maghrib"
        case .isha:    return L10n.t("Isya", "Isha")
        }
    }
}

/// One day of prayer times as returned by Aladhan (cached on disk).
struct PrayerDay: Codable, Equatable {
    let key: String                 // yyyy-MM-dd in the place's time zone
    let times: [String: String]     // Prayer.rawValue → "HH:mm"
    let hijriDay: Int
    let hijriMonth: Int
    let hijriMonthEn: String
    let hijriYear: String
}

struct PrayerSlot: Identifiable, Equatable {
    let prayer: Prayer
    let time: Date
    let text: String                // "15.16" (Indonesian) or "15:16"
    var id: String { prayer.rawValue }
}

/// Everything the Prayer Time tab draws, computed for one moment.
struct PrayerSnapshot {
    let city: String
    let hijri: String
    let slots: [PrayerSlot]         // today's five prayers
    let nextIndex: Int              // slots.count = all of today's are past; `next` is then tomorrow's Fajr
    let next: PrayerSlot
    let remaining: TimeInterval
    let progress: Double            // 0...1 along the timeline
}

/// "1j 24m" / "1h 24m"; under an hour just "42m". Rounds up to the minute.
func shortDuration(_ seconds: TimeInterval) -> String {
    let m = max(1, Int(ceil(seconds / 60)))
    let h = m / 60, r = m % 60
    if h == 0 { return "\(r)m" }
    return L10n.t("\(h)j \(r)m", "\(h)h \(r)m")
}

/// Prayer times from the Aladhan API (Kemenag RI method) for the saved city, cached per day.
/// Posts a notice when a prayer time comes in.
@MainActor
final class PrayerStore: ObservableObject {
    /// Used until a city is chosen in Settings.
    static let fallback = SavedPlace(city: "Jakarta", country: "Indonesia", latitude: -6.2088, longitude: 106.8456, timeZone: "Asia/Jakarta")

    private static let cacheKey = "prayer.cache"
    private static let notifiedKey = "prayer.lastNotified"
    private static let kemenagMethod = 20
    /// A prayer time older than this is not announced (e.g. the app was asleep).
    private static let noticeWindow: TimeInterval = 5 * 60

    @Published private(set) var now = Date()
    @Published private(set) var days: [String: PrayerDay] = [:]
    @Published private(set) var failed = false
    var onNotice: ((NoticeInfo) -> Void)?

    private let settings: SettingsStore
    private let defaults = UserDefaults.standard
    private var timer: Timer?
    private var placeObserver: AnyCancellable?
    private var loading = false
    private var retryAfter = Date.distantPast

    init(settings: SettingsStore) { self.settings = settings }

    private var place: SavedPlace { settings.place ?? Self.fallback }
    private var placeKey: String { String(format: "%.4f,%.4f", place.latitude, place.longitude) }
    private var tz: TimeZone { TimeZone(identifier: place.timeZone) ?? .current }
    private var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = tz
        return c
    }

    func start() {
        loadCache()
        placeObserver = settings.$place.dropFirst().sink { [weak self] _ in
            Task { @MainActor in self?.placeChanged() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        tick()
    }

    // MARK: Snapshot

    var snapshot: PrayerSnapshot? {
        guard let today = days[dayKey(now)] else { return nil }
        let slots = slots(for: today)
        guard slots.count == Prayer.allCases.count else { return nil }
        let index = slots.firstIndex { $0.time > now } ?? slots.count
        guard let next = index < slots.count ? slots[index] : tomorrowFajr() else { return nil }

        let progress: Double
        if index == 0 {
            progress = 0
        } else if index == slots.count {
            progress = 1
        } else {
            let from = slots[index - 1].time
            let elapsed = min(1, max(0, now.timeIntervalSince(from) / next.time.timeIntervalSince(from)))
            progress = (Double(index - 1) + elapsed) / Double(slots.count - 1)
        }
        return PrayerSnapshot(city: place.city, hijri: hijriText(today), slots: slots, nextIndex: index,
                              next: next, remaining: next.time.timeIntervalSince(now), progress: progress)
    }

    private func tomorrowFajr() -> PrayerSlot? {
        guard let tomorrow = cal.date(byAdding: .day, value: 1, to: now), let day = days[dayKey(tomorrow)] else { return nil }
        return slots(for: day).first
    }

    private func slots(for day: PrayerDay) -> [PrayerSlot] {
        let ymd = day.key.split(separator: "-").compactMap { Int($0) }
        guard ymd.count == 3 else { return [] }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = tz
        formatter.dateFormat = "HH:mm"
        return Prayer.allCases.compactMap { prayer in
            guard let raw = day.times[prayer.rawValue] else { return nil }
            let hm = raw.prefix(5).split(separator: ":").compactMap { Int($0) }
            guard hm.count == 2,
                  let time = cal.date(from: DateComponents(year: ymd[0], month: ymd[1], day: ymd[2], hour: hm[0], minute: hm[1]))
            else { return nil }
            let text = formatter.string(from: time)
            return PrayerSlot(prayer: prayer, time: time, text: L10n.t(text.replacingOccurrences(of: ":", with: "."), text))
        }
    }

    private static let hijriMonthsId = ["Muharam", "Safar", "Rabiul Awal", "Rabiul Akhir", "Jumadil Awal", "Jumadil Akhir",
                                        "Rajab", "Syakban", "Ramadan", "Syawal", "Zulkaidah", "Zulhijah"]

    private func hijriText(_ day: PrayerDay) -> String {
        let month = L10n.isIndonesian && (1...12).contains(day.hijriMonth) ? Self.hijriMonthsId[day.hijriMonth - 1] : day.hijriMonthEn
        return "\(day.hijriDay) \(month) \(day.hijriYear)"
    }

    /// "WIB" / "WITA" / "WIT" for Indonesian zones, otherwise the system abbreviation.
    var zoneLabel: String {
        switch place.timeZone {
        case "Asia/Jakarta", "Asia/Pontianak": return "WIB"
        case "Asia/Makassar":                  return "WITA"
        case "Asia/Jayapura":                  return "WIT"
        default:                               return tz.abbreviation() ?? place.timeZone
        }
    }

    // MARK: Ticking and notices

    private func tick() {
        now = Date()
        announceIfDue()
        if !loading, now >= retryAfter, days[dayKey(now)] == nil || tomorrowFajr() == nil {
            Task { await load() }
        }
    }

    private func announceIfDue() {
        guard let day = days[dayKey(now)] else { return }
        let slots = slots(for: day)
        for slot in slots where slot.time <= now && now.timeIntervalSince(slot.time) < Self.noticeWindow {
            let id = "\(day.key)-\(slot.prayer.rawValue)"
            guard defaults.string(forKey: Self.notifiedKey) != id else { continue }
            defaults.set(id, forKey: Self.notifiedKey)
            let following = (slots + [tomorrowFajr()].compactMap { $0 }).first { $0.time > slot.time }
            onNotice?(notice(for: slot, following: following))
        }
    }

    private func notice(for slot: PrayerSlot, following: PrayerSlot?) -> NoticeInfo {
        let detail = following.map {
            L10n.t("Berikutnya \($0.prayer.title) \($0.text) · \(shortDuration($0.time.timeIntervalSince(now))) lagi",
                   "Next: \($0.prayer.title) \($0.text) · in \(shortDuration($0.time.timeIntervalSince(now)))")
        } ?? ""
        return NoticeInfo(style: .prayer,
                          title: L10n.t("Waktu \(slot.prayer.title)", "Time for \(slot.prayer.title)"),
                          subtitle: place.city, detail: detail, value: slot.text, valueCaption: zoneLabel)
    }

    // MARK: Loading

    private func placeChanged() {
        days = [:]
        failed = false
        retryAfter = .distantPast
        tick()
    }

    private func load() async {
        loading = true
        defer { loading = false }
        let requested = place, requestedKey = placeKey
        let tomorrow = cal.date(byAdding: .day, value: 1, to: now) ?? now.addingTimeInterval(86_400)
        var changed = false, missed = false
        for key in [dayKey(now), dayKey(tomorrow)] where days[key] == nil {
            if let day = await fetch(key, place: requested) {
                guard requestedKey == placeKey else { return }   // the city changed meanwhile
                days[key] = day
                changed = true
            } else {
                missed = true
            }
        }
        failed = missed && days[dayKey(now)] == nil
        retryAfter = missed ? Date().addingTimeInterval(300) : .distantPast
        if changed { saveCache() }
    }

    private func fetch(_ key: String, place: SavedPlace) async -> PrayerDay? {
        let ymd = key.split(separator: "-").map(String.init)
        guard ymd.count == 3 else { return nil }
        var comps = URLComponents(string: "https://api.aladhan.com/v1/timings/\(ymd[2])-\(ymd[1])-\(ymd[0])")!
        comps.queryItems = [
            URLQueryItem(name: "latitude", value: String(place.latitude)),
            URLQueryItem(name: "longitude", value: String(place.longitude)),
            URLQueryItem(name: "method", value: String(Self.kemenagMethod)),
            URLQueryItem(name: "timezonestring", value: place.timeZone),
        ]
        var request = URLRequest(url: comps.url!)
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let reply = try? JSONDecoder().decode(AladhanReply.self, from: data) else { return nil }

        var times: [String: String] = [:]
        for prayer in Prayer.allCases {
            guard let raw = reply.data.timings[prayer.apiKey] else { return nil }
            times[prayer.rawValue] = String(raw.prefix(5))
        }
        let hijri = reply.data.date.hijri
        return PrayerDay(key: key, times: times, hijriDay: Int(hijri.day) ?? 0, hijriMonth: hijri.month.number,
                         hijriMonthEn: hijri.month.en, hijriYear: hijri.year)
    }

    private struct AladhanReply: Decodable {
        struct Payload: Decodable { let timings: [String: String]; let date: DateInfo }
        struct DateInfo: Decodable { let hijri: Hijri }
        struct Hijri: Decodable { let day: String; let month: Month; let year: String }
        struct Month: Decodable { let number: Int; let en: String }
        let data: Payload
    }

    private func dayKey(_ date: Date) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }

    // MARK: Cache (so the tab still works offline)

    private struct Cache: Codable { let placeKey: String; let days: [PrayerDay] }

    private func loadCache() {
        guard let data = defaults.data(forKey: Self.cacheKey),
              let cache = try? JSONDecoder().decode(Cache.self, from: data), cache.placeKey == placeKey else { return }
        days = Dictionary(uniqueKeysWithValues: cache.days.map { ($0.key, $0) })
    }

    private func saveCache() {
        let yesterday = cal.date(byAdding: .day, value: -1, to: now) ?? now
        let keep = days.values.filter { $0.key >= dayKey(yesterday) }
        if let data = try? JSONEncoder().encode(Cache(placeKey: placeKey, days: Array(keep))) {
            defaults.set(data, forKey: Self.cacheKey)
        }
    }
}
