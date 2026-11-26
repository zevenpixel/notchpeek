import Foundation
import Combine

/// Minimal GitHub REST client (read-only GET with the user's token). Never logs the token.
enum GitHubAPI {
    struct Failure: Error { let message: String }

    static func get(_ path: String, query: [URLQueryItem] = [], token: String) async throws -> Data {
        var comps = URLComponents(string: "https://api.github.com")!
        comps.path = path
        comps.queryItems = query.isEmpty ? nil : query
        var request = URLRequest(url: comps.url!)
        request.timeoutInterval = 15
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("NotchPeek", forHTTPHeaderField: "User-Agent")

        let data: Data, response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw Failure(message: L10n.t("Tidak bisa menghubungi GitHub (cek koneksi internet).", "Couldn't reach GitHub (check your internet connection)."))
        }
        switch (response as? HTTPURLResponse)?.statusCode ?? 0 {
        case 200:
            return data
        case 401:
            throw Failure(message: L10n.t("Token ditolak GitHub (salah atau kedaluwarsa).", "GitHub rejected the token (wrong or expired)."))
        case 403, 429:
            throw Failure(message: L10n.t("Batas request GitHub tercapai atau token tidak punya akses Actions.", "GitHub rate limit reached, or the token has no Actions access."))
        case 404:
            throw Failure(message: L10n.t("Repo tidak ditemukan, atau token tidak punya akses ke repo itu.", "Repo not found, or the token has no access to it."))
        case let status:
            throw Failure(message: L10n.t("GitHub membalas status \(status).", "GitHub replied with status \(status)."))
        }
    }

    static func decoder() -> JSONDecoder {
        let d = JSONDecoder()
        d.keyDecodingStrategy = .convertFromSnakeCase
        d.dateDecodingStrategy = .iso8601
        return d
    }
}

// MARK: - Model

struct WorkflowRun: Equatable, Identifiable {
    enum Outcome { case running, success, failed, other }

    let id: Int
    let repo: String            // "owner/name"
    let name: String            // workflow name
    let title: String           // commit message / PR title
    let branch: String
    let number: Int
    let status: String          // queued | in_progress | completed | ...
    let conclusion: String?
    let started: Date
    let updated: Date

    var isActive: Bool { status != "completed" }
    var shortRepo: String { repo.split(separator: "/").last.map(String.init) ?? repo }
    var duration: TimeInterval { max(0, updated.timeIntervalSince(started)) }

    var outcome: Outcome {
        if isActive { return .running }
        switch conclusion {
        case "success":                                  return .success
        case "failure", "timed_out", "startup_failure":  return .failed
        default:                                         return .other
        }
    }
}

/// The steps of the job being shown (the running job, the failed job, or the first one).
struct RunSteps: Equatable {
    struct Step: Equatable {
        enum State { case done, failed, running, pending }
        let name: String
        let state: State
    }

    let jobName: String
    let jobCount: Int
    let steps: [Step]

    /// The step to point at: the running one, else the failed one, else the first pending.
    var currentIndex: Int? {
        steps.firstIndex { $0.state == .running } ?? steps.firstIndex { $0.state == .failed } ?? steps.firstIndex { $0.state == .pending }
    }
}

/// "2m 31s" / "2j 05m" — Indonesian uses "d" for detik, like the sample notices.
func runDurationText(_ seconds: TimeInterval) -> String {
    let t = Int(seconds)
    if t >= 3600 { return L10n.t("\(t / 3600)j \(String(format: "%02d", t % 3600 / 60))m", "\(t / 3600)h \(String(format: "%02d", t % 3600 / 60))m") }
    if t >= 60 { return "\(t / 60)m \(String(format: "%02d", t % 60))\(L10n.t("d", "s"))" }
    return "\(t)\(L10n.t("d", "s"))"
}

