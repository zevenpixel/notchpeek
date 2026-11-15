import SwiftUI
import EventKit
import ServiceManagement

/// Settings window content, in tabs: General, Notifications, Series, Workflow, Prayer Time.
struct SettingsView: View {
    @ObservedObject var store: SettingsStore
    @ObservedObject var series: SeriesStore
    @ObservedObject var activity: ClaudeActivityStore
    @AppStorage(SettingsStore.prayerTabKey) private var prayerTabOn = true
    @AppStorage(SettingsStore.workflowTabKey) private var workflowTabOn = true
    var onTestNotice: (NoticeInfo) -> Void = { _ in }
    var onLanguageChange: () -> Void = {}
    var onOpenCalendarAccess: () -> Void = {}
    var onOpenRemindersAccess: () -> Void = {}

    @State private var language = L10n.setting
    @State private var launchAtLogin = SMAppService.mainApp.status == .enabled
    @State private var launchError: String?

    @State private var cityQuery = ""
    @State private var cityError: String?
    @State private var searching = false

    @State private var token = ""
    @State private var githubError: String?
    @State private var connecting = false

    @State private var showQuery = ""
    @State private var showResults: [ShowSearchResult] = []
    @State private var showError: String?
    @State private var searchingShows = false

    @State private var repoQuery = ""
    @State private var repoError: String?
    @State private var addingRepo = false

