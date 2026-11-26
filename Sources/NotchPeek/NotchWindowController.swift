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
    // 288 + tab bar (24) + VStack spacing (10)
    static let expandedSize = CGSize(width: 440, height: 322)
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
    private let prayer: PrayerStore
    private let workflow: WorkflowStore
    private let kuma: KumaStore
    private let series: SeriesStore
    private let panel: NSPanel
    private var cancellables = Set<AnyCancellable>()
    private var shrinkTask: Task<Void, Never>?
    private var pointerTimer: Timer?
    private var pointerInside = false
    private var geometry: NotchGeometry
    private(set) var isVisible = true
    /// Called when the gear button is pressed (opens the Settings window).
    var onOpenSettings: (() -> Void)?

    init(store: UsageStore, calendar: CalendarStore, reminders: ReminderStore, activity: ClaudeActivityStore,
         prayer: PrayerStore, workflow: WorkflowStore, kuma: KumaStore, series: SeriesStore) {
        self.store = store
        self.calendar = calendar
        self.reminders = reminders
        self.activity = activity
        self.prayer = prayer
        self.workflow = workflow
        self.kuma = kuma
        self.series = series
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

        let host = NSHostingView(rootView: NotchView(store: store, calendar: calendar, reminders: reminders, activity: activity, prayer: prayer, workflow: workflow, kuma: kuma, series: series, geometry: geometry, onOpenSettings: { [weak self] in self?.onOpenSettings?() }))
        panel.contentView = host

        // Window size: expanded > toast > collapsed.
        // No `receive(on:)` hop: @Published emits in willSet, so the window grows synchronously *before* SwiftUI
        // renders the new state. A hop makes the resize land mid-animation and the layers animate from the center.
        Publishers.CombineLatest(store.$isExpanded.removeDuplicates(), activity.$toast.removeDuplicates())
            .sink { [weak self] expanded, toast in
                self?.activity.setNotchExpanded(expanded)
                self?.applyFrame(expanded: expanded, toast: toast)
            }
            .store(in: &cancellables)

        store.isPointerInside = { [weak self] in self?.pointerIsOverNotch() ?? false }

        // Hover is detected by polling the pointer position, not only by SwiftUI's onHover: onHover is delayed or lost
        // for seconds on a non-active panel whose window is resized. Polling is cheap and reacts within ~40 ms.
        let timer = Timer(timeInterval: 0.04, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.pollPointer() }
        }
        RunLoop.main.add(timer, forMode: .common)
        pointerTimer = timer

        panel.orderFrontRegardless()
    }

    /// The visible notch area right now (not the window, which can be larger while it shrinks).
    private func notchRect() -> NSRect {
        if store.isExpanded { return geometry.frame(expanded: true) }
        if let toast = activity.toast { return geometry.toastFrame(contentHeight: toast.contentHeight) }
        return geometry.frame(expanded: false)
    }

    private func pointerIsOverNotch() -> Bool {
        notchRect().insetBy(dx: -2, dy: -2).contains(NSEvent.mouseLocation)
    }

    private func pollPointer() {
        guard isVisible else { pointerInside = false; return }
        let inside = pointerIsOverNotch()
        guard inside != pointerInside else { return }
        pointerInside = inside
        // Same routing as the view's onHover: while only a toast shows, hover just holds off its dismissal.
        if activity.toast != nil && !store.isExpanded {
            activity.setToastHover(inside)
        } else {
            store.setHover(inside)
        }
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
        shrinkTask?.cancel()
        let current = panel.frame
        if frame.width >= current.width && frame.height >= current.height {
            // Growing: the window opens at once; the SwiftUI shape animates inside it.
            panel.setFrame(frame, display: true)
        } else {
            // Shrinking: wait for the SwiftUI collapse animation to finish, otherwise the notch would be cut off.
            shrinkTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 450_000_000)
                if !Task.isCancelled { self?.panel.setFrame(frame, display: true) }
            }
        }
    }

    /// Called when a monitor is plugged in/unplugged or the resolution changes.
    func screenParametersChanged() {
        guard let screen = NotchGeometry.preferredScreen() else { return }
        geometry = NotchGeometry(screen: screen)
        panel.contentView = NSHostingView(rootView: NotchView(store: store, calendar: calendar, reminders: reminders, activity: activity, prayer: prayer, workflow: workflow, kuma: kuma, series: series, geometry: geometry, onOpenSettings: { [weak self] in self?.onOpenSettings?() }))
        applyFrame(expanded: store.isExpanded, toast: activity.toast)
        if isVisible { panel.orderFrontRegardless() }
    }
}
