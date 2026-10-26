import Foundation

/// Path 2: the UNOFFICIAL usage endpoint (the same one /usage in Claude Code uses).
/// Undocumented and may change at any time. All fragile details
/// (URL, header, field names) are deliberately kept in this file only.
///
/// NEEDS VERIFICATION on your Mac (see the README section "Where the usage numbers come from").
enum RemoteUsageError: LocalizedError {
    case noToken, http(Int), badFormat, rateLimited(TimeInterval?)

    var errorDescription: String? {
        switch self {
        case .noToken:      return L10n.t("Token Claude Code tidak ditemukan di Keychain", "Claude Code token not found in Keychain")
        case .http(let c):  return L10n.t("Endpoint usage membalas HTTP \(c)", "Usage endpoint replied with HTTP \(c)")
        case .badFormat:    return L10n.t("Format respons usage tidak dikenali", "Unrecognized usage response format")
        case .rateLimited:  return L10n.t("Dibatasi server (HTTP 429)", "Rate limited by server (HTTP 429)")
        }
    }
}

enum RemoteUsageService {
    // --- Fragile part: change here if Anthropic changes something ---
    static let endpoint = URL(string: "https://api.anthropic.com/api/oauth/usage")!
    static let betaHeader = "oauth-2025-04-20"
    static let keychainService = "Claude Code-credentials"
    // ------------------------------------------------------------------

    private static var cachedToken: String?

    static func fetch() async throws -> RemoteUsage {
        do {
            return try await request(token: try token(forceReload: false))
        } catch RemoteUsageError.http(let code) where code == 401 || code == 403 {
            // Token expired: re-read from Keychain (Claude Code refreshes it) and try once more.
            return try await request(token: try token(forceReload: true))
        }
    }

    private static func request(token: String) async throws -> RemoteUsage {
        var req = URLRequest(url: endpoint)
        req.timeoutInterval = 15
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue(betaHeader, forHTTPHeaderField: "anthropic-beta")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        let (data, resp) = try await URLSession.shared.data(for: req)
        guard let http = resp as? HTTPURLResponse else { throw RemoteUsageError.badFormat }
        if http.statusCode == 429 {
            let retry = http.value(forHTTPHeaderField: "Retry-After").flatMap { TimeInterval($0) }
            throw RemoteUsageError.rateLimited(retry)
        }
        guard http.statusCode == 200 else { throw RemoteUsageError.http(http.statusCode) }
        return try parse(data)
    }

    /// Tolerant parser: utilization is assumed to be 0...100, resets_at is ISO8601.
    static func parse(_ data: Data) throws -> RemoteUsage {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw RemoteUsageError.badFormat
        }
        func window(_ key: String) -> QuotaWindow? {
            guard let w = root[key] as? [String: Any],
                  let util = (w["utilization"] as? Double) ?? (w["utilization"] as? Int).map(Double.init)
            else { return nil }
            var date: Date?
            if let s = w["resets_at"] as? String {
                let f = ISO8601DateFormatter()
                f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                date = f.date(from: s) ?? ISO8601DateFormatter().date(from: s)
            }
            return QuotaWindow(percent: min(max(util, 0), 100), resetsAt: date)
        }
        let result = RemoteUsage(fiveHour: window("five_hour"), weekly: window("seven_day"))
        if result.fiveHour == nil && result.weekly == nil { throw RemoteUsageError.badFormat }
        return result
    }

    // MARK: - Token from Keychain (never printed or saved to disk)

    private static func token(forceReload: Bool) throws -> String {
        if !forceReload, let t = cachedToken { return t }
        guard let t = readTokenFromKeychain() else { throw RemoteUsageError.noToken }
        cachedToken = t
        return t
    }

    private static func readTokenFromKeychain() -> String? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", keychainService, "-w"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = Pipe()
        do { try p.run() } catch { return nil }
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { return nil }

        let raw = out.fileHandleForReading.readDataToEndOfFile()
        guard
            let json = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
            let oauth = json["claudeAiOauth"] as? [String: Any],
            let token = oauth["accessToken"] as? String
        else { return nil }
        return token
    }
}
