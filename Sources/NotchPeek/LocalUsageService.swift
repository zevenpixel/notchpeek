import Foundation

/// Path 1: read Claude Code's JSONL logs locally. Offline, no credentials.
/// Note: it only covers Claude Code usage on this Mac, and cache-read tokens
/// are not counted (they are huge and don't represent quota load).
///
/// The logs reach hundreds of MB, so they are streamed line by line and remembered per file:
/// the logs are append-only, so a later call reads just what was added.
enum LocalUsageService {
    private struct Entry { let date: Date; let tokens: Int; let key: String }
    private struct FileCache { var bytesRead: UInt64 = 0; var entries: [Entry] = [] }

    private static var cache: [URL: FileCache] = [:]
    private static let lock = NSLock()      // one scan at a time; also guards `cache`

    static func load(root: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude/projects")) -> LocalUsage {
        lock.lock()
        defer { lock.unlock() }

        guard let en = FileManager.default.enumerator(at: root, includingPropertiesForKeys: [.contentModificationDateKey]) else {
            return LocalUsage()
        }

        let now = Date()
        let cutoff = now.addingTimeInterval(-8 * 86_400)
        let isoFrac = ISO8601DateFormatter()
        isoFrac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let isoPlain = ISO8601DateFormatter()
        let marker = Data("\"usage\"".utf8)

        func entry(_ line: Data) -> Entry? {
            guard
                line.range(of: marker) != nil,      // most lines carry no usage: skip the JSON parsing
                let obj = try? JSONSerialization.jsonObject(with: line) as? [String: Any],
                let ts = obj["timestamp"] as? String,
                let date = isoFrac.date(from: ts) ?? isoPlain.date(from: ts),
                date >= cutoff,
                let msg = obj["message"] as? [String: Any],
                let usage = msg["usage"] as? [String: Any]
            else { return nil }
            let tokens = ["input_tokens", "output_tokens", "cache_creation_input_tokens"]
                .reduce(0) { $0 + ((usage[$1] as? Int) ?? 0) }
            return Entry(date: date, tokens: tokens,
                         key: ((msg["id"] as? String) ?? "") + ":" + ((obj["requestId"] as? String) ?? ""))
        }

        var seen = Set<String>()
        var events: [(Date, Int)] = []
        var kept: [URL: FileCache] = [:]

        for case let url as URL in en where url.pathExtension == "jsonl" {
            if let m = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
               m < cutoff { continue }

            var file = cache[url] ?? FileCache()
            readNewLines(url, into: &file, entry: entry)
            file.entries.removeAll { $0.date < cutoff }
            kept[url] = file

            // Dedup: one response can be logged several times.
            for e in file.entries where e.key == ":" || seen.insert(e.key).inserted {
                events.append((e.date, e.tokens))
            }
        }
        cache = kept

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

    /// Reads the complete lines added since the last call, 1 MB at a time.
    private static func readNewLines(_ url: URL, into file: inout FileCache, entry: (Data) -> Entry?) {
        guard let handle = try? FileHandle(forReadingFrom: url), let size = try? handle.seekToEnd() else { return }
        defer { try? handle.close() }
        if size < file.bytesRead { file = FileCache() }     // rewritten: start over
        guard size > file.bytesRead, (try? handle.seek(toOffset: file.bytesRead)) != nil else { return }

        var pending = Data()        // a line still waiting for its newline
        var more = true
        while more {
            more = autoreleasepool {
                guard let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty else { return false }
                var start = chunk.startIndex
                while let newline = chunk[start...].firstIndex(of: UInt8(ascii: "\n")) {
                    pending.append(chunk[start..<newline])
                    autoreleasepool {
                        if let e = entry(pending) { file.entries.append(e) }
                    }
                    file.bytesRead += UInt64(pending.count + 1)
                    pending.removeAll(keepingCapacity: true)
                    start = chunk.index(after: newline)
                }
                pending.append(chunk[start...])
                return true
            }
        }
    }
}
