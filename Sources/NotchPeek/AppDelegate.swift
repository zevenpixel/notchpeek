import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let store = UsageStore()
    private let calendar = CalendarStore()
    private let reminders = ReminderStore()
    private let activity = ClaudeActivityStore()
    private var controller: NotchWindowController?
    private var statusItem: NSStatusItem?
    private var toggleItem: NSMenuItem?
    private var silentItem: NSMenuItem?
    private var alerts: AlertSoundScheduler?
    private let settings = SettingsStore()
    private lazy var prayer = PrayerStore(settings: settings)
    private lazy var workflow = WorkflowStore(settings: settings)
    private lazy var kuma = KumaStore(settings: settings)
    private lazy var series = SeriesStore(settings: settings)
    private var settingsWindow: NSWindow?

    /// An accessory app has no main menu, so ⌘V/⌘C/⌘X/⌘A never reach text fields (pasting a token failed).
    /// An Edit menu in NSApp.mainMenu restores those key equivalents.
    private func installEditMenu() {
        let edit = NSMenu(title: "Edit")
        edit.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redo = edit.addItem(withTitle: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(.separator())
        edit.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        edit.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        edit.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        edit.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        let editItem = NSMenuItem(title: "Edit", action: nil, keyEquivalent: "")
        editItem.submenu = edit
        let main = NSMenu()
        main.addItem(editItem)
        NSApp.mainMenu = main
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        installEditMenu()
        controller = NotchWindowController(store: store, calendar: calendar, reminders: reminders, activity: activity,
                                           prayer: prayer, workflow: workflow, kuma: kuma, series: series)
        store.start()
        calendar.onAccessResolved = { [weak self] in self?.reminders.requestAccess() }
        reminders.start()
        calendar.start()
        activity.start()
        prayer.onNotice = { [weak self] in self?.activity.postNotice($0) }
        workflow.onNotice = { [weak self] in self?.activity.postNotice($0) }
        kuma.onNotice = { [weak self] in self?.activity.postNotice($0) }
        prayer.start()
        workflow.start()
        kuma.start()
        series.start()
        alerts = AlertSoundScheduler(calendar: calendar, reminders: reminders)
        alerts?.start()
        setupStatusItem()

        controller?.onOpenSettings = { [weak self] in self?.openSettings() }

        NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.controller?.screenParametersChanged() }
        }
    }

    /// Launching the already-running app again (open NotchPeek.app, click in Finder) brings the notch back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        setNotchVisible(true)
        return true
    }

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "gauge.with.dots.needle.33percent",
                                     accessibilityDescription: "NotchPeek")
        item.menu = buildMenu()
        statusItem = item
    }

    /// The menu is rebuilt when the language changes.
    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        let refresh = NSMenuItem(title: L10n.t("Refresh sekarang", "Refresh now"), action: #selector(refreshNow), keyEquivalent: "r")
        refresh.target = self
        menu.addItem(refresh)

        let settingsItem = NSMenuItem(title: L10n.t("Pengaturan…", "Settings…"), action: #selector(openSettings), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        let calendarAccess = NSMenuItem(title: L10n.t("Izin Kalender…", "Calendar Access…"), action: #selector(openCalendarPrivacy), keyEquivalent: "")
        calendarAccess.target = self
        menu.addItem(calendarAccess)

        let reminderAccess = NSMenuItem(title: L10n.t("Izin Pengingat…", "Reminders Access…"), action: #selector(openRemindersPrivacy), keyEquivalent: "")
        reminderAccess.target = self
        menu.addItem(reminderAccess)

        let silent = NSMenuItem(title: L10n.t("Mode senyap", "Silent mode"), action: #selector(toggleSilent), keyEquivalent: "")
        silent.target = self
        silent.state = activity.silentMode ? .on : .off
        menu.addItem(silent)
        silentItem = silent
        menu.delegate = self   // the mode can also change from the notch or Settings

        let claudeItem = NSMenuItem(title: L10n.t("Notifikasi Claude Code", "Claude Code Notifications"), action: nil, keyEquivalent: "")
        let claudeMenu = NSMenu()
        let options: [(String, Int, Bool)] = [
            (L10n.t("Tampilkan notifikasi", "Show notifications"), 1, activity.notificationsEnabled),
            (L10n.t("Hanya task lebih dari 30 detik", "Only tasks longer than 30 seconds"), 2, activity.onlyLongTasks),
            (L10n.t("Sembunyikan jika terminal sedang aktif", "Hide when the terminal is in front"), 3, activity.suppressWhenTerminalFront),
        ]
        for (title, tag, on) in options {
            let item = NSMenuItem(title: title, action: #selector(toggleClaudeOption(_:)), keyEquivalent: "")
            item.target = self
            item.tag = tag
            item.state = on ? .on : .off
            claudeMenu.addItem(item)
        }
        claudeItem.submenu = claudeMenu
        menu.addItem(claudeItem)
        menu.addItem(makeSoundMenu())

        let testItem = NSMenuItem(title: L10n.t("Uji notifikasi", "Test notifications"), action: nil, keyEquivalent: "")
        let testMenu = NSMenu()
        let tests: [(String, Int)] = [
            (L10n.t("Waktu salat masuk", "Prayer time"), 1),
            (L10n.t("Workflow selesai", "Workflow finished"), 2),
            (L10n.t("Workflow gagal", "Workflow failed"), 3),
        ]
        for (title, tag) in tests {
            let item = NSMenuItem(title: title, action: #selector(testNotice(_:)), keyEquivalent: "")
            item.target = self
            item.tag = tag
            testMenu.addItem(item)
        }
        testItem.submenu = testMenu
        menu.addItem(testItem)

        let visible = controller?.isVisible ?? true
        let toggle = NSMenuItem(title: visible ? L10n.t("Matikan notch", "Turn notch off") : L10n.t("Nyalakan notch", "Turn notch on"),
                                action: #selector(toggleNotch), keyEquivalent: "n")
        toggle.target = self
        menu.addItem(toggle)
        toggleItem = toggle

        let langItem = NSMenuItem(title: "Bahasa / Language", action: nil, keyEquivalent: "")
        let langMenu = NSMenu()
        let langChoices: [(String, AppLanguage)] = [
            (L10n.t("Otomatis (ikuti sistem)", "Automatic (follow system)"), .auto),
            ("English", .en),
            ("Bahasa Indonesia", .id),
        ]
        for (title, lang) in langChoices {
            let item = NSMenuItem(title: title, action: #selector(pickLanguage(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = lang.rawValue
            item.state = L10n.setting == lang ? .on : .off
            langMenu.addItem(item)
        }
        langItem.submenu = langMenu
        menu.addItem(langItem)

        menu.addItem(.separator())
        menu.addItem(withTitle: L10n.t("Keluar", "Quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        return menu
    }

    @objc private func pickLanguage(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let lang = AppLanguage(rawValue: raw) else { return }
        L10n.setting = lang
        statusItem?.menu = buildMenu()
        store.objectWillChange.send()   // makes the notch view redraw in the new language
    }

    func menuWillOpen(_ menu: NSMenu) {
        silentItem?.state = activity.silentMode ? .on : .off
    }

    @objc private func toggleSilent() {
        activity.silentMode.toggle()
    }

    @objc private func toggleClaudeOption(_ sender: NSMenuItem) {
        let on = sender.state != .on
        switch sender.tag {
        case 1: activity.notificationsEnabled = on
        case 2: activity.onlyLongTasks = on
        case 3: activity.suppressWhenTerminalFront = on
        default: return
        }
        sender.state = on ? .on : .off
    }

    // MARK: Sounds

    private func makeSoundMenu() -> NSMenuItem {
        let root = NSMenuItem(title: L10n.t("Suara", "Sounds"), action: nil, keyEquivalent: "")
        let rootMenu = NSMenu()
        let center = SoundCenter.shared
        for kind in SoundCenter.Kind.allCases {
            let sub = NSMenuItem(title: kind.title, action: nil, keyEquivalent: "")
            let menu = NSMenu()

            let on = NSMenuItem(title: L10n.t("Aktif", "Enabled"), action: #selector(toggleSound(_:)), keyEquivalent: "")
            on.target = self
            on.representedObject = kind.rawValue
            on.state = center.isEnabled(kind) ? .on : .off
            menu.addItem(on)
            menu.addItem(.separator())

            for name in SoundCenter.choices {
                let item = NSMenuItem(title: name, action: #selector(pickSound(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = kind.rawValue
                item.state = name == center.soundName(kind) ? .on : .off
                menu.addItem(item)
            }

            if kind == .meeting {
                menu.addItem(.separator())
                let header = NSMenuItem(title: L10n.t("Berbunyi sebelum meeting mulai:", "Play before the meeting starts:"), action: nil, keyEquivalent: "")
                header.isEnabled = false
                menu.addItem(header)
                for minutes in SoundCenter.meetingLeadChoices {
                    let item = NSMenuItem(title: L10n.t("\(minutes) menit", "\(minutes) min"), action: #selector(pickMeetingLead(_:)), keyEquivalent: "")
                    item.target = self
                    item.tag = minutes
                    item.state = minutes == SoundCenter.meetingLeadMinutes ? .on : .off
                    menu.addItem(item)
                }
            }
            sub.submenu = menu
            rootMenu.addItem(sub)
        }
        root.submenu = rootMenu
        return root
    }

    @objc private func toggleSound(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let kind = SoundCenter.Kind(rawValue: raw) else { return }
        let on = sender.state != .on
        SoundCenter.shared.setEnabled(kind, on)
        sender.state = on ? .on : .off
    }

    @objc private func pickSound(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String, let kind = SoundCenter.Kind(rawValue: raw) else { return }
        SoundCenter.shared.setSoundName(kind, sender.title)
        sender.menu?.items.filter { $0.action == #selector(pickSound(_:)) }.forEach { $0.state = $0 == sender ? .on : .off }
        SoundCenter.shared.play(kind, preview: true)
    }

    @objc private func pickMeetingLead(_ sender: NSMenuItem) {
        SoundCenter.meetingLeadMinutes = sender.tag
        sender.menu?.items.filter { $0.action == #selector(pickMeetingLead(_:)) }.forEach { $0.state = $0 == sender ? .on : .off }
    }

    /// Shows a sample notification, to preview the toast and its sound.
    @objc private func testNotice(_ sender: NSMenuItem) {
        switch sender.tag {
        case 1: activity.postNotice(.prayerSample)
        case 2: activity.postNotice(.workflowSuccessSample)
        case 3: activity.postNotice(.workflowFailedSample)
        default: return
        }
    }

    /// A normal window: the notch panel is non-activating, so text fields can't take typing there.
    @objc private func openSettings() {
        if settingsWindow == nil {
            let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.title = L10n.t("Pengaturan NotchPeek", "NotchPeek Settings")
            window.isReleasedWhenClosed = false
            window.contentView = NSHostingView(rootView: SettingsView(
                store: settings,
                series: series,
                activity: activity,
                tunnel: kuma.tunnel,
                onTestNotice: { [weak self] in self?.activity.postNotice($0) },
                onLanguageChange: { [weak self] in
                    self?.statusItem?.menu = self?.buildMenu()
                    self?.store.objectWillChange.send()   // makes the notch view redraw in the new language
                },
                onOpenCalendarAccess: { [weak self] in self?.openCalendarPrivacy() },
                onOpenRemindersAccess: { [weak self] in self?.openRemindersPrivacy() }
            ))
            window.center()
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func toggleNotch() {
        setNotchVisible(!(controller?.isVisible ?? true))
    }

    private func setNotchVisible(_ visible: Bool) {
        controller?.setVisible(visible)
        toggleItem?.title = visible ? L10n.t("Matikan notch", "Turn notch off") : L10n.t("Nyalakan notch", "Turn notch on")
    }

    @objc private func refreshNow() {
        store.refresh(manual: true)
        calendar.refresh()
        reminders.refresh()
    }

    @objc private func openRemindersPrivacy() {
        reminders.requestAccess()   // if never asked, show the permission dialog first
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Reminders") {
            NSWorkspace.shared.open(url)
        }
    }

    @objc private func openCalendarPrivacy() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars") {
            NSWorkspace.shared.open(url)
        }
    }
}
