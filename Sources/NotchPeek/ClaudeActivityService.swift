import AppKit
import Combine

/// One Claude Code session, read from ~/.claude/notchpeek-events/<session_id>.json
/// (written by the `scripts/notchpeek.py` hook).
struct ClaudeSession: Identifiable, Equatable {
    enum State: String { case working, done, waiting }

    let id: String
    var project: String
    var cwd: String
    var state: State
    var started: Date?
    var updated: Date
    var duration: TimeInterval
    var message: String
    var bundle: String?          // bundle id of the terminal app, e.g. com.googlecode.iterm2
    var itermSession: String?    // iTerm2 session GUID (to jump to the exact tab)
    var tool: String = ""        // the tool Claude is currently using (from the PreToolUse hook)

    /// Short label (max ~7 letters) so it fits on the left of the notch.
    var toolLabel: String {
        switch tool {
        case "": return L10n.t("Bekerja", "Working")
        case "Edit", "Write", "MultiEdit", "NotebookEdit": return "Edit"
        case "Bash", "BashOutput", "KillShell": return "Bash"
        case "Read": return L10n.t("Baca", "Read")
        case "Grep", "Glob", "LS": return L10n.t("Cari", "Find")
        case "WebFetch", "WebSearch": return "Web"
        case "Task", "Agent": return L10n.t("Agen", "Agent")
        case "TodoWrite": return L10n.t("Rencana", "Plan")
        default:
            if tool.hasPrefix("mcp__") { return "MCP" }
            return tool.count > 7 ? String(tool.prefix(6)) + "…" : tool
        }
    }
}

/// The running auto-dismiss countdown of the current toast (for the countdown bar).
struct ToastTimer: Equatable {
    let end: Date
    let duration: TimeInterval
}

struct ClaudeToast: Identifiable, Equatable {
    enum Kind { case done, waiting, notice }
    let id: String
    let kind: Kind
    let session: ClaudeSession
    /// Set for `.notice` toasts (prayer time, workflow); `session` is then only a placeholder.
    var notice: NoticeInfo? = nil

    /// Height of the area below the physical notch (card + spacing), used for the window size.
    var contentHeight: CGFloat {
        if notice != nil { return 142 }
        return session.message.isEmpty ? 114 : 150
    }
}

enum ClaudeChipState {
    case working(ClaudeSession)
    case done(ClaudeSession)
    case waiting(ClaudeSession)

    var isWaiting: Bool { if case .waiting = self { return true } else { return false } }
}

/// "42s", "4m 12s", "1h 5m" (Indonesian uses d for detik, j for jam).
func claudeDuration(_ t: TimeInterval) -> String {
    let s = max(0, Int(t))
    let sec = L10n.t("d", "s"), hr = L10n.t("j", "h")   // d = detik (seconds), j = jam (hours) in Indonesian
    if s >= 3_600 { return "\(s / 3_600)\(hr) \((s % 3_600) / 60)m" }
    if s >= 60 { return "\(s / 60)m \(s % 60)\(sec)" }
    return "\(s)\(sec)"
}

@MainActor
final class ClaudeActivityStore: ObservableObject {
    @Published private(set) var sessions: [ClaudeSession] = []
    @Published private(set) var toast: ClaudeToast?
    @Published private(set) var doneFlash: ClaudeSession?
    /// nil while no auto-dismiss countdown is running (paused, or the toast stays until answered).
    @Published private(set) var toastTimer: ToastTimer?

