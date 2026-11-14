import SwiftUI

// MARK: - Tabs

/// Tabs shown above the agenda area in the expanded notch.
enum NotchTab: CaseIterable, Identifiable {
    case events, prayer, workflow

    var id: Self { self }

    var title: String {
        switch self {
        case .events:   return L10n.t("Acara & Pengingat", "Events & Reminders")
        case .prayer:   return L10n.t("Waktu Salat", "Prayer Time")
        case .workflow: return L10n.t("Workflow", "Workflow")
        }
    }

    var icon: String {
        switch self {
        case .events:   return "calendar.badge.clock"
        case .prayer:   return "moon.stars.fill"
        case .workflow: return "bolt.horizontal.circle.fill"
        }
    }
}

struct NotchTabBar: View {
    let tabs: [NotchTab]
    @Binding var selection: NotchTab
    static let height: CGFloat = 24

    var body: some View {
        HStack(spacing: 2) {
            ForEach(tabs) { tab in
                let selected = tab == selection
                Button {
                    selection = tab
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: tab.icon).font(.system(size: 9, weight: .semibold))
                        Text(tab.title).font(.system(size: 9.5, weight: .semibold)).lineLimit(1)
                    }
                    .foregroundStyle(.white.opacity(selected ? 1 : 0.5))
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.height - 4)
                    .background(Capsule().fill(Color.white.opacity(selected ? 0.16 : 0)))
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .frame(height: Self.height)
        .background(Capsule().fill(Color.white.opacity(0.07)))
        .animation(.easeInOut(duration: 0.15), value: selection)
    }
}

// MARK: - Mockups (static sample data, not wired to real data yet)

private struct MockBadge: View {
    var body: some View {
        Text(L10n.t("CONTOH", "MOCKUP"))
            .font(.system(size: 8, weight: .bold))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Capsule().fill(Color.white.opacity(0.1)))
            .foregroundStyle(.white.opacity(0.5))
    }
}

private struct MockCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: NotchGeometry.meetingCardHeight)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.07)))
    }
}

struct PrayerTimeMockView: View {
    private struct Prayer: Identifiable {
        let id: String
        let name: String
        let time: String
    }

    private let prayers = [
        Prayer(id: "subuh", name: L10n.t("Subuh", "Fajr"), time: "04:32"),
        Prayer(id: "dzuhur", name: L10n.t("Dzuhur", "Dhuhr"), time: "11:54"),
        Prayer(id: "ashar", name: L10n.t("Ashar", "Asr"), time: "15:16"),
        Prayer(id: "maghrib", name: "Maghrib", time: "17:58"),
        Prayer(id: "isya", name: L10n.t("Isya", "Isha"), time: "19:10"),
    ]
    private let nextIndex = 2
    @AppStorage(SettingsStore.cityKey) private var city = "Jakarta"
    /// Elapsed fraction between the previous prayer and the next one (13:52 between 11:54 and 15:16).
    private let elapsed = 0.58
    private let accent = Color(red: 0.35, green: 0.95, blue: 0.80)
    private let accent2 = Color(red: 0.45, green: 0.60, blue: 1.00)
    private let dot: CGFloat = 11

    private func fmt(_ t: String) -> String { L10n.t(t.replacingOccurrences(of: ":", with: "."), t) }

    private var gradient: LinearGradient {
        LinearGradient(colors: [accent, accent2], startPoint: .leading, endPoint: .trailing)
    }

