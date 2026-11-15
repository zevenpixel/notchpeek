import Foundation
import Combine
import SwiftUI

// MARK: - Model

/// Where a followed title comes from: TVMaze (series) or AniList (anime). Both are free and need no API key.
enum ShowSource: String, Codable {
    case tvmaze, anilist

    var badge: String { self == .tvmaze ? L10n.t("Series", "Series") : "Anime" }
}

/// A series or anime the user follows. Stored in UserDefaults as JSON.
struct FollowedShow: Codable, Equatable, Identifiable {
    let source: ShowSource
    let remoteID: Int
    let title: String

    var id: String { "\(source.rawValue)-\(remoteID)" }
}

/// A search hit, shown in Settings before the user follows it.
struct ShowSearchResult: Identifiable, Equatable {
    let show: FollowedShow
    let detail: String       // e.g. "2022 · Running"

    var id: String { show.id }
}

/// One episode with a known air time.
struct EpisodeInfo: Equatable, Identifiable {
    let id: String
    let show: FollowedShow
    let label: String        // "S2E5" or "Ep 12"
    let air: Date
    let runtimeMinutes: Int

    var end: Date { air.addingTimeInterval(Double(runtimeMinutes) * 60) }
}

// MARK: - API clients

enum SeriesAPI {
    struct Failure: Error { let message: String }

    private static let offline = Failure(message: L10n.t("Tidak bisa menghubungi server (cek koneksi internet).",
                                                          "Couldn't reach the server (check your internet connection)."))

    private static func fetch(_ request: URLRequest) async throws -> Data? {
        var request = request
        request.timeoutInterval = 15
        request.setValue("NotchPeek", forHTTPHeaderField: "User-Agent")
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) } catch { throw offline }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200: return data
        case 404: return nil
        case 429: throw Failure(message: L10n.t("Batas request tercapai, coba lagi sebentar.", "Rate limit reached, try again in a moment."))
        case let status: throw Failure(message: L10n.t("Server membalas status \(status).", "The server replied with status \(status)."))
        }
    }

    private static func get(_ url: URL) async throws -> Data? { try await fetch(URLRequest(url: url)) }

    private static func graphQL(_ query: String, variables: [String: Any]) async throws -> [String: Any] {
        var request = URLRequest(url: URL(string: "https://graphql.anilist.co")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["query": query, "variables": variables])
        guard let data = try await fetch(request),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let payload = root["data"] as? [String: Any] else { throw Failure(message: L10n.t("Balasan AniList tidak terbaca.", "Couldn't read AniList's reply.")) }
        return payload
    }

    private static let isoFormatter = ISO8601DateFormatter()

    // MARK: Search

    static func search(_ query: String) async throws -> [ShowSearchResult] {
        async let series = searchTVMaze(query)
        async let anime = searchAniList(query)
        // One source failing should not hide the other's results.
        let a = (try? await series) ?? [], b = (try? await anime) ?? []
        if a.isEmpty && b.isEmpty { _ = try await series; _ = try await anime }
        return a + b
    }

    private static func searchTVMaze(_ query: String) async throws -> [ShowSearchResult] {
        var comps = URLComponents(string: "https://api.tvmaze.com/search/shows")!
        comps.queryItems = [URLQueryItem(name: "q", value: query)]
        guard let data = try await get(comps.url!),
              let rows = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return [] }
        return rows.prefix(6).compactMap { row in
            guard let show = row["show"] as? [String: Any], let id = show["id"] as? Int, let name = show["name"] as? String else { return nil }
            let year = (show["premiered"] as? String).map { String($0.prefix(4)) }
            let detail = [year, show["status"] as? String].compactMap { $0 }.joined(separator: " · ")
            return ShowSearchResult(show: FollowedShow(source: .tvmaze, remoteID: id, title: name), detail: detail)
        }
    }

    private static func searchAniList(_ query: String) async throws -> [ShowSearchResult] {
        let gql = """
        query($q:String){Page(perPage:6){media(search:$q,type:ANIME,sort:SEARCH_MATCH){id title{romaji english} status seasonYear}}}
        """
        let payload = try await graphQL(gql, variables: ["q": query])
        let media = ((payload["Page"] as? [String: Any])?["media"] as? [[String: Any]]) ?? []
        return media.compactMap { item in
            guard let id = item["id"] as? Int, let titles = item["title"] as? [String: Any],
                  let title = (titles["english"] as? String) ?? (titles["romaji"] as? String) else { return nil }
            let status = (item["status"] as? String)?.replacingOccurrences(of: "_", with: " ").capitalized
            let detail = [(item["seasonYear"] as? Int).map(String.init), status].compactMap { $0 }.joined(separator: " · ")
            return ShowSearchResult(show: FollowedShow(source: .anilist, remoteID: id, title: title), detail: detail)
        }
    }

    // MARK: Episodes

    /// Episodes of the followed shows that aired earlier today or will air later. Per-show failures are skipped.
    static func episodes(for shows: [FollowedShow]) async -> [EpisodeInfo] {
        let dayStart = Calendar.current.startOfDay(for: Date())
        var out: [EpisodeInfo] = []
        let anime = shows.filter { $0.source == .anilist }
        if !anime.isEmpty { out += (try? await animeEpisodes(anime, since: dayStart)) ?? [] }
        for show in shows where show.source == .tvmaze {
            out += (try? await seriesEpisodes(show, since: dayStart)) ?? []
        }
        return out.sorted { $0.air < $1.air }
    }

    private static func seriesEpisodes(_ show: FollowedShow, since: Date) async throws -> [EpisodeInfo] {
        var comps = URLComponents(string: "https://api.tvmaze.com/shows/\(show.remoteID)")!
        comps.percentEncodedQuery = "embed%5B%5D=previousepisode&embed%5B%5D=nextepisode"
        guard let data = try await get(comps.url!),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let embedded = root["_embedded"] as? [String: Any] else { return [] }
        let showRuntime = (root["averageRuntime"] as? Int) ?? (root["runtime"] as? Int)
        return ["previousepisode", "nextepisode"].compactMap { key in
            guard let ep = embedded[key] as? [String: Any], let id = ep["id"] as? Int,
                  let stamp = ep["airstamp"] as? String, let air = isoFormatter.date(from: stamp), air >= since else { return nil }
            let label = (ep["season"] as? Int).flatMap { s in (ep["number"] as? Int).map { "S\(s)E\($0)" } } ?? (ep["name"] as? String) ?? "Episode"
            return EpisodeInfo(id: "tvmaze-ep-\(id)", show: show, label: label, air: air,
                               runtimeMinutes: max((ep["runtime"] as? Int) ?? showRuntime ?? 45, 20))
        }
    }

    private static func animeEpisodes(_ shows: [FollowedShow], since: Date) async throws -> [EpisodeInfo] {
        let gql = """
        query($ids:[Int],$from:Int,$to:Int){Page(perPage:50){airingSchedules(mediaId_in:$ids,airingAt_greater:$from,airingAt_lesser:$to,sort:TIME){id episode airingAt mediaId}}}
        """
        let payload = try await graphQL(gql, variables: ["ids": shows.map(\.remoteID), "from": Int(since.timeIntervalSince1970),
                                                        "to": Int(since.addingTimeInterval(14 * 86_400).timeIntervalSince1970)])
        let rows = ((payload["Page"] as? [String: Any])?["airingSchedules"] as? [[String: Any]]) ?? []
        return rows.compactMap { row in
            guard let id = row["id"] as? Int, let episode = row["episode"] as? Int,
                  let at = row["airingAt"] as? Int, let media = row["mediaId"] as? Int,
                  let show = shows.first(where: { $0.remoteID == media }) else { return nil }
            return EpisodeInfo(id: "anilist-ep-\(id)", show: show, label: "Ep \(episode)",
                               air: Date(timeIntervalSince1970: TimeInterval(at)), runtimeMinutes: 24)
        }
    }
}