    static let folder = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".claude/notchpeek-events", isDirectory: true)

    /// Tasks shorter than this don't trigger a toast (when "only long tasks" is on).
    private let minDuration: TimeInterval = 30
    private let toastLifetime: TimeInterval = 8
    private let flashLifetime: TimeInterval = 20
    private let staleAfter: TimeInterval = 6 * 3_600

    private var pending: [ClaudeToast] = []
    private var lastSeen: [String: Date] = [:]
    private var firstScan = true
    /// The expanded notch hides toasts, so a notice must not run out its timer while the notch is open.
    private var notchExpanded = false
    private var source: DispatchSourceFileSystemObject?
    private var timer: Timer?
    private var debounceTask: Task<Void, Never>?
    private var dismissTask: Task<Void, Never>?
    private var flashTask: Task<Void, Never>?

    // MARK: Settings (UserDefaults, all on by default)

    private static func flag(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }
    private func setFlag(_ key: String, _ value: Bool) {
        UserDefaults.standard.set(value, forKey: key)
        objectWillChange.send()
    }
    var notificationsEnabled: Bool {
        get { Self.flag("claudeNotify") }
        set { setFlag("claudeNotify", newValue); if !newValue { clearAll() } }
    }
    /// Off by default. Cards and sounds that arrive while on are dropped, not queued; status chips stay.
    var silentMode: Bool {
        get { UserDefaults.standard.bool(forKey: SoundCenter.silentKey) }
        set { setFlag(SoundCenter.silentKey, newValue); if newValue { clearToasts() } }
    }
    var onlyLongTasks: Bool {
        get { Self.flag("claudeOnlyLong") }
        set { setFlag("claudeOnlyLong", newValue) }
    }
    var suppressWhenTerminalFront: Bool {
        get { Self.flag("claudeSuppressFront") }
        set { setFlag("claudeSuppressFront", newValue) }
    }

    // MARK: Status chip for the left of the notch (collapsed)

    var chip: ClaudeChipState? {
        guard notificationsEnabled else { return nil }
        if let w = sessions.first(where: { $0.state == .waiting }) { return .waiting(w) }
        if let f = doneFlash { return .done(f) }
        if let w = sessions.first(where: { $0.state == .working }) { return .working(w) }
        return nil
    }

    /// Changes every time the chip view should animate.
    var chipKey: String {
        switch chip {
        case .waiting(let s)?: return "w-" + s.id
        case .done(let s)?:    return "d-" + s.id
        case .working(let s)?: return "k-" + s.id
        case nil:              return "-"
        }
    }

    // MARK: Start

    func start() {
        try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        scan()
        watch()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.scan() }
        }
    }

    /// Watches the folder: the hook writes with an atomic rename, which triggers a folder event.
    private func watch() {
        let fd = Darwin.open(Self.folder.path, O_EVTONLY)
        guard fd >= 0 else { return }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd,
                                                            eventMask: [.write, .rename, .delete],
                                                            queue: .main)
        src.setEventHandler { [weak self] in
            Task { @MainActor in self?.scheduleScan() }
        }
        src.setCancelHandler { Darwin.close(fd) }
        src.resume()
        source = src
    }

    private func scheduleScan() {
        debounceTask?.cancel()
        debounceTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 120_000_000)
            if !Task.isCancelled { self?.scan() }
        }
    }

    // MARK: Reading sessions

    private func scan() {
        let urls = (try? FileManager.default.contentsOfDirectory(at: Self.folder,
                                                                 includingPropertiesForKeys: nil)) ?? []
        let now = Date()
        var found: [ClaudeSession] = []

        for url in urls where url.pathExtension == "json" && !url.lastPathComponent.hasPrefix(".") {
            guard let s = Self.parse(url), now.timeIntervalSince(s.updated) < staleAfter else { continue }
            found.append(s)
            let changed = lastSeen[s.id].map { s.updated > $0 } ?? true
            lastSeen[s.id] = s.updated
            // The first scan only records the initial state; don't pop up old toasts.
            if changed && !firstScan { handleChange(s) }
        }
        firstScan = false

        // Sessions whose file is gone (SessionEnd): clear the related toast.
        let alive = Set(found.map(\.id))
        for id in lastSeen.keys where !alive.contains(id) {
            lastSeen[id] = nil
            removeToast(forSession: id)
        }

        found.sort { $0.updated > $1.updated }
        if found != sessions { sessions = found }
    }

    private static func number(_ v: Any?) -> Double? { (v as? NSNumber)?.doubleValue }

    private static func parse(_ url: URL) -> ClaudeSession? {
        guard let data = try? Data(contentsOf: url),
              let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let id = o["session_id"] as? String,
              let raw = o["state"] as? String, let state = ClaudeSession.State(rawValue: raw),
              let updated = number(o["updated"]) else { return nil }
        let term = o["term"] as? [String: Any]
        return ClaudeSession(
            id: id,
            project: (o["project"] as? String) ?? "Claude Code",
            cwd: (o["cwd"] as? String) ?? "",
            state: state,
            started: number(o["started"]).map { Date(timeIntervalSince1970: $0) },
            updated: Date(timeIntervalSince1970: updated),
            duration: number(o["duration"]) ?? 0,
            message: (o["message"] as? String) ?? "",
            bundle: term?["bundle"] as? String,
            itermSession: term?["iterm_session"] as? String,
            tool: (o["tool"] as? String) ?? "")
    }

    // MARK: Toast

    private func handleChange(_ s: ClaudeSession) {
        guard notificationsEnabled else { return }
        switch s.state {
        case .working:
            removeToast(forSession: s.id)            // permission was answered, or a new prompt started
            if doneFlash?.id == s.id { doneFlash = nil }
        case .waiting:
            SoundCenter.shared.play(.permission)
            enqueue(ClaudeToast(id: "\(s.id)-\(s.updated.timeIntervalSince1970)", kind: .waiting, session: s))
        case .done:
            removeToast(forSession: s.id)
            if onlyLongTasks && s.duration < minDuration { return }
            flash(s)                                  // the "Done" chip still appears even if the toast is held back
            if suppressWhenTerminalFront && s.bundle != nil
                && NSWorkspace.shared.frontmostApplication?.bundleIdentifier == s.bundle { return }
            SoundCenter.shared.play(.done)
            enqueue(ClaudeToast(id: "\(s.id)-\(s.updated.timeIntervalSince1970)", kind: .done, session: s))
        }
    }

    /// Shows a generic notification (prayer time, workflow finished) with its sound, through the same queue as Claude's toasts.
    func postNotice(_ notice: NoticeInfo) {
        SoundCenter.shared.play(notice.sound)
        let placeholder = ClaudeSession(id: "notice-\(notice.key)", project: notice.title, cwd: "", state: .done,
                                        started: nil, updated: Date(), duration: 0, message: "", bundle: nil, itermSession: nil)
        enqueue(ClaudeToast(id: "notice-\(notice.key)-\(Date().timeIntervalSince1970)", kind: .notice,
                            session: placeholder, notice: notice))
    }

    private func enqueue(_ t: ClaudeToast) {
        guard !silentMode else { return }
        pending.removeAll { $0.session.id == t.session.id }
        pending.append(t)
        showNext()
    }

    /// A permission request matters more than "done".
    private func showNext() {
        let next = pending.first(where: { $0.kind == .waiting }) ?? pending.last
        if toast != next { toast = next }
        armDismiss(after: toastLifetime)
    }

    private func cancelDismiss() {
        dismissTask?.cancel()
        toastTimer = nil
    }

    private func armDismiss(after seconds: TimeInterval) {
        cancelDismiss()
        guard let t = toast, t.kind != .waiting, !(t.kind == .notice && notchExpanded) else { return }
        toastTimer = ToastTimer(end: Date().addingTimeInterval(seconds), duration: seconds)
        dismissTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            if !Task.isCancelled { self?.dismissToast() }
        }
    }

    func dismissToast() {
        cancelDismiss()
        if let t = toast { pending.removeAll { $0.id == t.id } }
        toast = nil
        showNext()
    }

    /// Called when the notch expands or collapses. A notice only starts its countdown once it is actually visible.
    func setNotchExpanded(_ expanded: Bool) {
        notchExpanded = expanded
        guard toast?.kind == .notice else { return }
        if expanded { cancelDismiss() } else { armDismiss(after: toastLifetime) }
    }

    private func removeToast(forSession id: String) {
        pending.removeAll { $0.session.id == id }
        if toast?.session.id == id {
            toast = nil
            showNext()
        }
    }

    private func flash(_ s: ClaudeSession) {
        doneFlash = s
        flashTask?.cancel()
        flashTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(nanoseconds: UInt64(self.flashLifetime * 1_000_000_000))
            if !Task.isCancelled { self.doneFlash = nil }
        }
    }

    private func clearToasts() {
        pending.removeAll()
        cancelDismiss()
        toast = nil
    }

    private func clearAll() {
        clearToasts()
        flashTask?.cancel()
        doneFlash = nil
    }

    // MARK: Open terminal

    func focus(_ s: ClaudeSession) {
        let bundle = s.bundle ?? "com.googlecode.iterm2"
        if bundle == "com.googlecode.iterm2", let guid = s.itermSession, selectITermSession(guid) { return }
        NSRunningApplication.runningApplications(withBundleIdentifier: bundle).first?
            .activate(options: [.activateIgnoringOtherApps])
    }

    /// Picks the right iTerm2 tab/session via AppleScript (needs Automation permission the first time).
    private func selectITermSession(_ guid: String) -> Bool {
        let safe = guid.filter { $0.isLetter || $0.isNumber || $0 == "-" }
        let source = """
        tell application "iTerm2"
            activate
            repeat with w in windows
                repeat with t in tabs of w
                    repeat with s in sessions of t
                        if unique id of s is "\(safe)" then
                            select w
                            select t
                            select s
                            return "ok"
                        end if
                    end repeat
                end repeat
            end repeat
        end tell
        return "miss"
        """
        var error: NSDictionary?
        let result = NSAppleScript(source: source)?.executeAndReturnError(&error)
        return error == nil && result?.stringValue == "ok"
    }
}
