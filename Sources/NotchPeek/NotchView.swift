import SwiftUI
import AppKit

// MARK: - Shapes & colors

struct NotchShape: Shape {
    var bottomRadius: CGFloat
    var animatableData: CGFloat {
        get { bottomRadius }
        set { bottomRadius = newValue }
    }
    func path(in r: CGRect) -> Path {
        var p = Path()
        let br = min(bottomRadius, r.height / 2)
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - br))
        p.addQuadCurve(to: CGPoint(x: r.maxX - br, y: r.maxY), control: CGPoint(x: r.maxX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX + br, y: r.maxY))
        p.addQuadCurve(to: CGPoint(x: r.minX, y: r.maxY - br), control: CGPoint(x: r.minX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// A notch shape of an animatable size, pinned to the top center of its rect. Used for the fill, the clip and the hover area,
/// so the notch grows from the top edge downward while its width follows.
struct NotchRevealShape: Shape {
    var width: CGFloat
    var height: CGFloat
    var bottomRadius: CGFloat
    var animatableData: AnimatablePair<AnimatablePair<CGFloat, CGFloat>, CGFloat> {
        get { AnimatablePair(AnimatablePair(width, height), bottomRadius) }
        set { width = newValue.first.first; height = newValue.first.second; bottomRadius = newValue.second }
    }
    func path(in r: CGRect) -> Path {
        let rect = CGRect(x: r.midX - width / 2, y: r.minY, width: width, height: height)
        return NotchShape(bottomRadius: bottomRadius).path(in: rect)
    }
}

enum Palette {
    /// Warning color based on percentage (used when quota is nearly exhausted).
    static func status(_ percent: Double) -> [Color] {
        switch percent {
        case ..<60:
            return [Color(red: 0.20, green: 0.85, blue: 0.55), Color(red: 0.35, green: 0.95, blue: 0.85)]
        case ..<85:
            return [Color(red: 1.00, green: 0.80, blue: 0.25), Color(red: 1.00, green: 0.55, blue: 0.20)]
        default:
            return [Color(red: 1.00, green: 0.35, blue: 0.40), Color(red: 1.00, green: 0.25, blue: 0.65)]
        }
    }

    // Identity color per quota so they are easy to tell apart.
    static let session: [Color] = [Color(red: 0.30, green: 0.80, blue: 1.00), Color(red: 0.35, green: 0.55, blue: 1.00)] // cyan-blue
    static let weekly: [Color]  = [Color(red: 0.75, green: 0.45, blue: 1.00), Color(red: 1.00, green: 0.45, blue: 0.80)] // purple-pink
    static let accent = [Color(red: 0.40, green: 0.70, blue: 1.0), Color(red: 0.65, green: 0.50, blue: 1.0)]
    static let claude = Color(red: 0.85, green: 0.47, blue: 0.34)

    /// Uses the identity color, unless >= 85% (turns red as a warning).
    static func tinted(_ percent: Double, _ tint: [Color]) -> [Color] {
        percent >= 85 ? status(percent) : tint
    }
}

enum LinkStatus {
    case connecting, live, cache, offline

    var text: String {
        switch self {
        case .connecting: return L10n.t("Memuat", "Loading")
        case .live:       return "Online"
        case .cache:      return "Cache"
        case .offline:    return "Offline"
        }
    }
    var color: Color {
        switch self {
        case .connecting: return Color(red: 0.55, green: 0.70, blue: 1.0)
        case .live:       return Color(red: 0.30, green: 0.90, blue: 0.60)
        case .cache:      return .orange
        case .offline:    return Color(red: 1.0, green: 0.38, blue: 0.40)
        }
    }
}

// MARK: - Components

struct GradientRing: View {
    let percent: Double?     // nil = no data
    var loading: Bool = false
    let lineWidth: CGFloat
    let tint: [Color]
    @State private var spin = false

    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.12), lineWidth: lineWidth)

            if loading {
                Circle()
                    .trim(from: 0, to: 0.28)
                    .stroke(tint[0], style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .rotationEffect(.degrees(spin ? 360 : 0))
                    .onAppear {
                        withAnimation(.linear(duration: 1).repeatForever(autoreverses: false)) { spin = true }
                    }
            } else if let percent {
                let shown = max(percent, 4)
                let colors = Palette.tinted(percent, tint)
                Circle()
                    .trim(from: 0, to: shown / 100)
                    .stroke(
                        AngularGradient(gradient: Gradient(colors: colors),
                                        center: .center,
                                        startAngle: .degrees(0),
                                        endAngle: .degrees(360 * shown / 100)),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .shadow(color: colors[0].opacity(0.5), radius: 3)
                    .animation(.easeOut(duration: 0.6), value: percent)
            }
        }
    }
}

/// Thin bar for collapsed mode: percentage number on the left, the bar fills to the right.
/// While loading, a light segment moves back and forth (computed from time, no @State).
struct CompactBar: View {
    let percent: Double?
    let loading: Bool
    let tint: [Color]

    var body: some View {
        HStack(spacing: 5) {
            Text(loading ? "" : (percent.map { "\(Int($0.rounded()))" } ?? "--"))
                .font(.system(size: 9, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.white.opacity(0.9))
                .frame(width: 16, alignment: .trailing)
            track
                .frame(width: 44, height: 6)
        }
    }

    @ViewBuilder
    private var track: some View {
        if loading {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { ctx in
                let t = ctx.date.timeIntervalSinceReferenceDate
                let p = (t.truncatingRemainder(dividingBy: 1.2)) / 1.2          // 0...1
                GeometryReader { g in
                    let seg = g.size.width * 0.38
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.14))
                        Capsule()
                            .fill(LinearGradient(colors: tint, startPoint: .leading, endPoint: .trailing))
                            .frame(width: seg)
                            .offset(x: CGFloat(p) * (g.size.width + seg) - seg)
                    }
                    .clipShape(Capsule())
                }
            }
        } else {
            GeometryReader { g in
                let value = max(percent ?? 0, percent == nil ? 0 : 5) / 100
                let colors = Palette.tinted(percent ?? 0, tint)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.14))
                    Capsule()
                        .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                        .frame(width: g.size.width * CGFloat(min(value, 1)))
                        .shadow(color: colors[0].opacity(0.45), radius: 2)
                }
            }
        }
    }
}