extension NoticeInfo {
    /// Notice for a finished run. `steps` (when known) fills the detail line.
    static func workflow(_ run: WorkflowRun, steps: RunSteps?) -> NoticeInfo {
        let failed = run.outcome == .failed
        let verdict = failed ? L10n.t("gagal", "failed") : L10n.t("lulus", "passed")
        var detail = run.title
        if let steps, !steps.steps.isEmpty {
            if failed, let i = steps.steps.firstIndex(where: { $0.state == .failed }) {
                detail = L10n.t("Gagal di langkah \(i + 1)/\(steps.steps.count): \(steps.steps[i].name)",
                                "Failed at step \(i + 1)/\(steps.steps.count): \(steps.steps[i].name)")
            } else if !failed {
                detail = L10n.t("\(run.title) · \(steps.steps.count) langkah", "\(run.title) · \(steps.steps.count) steps")
            }
        }
        return NoticeInfo(style: failed ? .workflowFailed : .workflowSuccess,
                          title: "\(run.name) · \(verdict)",
                          subtitle: "\(run.shortRepo) · \(run.branch) · #\(run.number)",
                          detail: detail,
                          value: runDurationText(run.duration),
                          valueCaption: L10n.t("durasi", "duration"))
    }
}

// MARK: - Store

/// Polls GitHub Actions for the repos chosen in Settings: 10 s while a run is active, 60 s otherwise.
/// Keeps the active run and the last two finished ones (each can be removed from the tab).
/// Posts a notice when a run finishes (only runs that finished after the app started).
@MainActor
final class WorkflowStore: ObservableObject {
    enum Phase { case loading, needsToken, needsRepos, ready }

    private static let dismissedKey = "workflow.dismissed"
    private static let historyLimit = 2

    @Published private(set) var phase: Phase = .loading
    @Published private(set) var run: WorkflowRun?            // the active run, if any
    @Published private(set) var history: [WorkflowRun] = []  // newest finished runs, minus removed ones
    @Published private(set) var steps: RunSteps?
    @Published private(set) var error: String?
    @Published private(set) var repoCount = 0
    var onNotice: ((NoticeInfo) -> Void)?

    private let settings: SettingsStore
    private let launch = Date()
    private var loop: Task<Void, Never>?
    private var observers: [AnyCancellable] = []
    private var announced = Set<Int>()
    private var dismissed = UserDefaults.standard.stringArray(forKey: WorkflowStore.dismissedKey) ?? []

    init(settings: SettingsStore) { self.settings = settings }

    func start() {
        // A new token or repo list should show up right away instead of at the next poll.
        observers = [
            settings.$repos.dropFirst().sink { [weak self] _ in self?.restart() },
            settings.$githubLogin.dropFirst().sink { [weak self] _ in self?.restart() },
        ]
        restart()
    }

