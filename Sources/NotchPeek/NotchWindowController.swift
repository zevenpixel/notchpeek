import AppKit
import SwiftUI
import Combine

struct NotchGeometry {
    let screen: NSScreen

    var hasNotch: Bool { screen.safeAreaInsets.top > 0 }
    var notchHeight: CGFloat { hasNotch ? screen.safeAreaInsets.top : 32 }
    var notchWidth: CGFloat {
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea {
            return screen.frame.width - l.width - r.width
        }
        return 190 // "virtual notch" for Macs without a notch
    }

    static let sideWidth: CGFloat = 86
    static let expandedSize = CGSize(width: 440, height: 288)
    static let meetingCardHeight: CGFloat = 170

    static func preferredScreen() -> NSScreen? {
        NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main
    }

    /// Toast window: as wide as the expanded view, as tall as the notch + toast content.
    func toastFrame(contentHeight: CGFloat) -> NSRect {
        let w = Self.expandedSize.width
        let h = notchHeight + contentHeight
        return NSRect(x: screen.frame.midX - w / 2, y: screen.frame.maxY - h, width: w, height: h)
    }

    func frame(expanded: Bool) -> NSRect {
        let w = expanded ? Self.expandedSize.width : notchWidth + Self.sideWidth * 2
        let h = expanded ? notchHeight + Self.expandedSize.height : notchHeight
        return NSRect(x: screen.frame.midX - w / 2, y: screen.frame.maxY - h, width: w, height: h)
    }
}

@MainActor
final class NotchWindowController {
    private let store: UsageStore
    private let calendar: CalendarStore
    private let reminders: ReminderStore
    private let activity: ClaudeActivityStore
    private let panel: NSPanel
    private var cancellables = Set<AnyCancellable>()
    private var geometry: NotchGeometry
    private(set) var isVisible = true
    /// Called when the "Turn notch off" button is pressed.
    var onTurnOff: (() -> Void)?

    init(store: UsageStore, calendar: CalendarStore, reminders: ReminderStore, activity: ClaudeActivityStore) {
        self.store = store
        self.calendar = calendar
        self.reminders = reminders
        self.activity = activity
        let screen = NotchGeometry.preferredScreen() ?? NSScreen.screens[0]
        geometry = NotchGeometry(screen: screen)

        panel = NSPanel(contentRect: geometry.frame(expanded: false),
                        styleMask: [.borderless, .nonactivatingPanel],
                        backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.isMovable = false

        let host = NSHostingView(rootView: NotchView(store: store, calendar: calendar, reminders: reminders, activity: activity, geometry: geometry, onTurnOff: { [weak self] in self?.onTurnOff?() }))
        panel.contentView = host

        // Window size: expanded > toast > collapsed.
        Publishers.CombineLatest(store.$isExpanded.removeDuplicates(), activity.$toast.removeDuplicates())
            .receive(on: DispatchQueue.main)
            .sink { [weak self] expanded, toast in self?.applyFrame(expanded: expanded, toast: toast) }
            .store(in: &cancellables)

        panel.orderFrontRegardless()
    }

    /// Shows or hides the notch. When hidden, only the menu bar icon remains.
    func setVisible(_ visible: Bool) {
        isVisible = visible
        if visible {
            panel.orderFrontRegardless()
        } else {
            store.isExpanded = false
            panel.orderOut(nil)
        }
    }

    private func applyFrame(expanded: Bool, toast: ClaudeToast?) {
        let frame: NSRect
        if expanded {
            frame = geometry.frame(expanded: true)
        } else if let toast {
            frame = geometry.toastFrame(contentHeight: toast.contentHeight)
        } else {
            frame = geometry.frame(expanded: false)
        }
        panel.setFrame(frame, display: true)
    }

    /// Called when a monitor is plugged in/unplugged or the resolution changes.
    func screenParametersChanged() {
        guard let screen = NotchGeometry.preferredScreen() else { return }
        geometry = NotchGeometry(screen: screen)
        panel.contentView = NSHostingView(rootView: NotchView(store: store, calendar: calendar, reminders: reminders, activity: activity, geometry: geometry, onTurnOff: { [weak self] in self?.onTurnOff?() }))
        applyFrame(expanded: store.isExpanded, toast: activity.toast)
        if isVisible { panel.orderFrontRegardless() }
    }
}