/// Small ring for collapsed mode, percentage in the center.
struct CompactRing: View {
    let percent: Double?
    let loading: Bool
    let tint: [Color]

    var body: some View {
        ZStack {
            GradientRing(percent: percent, loading: loading, lineWidth: 2.5, tint: tint)
            if !loading {
                Text(percent.map { "\(Int($0.rounded()))" } ?? "--")
                    .font(.system(size: 7.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .foregroundStyle(.white.opacity(0.9))
                    .padding(3)
            }
        }
        .frame(width: 24, height: 24)
    }
}

/// Logo on the left. By default it uses a generic symbol; to use an official logo,
/// put a PNG file (silhouette, transparent background) at ~/.notchpeek/logo.png
struct ClaudeMark: View {
    private static let custom: NSImage? = {
        let url = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".notchpeek/logo.png")
        return NSImage(contentsOf: url)
    }()

    var body: some View {
        if let img = Self.custom {
            Image(nsImage: img)
                .resizable()
                .renderingMode(.template)
                .scaledToFit()
        } else {
            Image(systemName: "sparkle")
                .resizable()
                .scaledToFit()
        }
    }
}

struct StatusDot: View {
    let color: Color
    let pulsing: Bool
    @State private var pulse = false

    var body: some View {
        ZStack {
            if pulsing {
                Circle()
                    .fill(color.opacity(0.5))
                    .frame(width: 9, height: 9)
                    .scaleEffect(pulse ? 1.0 : 0.4)
                    .opacity(pulse ? 0 : 0.9)
            }
            Circle()
                .fill(color)
                .frame(width: 5.5, height: 5.5)
                .overlay(Circle().stroke(Color.black, lineWidth: 1))
        }
        .frame(width: 9, height: 9)
        .onAppear {
            guard pulsing else { return }
            withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { pulse = true }
        }
    }
}

struct GaugeCard: View {
    let title: String
    let icon: String
    let tint: [Color]
    let window: QuotaWindow?
    let totalSeconds: Double
    let fallbackTokens: Int

    private var pace: (text: String, color: Color)? {
        guard let w = window, let reset = w.resetsAt else { return nil }
        let remaining = max(reset.timeIntervalSinceNow, 0)
        let elapsed = 1 - remaining / totalSeconds
        guard elapsed > 0.05, elapsed <= 1 else { return nil }
        let ratio = w.percent / (elapsed * 100)
        if ratio > 1.15 { return (L10n.t("Laju cepat", "Pace: high"), .orange) }
        if ratio < 0.85 { return (L10n.t("Laju hemat", "Pace: low"), Color(red: 0.35, green: 0.95, blue: 0.80)) }
        return (L10n.t("Laju normal", "Pace: normal"), .white.opacity(0.6))
    }

    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                GradientRing(percent: window?.percent, lineWidth: 6, tint: tint)
                Text(window.map { "\(Int($0.percent.rounded()))" } ?? "--")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            .frame(width: 54, height: 54)

            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Image(systemName: icon)
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(tint[0])
                    Text(title).font(.system(size: 11, weight: .semibold))
                }
                .foregroundStyle(.white.opacity(0.9))

                if let w = window {
                    Text(L10n.t("Reset ", "Resets in ") + formatReset(w.resetsAt))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                    if let pace {
                        Text(pace.text)
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(pace.color)
                    }
                } else {
                    Text("\(formatTokens(fallbackTokens)) token")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(.white.opacity(0.6))
                    Text(L10n.t("data lokal", "local data"))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.orange)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.07))
        )
    }
}

// MARK: - Meeting (calendar)

struct MeetingIcon: View {
    let meeting: MeetingInfo
    let size: CGFloat

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(meeting.color.opacity(0.22))
            Image(systemName: meeting.joinURL != nil ? "video.fill" : "calendar")
                .font(.system(size: size * 0.5, weight: .semibold))
                .foregroundStyle(meeting.color)
        }
        .frame(width: size, height: size)
    }
}

/// Replaces the Claude logo on the left of the (collapsed) notch: meeting icon + countdown.
struct MeetingChip: View {
    let meeting: MeetingInfo
    var hasReminder = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { ctx in
            let now = ctx.date
            let ongoing = meeting.isOngoing(at: now)
            let minutes = meeting.minutesUntilStart(at: now)
            HStack(spacing: 7) {
                MeetingIcon(meeting: meeting, size: 20)
                    .overlay(alignment: .topTrailing) {
                        if hasReminder {
                            Image(systemName: "bell.fill")
                                .font(.system(size: 7))
                                .foregroundStyle(ReminderPalette.upcoming)
                                .offset(x: 4, y: -4)
                        }
                    }
                Text(meeting.shortLabel(at: now))
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .minimumScaleFactor(0.8)
                    .lineLimit(1)
                    .foregroundStyle(ongoing ? LinkStatus.live.color
                                             : (minutes <= 5 ? Color.orange : Color.white.opacity(0.9)))
            }
        }
    }
}

