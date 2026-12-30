import AppKit

/// Notification sounds. Each kind has its own switch and sound choice (stored in UserDefaults).
@MainActor
final class SoundCenter {
    static let shared = SoundCenter()

    enum Kind: String, CaseIterable {
        case done, permission, meeting, reminder, prayer, workflow, service

        var title: String {
            switch self {
            case .done:       return L10n.t("Task Claude selesai", "Claude task finished")
            case .permission: return L10n.t("Claude butuh izin", "Claude needs approval")
            case .meeting:  return L10n.t("Meeting sebentar lagi", "Meeting starting soon")
            case .reminder: return L10n.t("Pengingat jatuh tempo", "Reminder due")
            case .prayer:   return L10n.t("Waktu salat masuk", "Prayer time")
            case .workflow: return L10n.t("Workflow selesai", "Workflow finished")
            case .service:  return L10n.t("Layanan down / pulih", "Service down / back up")
            }
        }
        var defaultSound: String {
            switch self {
            case .done:       return "Glass"
            case .permission: return "Funk"
            case .meeting:  return "Hero"
            case .reminder: return "Ping"
            case .prayer:   return "Purr"
            case .workflow: return "Pop"
            case .service:  return "Sosumi"
            }
        }
    }

    /// Built-in macOS sounds (/System/Library/Sounds).
    static let choices = ["Glass", "Hero", "Ping", "Pop", "Purr", "Submarine", "Tink", "Funk", "Frog", "Bottle", "Blow", "Morse", "Sosumi", "Basso"]
    static let meetingLeadChoices = [1, 5, 10, 15, 30]

    /// How many minutes before a meeting starts the sound plays.
    static var meetingLeadMinutes: Int {
        get {
            let v = UserDefaults.standard.integer(forKey: "meetingSoundLead")
            return meetingLeadChoices.contains(v) ? v : 5
        }
        set { UserDefaults.standard.set(newValue, forKey: "meetingSoundLead") }
    }

    private var current: NSSound?

    func isEnabled(_ kind: Kind) -> Bool {
        UserDefaults.standard.object(forKey: "sound.\(kind.rawValue).on") as? Bool ?? true
    }
    func setEnabled(_ kind: Kind, _ on: Bool) {
        UserDefaults.standard.set(on, forKey: "sound.\(kind.rawValue).on")
    }
    func soundName(_ kind: Kind) -> String {
        UserDefaults.standard.string(forKey: "sound.\(kind.rawValue).name") ?? kind.defaultSound
    }
    func setSoundName(_ kind: Kind, _ name: String) {
        UserDefaults.standard.set(name, forKey: "sound.\(kind.rawValue).name")
    }

    /// Silent mode: no sounds and no notification cards. Toggled through `ClaudeActivityStore.silentMode`.
    nonisolated static let silentKey = "silentMode"

    /// `preview` plays even when this kind is turned off or in silent mode (used when picking a sound in the menu).
    func play(_ kind: Kind, preview: Bool = false) {
        guard preview || (isEnabled(kind) && !UserDefaults.standard.bool(forKey: Self.silentKey)) else { return }
        current?.stop()
        current = NSSound(named: NSSound.Name(soundName(kind)))
        current?.play()
    }
}

/// Plays a sound for meetings about to start and reminders that come due.
/// Checks today's agenda every 15 seconds; each item sounds only once.
@MainActor
final class AlertSoundScheduler {
    private let calendar: CalendarStore
    private let reminders: ReminderStore
    private var timer: Timer?
    private var alerted: [String: Date] = [:]      // item key -> time it fired
    private let startedAt = Date()

    /// Reminders overdue by more than this are no longer sounded (e.g. right after launching the app).
    private let reminderGrace: TimeInterval = 5 * 60
    /// The first few seconds only record the initial state, so old items don't ring.
    private let silentWarmup: TimeInterval = 20

    init(calendar: CalendarStore, reminders: ReminderStore) {
        self.calendar = calendar
        self.reminders = reminders
    }

    func start() {
        evaluate()
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.evaluate() }
        }
    }

    private func evaluate() {
        let now = Date()
        let audible = now.timeIntervalSince(startedAt) > silentWarmup
        var ring: SoundCenter.Kind?

        // Meeting: sounds once, `meetingLeadMinutes` minutes before it starts.
        let lead = TimeInterval(SoundCenter.meetingLeadMinutes * 60)
        for m in calendar.today where m.start > now {
            let trigger = m.start.addingTimeInterval(-lead)
            guard trigger <= now else { continue }
            if claim("m-\(m.id)-\(Int(m.start.timeIntervalSince1970))", trigger), audible { ring = .meeting }
        }

        // Timed reminder: sounds once when it comes due.
        for r in reminders.today where r.hasTime && r.due <= now {
            if claim("r-\(r.id)-\(Int(r.due.timeIntervalSince1970))", r.due),
               audible, now.timeIntervalSince(r.due) <= reminderGrace, ring == nil {
                ring = .reminder
            }
        }

        if let ring { SoundCenter.shared.play(ring) }

        // Drop old records.
        alerted = alerted.filter { now.timeIntervalSince($0.value) < 24 * 3_600 }
    }

    /// true if this item is being recorded for the first time.
    private func claim(_ key: String, _ trigger: Date) -> Bool {
        if alerted[key] != nil { return false }
        alerted[key] = trigger
        return true
    }
}
