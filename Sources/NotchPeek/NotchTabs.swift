import SwiftUI

// MARK: - Tabs

/// Tabs shown above the agenda area in the expanded notch.
enum NotchTab: CaseIterable, Identifiable {
    case events, workflow, status, prayer

    var id: Self { self }

    var title: String {
        switch self {
        case .events:   return "Agenda"
        case .status:   return "Status"
        case .prayer:   return L10n.t("Waktu Salat", "Prayer Time")
        case .workflow: return L10n.t("Workflow", "Workflow")
        }
    }

    var icon: String {
        switch self {
        case .events:   return "calendar.badge.clock"
        case .status:   return "waveform.path.ecg"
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

// MARK: - Shared card

/// Frame shared by the Prayer Time, Workflow and Status tabs.
struct TabCard<Content: View>: View {
    var background = AnyView(Color.white.opacity(0.07))
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: NotchGeometry.meetingCardHeight)
            .background(background.clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)))
    }
}

/// Empty state shared by the tabs: a tinted icon tile, a title and one line of explanation.
struct TabEmptyState: View {
    let symbol: String      // SF Symbol name
    let tint: Color
    let title: String
    let text: String

    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(tint.opacity(0.17)))
                .padding(.bottom, 4)
            Text(title).font(.system(size: 12, weight: .bold))
            Text(text)
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.55))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