/// Replaces the Claude logo on the left of the notch when a reminder is near (and no meeting is near).
struct ReminderChip: View {
    let reminder: ReminderInfo

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { ctx in
            let now = ctx.date
            let overdue = reminder.isOverdue(at: now)
            let color = overdue ? ReminderPalette.overdue : ReminderPalette.upcoming
            HStack(spacing: 7) {
                ZStack {
                    RoundedRectangle(cornerRadius: 20 * 0.28, style: .continuous)
                        .fill(color.opacity(0.22))
                    Image(systemName: "bell.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(color)
                }
                .frame(width: 20, height: 20)
                Text(overdue ? L10n.t("Telat", "Late") : "\(reminder.minutesUntilDue(at: now))m")
                    .font(.system(size: 9.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .lineLimit(1)
                    .foregroundStyle(overdue ? color : Color.white.opacity(0.9))
            }
        }
    }
}

/// Meeting details in the expanded view.
struct MeetingCard: View {
    let meeting: MeetingInfo
    var onBack: (() -> Void)? = nil

    private var timeRange: String {
        let day = meeting.dayLabel
        return (day.isEmpty ? "" : day + " ") +
            meeting.start.formatted(date: .omitted, time: .shortened) + " – " +
            meeting.end.formatted(date: .omitted, time: .shortened)
    }

    var body: some View {
        TimelineView(.periodic(from: .now, by: 15)) { ctx in
            let now = ctx.date
            let ongoing = meeting.isOngoing(at: now)
            let minutes = meeting.minutesUntilStart(at: now)
            let soon = ongoing || minutes <= 10

            HStack(spacing: 10) {
                if let onBack {
                    Button(action: onBack) {
                        Image(systemName: "chevron.left")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(.white.opacity(0.75))
                            .frame(width: 22, height: 40)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(L10n.t("Kembali ke jadwal hari ini", "Back to today's schedule"))
                }
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(meeting.color)
                    .frame(width: 3)

                VStack(alignment: .leading, spacing: 3) {
                    Text(meeting.title)
                        .font(.system(size: 12, weight: .semibold))
                        .lineLimit(2)

                    HStack(spacing: 5) {
                        Text(timeRange)
                            .foregroundStyle(.white.opacity(0.65))
                        Text("·")
                            .foregroundStyle(.white.opacity(0.35))
                        Text(ongoing ? L10n.t("Berlangsung, sisa \(meeting.minutesRemaining(at: now)) mnt", "In progress, \(meeting.minutesRemaining(at: now)) min left")
                                     : L10n.t("Dimulai dalam \(meeting.untilText(at: now))", "Starts in \(meeting.untilText(at: now))"))
                            .foregroundStyle(ongoing ? LinkStatus.live.color
                                                     : (minutes <= 5 ? Color.orange : Color.white.opacity(0.85)))
                    }
                    .font(.system(size: 10, weight: .medium))
                    .lineLimit(1)

                    HStack(spacing: 10) {
                        if let place = meeting.provider ?? meeting.location {
                            detail(icon: meeting.joinURL != nil ? "video" : "mappin.and.ellipse", text: place)
                        }
                        if meeting.attendeeCount > 0 {
                            detail(icon: "person.2", text: L10n.t("\(meeting.attendeeCount) peserta", "\(meeting.attendeeCount) attendees"))
                        }
                    }
                    if !meeting.calendarName.isEmpty {
                        detail(icon: "calendar", text: meeting.calendarName)
                    }
                }

                Spacer(minLength: 6)

                if let url = meeting.joinURL {
                    Button { NSWorkspace.shared.open(url) } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "video.fill")
                                .font(.system(size: 9, weight: .bold))
                            Text(L10n.t("Gabung", "Join"))
                                .font(.system(size: 10, weight: .bold))
                        }
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .foregroundStyle(soon ? Color.black : Color.white)
                        .background(Capsule().fill(soon ? LinkStatus.live.color : Color.white.opacity(0.16)))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity)
        .frame(height: NotchGeometry.meetingCardHeight)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.07))
        )
    }

    private func detail(icon: String, text: String) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 8))
            Text(text).lineLimit(1)
        }
        .font(.system(size: 9))
        .foregroundStyle(.white.opacity(0.55))
    }
}

private let clockFormatter: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = L10n.t("HH.mm", "HH:mm")
    return f
}()

/// 24-hour time formatted like "13.00" (or "13:00" in English).
func clockText(_ date: Date) -> String { clockFormatter.string(from: date) }

/// One day's agenda as a horizontal timeline (3–6 hour window, adjusts automatically).
/// Meetings are colored blocks, overlapping ones drop to a second row, the orange line marks now.
/// Click a block to see its details in the bottom row.
struct AgendaCard: View {
    let meetings: [MeetingInfo]
    let denied: Bool
    var meetingsNoAccess = false
    var reminders: [ReminderInfo] = []
    var remindersDenied = false
    var remindersNote = ""
    var onRetryReminders: () -> Void = {}
    var onComplete: (ReminderInfo) -> Void = { _ in }

    @State private var selectedID: String?
    @State private var manualStart: Double?   // nil = window follows the current time

    /// Window width choices (hours), tightest first. Chosen automatically by `bestSpan`.
    private static let spanChoices: [Double] = [6, 5, 4, 3]
    /// Estimated track width for judging whether a title fits (the real width comes from GeometryReader).
    private static let trackWidthEstimate: CGFloat = 384
    private let trackHeight: CGFloat = 92
    /// Spacing between meeting chips, horizontal and vertical.
    private static let chipGap: CGFloat = 5

    var body: some View {
        if meetings.isEmpty && reminders.isEmpty {
            MeetingEmptyCard(denied: denied || remindersDenied)
        } else {
            timeline
        }
    }

    // MARK: Calculations

    private func autoStart(nowH: Double, span: Double) -> Double {
        min(max(floor(nowH) - 1, 0), 24 - span)
    }

    private func titleWidth(_ title: String) -> CGFloat {
        let font = NSFont.systemFont(ofSize: 9, weight: .semibold)
        return ceil((title as NSString).size(withAttributes: [.font: font]).width)
    }

