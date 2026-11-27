import EventKit
import AppKit
import SwiftUI

/// One meeting from the macOS calendar (Calendar.app), including Google/iCloud/Exchange accounts that were added.
struct MeetingInfo: Equatable, Identifiable {
    let id: String
    let title: String
    let start: Date
    let end: Date
    let location: String?     // physical location (not a URL)
    let joinURL: URL?         // Zoom / Meet / Teams / Webex link, if any
    let provider: String?     // name of the meeting service, taken from the link
    let calendarName: String
    var color: Color      // color per meeting (see CalendarStore.meetingPalette)
    let attendeeCount: Int
    var isEpisode = false     // a series/anime episode from SeriesStore, not a calendar meeting

    func isOngoing(at now: Date) -> Bool { start <= now && end > now }
    func minutesUntilStart(at now: Date) -> Int { max(1, Int(ceil(start.timeIntervalSince(now) / 60))) }
    func minutesRemaining(at now: Date) -> Int { max(1, Int(ceil(end.timeIntervalSince(now) / 60))) }

    /// "45 min" or "3h 20m" (for meetings that are still far away).
    func untilText(at now: Date) -> String {
        let m = minutesUntilStart(at: now)
        return durationText(minutes: m)
    }

    /// Empty for today, "Tomorrow", or the weekday name.
    var dayLabel: String {
        let cal = Calendar.current
        if cal.isDateInToday(start) { return "" }
        if cal.isDateInTomorrow(start) { return L10n.t("Besok", "Tomorrow") }
        let f = DateFormatter()
        f.locale = L10n.locale
        f.dateFormat = "EEE"
        return f.string(from: start)
    }

    /// Short label for the left side of the collapsed notch.
    func shortLabel(at now: Date) -> String {
        if isOngoing(at: now) { return L10n.t("Sekarang", "Now") }
        let m = minutesUntilStart(at: now)
        return L10n.t("\(m)m lagi", "in \(m)m")
    }
}

@MainActor
final class CalendarStore: ObservableObject {
    /// A meeting that is near (<= leadTime) or in progress: used by the chip on the left of the notch.
    @Published var meeting: MeetingInfo?
    /// The next meeting within `lookahead`: used by the card in the expanded view.
    @Published var next: MeetingInfo?
    /// All of today's meetings (including past ones), ordered by start time: used by the agenda in the expanded view.
    @Published var today: [MeetingInfo] = []
    @Published var denied = false
    /// true once Calendar (full) access has been granted.
    @Published var authorized = false
    /// Called when the permission step is done (dialog answered or not needed), to start the next permission request.
    var onAccessResolved: (() -> Void)?

    /// A meeting counts as "near" if it starts within this range, or is in progress.
    static let leadTime: TimeInterval = 30 * 60
    /// Colors for the first 5 meetings of the day (by start time); the 6th and later reuse them from the start.
    static let meetingPalette: [Color] = [
        Color(red: 0.22, green: 0.74, blue: 0.97),   // sky blue
        Color(red: 0.75, green: 0.52, blue: 0.99),   // purple
        Color(red: 0.98, green: 0.75, blue: 0.14),   // yellow
        Color(red: 0.98, green: 0.44, blue: 0.52),   // pink
        Color(red: 0.20, green: 0.83, blue: 0.60)    // green
    ]

    /// How far ahead to look for the "next meeting".
    static let lookahead: TimeInterval = 24 * 3_600

    private let store = EKEventStore()
    private var timer: Timer?

    func start() {
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        requestAccessIfNeeded()
    }

    // MARK: - Permission

    private var hasAccess: Bool {
        let status = EKEventStore.authorizationStatus(for: .event)
        if #available(macOS 14.0, *) { return status == .fullAccess }
        return status == .authorized
    }

