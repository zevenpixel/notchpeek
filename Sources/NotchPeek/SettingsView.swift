import SwiftUI

/// Settings window content: location (prayer times) and GitHub account (workflows).
struct SettingsView: View {
    @ObservedObject var store: SettingsStore
    @AppStorage(SettingsStore.prayerTabKey) private var prayerTabOn = true
    @AppStorage(SettingsStore.workflowTabKey) private var workflowTabOn = true
    var onTestNotice: (NoticeInfo) -> Void = { _ in }

    @State private var cityQuery = ""
    @State private var cityError: String?
    @State private var searching = false

    @State private var token = ""
    @State private var githubError: String?
    @State private var connecting = false

    @State private var repoQuery = ""
    @State private var repoError: String?
    @State private var addingRepo = false

    var body: some View {
        Form {
            Section {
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
            } header: {
                sectionHeader(L10n.t("Lokasi · Waktu Salat", "Location · Prayer Time"), isOn: $prayerTabOn)
            }

            Section {
                SecureField(L10n.t("Personal access token", "Personal access token"), text: $token, prompt: Text("github_pat_… / ghp_…"))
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

                if store.githubLogin != nil {
                    ForEach(store.repos, id: \.self) { repo in
                        HStack {
                            Label(repo, systemImage: "arrow.triangle.branch")
                            Spacer()
                            Button(role: .destructive) { store.removeRepo(repo) } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless)
                        }
                    }
                    HStack {
                        TextField(L10n.t("Repo untuk dipantau", "Repo to follow"), text: $repoQuery, prompt: Text("owner/repo"))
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
            } header: {
                sectionHeader(L10n.t("Akun GitHub · Workflow", "GitHub account · Workflow"), isOn: $workflowTabOn)
            }

            Section {
                HStack {
                    Button(L10n.t("Waktu salat", "Prayer time")) { onTestNotice(.prayerSample) }
                    Button(L10n.t("Workflow selesai", "Workflow finished")) { onTestNotice(.workflowSuccessSample) }
                    Button(L10n.t("Workflow gagal", "Workflow failed")) { onTestNotice(.workflowFailedSample) }
                }
                Text(L10n.t("Toast muncul di notch begitu kursor tidak berada di atas notch.",
                            "The toast appears at the notch once the pointer is not over it."))
                    .font(.caption).foregroundStyle(.secondary)
            } header: {
                Text(L10n.t("Uji notifikasi", "Test notifications"))
            }

            Section {
                Button(L10n.t("Keluar dari NotchPeek", "Quit NotchPeek"), role: .destructive) { NSApp.terminate(nil) }
            } header: {
                Text(L10n.t("Aplikasi", "App"))
            }
        }
        .formStyle(.grouped)
        .frame(width: 460)
        .fixedSize(horizontal: false, vertical: true)
        .onAppear { cityQuery = store.place?.city ?? "" }
    }

    /// Section title with a switch on the right that shows or hides the feature's tab in the expanded notch.
    private func sectionHeader(_ title: String, isOn: Binding<Bool>) -> some View {
        HStack {
            Text(title)
            Spacer()
            Toggle(L10n.t("Tampilkan tab", "Show tab"), isOn: isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
                .help(L10n.t("Tampilkan tab ini saat notch terbuka", "Show this tab when the notch expands"))
        }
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
