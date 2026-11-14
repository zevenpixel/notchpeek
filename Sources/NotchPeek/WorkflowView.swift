import SwiftUI

/// Workflow tab: the active GitHub Actions run (or the latest finished one) across the repos chosen in Settings.
struct WorkflowView: View {
    @ObservedObject var store: WorkflowStore
    var onOpenSettings: () -> Void = {}

    private let amber = Color(red: 1.00, green: 0.80, blue: 0.25)
    private let amber2 = Color(red: 1.00, green: 0.55, blue: 0.20)
    private let red = Color(red: 1.00, green: 0.35, blue: 0.40)
    private let green = ClaudePalette.done

    var body: some View {
        TabCard {
            switch store.phase {
            case .loading:
                message("arrow.triangle.2.circlepath", L10n.t("Memuat workflow…", "Loading workflows…"))
            case .needsToken:
                setup(L10n.t("Hubungkan akun GitHub di Pengaturan untuk memantau workflow.", "Connect your GitHub account in Settings to follow workflows."))
            case .needsRepos:
                setup(L10n.t("Tambahkan repo yang mau dipantau di Pengaturan.", "Add the repos you want to follow in Settings."))
            case .ready:
                if let run = store.run {
                    details(run)
                } else {
                    message("tray", store.error ?? L10n.t("Belum ada run di repo yang dipantau.", "No runs yet in the followed repos."))
                }
            }
        }
    }

    // MARK: Empty states

    private func message(_ icon: String, _ text: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: icon).font(.system(size: 18)).foregroundStyle(amber)
            Text(text)
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func setup(_ text: String) -> some View {
        VStack(spacing: 8) {
            message("bolt.horizontal.circle.fill", text)
            Button(action: onOpenSettings) {
                Text(L10n.t("Buka Pengaturan", "Open Settings"))
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(Color.black.opacity(0.85))
                    .padding(.horizontal, 11)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(amber))
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Run

    private func details(_ run: WorkflowRun) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            Spacer(minLength: 0)
            title(run)
            if let steps = store.steps {
                Spacer().frame(height: 14)
                stepBar(run, steps)
            }
            Spacer(minLength: 0)
        }
    }

    private var header: some View {
        HStack(spacing: 5) {
            Image(systemName: "bolt.horizontal.circle.fill").font(.system(size: 9))
            Text("GitHub Actions").font(.system(size: 9.5, weight: .bold))
            Text("· \(store.repoCount) repo").font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.45))
            Spacer()
            if let error = store.error {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(red).help(error)
            }
        }
        .foregroundStyle(.white.opacity(0.7))
    }

    private func color(_ run: WorkflowRun) -> Color {
        switch run.outcome {
        case .running: return amber
        case .success: return green
        case .failed:  return red
        case .other:   return .white.opacity(0.6)
        }
    }

    private func statusText(_ run: WorkflowRun) -> String {
        switch run.outcome {
        case .running: return run.status == "in_progress" ? L10n.t("Berjalan", "Running") : L10n.t("Antre", "Queued")
        case .success: return L10n.t("Berhasil", "Passed")
        case .failed:  return L10n.t("Gagal", "Failed")
        case .other:   return run.conclusion == "cancelled" ? L10n.t("Dibatalkan", "Cancelled") : L10n.t("Selesai", "Done")
        }
    }

    private func title(_ run: WorkflowRun) -> some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(run.name).font(.system(size: 20, weight: .bold)).lineLimit(1)
                Text("\(run.shortRepo) · \(run.branch) · #\(run.number)")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Image(systemName: "arrow.triangle.branch").font(.system(size: 8.5))
                    Text(run.title).lineLimit(1)
                }
                .font(.system(size: 10))
                .foregroundStyle(.white.opacity(0.4))
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                HStack(spacing: 5) {
                    Circle().fill(color(run)).frame(width: 6, height: 6)
                    Text(statusText(run)).font(.system(size: 9.5, weight: .semibold))
                }
                .foregroundStyle(color(run))
                if run.isActive {
                    TimelineView(.periodic(from: .now, by: 1)) { ctx in
                        let t = max(0, Int(ctx.date.timeIntervalSince(run.started)))
                        Text(String(format: "%d:%02d", t / 60, t % 60))
                            .font(.system(size: 24, weight: .bold).monospacedDigit())
                    }
                } else {
                    Text(runDurationText(run.duration)).font(.system(size: 24, weight: .bold).monospacedDigit())
                }
            }
        }
    }

    private func stepBar(_ run: WorkflowRun, _ steps: RunSteps) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 4) {
                ForEach(Array(steps.steps.enumerated()), id: \.offset) { _, step in
                    Capsule()
                        .fill(fill(step, running: run.isActive))
                        .frame(height: 4)
                }
            }
            HStack(spacing: 6) {
                Text(stepLine(run, steps)).lineLimit(1)
                Spacer(minLength: 4)
                Text(steps.jobCount > 1 ? "\(steps.jobName) · \(L10n.t("\(steps.jobCount) job", "\(steps.jobCount) jobs"))" : steps.jobName)
                    .lineLimit(1)
            }
            .font(.system(size: 9.5))
            .foregroundStyle(.white.opacity(0.5))
        }
    }

    private func fill(_ step: RunSteps.Step, running: Bool) -> AnyShapeStyle {
        switch step.state {
        case .done:    return AnyShapeStyle(running ? amber : green)
        case .failed:  return AnyShapeStyle(red)
        case .running: return AnyShapeStyle(LinearGradient(colors: [amber, amber2], startPoint: .leading, endPoint: .trailing))
        case .pending: return AnyShapeStyle(Color.white.opacity(0.1))
        }
    }

    private func stepLine(_ run: WorkflowRun, _ steps: RunSteps) -> String {
        let total = steps.steps.count
        guard run.outcome == .running || run.outcome == .failed, let i = steps.currentIndex else {
            return L10n.t("\(total) langkah", "\(total) steps")
        }
        let label = run.outcome == .failed ? L10n.t("Gagal di langkah", "Failed at step") : L10n.t("Langkah", "Step")
        return "\(label) \(i + 1)/\(total) · \(steps.steps[i].name)"
    }
}