    private func requestAccessIfNeeded() {
        guard EKEventStore.authorizationStatus(for: .event) == .notDetermined else {
            refresh()
            onAccessResolved?()
            return
        }
        // Dock-less app: activate first so the permission dialog doesn't hide behind other windows.
        NSApp.activate(ignoringOtherApps: true)
        Task { @MainActor in
            var granted = false
            do {
                if #available(macOS 14.0, *) {
                    granted = try await store.requestFullAccessToEvents()
                } else {
                    granted = try await store.requestAccess(to: .event)
                }
            } catch {
                granted = false
            }
            denied = !granted
            refresh()
            onAccessResolved?()
        }
    }

    // MARK: - Find the nearest meeting

    func refresh() {
        let status = EKEventStore.authorizationStatus(for: .event)
        let isDenied = (status == .denied || status == .restricted)
        if isDenied != denied { denied = isDenied }

        let granted = hasAccess
        if granted != authorized { authorized = granted }
        guard granted else {
            if meeting != nil { meeting = nil }
            if next != nil { next = nil }
            if !today.isEmpty { today = [] }
            return
        }

        let now = Date()
        // The range [now, now + lookahead] also covers meetings already in progress.
        let predicate = store.predicateForEvents(withStart: now,
                                                 end: now.addingTimeInterval(Self.lookahead),
                                                 calendars: nil)
        let events = store.events(matching: predicate)
            .filter { !$0.isAllDay && $0.status != .canceled && $0.endDate > now && !isDeclined($0) }
            .sorted { $0.startDate < $1.startDate }

        // "Near" meeting (collapsed chip): one starting within leadTime, otherwise the one in progress.
        let nearLimit = now.addingTimeInterval(Self.leadTime)
        let nearPick = events.first(where: { $0.startDate > now && $0.startDate <= nearLimit })
            ?? events.first(where: { $0.startDate <= now })
        // Next meeting (expanded card): the near one, or else the nearest upcoming meeting within lookahead.
        let nextPick = nearPick ?? events.first(where: { $0.startDate > now })

        // Today's agenda: from 00:00 to 24:00, including meetings that already ended.
        let dayStart = Calendar.current.startOfDay(for: now)
        let dayEnd = Calendar.current.date(byAdding: .day, value: 1, to: dayStart) ?? now.addingTimeInterval(86_400)
        let dayPredicate = store.predicateForEvents(withStart: dayStart, end: dayEnd, calendars: nil)
        let todayInfos = store.events(matching: dayPredicate)
            .filter { !$0.isAllDay && $0.status != .canceled && !isDeclined($0) }
            .sorted { $0.startDate < $1.startDate }
            .map(makeInfo)
            .enumerated()
            .map { index, info -> MeetingInfo in
                var m = info
                m.color = Self.meetingPalette[index % Self.meetingPalette.count]
                return m
            }
        if todayInfos != today { today = todayInfos }

        // The same meeting gets the same color in the chip, the agenda, and the card.
        let colorByID = Dictionary(todayInfos.map { ($0.id, $0.color) }, uniquingKeysWith: { first, _ in first })
        func recolored(_ info: MeetingInfo?) -> MeetingInfo? {
            guard var m = info, let color = colorByID[m.id] else { return info }
            m.color = color
            return m
        }

        let nearInfo = recolored(nearPick.map(makeInfo))
        let nextInfo = (nextPick === nearPick) ? nearInfo : recolored(nextPick.map(makeInfo))
        if nearInfo != meeting { meeting = nearInfo }
        if nextInfo != next { next = nextInfo }
    }

    private func isDeclined(_ event: EKEvent) -> Bool {
        event.attendees?.contains { $0.isCurrentUser && $0.participantStatus == .declined } ?? false
    }

    private func makeInfo(_ event: EKEvent) -> MeetingInfo {
        let (url, provider) = Self.findJoinLink(in: event)

        var place: String?
        if let loc = event.location?.trimmingCharacters(in: .whitespacesAndNewlines),
           !loc.isEmpty, !loc.lowercased().hasPrefix("http") {
            place = loc
        }

        let rawTitle = event.title ?? ""
        let title = rawTitle.isEmpty ? L10n.t("(Tanpa judul)", "(Untitled)") : rawTitle
        let id = "\(event.eventIdentifier ?? title)-\(Int(event.startDate.timeIntervalSince1970))"

        return MeetingInfo(id: id,
                           title: title,
                           start: event.startDate,
                           end: event.endDate,
                           location: place,
                           joinURL: url,
                           provider: provider,
                           calendarName: event.calendar?.title ?? "",
                           color: Self.tint(event.calendar?.cgColor),
                           attendeeCount: event.attendees?.count ?? 0)
    }

    // MARK: - Meeting links

    private static let linkRegex = try? NSRegularExpression(pattern: #"https?://[^\s<>"')\]]+"#,
                                                            options: [.caseInsensitive])

    private static let providers: [(host: String, name: String)] = [
        ("zoom.us", "Zoom"),
        ("meet.google.com", "Google Meet"),
        ("teams.microsoft.com", "Microsoft Teams"),
        ("teams.live.com", "Microsoft Teams"),
        ("webex.com", "Webex"),
        ("whereby.com", "Whereby"),
        ("gotomeeting.com", "GoToMeeting"),
        ("bluejeans.com", "BlueJeans")
    ]

    /// Looks for a meeting link in the event URL, then location, then notes.
    private static func findJoinLink(in event: EKEvent) -> (URL?, String?) {
        var texts: [String] = []
        if let u = event.url?.absoluteString { texts.append(u) }
        if let l = event.location { texts.append(l) }
        if let n = event.notes { texts.append(n) }

        for text in texts {
            let ns = text as NSString
            let matches = linkRegex?.matches(in: text, range: NSRange(location: 0, length: ns.length)) ?? []
            for m in matches {
                guard let url = URL(string: ns.substring(with: m.range)),
                      let host = url.host?.lowercased() else { continue }
                if let p = providers.first(where: { host == $0.host || host.hasSuffix("." + $0.host) }) {
                    return (url, p.name)
                }
            }
        }
        return (nil, nil)
    }

    /// The calendar color is brightened slightly so it reads on the notch's black background.
    private static func tint(_ cg: CGColor?) -> Color {
        guard let cg, let ns = NSColor(cgColor: cg)?.usingColorSpace(.sRGB) else { return Palette.accent[0] }
        let mix: CGFloat = 0.35
        let r = ns.redComponent, g = ns.greenComponent, b = ns.blueComponent
        return Color(red: Double(r + (1 - r) * mix),
                     green: Double(g + (1 - g) * mix),
                     blue: Double(b + (1 - b) * mix))
    }
}