    private func restart() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                guard let wait = await self?.poll() else { return }
                try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000))
            }
        }
    }

    /// Removes a finished run from the tab. Nothing changes on GitHub.
    func dismiss(_ run: WorkflowRun) {
        dismissed = Array((dismissed + [dismissKey(run)]).suffix(50))
        UserDefaults.standard.set(dismissed, forKey: Self.dismissedKey)
        history.removeAll { $0.id == run.id }
    }

    /// Includes the finish time, so a re-run of a removed run shows up again.
    private func dismissKey(_ run: WorkflowRun) -> String {
        "\(run.id)-\(Int(run.updated.timeIntervalSince1970))"
    }

    /// One polling round; returns how long to wait before the next one.
    private func poll() async -> TimeInterval {
        guard let token = settings.githubToken else { return reset(.needsToken) }
        let repos = settings.repos
        guard !repos.isEmpty else { return reset(.needsRepos) }

        var all: [WorkflowRun] = []
        var failure: String?
        for repo in repos {
            do {
                all += try await fetchRuns(repo, token: token)
            } catch let f as GitHubAPI.Failure {
                failure = failure ?? f.message
            } catch {}
        }
        guard !Task.isCancelled else { return 0 }

        let shown = all.filter(\.isActive).max { $0.updated < $1.updated }
        await announceFinished(all, token: token)
        var shownSteps: RunSteps?
        if let shown { shownSteps = try? await fetchSteps(shown, token: token) }
        guard !Task.isCancelled else { return 0 }

        repoCount = repos.count
        phase = .ready
        error = all.isEmpty ? failure : nil
        if run != shown { run = shown }
        if steps != shownSteps { steps = shownSteps }
        // Take the newest two first, then drop removed ones, so older runs don't move up to replace them.
        let finished = all.filter { !$0.isActive }.sorted { $0.updated > $1.updated }.prefix(Self.historyLimit)
            .filter { !dismissed.contains(dismissKey($0)) }
        if history != finished { history = finished }
        return all.contains(where: \.isActive) ? 10 : 60
    }

    private func reset(_ phase: Phase) -> TimeInterval {
        self.phase = phase
        run = nil
        steps = nil
        history = []
        error = nil
        return 30
    }

    private func announceFinished(_ runs: [WorkflowRun], token: String) async {
        for r in runs where !r.isActive && r.updated > launch && !announced.contains(r.id) {
            announced.insert(r.id)
            guard r.outcome == .success || r.outcome == .failed else { continue }   // cancelled/skipped stay quiet
            let detail = try? await fetchSteps(r, token: token)
            onNotice?(.workflow(r, steps: detail))
        }
    }

    // MARK: Requests

    private struct RunsReply: Decodable {
        struct Item: Decodable {
            let id: Int
            let name: String?
            let displayTitle: String?
            let runNumber: Int
            let headBranch: String?
            let status: String?
            let conclusion: String?
            let runStartedAt: Date?
            let createdAt: Date
            let updatedAt: Date
        }
        let workflowRuns: [Item]
    }

    private struct JobsReply: Decodable {
        struct Job: Decodable {
            struct Step: Decodable { let name: String; let status: String; let conclusion: String? }
            let name: String
            let status: String
            let conclusion: String?
            let steps: [Step]?
        }
        let jobs: [Job]
    }

    private func fetchRuns(_ repo: String, token: String) async throws -> [WorkflowRun] {
        let data = try await GitHubAPI.get("/repos/\(repo)/actions/runs", query: [URLQueryItem(name: "per_page", value: "5")], token: token)
        guard let reply = try? GitHubAPI.decoder().decode(RunsReply.self, from: data) else { return [] }
        return reply.workflowRuns.map {
            WorkflowRun(id: $0.id, repo: repo, name: $0.name ?? "Workflow", title: $0.displayTitle ?? "",
                        branch: $0.headBranch ?? "", number: $0.runNumber, status: $0.status ?? "completed",
                        conclusion: $0.conclusion, started: $0.runStartedAt ?? $0.createdAt, updated: $0.updatedAt)
        }
    }

    private func fetchSteps(_ run: WorkflowRun, token: String) async throws -> RunSteps? {
        let data = try await GitHubAPI.get("/repos/\(run.repo)/actions/runs/\(run.id)/jobs", token: token)
        guard let jobs = (try? GitHubAPI.decoder().decode(JobsReply.self, from: data))?.jobs, !jobs.isEmpty else { return nil }

        let failedConclusions: Set<String?> = ["failure", "timed_out"]
        let job: JobsReply.Job
        if run.isActive {
            job = jobs.first { $0.status == "in_progress" } ?? jobs.first { $0.status != "completed" } ?? jobs[jobs.count - 1]
        } else {
            job = jobs.first { failedConclusions.contains($0.conclusion) } ?? jobs[0]
        }
        guard let raw = job.steps, !raw.isEmpty else { return nil }
        let steps = raw.map { s -> RunSteps.Step in
            let state: RunSteps.Step.State
            if s.status == "completed" { state = failedConclusions.contains(s.conclusion) ? .failed : .done }
            else { state = s.status == "in_progress" ? .running : .pending }
            return RunSteps.Step(name: s.name, state: state)
        }
        return RunSteps(jobName: job.name, jobCount: jobs.count, steps: steps)
    }
}
