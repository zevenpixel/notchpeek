import SwiftUI

/// Prayer Time tab: next prayer with a countdown, and today's five prayers on a timeline.
struct PrayerTimeView: View {
    @ObservedObject var store: PrayerStore

    private let accent = PrayerBackground.gold
    private let accent2 = Color(red: 0.62, green: 0.50, blue: 0.22)
    private let dot: CGFloat = 11

    private var gradient: LinearGradient {
        LinearGradient(colors: [accent, accent2], startPoint: .leading, endPoint: .trailing)
    }

    private var cardBackground: some View {
        PrayerBackground(patternOpacity: 0.16)
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(accent.opacity(0.55), lineWidth: 1))
    }

    var body: some View {
        TabCard(background: AnyView(cardBackground)) {
            if let snap = store.snapshot {
                VStack(alignment: .leading, spacing: 16) {
                    header(snap)
                    nextInfo(snap)
                    timeline(snap)
                    Spacer(minLength: 0)
                }
            } else {
                VStack(spacing: 6) {
                    Image(systemName: store.failed ? "wifi.exclamationmark" : "moon.stars.fill")
                        .font(.system(size: 18))
                        .foregroundStyle(accent)
                    Text(store.failed
                         ? L10n.t("Jadwal salat tidak bisa dimuat. Cek koneksi internet.", "Couldn't load prayer times. Check your internet connection.")
                         : L10n.t("Memuat jadwal salat…", "Loading prayer times…"))
                        .font(.system(size: 10.5))
                        .foregroundStyle(.white.opacity(0.55))
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private func header(_ snap: PrayerSnapshot) -> some View {
        HStack(spacing: 5) {
            Image(systemName: "location.fill").font(.system(size: 8))
            Text(snap.city).font(.system(size: 9.5, weight: .bold))
            Text("· \(snap.hijri)").font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.45))
            Spacer()
        }
        .foregroundStyle(.white.opacity(0.7))
    }

    private func nextInfo(_ snap: PrayerSnapshot) -> some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.t("Berikutnya", "Next up")).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.5))
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(snap.next.prayer.title).font(.system(size: 26, weight: .bold))
                    Text(snap.next.text).font(.system(size: 15, weight: .light).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.7))
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(L10n.t("tinggal", "in")).font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.5))
                Text(shortDuration(snap.remaining))
                    .font(.system(size: 22, weight: .bold).monospacedDigit())
                    .foregroundStyle(accent)
            }
        }
    }

    private func timeline(_ snap: PrayerSnapshot) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(snap.slots.enumerated()), id: \.element.id) { i, slot in
                let isNext = i == snap.nextIndex
                let past = i < snap.nextIndex
                VStack(spacing: 3) {
                    ZStack {
                        Circle().fill(PrayerBackground.emerald)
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
                    Text(slot.prayer.title).font(.system(size: 9.5, weight: .semibold))
                    Text(slot.text).font(.system(size: 10, weight: .medium).monospacedDigit())
                }
                .foregroundStyle(isNext ? accent : .white.opacity(past ? 0.4 : 0.85))
                .frame(maxWidth: .infinity)
            }
        }
        .background(alignment: .topLeading) {
            GeometryReader { g in
                let col = g.size.width / CGFloat(snap.slots.count)
                let w = g.size.width - col
                let y = dot / 2 - 1.5
                Capsule().fill(Color.white.opacity(0.12)).frame(width: w, height: 3).offset(x: col / 2, y: y)
                Capsule().fill(gradient).frame(width: w * snap.progress, height: 3).offset(x: col / 2, y: y)
                Circle().fill(Color.white).frame(width: 5, height: 5)
                    .shadow(color: accent, radius: 3)
                    .offset(x: col / 2 + w * snap.progress - 2.5, y: dot / 2 - 2.5)
            }
        }
    }
}
