import Foundation

/// One quota window (5-hour or weekly) from the usage endpoint.
struct QuotaWindow: Codable {
    var percent: Double      // 0...100
    var resetsAt: Date?
}

struct RemoteUsage: Codable {
    var fiveHour: QuotaWindow?
    var weekly: QuotaWindow?
}

struct DayUsage: Identifiable {
    let id: Date
    let tokens: Int
}

/// Usage computed from Claude Code's local logs (~/.claude/projects).
struct LocalUsage {
    var last5hTokens = 0
    var last7dTokens = 0
    var todayTokens = 0
    var daily: [DayUsage] = []   // last 7 days, oldest -> newest
}

func formatTokens(_ n: Int) -> String {
    switch n {
    case 1_000_000...: return String(format: "%.1fM", Double(n) / 1_000_000)
    case 1_000...:     return String(format: "%.0fK", Double(n) / 1_000)
    default:           return "\(n)"
    }
}

func formatReset(_ date: Date?) -> String {
    guard let date else { return "-" }
    let s = Int(date.timeIntervalSinceNow)
    if s <= 0 { return L10n.t("segera", "soon") }
    let d = s / 86_400, h = (s % 86_400) / 3_600, m = (s % 3_600) / 60
    if d > 0 { return L10n.t("\(d)h \(h) jam", "\(d)d \(h)h") }
    if h > 0 { return L10n.t("\(h) jam \(m)m", "\(h)h \(m)m") }
    return "\(m)m"
}
