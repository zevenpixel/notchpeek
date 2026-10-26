import EventKit
import AppKit
import SwiftUI

/// Reminder colors: amber for upcoming, red for overdue.
enum ReminderPalette {
    static let upcoming = Color(red: 1.00, green: 0.71, blue: 0.28)
    static let overdue  = Color(red: 1.00, green: 0.42, blue: 0.42)
}

/// "14 min", "2h 5m", "3d" (Indonesian: "14 mnt", "2 jam 5 mnt", "3 hari").
func durationText(minutes: Int) -> String {
    if minutes < 60 { return L10n.t("\(minutes) mnt", "\(minutes) min") }
    if minutes < 24 * 60 {
        let h = minutes / 60, r = minutes % 60
        if L10n.isIndonesian { return r == 0 ? "\(h) jam" : "\(h) jam \(r) mnt" }
        return r == 0 ? "\(h)h" : "\(h)h \(r)m"
    }
    return L10n.t("\(minutes / (24 * 60)) hari", "\(minutes / (24 * 60))d")
}

/// One (timed) reminder from the macOS Reminders app.
struct ReminderInfo: Equatable, Identifiable {
    let id: String
    let title: String
    let due: Date          // for reminders without a time: the start of the due day
    let hasTime: Bool      // false = date only ("all day")
    let listName: String

    func isOverdue(at now: Date) -> Bool {
        hasTime ? due < now : due < Calendar.current.startOfDay(for: now)
    }
    func minutesUntilDue(at now: Date) -> Int { max(1, Int(ceil(due.timeIntervalSince(now) / 60))) }
    func minutesLate(at now: Date) -> Int { max(1, Int(ceil(now.timeIntervalSince(due) / 60))) }
    func untilText(at now: Date) -> String { durationText(minutes: minutesUntilDue(at: now)) }
    func lateText(at now: Date) -> String { durationText(minutes: minutesLate(at: now)) }
}

/// Reads incomplete reminders (due today or overdue) through EventKit.
/// Reminders without a time (date only) also appear as an "all day" marker on the left edge of the timeline.
@MainActor
final class ReminderStore: ObservableObject {
    /// Reminders due through the end of today, including overdue ones; untimed ones first, then by time.
    @Published var today: [ReminderInfo] = []
    /// Reminders that are near (<= leadTime) or just overdue (<= overdueChipWindow): used by the chip on the left of the notch.
    @Published var near: ReminderInfo?
    @Published var denied = false
    /// true once Reminders access has been granted.
    @Published var authorized = false
    /// Diagnostic note (permission status / error) shown when reminders can't be read.
    @Published var note = ""

    static let leadTime: TimeInterval = 30 * 60
    static let overdueChipWindow: TimeInterval = 60 * 60

    /// The store is recreated after access is granted: a store created before permission can return empty results.
    private var store = EKEventStore()
    private var timer: Timer?
    private var generation = 0          // only the latest fetch result is used
    private var emptyStreak = 0         // consecutive empty results; a single empty result doesn't clear the list right away