    /// "Hidden title" score for one window width (lower is better). Computed for meetings that
    /// haven't ended and fall in the 6-hour reference window: each meeting contributes the part of its title that doesn't fit (0...1);
    /// a meeting cut by the window edge counts 0.5; one entirely outside the window counts 1.
    private func hiddenScore(span: Double, now: Date, dayStart: Date, nowH: Double) -> Double {
        let widest = Self.spanChoices[0]
        let ref0 = min(max(manualStart ?? autoStart(nowH: nowH, span: widest), 0), 24 - widest)
        let w0 = min(max(manualStart ?? autoStart(nowH: nowH, span: span), 0), 24 - span)
        let pph = Self.trackWidthEstimate / CGFloat(span)
        var score = 0.0
        for m in meetings where m.end > now {
            let s = m.start.timeIntervalSince(dayStart) / 3600
            let e = m.end.timeIntervalSince(dayStart) / 3600
            guard e > ref0, s < ref0 + widest else { continue }       // outside the reference window: ignore
            if e <= w0 || s >= w0 + span { score += 1; continue }     // pushed out of the window
            if s < w0 || e > w0 + span { score += 0.5; continue }     // cut by an edge
            let width = max(CGFloat(e - s) * pph - Self.chipGap, 4)
            // text space = block width - 3 pt color line - 2 x 5 pt padding
            let avail = max(width - 13, 0)
            let need = max(titleWidth(m.title), 1)
            score += Double(max(0, 1 - avail / need))
        }
        return score
    }

    /// Dynamic hour spacing: pick the window width with the lowest hidden-title score. If the difference is small
    /// (<= 0.05), the tighter one is used. With no meeting that needs widening, the result is always the tightest.
    private func bestSpan(now: Date, dayStart: Date, nowH: Double) -> Double {
        let scores = Self.spanChoices.map { hiddenScore(span: $0, now: now, dayStart: dayStart, nowH: nowH) }
        let lowest = scores.min() ?? 0
        for (i, s) in Self.spanChoices.enumerated() where scores[i] <= lowest + 0.05 { return s }
        return Self.spanChoices[0]
    }

    /// Row for each meeting: overlapping ones drop to the second row.
    private struct LaneItem: Identifiable {
        let meeting: MeetingInfo
        let lane: Int
        var id: String { meeting.id }
    }

    private func lanes() -> [LaneItem] {
        var ends: [Date] = []
        var out: [LaneItem] = []
        for m in meetings {
            var lane = 0
            while lane < ends.count && ends[lane] > m.start { lane += 1 }
            if lane == ends.count { ends.append(m.end) } else { ends[lane] = m.end }
            out.append(LaneItem(meeting: m, lane: min(lane, 1)))
        }
        return out
    }

    /// The item whose details are shown: a meeting or a reminder.
    private enum Selection {
        case meeting(MeetingInfo)
        case reminder(ReminderInfo)

        var id: String {
            switch self {
            case .meeting(let m): return m.id
            case .reminder(let r): return r.id
            }
        }
    }

    /// The user's selection; if none: the meeting in progress, then the next meeting. A reminder only becomes
    /// the initial choice when no meetings remain (reminders can still be selected via their markers).
    private func resolveSelection(now: Date) -> Selection? {
        if let id = selectedID {
            if let m = meetings.first(where: { $0.id == id }) { return .meeting(m) }
            if let r = reminders.first(where: { $0.id == id }) { return .reminder(r) }
        }
        if let m = meetings.first(where: { $0.isOngoing(at: now) }) { return .meeting(m) }
        if let m = meetings.first(where: { $0.start > now }) { return .meeting(m) }
        if let r = reminders.first(where: { !$0.isOverdue(at: now) }) { return .reminder(r) }
        if let r = reminders.last(where: { $0.isOverdue(at: now) }) { return .reminder(r) }
        return meetings.last.map { Selection.meeting($0) }
    }

    private struct MarkerItem: Identifiable {
        let reminder: ReminderInfo
        let x: CGFloat
        var id: String { reminder.id }
    }

    /// Position of reminder markers. Those overdue from before the window are pinned to the left edge;
    /// markers close together are shifted so they don't stack.
    private func markers(dayStart: Date, now: Date, w0: Double, span: Double, pph: CGFloat, width: CGFloat) -> [MarkerItem] {
        var out: [MarkerItem] = []
        var lastX: CGFloat = -100
        for r in reminders {
            let h = r.due.timeIntervalSince(dayStart) / 3600
            var x: CGFloat
            if !r.hasTime {
                x = 0                      // no time: at the left edge, in order
            } else if h < w0 {
                guard r.due < now else { continue }
                x = 0
            } else if h > w0 + span {
                continue
            } else {
                x = CGFloat(h - w0) * pph - 8
            }
            x = max(x, 0, lastX + 18)
            x = min(x, width - 16)
            lastX = x
            out.append(MarkerItem(reminder: r, x: x))
        }
        return out
    }

    private func label(for m: MeetingInfo, width: CGFloat) -> String {
        if width >= 55 { return m.title }
        if width >= 34 { return m.title.split(separator: " ").first.map(String.init) ?? m.title }
        return String(m.title.prefix(1))
    }

    // MARK: View

    private var timeline: some View {
        TimelineView(.periodic(from: .now, by: 30)) { ctx in
            let now = ctx.date
            let dayStart = Calendar.current.startOfDay(for: now)
            let nowH = now.timeIntervalSince(dayStart) / 3600
            let span = bestSpan(now: now, dayStart: dayStart, nowH: nowH)
            let auto = autoStart(nowH: nowH, span: span)
            let w0 = min(max(manualStart ?? auto, 0), 24 - span)
            let selection = resolveSelection(now: now)

            VStack(alignment: .leading, spacing: 4) {
                header(now: now, w0: w0, span: span)
                track(now: now, dayStart: dayStart, nowH: nowH, w0: w0, span: span, selectedID: selection?.id)
                if let selection {
                    switch selection {
                    case .meeting(let m): detail(m, now: now)
                    case .reminder(let r): reminderDetail(r, now: now)
                    }
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity)
            .frame(height: NotchGeometry.meetingCardHeight)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(Color.white.opacity(0.07))
            )
        }
    }

