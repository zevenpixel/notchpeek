import Foundation
import CoreLocation
import Security

/// A place chosen for prayer times.
struct SavedPlace: Equatable {
    let city: String
    let country: String
    let latitude: Double
    let longitude: Double
    let timeZone: String
}

/// Minimal Keychain wrapper for one generic password per account (service = bundle id).
enum Keychain {
    private static let service = "id.web.nanio.notchpeek"

    private static func query(_ account: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: service,
         kSecAttrAccount as String: account]
    }

    static func set(_ value: String, account: String) {
        delete(account: account)
        var q = query(account)
        q[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(q as CFDictionary, nil)
    }

    static func get(account: String) -> String? {
        var q = query(account)
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete(account: String) {
        SecItemDelete(query(account) as CFDictionary)
    }
}

/// User settings for the prayer-time and workflow tabs: location (UserDefaults) and GitHub token (Keychain).
@MainActor
final class SettingsStore: ObservableObject {
    // UserDefaults keys. "prayer.city" is also read by the Prayer Time tab through @AppStorage.
    nonisolated static let cityKey = "prayer.city"
    // Whether the Prayer Time / Workflow tab is shown in the expanded notch (default on). Read through @AppStorage.
    nonisolated static let prayerTabKey = "tab.prayer.enabled"
    nonisolated static let workflowTabKey = "tab.workflow.enabled"
    nonisolated static let statusTabKey = "tab.status.enabled"
    private static let kumaURLKey = "kuma.url"
    private static let sshTargetKey = "kuma.sshTarget"
    private static let countryKey = "prayer.country"
    private static let latKey = "prayer.lat"
    private static let lonKey = "prayer.lon"
    private static let tzKey = "prayer.tz"
    private static let loginKey = "github.login"
    private static let reposKey = "workflow.repos"
    private static let showsKey = "series.followed"
    private static let tokenAccount = "github-token"

    @Published private(set) var place: SavedPlace?
    @Published private(set) var githubLogin: String?
    /// "owner/name" repos whose GitHub Actions runs the Workflow tab follows.
    @Published private(set) var repos: [String] = []
    /// Series and anime whose new episodes show up in the Events & Reminders agenda.
    @Published private(set) var followedShows: [FollowedShow] = []

    /// Address of the Uptime Kuma status page the Status tab reads; empty until set.
    @Published private(set) var kumaURL = ""
    /// SSH destination for the tunnel to Kuma; empty means no tunnel.
    @Published private(set) var sshTarget = ""

    private let defaults = UserDefaults.standard

    init() {
        if let city = defaults.string(forKey: Self.cityKey), defaults.object(forKey: Self.latKey) != nil {
            place = SavedPlace(city: city,
                               country: defaults.string(forKey: Self.countryKey) ?? "",
                               latitude: defaults.double(forKey: Self.latKey),
                               longitude: defaults.double(forKey: Self.lonKey),
                               timeZone: defaults.string(forKey: Self.tzKey) ?? TimeZone.current.identifier)
        }
        // Only trust the stored login if the token is still in the Keychain.
        if Keychain.get(account: Self.tokenAccount) != nil { githubLogin = defaults.string(forKey: Self.loginKey) }
        repos = defaults.stringArray(forKey: Self.reposKey) ?? []
        kumaURL = defaults.string(forKey: Self.kumaURLKey) ?? ""
        sshTarget = defaults.string(forKey: Self.sshTargetKey) ?? ""
        if let data = defaults.data(forKey: Self.showsKey), let shows = try? JSONDecoder().decode([FollowedShow].self, from: data) {
            followedShows = shows
        }
    }

    // MARK: Uptime Kuma

    /// Returns an error message when the text isn't an SSH destination; empty turns the tunnel off.
    func setSSHTarget(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.isEmpty || SSHTunnel.isValid(target: text) else {
            return L10n.t("Isi user@host atau alias dari ~/.ssh/config, tanpa opsi.",
                          "Enter user@host or a ~/.ssh/config alias, without options.")
        }
        sshTarget = text
        defaults.set(text, forKey: Self.sshTargetKey)
        return nil
    }

    /// Saves the status page address (empty clears it). Returns an error message, or nil on success.
    func setKumaURL(_ raw: String) -> String? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.isEmpty || KumaAPI.parse(text) != nil else {
            return L10n.t("Pakai alamat status page, mis. http://localhost:3006/status/nama.",
                          "Use the status page address, e.g. http://localhost:3006/status/name.")
        }
        kumaURL = text
        defaults.set(text, forKey: Self.kumaURLKey)
        return nil
    }

    // MARK: Series & anime

    func follow(_ show: FollowedShow) {
        guard !followedShows.contains(show) else { return }
        followedShows.append(show)
        saveShows()
    }

    func unfollow(_ show: FollowedShow) {
        followedShows.removeAll { $0 == show }
        saveShows()
    }

    private func saveShows() {
        defaults.set(try? JSONEncoder().encode(followedShows), forKey: Self.showsKey)
    }

    /// The saved GitHub token, for the workflow service. Never log it.
    var githubToken: String? { Keychain.get(account: Self.tokenAccount) }

    // MARK: Location

    /// Looks the city up and saves it. Returns an error message, or nil on success.
    func saveCity(_ query: String) async -> String? {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return L10n.t("Isi nama kota dulu.", "Enter a city name first.") }
        do {
            let marks = try await CLGeocoder().geocodeAddressString(text)
            guard let mark = marks.first, let coord = mark.location?.coordinate else {
                return L10n.t("Kota tidak ditemukan.", "City not found.")
            }
            let found = SavedPlace(city: mark.locality ?? mark.name ?? text,
                                   country: mark.country ?? "",
                                   latitude: coord.latitude,
                                   longitude: coord.longitude,
                                   timeZone: mark.timeZone?.identifier ?? TimeZone.current.identifier)
            defaults.set(found.city, forKey: Self.cityKey)
            defaults.set(found.country, forKey: Self.countryKey)
            defaults.set(found.latitude, forKey: Self.latKey)
            defaults.set(found.longitude, forKey: Self.lonKey)
            defaults.set(found.timeZone, forKey: Self.tzKey)
            place = found
            return nil
        } catch let error as CLError where error.code == .geocodeFoundNoResult {
            return L10n.t("Kota tidak ditemukan.", "City not found.")
        } catch {
            return L10n.t("Pencarian gagal (cek koneksi internet).", "Search failed (check your internet connection).")
        }
    }

    // MARK: GitHub

    /// Checks the token against GitHub and, if valid, stores it in the Keychain. Returns an error message, or nil on success.
    func connectGitHub(token raw: String) async -> String? {
        let token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else { return L10n.t("Tempel token dulu.", "Paste a token first.") }

        var request = URLRequest(url: URL(string: "https://api.github.com/user")!)
        request.timeoutInterval = 15
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("NotchPeek", forHTTPHeaderField: "User-Agent")

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status == 200 else {
                return status == 401
                    ? L10n.t("Token ditolak GitHub (salah atau kedaluwarsa).", "GitHub rejected the token (wrong or expired).")
                    : L10n.t("GitHub membalas status \(status).", "GitHub replied with status \(status).")
            }
            guard let login = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["login"] as? String else {
                return L10n.t("Balasan GitHub tidak terbaca.", "Couldn't read GitHub's reply.")
            }
            Keychain.set(token, account: Self.tokenAccount)
            defaults.set(login, forKey: Self.loginKey)
            githubLogin = login
            return nil
        } catch {
            return L10n.t("Tidak bisa menghubungi GitHub (cek koneksi internet).", "Couldn't reach GitHub (check your internet connection).")
        }
    }

    /// Adds an "owner/name" repo after checking that the token can read its Actions runs. Returns an error message, or nil on success.
    func addRepo(_ raw: String) async -> String? {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for prefix in ["https://github.com/", "github.com/"] where text.hasPrefix(prefix) { text.removeFirst(prefix.count) }
        if text.hasSuffix(".git") { text.removeLast(4) }
        guard text.range(of: #"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$"#, options: .regularExpression) != nil else {
            return L10n.t("Tulis dengan format owner/repo, mis. nanio/notchpeek.", "Use the owner/repo format, e.g. nanio/notchpeek.")
        }
        guard !repos.contains(where: { $0.caseInsensitiveCompare(text) == .orderedSame }) else {
            return L10n.t("Repo itu sudah ada di daftar.", "That repo is already in the list.")
        }
        guard let token = githubToken else { return L10n.t("Hubungkan akun GitHub dulu.", "Connect your GitHub account first.") }
        do {
            _ = try await GitHubAPI.get("/repos/\(text)/actions/runs", query: [URLQueryItem(name: "per_page", value: "1")], token: token)
        } catch let failure as GitHubAPI.Failure {
            return failure.message
        } catch {
            return error.localizedDescription
        }
        repos.append(text)
        defaults.set(repos, forKey: Self.reposKey)
        return nil
    }

    func removeRepo(_ repo: String) {
        repos.removeAll { $0 == repo }
        defaults.set(repos, forKey: Self.reposKey)
    }

    func disconnectGitHub() {
        Keychain.delete(account: Self.tokenAccount)
        defaults.removeObject(forKey: Self.loginKey)
        githubLogin = nil
    }
}
