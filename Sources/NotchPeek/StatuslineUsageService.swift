import Foundation

/// Path 1 (recommended): Claude Code sends `rate_limits` (5-hour and 7-day windows) to the status line.
/// The script `scripts/notchpeek.py statusline` saves it to ~/.claude/notchpeek-usage.json,
/// and that file is read here. No network calls and no Keychain token needed.
enum StatuslineUsageService {
    static let fileURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/notchpeek-usage.json")
    /// File name from before this app was called NotchPeek (NotchQuota); read as a fallback until install.sh is run again.
    private static let legacyURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/notchquota-usage.json")

    struct Snapshot {
        var usage: RemoteUsage
        var updated: Date      // when Claude Code last wrote this file
    }

    static func load() -> Snapshot? {
        guard let data = (try? Data(contentsOf: fileURL)) ?? (try? Data(contentsOf: legacyURL)),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }

        let stamp = number(root["updated"]) ?? 0
        let updated = Date(timeIntervalSince1970: stamp)

        let five = window(root["five_hour"])
        let week = window(root["seven_day"])
        if five == nil && week == nil { return nil }
        return Snapshot(usage: RemoteUsage(fiveHour: five, weekly: week), updated: updated)
    }

    private static func number(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let i = v as? Int { return Double(i) }
        return nil
    }

    /// `resets_at` can be an epoch (seconds or milliseconds) or an ISO 8601 string.
    private static func date(_ v: Any?) -> Date? {
        if let n = number(v) { return Date(timeIntervalSince1970: n > 1e12 ? n / 1000 : n) }
        if let s = v as? String {
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
        }
        return nil
    }

    private static func window(_ v: Any?) -> QuotaWindow? {
        guard let w = v as? [String: Any], let pct = number(w["used_percentage"]) else { return nil }
        let reset = date(w["resets_at"])
        // The window has passed its reset: the old usage no longer applies.
        if let reset, reset <= Date() { return QuotaWindow(percent: 0, resetsAt: nil) }
        return QuotaWindow(percent: min(max(pct, 0), 100), resetsAt: reset)
    }
}