    var body: some View {
        MockCard {
            VStack(alignment: .leading, spacing: 16) {
                header
                nextInfo
                timeline
                Spacer(minLength: 0)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 5) {
            Image(systemName: "location.fill").font(.system(size: 8))
            Text(city).font(.system(size: 9.5, weight: .bold))
            Text("· 3 Jumadil Awal 1448").font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.45))
            Spacer()
            MockBadge()
        }
        .foregroundStyle(.white.opacity(0.7))
    }

    private var nextInfo: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("Berikutnya", "Next up")).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.5))
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(prayers[nextIndex].name).font(.system(size: 26, weight: .bold))
                    Text(fmt(prayers[nextIndex].time)).font(.system(size: 15, weight: .light).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(L10n.t("tinggal", "in")).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.5))
                Text(L10n.t("1j 24m", "1h 24m"))
                    .font(.system(size: 22, weight: .bold).monospacedDigit())
                    .foregroundStyle(accent)
            }
        }
    }

    private var timeline: some View {
        let progress = (Double(nextIndex - 1) + elapsed) / Double(prayers.count - 1)
        return HStack(spacing: 0) {
            ForEach(Array(prayers.enumerated()), id: \.element.id) { i, p in
                let isNext = i == nextIndex
                let past = i < nextIndex
                VStack(spacing: 3) {
                    ZStack {
                        Circle().fill(Color.black)
                        if isNext {
                            Circle().fill(accent.opacity(0.25))
                            Circle().stroke(accent, lineWidth: 2)
                        } else if past {
                            Circle().fill(accent2.opacity(0.8))
                        } else {
                            Circle().stroke(Color.white.opacity(0.3), lineWidth: 1.5)
                        }
                    }
                    .frame(width: dot, height: dot)
                    Text(p.name).font(.system(size: 9.5, weight: .semibold))
                    Text(fmt(p.time)).font(.system(size: 10, weight: .medium).monospacedDigit())
                }
                .foregroundStyle(isNext ? accent : .white.opacity(past ? 0.4 : 0.85))
                .frame(maxWidth: .infinity)
            }
        }
        .background(alignment: .topLeading) {
            GeometryReader { g in
                let col = g.size.width / CGFloat(prayers.count)
                let w = g.size.width - col
                let y = dot / 2 - 1.5
                Capsule().fill(Color.white.opacity(0.12)).frame(width: w, height: 3).offset(x: col / 2, y: y)
                Capsule().fill(gradient).frame(width: w * progress, height: 3).offset(x: col / 2, y: y)
                Circle().fill(Color.white).frame(width: 5, height: 5)
                    .shadow(color: accent, radius: 3)
                    .offset(x: col / 2 + w * progress - 2.5, y: dot / 2 - 2.5)
            }
        }
    }
}

struct WorkflowMockView: View {
    private let amber = Color(red: 1.00, green: 0.80, blue: 0.25)
    private let amber2 = Color(red: 1.00, green: 0.55, blue: 0.20)
    private let stepCount = 5
    private let currentStep = 2          // 0-based: "Run tests"
    private let currentProgress = 0.5    // how far the current step is

    var body: some View {
        MockCard {
            VStack(alignment: .leading, spacing: 0) {
                header
                Spacer(minLength: 0)
                title
                Spacer().frame(height: 14)
                steps
                Spacer(minLength: 0)
            }
        }
    }

    private var header: some View {
        HStack(spacing: 5) {
            Image(systemName: "bolt.horizontal.circle.fill").font(.system(size: 9))
            Text("GitHub Actions").font(.system(size: 9.5, weight: .bold))
            Spacer()
            MockBadge()
        }
        .foregroundStyle(.white.opacity(0.7))
    }

    private var title: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text("CI · build").font(.system(size: 20, weight: .bold))
                Text("NotchPeek · main · #482")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.55))
                HStack(spacing: 4) {
                    Image(systemName: "arrow.triangle.branch").font(.system(size: 8.5))
                    Text("feat: add notch tabs").lineLimit(1)
                }
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.4))
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 5) {
                    Circle().fill(amber).frame(width: 6, height: 6)
                    Text(L10n.t("Berjalan", "Running")).font(.system(size: 9.5, weight: .semibold))
                }
                .foregroundStyle(amber)
                Text("1:12").font(.system(size: 24, weight: .bold).monospacedDigit())
            }
        }
    }

    private var steps: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                ForEach(0..<stepCount, id: \.self) { i in
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.1))
                            if i < currentStep {
                                Capsule().fill(amber)
                            } else if i == currentStep {
                                Capsule()
                                    .fill(LinearGradient(colors: [amber, amber2], startPoint: .leading, endPoint: .trailing))
                                    .frame(width: g.size.width * currentProgress)
                            }
                        }
                    }
                    .frame(height: 4)
                }
            }
            HStack {
                Text(L10n.t("Langkah 3/5 · Run tests", "Step 3/5 · Run tests"))
                Spacer()
                Text(L10n.t("± 2 mnt lagi", "~2 min left"))
            }
            .font(.system(size: 9.5))
            .foregroundStyle(.white.opacity(0.5))
        }
    }
}