    private func header(now: Date, w0: Double, span: Double) -> some View {
        let remaining = meetings.filter { !$0.isEpisode && $0.end > now }.count
        let hasMeetings = meetings.contains { !$0.isEpisode }
        let episodesUpcoming = meetings.filter { $0.isEpisode && $0.start > now }.count
        let episodesReady = meetings.filter { $0.isEpisode && $0.start <= now }.count
        let overdueCount = reminders.filter { $0.isOverdue(at: now) }.count
        return HStack(spacing: 5) {
            Text(L10n.t("Hari ini", "Today"))
                .font(.system(size: 9.5, weight: .bold))
            if hasMeetings {
                Text(L10n.t("· \(remaining) meeting lagi", "· \(remaining) \(remaining == 1 ? "meeting" : "meetings") left"))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.white.opacity(0.5))
            }
            if episodesUpcoming > 0 {
                Text(L10n.t("· \(episodesUpcoming) episode akan tayang", "· \(episodesUpcoming) \(episodesUpcoming == 1 ? "episode" : "episodes") upcoming"))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.white.opacity(0.5))
            }
            if episodesReady > 0 {
                Text(L10n.t("· \(episodesReady) episode siap ditonton", "· \(episodesReady) \(episodesReady == 1 ? "episode" : "episodes") ready"))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(LinkStatus.live.color)
            }
            if !reminders.isEmpty {
                Text(L10n.t("· \(reminders.count) pengingat", "· \(reminders.count) \(reminders.count == 1 ? "reminder" : "reminders")"))
                    .font(.system(size: 9.5))
                    .foregroundStyle(.white.opacity(0.5))
            }
            if meetingsNoAccess {
                Text(L10n.t("· izin Kalender belum ada", "· no Calendar access"))
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Color.orange)
            }
            if remindersDenied {
                Button(action: onRetryReminders) {
                    Text(remindersNote.isEmpty ? L10n.t("· izin Pengingat belum ada", "· no Reminders access") : L10n.t("· Pengingat: \(remindersNote) (ketuk)", "· Reminders: \(remindersNote) (tap)"))
                }
                .buttonStyle(.plain)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(Color.orange)
            }
            if overdueCount > 0 {
                Text(L10n.t("· \(overdueCount) terlambat", "· \(overdueCount) overdue"))
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundStyle(ReminderPalette.overdue)
            }
            Spacer(minLength: 0)
            if manualStart != nil {
                Button { manualStart = nil } label: {
                    Text(L10n.t("Sekarang", "Now"))
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Color.orange)
                }
                .buttonStyle(.plain)
            }
            shiftButton(icon: "chevron.left", enabled: w0 > 0) {
                manualStart = max(w0 - 2, 0)
            }
            shiftButton(icon: "chevron.right", enabled: w0 < 24 - span) {
                manualStart = min(w0 + 2, 24 - span)
            }
        }
        .foregroundStyle(.white.opacity(0.8))
        .frame(height: 14)
    }

    private func shiftButton(icon: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .bold))
                .frame(width: 16, height: 14)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(enabled ? 0.8 : 0.25)
        .disabled(!enabled)
    }

    private func track(now: Date, dayStart: Date, nowH: Double, w0: Double, span: Double, selectedID: String?) -> some View {
        GeometryReader { g in
            let pph = g.size.width / CGFloat(span)
            ZStack(alignment: .topLeading) {
                // hour lines and labels
                ForEach(0...Int(span), id: \.self) { i in
                    Rectangle()
                        .fill(Color.white.opacity(0.08))
                        .frame(width: 1, height: trackHeight - 12)
                        .offset(x: CGFloat(i) * pph, y: 12)
                    if i < Int(span) {
                        Text(String(format: "%02d", Int(w0) + i))
                            .font(.system(size: 8, weight: .semibold))
                            .foregroundStyle(.white.opacity(0.5))
                            .offset(x: CGFloat(i) * pph + 3, y: 0)
                    }
                }

                // meeting blocks
                ForEach(lanes()) { item in
                    block(item.meeting, lane: item.lane, dayStart: dayStart, now: now,
                          w0: w0, span: span, pph: pph, selected: item.meeting.id == selectedID)
                }

                // separator and reminder markers
                if !reminders.isEmpty {
                    Rectangle()
                        .fill(Color.white.opacity(0.08))
                        .frame(height: 1)
                        .offset(y: trackHeight - 21)
                    ForEach(markers(dayStart: dayStart, now: now, w0: w0, span: span, pph: pph, width: g.size.width)) { item in
                        marker(item, now: now, selected: item.reminder.id == selectedID)
                    }
                }

                // "now" line
                if nowH >= w0 && nowH <= w0 + span {
                    let x = CGFloat(nowH - w0) * pph
                    Rectangle()
                        .fill(Color.orange.opacity(0.5))
                        .frame(width: 1.5, height: trackHeight - 10)
                        .offset(x: x - 0.75, y: 10)
                        .allowsHitTesting(false)
                    Circle()
                        .fill(Color.orange.opacity(0.8))
                        .frame(width: 7, height: 7)
                        .offset(x: x - 3.5, y: 7)
                        .allowsHitTesting(false)
                }
            }
        }
        .frame(height: trackHeight)
        .clipped()
        .animation(.easeInOut(duration: 0.25), value: span)
    }

    @ViewBuilder
    private func block(_ m: MeetingInfo, lane: Int, dayStart: Date, now: Date,
                       w0: Double, span: Double, pph: CGFloat, selected: Bool) -> some View {
        let s = max(m.start.timeIntervalSince(dayStart) / 3600, w0)
        let e = min(m.end.timeIntervalSince(dayStart) / 3600, w0 + span)
        if e > s {
            let width = max(CGFloat(e - s) * pph - Self.chipGap, 4)
            let past = m.end <= now
            let ongoing = m.isOngoing(at: now)
            Button { selectedID = m.id } label: {
                HStack(spacing: 0) {
                    Rectangle().fill(m.color).frame(width: 3)
                    Text(label(for: m, width: width))
                        .font(.system(size: 9, weight: .semibold))
                        .lineLimit(1)
                        .padding(.horizontal, 5)
                    Spacer(minLength: 0)
                }
                .frame(width: width, height: 24)
                .background(m.color.opacity(0.22))
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .stroke(m.color.opacity(selected ? 0.95 : (ongoing ? 0.45 : 0)), lineWidth: 1)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .opacity(past ? 0.4 : 1)
            .help(m.title)
            .offset(x: CGFloat(s - w0) * pph, y: 18 + CGFloat(lane) * (24 + Self.chipGap))
        }
    }

    private func marker(_ item: MarkerItem, now: Date, selected: Bool) -> some View {
        let color = item.reminder.isOverdue(at: now) ? ReminderPalette.overdue : ReminderPalette.upcoming
        return Button { selectedID = item.reminder.id } label: {
            ZStack {
                Circle().fill(selected ? color.opacity(0.25) : Color.black)
                Circle().stroke(color, style: StrokeStyle(lineWidth: 1.5, dash: item.reminder.hasTime ? [] : [2.5, 2]))
                Image(systemName: "bell.fill")
                    .font(.system(size: 7))
                    .foregroundStyle(color)
            }
            .frame(width: 16, height: 16)
            .overlay(
                Circle().stroke(Color.white.opacity(selected ? 0.35 : 0), lineWidth: 2).padding(-2)
            )
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(item.reminder.title)
        .offset(x: item.x, y: trackHeight - 18)
    }

    private func reminderDetail(_ r: ReminderInfo, now: Date) -> some View {
        let overdue = r.isOverdue(at: now)
        let color = overdue ? ReminderPalette.overdue : ReminderPalette.upcoming
        var status: String
        if r.hasTime {
            status = overdue ? L10n.t("Terlambat \(r.lateText(at: now))", "\(r.lateText(at: now)) overdue") : L10n.t("\(r.untilText(at: now)) lagi", "in \(r.untilText(at: now))")
        } else {
            status = overdue ? L10n.t("Terlambat \(r.lateText(at: now))", "\(r.lateText(at: now)) overdue") : L10n.t("Hari ini, tanpa jam", "Today, no time")
        }
        if !r.listName.isEmpty { status += L10n.t(" · Daftar: \(r.listName)", " · List: \(r.listName)") }

        return HStack(spacing: 8) {
            Button { onComplete(r) } label: {
                Circle()
                    .stroke(color, lineWidth: 1.8)
                    .frame(width: 14, height: 14)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(L10n.t("Tandai selesai", "Mark as done"))

            VStack(alignment: .leading, spacing: 1) {
                Text(r.title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(r.hasTime ? clockText(r.due) : "Seharian")
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(color)
                    Text("· " + status)
                        .font(.system(size: 9))
                        .foregroundStyle(overdue ? color.opacity(0.9) : Color.white.opacity(0.62))
                }
                .lineLimit(1)
            }
            Spacer(minLength: 6)
            Button { onComplete(r) } label: {
                HStack(spacing: 4) {
                    Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                    Text(L10n.t("Selesai", "Done")).font(.system(size: 10, weight: .bold))
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .foregroundStyle(Color.white)
                .background(Capsule().fill(Color.white.opacity(0.16)))
            }
            .buttonStyle(.plain)
        }
        .padding(.top, 5)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
        }
    }

    private func detail(_ m: MeetingInfo, now: Date) -> some View {
        let range = clockText(m.start) + " – " + clockText(m.end)
        let ongoing = m.isOngoing(at: now)
        let past = m.end <= now
        let minutes = m.minutesUntilStart(at: now)
        let status = m.isEpisode && m.start <= now ? L10n.t("Siap ditonton", "Ready to watch") : ongoing ? L10n.t("Sekarang, sisa \(m.minutesRemaining(at: now)) mnt", "Now, \(m.minutesRemaining(at: now)) min left")
                             : (past ? L10n.t("Selesai", "Done")
                                     : m.isEpisode ? L10n.t("Tayang dalam \(m.untilText(at: now))", "Airs in \(m.untilText(at: now))")
                                                   : L10n.t("Dimulai dalam \(m.untilText(at: now))", "Starts in \(m.untilText(at: now))"))
        var parts = [status]
        if let place = m.provider ?? m.location { parts.append(place) }
        if m.attendeeCount > 0 { parts.append(L10n.t("\(m.attendeeCount) peserta", "\(m.attendeeCount) attendees")) }
        let soon = ongoing || (!past && minutes <= 10)

        return HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 2, style: .continuous)
                .fill(m.color)
                .frame(width: 3, height: 26)
            VStack(alignment: .leading, spacing: 1) {
                Text(m.title)
                    .font(.system(size: 11, weight: .semibold))
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(range)
                        .font(.system(size: 9, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(m.color)
                    Text("· " + parts.joined(separator: " · "))
                        .font(.system(size: 9))
                        .foregroundStyle(ongoing ? LinkStatus.live.color : Color.white.opacity(0.62))
                }
                .lineLimit(1)
            }
            Spacer(minLength: 6)
            if let url = m.joinURL, !past {
                Button { NSWorkspace.shared.open(url) } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "video.fill")
                            .font(.system(size: 9, weight: .bold))
                            .foregroundStyle(soon ? Color.black : m.color)
                        Text(L10n.t("Gabung", "Join")).font(.system(size: 10, weight: .bold))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .foregroundStyle(soon ? Color.black : Color.white)
                    .background(Capsule().fill(soon ? LinkStatus.live.color : Color.white.opacity(0.16)))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.top, 5)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1)
        }
    }
}