    func start() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        // Fallback: if the Calendar permission callback never arrives, still request Reminders access after a few seconds.
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            self?.allowRequest = true
            self?.refresh()
        }
    }

    /// Called after the Calendar permission is settled, so two permission dialogs don't appear at once.
    func requestAccess() {
        allowRequest = true
        requestAccessIfNeeded(force: true)
    }

    private var allowRequest = false
    private var requesting = false

    // MARK: - Permission

    /// Access counts as granted unless the status is "not determined", "denied", or "restricted".
    private var hasAccess: Bool {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        return status != .notDetermined && status != .denied && status != .restricted
    }

    private var requestStarted = Date.distantPast

    /// `force`: used by tapping the header; ignores an old stuck request (a dialog that was never answered).
    private func requestAccessIfNeeded(force: Bool = false) {
        guard EKEventStore.authorizationStatus(for: .reminder) == .notDetermined else {
            refresh()
            return
        }
        if requesting {
            // The previous request is considered stuck after 8 seconds without an answer.
            guard force || Date().timeIntervalSince(requestStarted) > 8 else { return }
        }
        requesting = true
        requestStarted = Date()
        note = L10n.t("menunggu dialog izin…", "waiting for permission dialog…")
        NSApp.activate(ignoringOtherApps: true)

        // A fresh store for each request, and a callback-based API (it doesn't hang like await).
        let fresh = EKEventStore()
        let finish: (Bool, Error?) -> Void = { [weak self] granted, error in
            Task { @MainActor in
                guard let self else { return }
                self.requesting = false
                if let error { self.note = "\(L10n.errorPrefix): \(error.localizedDescription)" }
                self.denied = !granted
                if granted { self.store = EKEventStore() }   // a fresh store so it reads data with the newly granted permission
                self.refresh()
            }
        }
        if #available(macOS 14.0, *) {
            fresh.requestFullAccessToReminders(completion: finish)
        } else {
            fresh.requestAccess(to: .reminder, completion: finish)
        }
    }

    // MARK: - Fetch reminders

    func refresh() {
        let status = EKEventStore.authorizationStatus(for: .reminder)
        let isDenied = (status == .denied || status == .restricted)
        if isDenied != denied { denied = isDenied }

        // Permission was never asked (or the earlier dialog was missed): ask again, only one dialog at a time.
        if EKEventStore.authorizationStatus(for: .reminder) == .notDetermined, allowRequest, !requesting {
            requestAccessIfNeeded()
        }
        let granted = hasAccess
        if granted != authorized { authorized = granted }
        let raw = EKEventStore.authorizationStatus(for: .reminder).rawValue
        if granted { if !note.isEmpty && !note.hasPrefix(L10n.errorPrefix) { note = "" } } else if !note.hasPrefix(L10n.errorPrefix) { note = "status \(raw)" }
        guard granted else {
            if !today.isEmpty { today = [] }
            if near != nil { near = nil }
            return
        }

        let cal = Calendar.current
        let now = Date()
        let endOfToday = cal.date(byAdding: .day, value: 1, to: cal.startOfDay(for: now))
            ?? now.addingTimeInterval(86_400)
        let predicate = store.predicateForIncompleteReminders(withDueDateStarting: nil,
                                                              ending: endOfToday,
                                                              calendars: nil)
        store.refreshSourcesIfNecessary()   // ask for an iCloud sync if needed
        generation += 1
        let gen = generation
        store.fetchReminders(matching: predicate) { [weak self] reminders in
            if reminders == nil { Task { @MainActor in self?.note = "\(L10n.errorPrefix): " + L10n.t("fetch gagal", "fetch failed") } }
            let infos: [ReminderInfo] = (reminders ?? []).compactMap { r in
                guard let comps = r.dueDateComponents,
                      let due = Calendar.current.date(from: comps) else { return nil }
                let title = (r.title ?? "").isEmpty ? L10n.t("(Tanpa judul)", "(Untitled)") : (r.title ?? "")
                return ReminderInfo(id: r.calendarItemIdentifier,
                                    title: title,
                                    due: due,
                                    hasTime: comps.hour != nil,
                                    listName: r.calendar?.title ?? "")
            }
            .sorted { $0.due < $1.due }
            let failed = (reminders == nil)
            Task { @MainActor in self?.apply(infos, generation: gen, failed: failed) }
        }
    }

    private func apply(_ infos: [ReminderInfo], generation gen: Int, failed: Bool) {
        // Ignore stale results that arrive late (fetches can finish out of order).
        guard gen == generation else { return }
        // Fetch failed, or came back empty once although the list had items before: wait for a second confirmation before clearing the list.
        if failed || (infos.isEmpty && !today.isEmpty) {
            emptyStreak += 1
            if failed || emptyStreak < 2 { return }
        } else {
            emptyStreak = 0
        }
        if infos != today { today = infos }
        let now = Date()
        let timed = infos.filter { $0.hasTime }
        let upcoming = timed.first(where: { $0.due >= now && $0.due.timeIntervalSince(now) <= Self.leadTime })
        let overdue = timed.last(where: { $0.due < now && now.timeIntervalSince($0.due) <= Self.overdueChipWindow })
        let pick = upcoming ?? overdue
        if pick != near { near = pick }
    }

    // MARK: - Complete

    /// Marks a reminder as done in the Reminders app.
    func complete(_ info: ReminderInfo) {
        guard let reminder = store.calendarItem(withIdentifier: info.id) as? EKReminder else { return }
        reminder.isCompleted = true
        do {
            try store.save(reminder, commit: true)
        } catch {
            return
        }
        today.removeAll { $0.id == info.id }
        if near?.id == info.id { near = nil }
        refresh()
    }
}
