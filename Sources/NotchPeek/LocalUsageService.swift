import Foundation

/// Path 1: read Claude Code's JSONL logs locally. Offline, no credentials.
/// Note: it only covers Claude Code usage on this Mac, and cache-read tokens
/// are not counted (they are huge and don't represent quota load).
enum LocalUsageService {
    static func load() -> LocalUsage {
        let fm = FileManager.default
        let root = fm.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")
        guard let en = fm.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey]) else {
            return LocalUsage()
        }

        let now = Date()
        let cutoff = now.addingTimeInterval(-8 * 86_400)
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()

        var seen = Set<String>()
        var events: [(Date, Int)] = []

        for case let url as URL in en where url.pathExtension == "jsonl" {
            if let m = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
               m < cutoff { continue }
            guard let data = try? Data(contentsOf: url) else { continue }

            for line in data.split(separator: UInt8(ascii: "\n")) {
                guard
                    let obj = try? JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
                    let ts = obj["timestamp"] as? String,
                    let date = isoFrac.date(from: ts) ?? isoPlain.date(from: ts),
                    date >= cutoff,
                    let msg = obj["message"] as? [String: Any],
                    let usage = msg["usage"] as? [String: Any]
                else { continue }

                // Dedup: one response can be logged several times.
                let key = ((msg["id"] as? String) ?? "") + ":" + ((obj["requestId"] as? String) ?? "")
                if key != ":" && !seen.insert(key).inserted { continue }

                let tokens = ["input_tokens", "output_tokens", "cache_creation_input_tokens"]
                    .reduce(0) { $0 + ((usage[$1] as? Int) ?? 0) }
                events.append((date, tokens))
            }
        }

        var result = LocalUsage()
        let cal = Calendar.current
        let startToday = cal.startOfDay(for: now)
        let fiveHAgo = now.addingTimeInterval(-5 * 3_600)
        let sevenDAgo = now.addingTimeInterval(-7 * 86_400)

        var perDay: [Date: Int] = [:]
        for (date, t) in events {
            if date >= fiveHAgo { result.last5hTokens += t }
            if date >= sevenDAgo { result.last7dTokens += t }
            if date >= startToday { result.todayTokens += t }
            perDay[cal.startOfDay(for: date), default: 0] += t
        }
        result.daily = (0..<7).reversed().compactMap { offset in
            guard let day = cal.date(byAdding: .day, value: -offset, to: startToday) else { return nil }
            return DayUsage(id: day, tokens: perDay[day] ?? 0)
        }
        return result
    }
}