/// Calendar illustration for the empty state: a calendar sheet with a badge (checkmark or lock) and a soft sparkle.
struct EmptyAgendaIllustration: View {
    let tint: Color
    let symbol: String      // SF Symbol name for the badge

    var body: some View {
        let sheet = RoundedRectangle(cornerRadius: 12, style: .continuous)
        ZStack {
            // Soft glow behind
            Circle()
                .fill(RadialGradient(colors: [tint.opacity(0.38), tint.opacity(0)],
                                     center: .center, startRadius: 0, endRadius: 46))
                .frame(width: 92, height: 92)
                .offset(y: 2)

            // Calendar sheet with a colored ribbon on top
            ZStack(alignment: .top) {
                Rectangle().fill(LinearGradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.07)],
                                                startPoint: .top, endPoint: .bottom))
                Rectangle().fill(tint.opacity(0.5)).frame(height: 15)
            }
            .frame(width: 52, height: 54)
            .clipShape(sheet)
            .overlay(sheet.stroke(Color.white.opacity(0.16), lineWidth: 1))
            .offset(y: 1)

            // Two binder rings
            HStack(spacing: 20) {
                Capsule().fill(Color.white.opacity(0.85)).frame(width: 4, height: 11)
                Capsule().fill(Color.white.opacity(0.85)).frame(width: 4, height: 11)
            }
            .offset(y: -25.5)

            // Badge
            Circle()
                .fill(tint.opacity(0.2))
                .overlay(Circle().stroke(tint.opacity(0.9), lineWidth: 1.4))
                .frame(width: 25, height: 25)
                .overlay(
                    Image(systemName: symbol)
                        .font(.system(size: 11, weight: .heavy))
                        .foregroundStyle(tint)
                )
                .offset(y: 10)

            // Sparkle
            Image(systemName: "sparkle")
                .font(.system(size: 10, weight: .bold))
                .foregroundStyle(tint)
                .offset(x: 30, y: -15)
            Image(systemName: "sparkle")
                .font(.system(size: 6, weight: .bold))
                .foregroundStyle(tint.opacity(0.8))
                .offset(x: -31, y: 7)
        }
        .frame(width: 80, height: 80)
        .scaleEffect(0.8)
        .frame(width: 66, height: 64)
    }
}