    var body: some View {
        VStack(spacing: 0) {
            TabView {
                generalTab.tabItem { Label(L10n.t("Umum", "General"), systemImage: "gearshape") }
                notificationsTab.tabItem { Label(L10n.t("Notifikasi", "Notifications"), systemImage: "bell") }
                seriesTab.tabItem { Label("Series & Anime", systemImage: "play.rectangle") }
                workflowTab.tabItem { Label("Workflow", systemImage: "arrow.triangle.branch") }
                prayerTab.tabItem { Label(L10n.t("Waktu Salat", "Prayer Time"), systemImage: "moon.stars") }
            }
            .padding(.top, 18)       // keeps the tab strip away from the title bar
            .padding(.horizontal, 12)

            Divider()
            HStack {
                Spacer()
                Button(L10n.t("Keluar dari NotchPeek", "Quit NotchPeek"), role: .destructive) { NSApp.terminate(nil) }
                    .controlSize(.small)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(width: 500, height: 470)
        .onAppear { cityQuery = store.place?.city ?? "" }
    }

    // MARK: Tabs

    private var generalTab: some View {
        Form {
            Section {
                Picker("Bahasa / Language", selection: $language) {
                    Text(L10n.t("Otomatis (ikuti sistem)", "Automatic (follow system)")).tag(AppLanguage.auto)
                    Text("English").tag(AppLanguage.en)
                    Text("Bahasa Indonesia").tag(AppLanguage.id)
                }
                .onChange(of: language) { new in
                    L10n.setting = new
                    onLanguageChange()
                }
            }
            Section {
                Toggle(L10n.t("Buka NotchPeek saat login", "Open NotchPeek at login"), isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { on in
                        do {
                            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                            launchError = nil
                        } catch {
                            launchError = error.localizedDescription
                            launchAtLogin = SMAppService.mainApp.status == .enabled
                        }
                    }
                if let launchError {
                    Text(launchError).font(.caption).foregroundStyle(.red)
                }
            }
            Section(L10n.t("Izin akses", "Access")) {
                PermissionRow(icon: "calendar", title: L10n.t("Kalender", "Calendar"),
                              detail: L10n.t("Untuk menampilkan meeting hari ini", "Shows today's meetings"),
                              entity: .event, action: onOpenCalendarAccess)
                PermissionRow(icon: "checklist", title: L10n.t("Pengingat", "Reminders"),
                              detail: L10n.t("Untuk menampilkan pengingat hari ini", "Shows today's reminders"),
                              entity: .reminder, action: onOpenRemindersAccess)
            }
        }
        .formStyle(.grouped)
        .padding(.top, 12)
    }

    private var notificationsTab: some View {
        Form {
            Section(L10n.t("Claude Code", "Claude Code")) {
                Toggle(L10n.t("Tampilkan notifikasi", "Show notifications"), isOn: Binding(
                    get: { activity.notificationsEnabled }, set: { activity.notificationsEnabled = $0 }))
                Toggle(L10n.t("Hanya task lebih dari 30 detik", "Only tasks longer than 30 seconds"), isOn: Binding(
                    get: { activity.onlyLongTasks }, set: { activity.onlyLongTasks = $0 }))
                Toggle(L10n.t("Sembunyikan jika terminal aktif", "Hide when the terminal is in front"), isOn: Binding(
                    get: { activity.suppressWhenTerminalFront }, set: { activity.suppressWhenTerminalFront = $0 }))
            }
            Section(L10n.t("Suara", "Sounds")) {
                ForEach(SoundCenter.Kind.allCases, id: \.self) { SoundRow(kind: $0) }
                Picker(L10n.t("Bunyi sebelum meeting", "Meeting sound lead"), selection: Binding(
                    get: { SoundCenter.meetingLeadMinutes }, set: { SoundCenter.meetingLeadMinutes = $0 })) {
                    ForEach(SoundCenter.meetingLeadChoices, id: \.self) { Text(L10n.t("\($0) menit", "\($0) min")).tag($0) }
                }
            }
            Section(L10n.t("Uji notifikasi", "Test notifications")) {
                HStack {
                    Button(L10n.t("Waktu salat", "Prayer time")) { onTestNotice(.prayerSample) }
                    Button(L10n.t("Workflow selesai", "Workflow finished")) { onTestNotice(.workflowSuccessSample) }
                    Button(L10n.t("Workflow gagal", "Workflow failed")) { onTestNotice(.workflowFailedSample) }
                }
            }
        }
        .formStyle(.grouped)
        .padding(.top, 12)
    }

    private var seriesTab: some View {
        Form {
            Section(L10n.t("Diikuti", "Following")) {
                if store.followedShows.isEmpty {
                    Text(L10n.t("Belum ada. Cari judul di bawah, episode barunya akan muncul di tab Acara & Pengingat.",
                                "Nothing yet. Search below and new episodes will show up in the Events & Reminders tab."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(store.followedShows) { show in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(show.title)
                            Text(nextEpisodeText(show)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(show.source.badge).font(.caption2).foregroundStyle(.secondary)
                        Button(role: .destructive) { store.unfollow(show) } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                    }
                }
            }
            Section(L10n.t("Cari judul", "Find a title")) {
                HStack {
                    TextField(L10n.t("Judul", "Title"), text: $showQuery, prompt: Text(L10n.t("mis. Severance, Frieren", "e.g. Severance, Frieren")))
                        .onSubmit(searchShows)
                    Button(L10n.t("Cari", "Search"), action: searchShows)
                        .disabled(searchingShows || showQuery.trimmingCharacters(in: .whitespaces).isEmpty)
                    if searchingShows { ProgressView().controlSize(.small) }
                }
                ForEach(showResults) { result in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(result.show.title)
                            Text([result.show.source.badge, result.detail].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if store.followedShows.contains(result.show) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                        } else {
                            Button(L10n.t("Ikuti", "Follow")) { store.follow(result.show) }
                        }
                    }
                }
                if let showError { Text(showError).font(.caption).foregroundStyle(.red) }
                Text(L10n.t("Data dari TVMaze (series) dan AniList (anime). Jam tayang mengikuti zona waktumu.",
                            "Data from TVMaze (series) and AniList (anime). Air times follow your time zone."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .padding(.top, 12)
    }

    private func nextEpisodeText(_ show: FollowedShow) -> String {
        guard let ep = series.next(for: show) else { return L10n.t("Belum ada jadwal episode baru", "No upcoming episode scheduled") }
        let f = DateFormatter()
        f.locale = L10n.locale
        f.dateFormat = "EEE d MMM, HH:mm"
        return "\(ep.label) · \(f.string(from: ep.air))"
    }

    private func searchShows() {
        let text = showQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        searchingShows = true
        showError = nil
        Task {
            defer { searchingShows = false }
            do {
                showResults = try await SeriesAPI.search(text)
                if showResults.isEmpty { showError = L10n.t("Judul tidak ditemukan.", "No titles found.") }
            } catch let failure as SeriesAPI.Failure {
                showError = failure.message
            } catch {
                showError = error.localizedDescription
            }
        }
    }

    private var prayerTab: some View {
        Form {
            Section {
                Toggle(L10n.t("Tampilkan tab di notch", "Show tab in the notch"), isOn: $prayerTabOn)
            }
            Section(L10n.t("Lokasi", "Location")) {
                HStack {
                    TextField(L10n.t("Kota", "City"), text: $cityQuery, prompt: Text(L10n.t("mis. Jakarta", "e.g. Jakarta")))
                        .onSubmit(search)
                    Button(L10n.t("Cari", "Search"), action: search)
                        .disabled(searching || cityQuery.trimmingCharacters(in: .whitespaces).isEmpty)
                    if searching { ProgressView().controlSize(.small) }
                }
                if let place = store.place {
                    VStack(alignment: .leading, spacing: 2) {
                        Label([place.city, place.country].filter { !$0.isEmpty }.joined(separator: ", "), systemImage: "location.fill")
                        Text(String(format: "%.4f, %.4f · %@", place.latitude, place.longitude, place.timeZone))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                } else {
                    Text(L10n.t("Belum ada lokasi. Tab Waktu Salat memakai Jakarta.",
                                "No location yet. The Prayer Time tab uses Jakarta."))
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let cityError { Text(cityError).font(.caption).foregroundStyle(.red) }
            }
        }
        .formStyle(.grouped)
        .padding(.top, 12)
    }

    private var workflowTab: some View {
        Form {
            Section {
                Toggle(L10n.t("Tampilkan tab di notch", "Show tab in the notch"), isOn: $workflowTabOn)
            }
            Section(L10n.t("Akun GitHub", "GitHub account")) {
                SecureField("Personal access token", text: $token, prompt: Text("github_pat_… / ghp_…"))
                    .onSubmit(connect)
                HStack {
                    Button(L10n.t("Simpan & uji", "Save & test"), action: connect)
                        .disabled(connecting || token.trimmingCharacters(in: .whitespaces).isEmpty)
                    if store.githubLogin != nil {
                        Button(L10n.t("Putuskan", "Disconnect"), role: .destructive) { store.disconnectGitHub() }
                    }
                    if connecting { ProgressView().controlSize(.small) }
                }
                if let login = store.githubLogin {
                    Label(L10n.t("Terhubung sebagai @\(login)", "Connected as @\(login)"), systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                }
                if let githubError { Text(githubError).font(.caption).foregroundStyle(.red) }
                Text(L10n.t("Token disimpan di Keychain, tidak pernah ditampilkan lagi. Butuh akses baca Actions (fine-grained: Actions › Read-only; classic: scope repo).",
                            "The token is stored in the Keychain and never shown again. It needs read access to Actions (fine-grained: Actions › Read-only; classic: repo scope)."))
                    .font(.caption).foregroundStyle(.secondary)
                Link(L10n.t("Buat token di GitHub", "Create a token on GitHub"),
                     destination: URL(string: "https://github.com/settings/personal-access-tokens/new")!)
                    .font(.caption)
            }
            if store.githubLogin != nil {
                Section(L10n.t("Repo dipantau", "Followed repos")) {
                    ForEach(store.repos, id: \.self) { repo in
                        HStack {
                            Label(repo, systemImage: "arrow.triangle.branch")
                            Spacer()
                            Button(role: .destructive) { store.removeRepo(repo) } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                        }
                    }
                    HStack {
                        TextField(L10n.t("Tambah repo", "Add repo"), text: $repoQuery, prompt: Text("owner/repo"))
                            .onSubmit(addRepo)
                        Button(L10n.t("Tambah", "Add"), action: addRepo)
                            .disabled(addingRepo || repoQuery.trimmingCharacters(in: .whitespaces).isEmpty)
                        if addingRepo { ProgressView().controlSize(.small) }
                    }
                    if let repoError { Text(repoError).font(.caption).foregroundStyle(.red) }
                    if store.repos.isEmpty {
                        Text(L10n.t("Tab Workflow hanya memantau repo di daftar ini.", "The Workflow tab only follows the repos in this list."))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        .formStyle(.grouped)
        .padding(.top, 12)
    }

    private func search() {
        guard !searching else { return }
        searching = true
        cityError = nil
        Task {
            cityError = await store.saveCity(cityQuery)
            if cityError == nil { cityQuery = store.place?.city ?? cityQuery }
            searching = false
        }
    }

    private func addRepo() {
        guard !addingRepo else { return }
        addingRepo = true
        repoError = nil
        Task {
            repoError = await store.addRepo(repoQuery)
            if repoError == nil { repoQuery = "" }
            addingRepo = false
        }
    }

    private func connect() {
        guard !connecting else { return }
        connecting = true
        githubError = nil
        Task {
            githubError = await store.connectGitHub(token: token)
            if githubError == nil { token = "" }
            connecting = false
        }
    }
}

/// One notification sound: on/off switch and sound choice (previewed when picked).
private struct SoundRow: View {
    let kind: SoundCenter.Kind
    @State private var enabled: Bool
    @State private var name: String

    init(kind: SoundCenter.Kind) {
        self.kind = kind
        _enabled = State(initialValue: SoundCenter.shared.isEnabled(kind))
        _name = State(initialValue: SoundCenter.shared.soundName(kind))
    }

    var body: some View {
        HStack {
            Toggle(kind.title, isOn: $enabled)
                .onChange(of: enabled) { on in SoundCenter.shared.setEnabled(kind, on) }
            Picker("", selection: $name) {
                ForEach(SoundCenter.choices, id: \.self) { Text($0).tag($0) }
            }
            .labelsHidden()
            .frame(width: 120)
            .onChange(of: name) { new in
                SoundCenter.shared.setSoundName(kind, new)
                SoundCenter.shared.play(kind, preview: true)
            }
        }
    }
}

/// One macOS permission: shows whether it is granted and offers the way to change it.
private struct PermissionRow: View {
    let icon: String
    let title: String
    let detail: String
    let entity: EKEntityType
    let action: () -> Void

    @State private var granted = false

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: icon).frame(width: 22).foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Label(granted ? L10n.t("Diizinkan", "Allowed") : L10n.t("Belum diizinkan", "Not allowed"),
                  systemImage: granted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(granted ? .green : .orange)
            Button(granted ? L10n.t("Kelola", "Manage") : L10n.t("Izinkan…", "Allow…"), action: action)
        }
        .onAppear(perform: refresh)
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
    }

    private func refresh() {
        let status = EKEventStore.authorizationStatus(for: entity)
        granted = status != .notDetermined && status != .denied && status != .restricted
    }
}
