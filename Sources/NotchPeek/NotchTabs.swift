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

// MARK: - Shared card

/// Frame shared by the Prayer Time and Workflow tabs.
struct TabCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .frame(height: NotchGeometry.meetingCardHeight)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.07)))
    }
}