/// Shown when there are no meetings or reminders today, or Calendar/Reminders access hasn't been granted.
struct MeetingEmptyCard: View {
    let denied: Bool

    var body: some View {
        VStack(spacing: 4) {
            EmptyAgendaIllustration(tint: denied ? ClaudePalette.waiting : ClaudePalette.done,
                                    symbol: denied ? "lock.fill" : "checkmark")
            Text(denied ? L10n.t("Izin belum diberikan", "Access not granted") : L10n.t("Hari ini kosong", "Nothing today"))
                .font(.system(size: 12.5, weight: .semibold))
            Text(denied ? L10n.t("Menu bar › Izin Kalender… / Izin Pengingat…", "Menu bar › Calendar Access… / Reminders Access…") : L10n.t("Tidak ada meeting atau pengingat.", "No meetings or reminders."))
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.5))
        }
        .frame(maxWidth: .infinity)
        .frame(height: NotchGeometry.meetingCardHeight)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color.white.opacity(0.07))
        )
    }
}

// MARK: - Main view

struct NotchView: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var calendar: CalendarStore
    @ObservedObject var reminders: ReminderStore
    @ObservedObject var activity: ClaudeActivityStore
    let prayer: PrayerStore
    let workflow: WorkflowStore
    @ObservedObject var series: SeriesStore
    let geometry: NotchGeometry
    var onOpenSettings: () -> Void = {}
    @State private var tab: NotchTab = .events
    @AppStorage(SettingsStore.prayerTabKey) private var prayerTabOn = true
    @AppStorage(SettingsStore.workflowTabKey) private var workflowTabOn = true

    /// Tabs shown above the agenda area. Events & Reminders is always there; the others can be turned off in Settings.
    private var tabs: [NotchTab] {
        NotchTab.allCases.filter { $0 == .events || ($0 == .prayer && prayerTabOn) || ($0 == .workflow && workflowTabOn) }
    }
    /// The selected tab, or Events when the selected one has just been turned off.
    private var activeTab: NotchTab { tabs.contains(tab) ? tab : .events }

    private var link: LinkStatus {
        if store.remoteLive { return .live }
        if store.remote != nil { return .cache }
        return store.lastUpdate == nil ? .connecting : .offline
    }

    /// Mascot expression: sleepy when offline, busy when loading, worried when using cache or quota >= 85%.
    private var mascotMood: MascotMood {
        switch link {
        case .connecting: return .busy
        case .offline:    return .sleepy
        case .cache:      return .worried
        case .live:
            let top = max(store.remote?.fiveHour?.percent ?? 0, store.remote?.weekly?.percent ?? 0)
            return top >= 85 ? .worried : .happy
        }
    }

    /// Size the black notch shape animates to. The window is already at least this big (see NotchWindowController).
    private func shapeSize(expanded: Bool) -> CGSize {
        if expanded {
            return CGSize(width: NotchGeometry.expandedSize.width, height: geometry.notchHeight + NotchGeometry.expandedSize.height)
        }
        if let toast = activity.toast {
            return CGSize(width: NotchGeometry.expandedSize.width, height: geometry.notchHeight + toast.contentHeight)
        }
        return CGSize(width: geometry.notchWidth + NotchGeometry.sideWidth * 2, height: geometry.notchHeight)
    }

    var body: some View {
        let expanded = store.isExpanded
        let size = shapeSize(expanded: expanded)
        let shape = NotchRevealShape(width: size.width, height: size.height,
                                     bottomRadius: expanded ? 26 : (activity.toast != nil ? 22 : 10))
        ZStack(alignment: .top) {
            Color.black

            if expanded {
                // Fixed-size layout; the animated clip shape reveals it from the top down.
                expandedContent
                    .frame(width: NotchGeometry.expandedSize.width,
                           height: geometry.notchHeight + NotchGeometry.expandedSize.height,
                           alignment: .top)
                    .transition(.opacity)
            } else if let toast = activity.toast {
                // The top row keeps showing the collapsed view (status, meeting, quota); the toast sits below it.
                ZStack(alignment: .top) {
                    if let notice = toast.notice {
                        NoticeToastView(notice: notice, timer: activity.toastTimer, notchHeight: geometry.notchHeight,
                                        onClose: { activity.dismissToast() })
                    } else {
                        ClaudeToastView(toast: toast, notchHeight: geometry.notchHeight,
                                        onOpen: { activity.focus(toast.session); activity.dismissToast() },
                                        onClose: { activity.dismissToast() })
                    }
                    collapsedContent
                }
                .transition(.opacity)
            } else {
                collapsedContent
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .clipShape(shape)
        .contentShape(shape)
        .foregroundStyle(.white)
        .animation(.spring(response: 0.42, dampingFraction: 0.9), value: expanded)
        .animation(.spring(response: 0.38, dampingFraction: 0.85), value: activity.toast?.id)
        // Hover only counts inside the visible shape, not the transparent part of the window while it shrinks.
        .onHover { hovering in
            // While a toast is showing, the cursor only holds off the automatic dismissal; the notch doesn't expand fully.
            if activity.toast != nil && !store.isExpanded {
                activity.setToastHover(hovering)
            } else {
                store.setHover(hovering)
            }
        }
    }

    // MARK: Collapsed: [Claude logo + status] [ notch ] [session ring | weekly ring]

    private var collapsedContent: some View {
        HStack(spacing: 0) {
            collapsedLeft
                .padding(.leading, 12)
                .frame(width: NotchGeometry.sideWidth, alignment: .leading)

            Spacer().frame(width: geometry.notchWidth)

            collapsedRight
                .padding(.trailing, 12)
                .frame(width: NotchGeometry.sideWidth, alignment: .trailing)
        }
        .frame(height: geometry.notchHeight)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: calendar.meeting?.id)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: reminders.near?.id)
        .animation(.spring(response: 0.4, dampingFraction: 0.85), value: activity.chipKey)
    }

    /// Left-side priority: Claude needs approval > near meeting > near reminder > Claude Code status > Claude logo.
    @ViewBuilder
    private var collapsedLeft: some View {
        if let chip = activity.chip, chip.isWaiting {
            ClaudeChip(chip: chip)
                .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .leading)))
        } else if let meeting = calendar.meeting {
            MeetingChip(meeting: meeting, hasReminder: reminders.near != nil)
                .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .leading)))
        } else if let reminder = reminders.near {
            ReminderChip(reminder: reminder)
                .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .leading)))
        } else if let chip = activity.chip {
            ClaudeChip(chip: chip)
                .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .leading)))
        } else {
            claudeStatus
                .transition(.opacity.combined(with: .scale(scale: 0.85, anchor: .leading)))
        }
    }

    private var claudeStatus: some View {
        HStack(spacing: 7) {
            MascotView(mood: mascotMood)
                .frame(width: 24, height: 24)
            HStack(spacing: 3) {
                StatusDot(color: link.color, pulsing: link == .live)
                    .id(link)
                Text(link.text)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(link.color)
            }
        }
    }

    private var collapsedRight: some View {
        HStack(spacing: 0) {
            CompactBar(percent: store.remote?.fiveHour?.percent,
                       loading: link == .connecting,
                       tint: Palette.session)
        }
    }

    // MARK: Expanded

    private var expandedContent: some View {
        TimelineView(.periodic(from: .now, by: 30)) { _ in
            VStack(spacing: 0) {
                header
                    .frame(height: geometry.notchHeight)

                VStack(spacing: 10) {
                    HStack(spacing: 10) {
                        GaugeCard(title: L10n.t("Sesi 5 jam", "5-hour session"), icon: "clock", tint: Palette.session,
                                  window: store.remote?.fiveHour,
                                  totalSeconds: 5 * 3_600,
                                  fallbackTokens: store.local.last5hTokens)
                        GaugeCard(title: L10n.t("Mingguan", "Weekly"), icon: "calendar", tint: Palette.weekly,
                                  window: store.remote?.weekly,
                                  totalSeconds: 7 * 86_400,
                                  fallbackTokens: store.local.last7dTokens)
                    }

                    NotchTabBar(tabs: tabs, selection: Binding(get: { activeTab }, set: { tab = $0 }))

                    switch activeTab {
                    case .events:
                        AgendaCard(meetings: (calendar.today + series.today).sorted { $0.start < $1.start }, denied: calendar.denied,
                                   meetingsNoAccess: !calendar.authorized,
                                   reminders: reminders.today, remindersDenied: !reminders.authorized, remindersNote: reminders.note,
                                   onRetryReminders: { reminders.requestAccess() },
                                   onComplete: { reminders.complete($0) })
                    case .prayer:
                        PrayerTimeView(store: prayer)
                    case .workflow:
                        WorkflowView(store: workflow, onOpenSettings: onOpenSettings)
                    }

                    footer
                        .padding(.horizontal, 6)
                }
                .padding(.horizontal, 16)
                .padding(.top, 4)
                .padding(.bottom, 12)
            }
        }
    }

    // The header sits in the notch-height area: left and right of the physical notch.
    private var header: some View {
        HStack(spacing: 0) {
            HStack(spacing: 5) {
                MascotView(mood: mascotMood)
                    .frame(width: 22, height: 22)
                Text("Claude")
                    .font(.system(size: 11, weight: .semibold))
            }
            Spacer(minLength: geometry.notchWidth)
            HStack(spacing: 8) {
                statusChip
                // The menu bar icon can be hidden (Bartender, or pushed behind the notch), so Settings is reachable from here too.
                // A plain window, not a menu: a menu popped up from this non-activating panel doesn't respond.
                Button(action: onOpenSettings) {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.6))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(L10n.t("Pengaturan", "Settings"))
            }
        }
        .padding(.horizontal, 24)
    }

    private var statusChip: some View {
        HStack(spacing: 4) {
            Circle().fill(link.color).frame(width: 5, height: 5)
            Text(link.text).font(.system(size: 9, weight: .semibold))
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2.5)
        .background(Capsule().fill(link.color.opacity(0.16)))
        .foregroundStyle(link.color)
    }

    private var footer: some View {
        HStack {
            if let e = store.remoteError {
                Text(e)
                    .foregroundStyle(.orange)
                    .lineLimit(1)
            } else if let t = store.lastUpdate {
                Text(L10n.t("Diperbarui ", "Updated ") + t.formatted(date: .omitted, time: .shortened))
                    .foregroundStyle(.white.opacity(0.4))
            } else {
                Text(L10n.t("Memuat...", "Loading...")).foregroundStyle(.white.opacity(0.4))
            }
            Spacer()
        }
        .font(.system(size: 9))
    }
}