// MARK: - Store

/// Keeps the air times of the followed shows fresh and exposes today's episodes as agenda items.
@MainActor
final class SeriesStore: ObservableObject {
    /// Today's and upcoming episodes of the followed shows, soonest first.
    @Published private(set) var episodes: [EpisodeInfo] = []

    private static let color = Color(red: 0.75, green: 0.55, blue: 1.0)
    private let settings: SettingsStore
    private var loop: Task<Void, Never>?
    private var observer: AnyCancellable?

    init(settings: SettingsStore) { self.settings = settings }

    func start() {
        observer = settings.$followedShows.dropFirst().sink { [weak self] _ in self?.restart() }
        restart()
    }

    private func restart() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(nanoseconds: 30 * 60 * 1_000_000_000)
            }
        }
    }

    private func refresh() async {
        let shows = settings.followedShows
        let result = shows.isEmpty ? [] : await SeriesAPI.episodes(for: shows)
        guard !Task.isCancelled else { return }
        episodes = result
    }

    /// The soonest episode that hasn't aired yet for one followed show.
    func next(for show: FollowedShow, now: Date = Date()) -> EpisodeInfo? {
        episodes.first { $0.show == show && $0.air > now }
    }

    /// Today's episodes in the shape the agenda timeline already draws.
    var today: [MeetingInfo] {
        let cal = Calendar.current
        return episodes.filter { cal.isDateInToday($0.air) }.map { ep in
            MeetingInfo(id: ep.id, title: ep.show.title, start: ep.air, end: ep.end, location: nil, joinURL: nil,
                        provider: "\(ep.label) · \(ep.show.source.badge)", calendarName: ep.show.source.badge,
                        color: Self.color, attendeeCount: 0, isEpisode: true)
        }
    }
}
