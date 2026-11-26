import SwiftUI

/// Workflow tab: the active GitHub Actions run, if any, above the last finished ones across the repos chosen in Settings.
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
                if store.run == nil, store.history.isEmpty, let error = store.error {
                    message("tray", error)
                } else {
                    runs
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

    // MARK: Runs

    private var runs: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if let run = store.run {
                active(run).padding(.top, 5)
                if let steps = store.steps {
                    stepBar(steps).padding(.top, 5)
                }
                historySection.padding(.top, 4)
            } else if store.history.isEmpty {
                emptyState
            } else {
                historySection.padding(.top, 7)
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

    private func active(_ run: WorkflowRun) -> some View {
        HStack(spacing: 6) {
            Text(run.name).font(.system(size: 14, weight: .bold)).lineLimit(1).layoutPriority(1)
            Text("\(run.shortRepo) · \(run.branch) · #\(run.number)")
                .font(.system(size: 9.5))
                .foregroundStyle(.white.opacity(0.5))
                .lineLimit(1)
                .help(run.title)
            Spacer(minLength: 4)
            HStack(spacing: 5) {
                Circle().fill(color(run)).frame(width: 6, height: 6)
                Text(statusText(run)).font(.system(size: 9.5, weight: .semibold))
            }
            .foregroundStyle(color(run))
            .fixedSize()
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let t = max(0, Int(ctx.date.timeIntervalSince(run.started)))
                Text(String(format: "%d:%02d", t / 60, t % 60))
                    .font(.system(size: 16, weight: .bold).monospacedDigit())
            }
            .fixedSize()
        }
    }

    // MARK: History

    private var historySection: some View {
        let compact = store.run != nil
        return VStack(alignment: .leading, spacing: compact ? 3 : 4) {
            Text(L10n.t("RIWAYAT", "HISTORY"))
                .font(.system(size: 8, weight: .heavy))
                .tracking(0.6)
                .foregroundStyle(.white.opacity(0.45))
            if store.history.isEmpty {
                Text(L10n.t("Belum ada riwayat", "No history yet"))
                    .font(.system(size: 10))
                    .foregroundStyle(.white.opacity(0.45))
                    .frame(maxWidth: .infinity)
                    .frame(height: 51)
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.14), style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
            } else {
                ForEach(store.history) { run in
                    historyRow(run, height: compact ? 24 : 28)
                }
            }
        }
    }

    private func historyRow(_ run: WorkflowRun, height: CGFloat) -> some View {
        let icon = run.outcome == .success ? "checkmark" : run.outcome == .failed ? "xmark" : "minus"
        return HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .heavy))
                .foregroundStyle(color(run))
                .frame(width: 17, height: 17)
                .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(color(run).opacity(0.17)))
                .help(statusText(run))
                .accessibilityLabel(statusText(run))
            Text(run.name).font(.system(size: 11, weight: .bold)).lineLimit(1).layoutPriority(1)
            Text("\(run.shortRepo) · \(run.branch) · #\(run.number)")
                .font(.system(size: 9.5))
                .foregroundStyle(.white.opacity(0.5))
                .lineLimit(1)
                .help(run.title)
            Spacer(minLength: 4)
            Text(runDurationText(run.duration)).font(.system(size: 11, weight: .bold).monospacedDigit()).fixedSize()
            Button { store.dismiss(run) } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(.white.opacity(0.8))
                    .frame(width: 16, height: 16)
                    .background(Circle().fill(Color.white.opacity(0.12)))
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .help(L10n.t("Hapus dari riwayat", "Remove from history"))
            .accessibilityLabel(L10n.t("Hapus dari riwayat", "Remove from history"))
        }
        .padding(.horizontal, 6)
        .frame(height: height)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.05)))
    }

    private var emptyState: some View {
        VStack(spacing: 4) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white.opacity(0.8))
                .frame(width: 36, height: 36)
                .background(RoundedRectangle(cornerRadius: 11, style: .continuous).fill(Color.white.opacity(0.08)))
                .padding(.bottom, 4)
            Text(L10n.t("Belum ada riwayat", "No history yet")).font(.system(size: 12, weight: .bold))
            Text(L10n.t("Run yang sudah selesai akan muncul di sini.", "Finished runs will show up here."))
                .font(.system(size: 10.5))
                .foregroundStyle(.white.opacity(0.55))
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func stepBar(_ steps: RunSteps) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                ForEach(Array(steps.steps.enumerated()), id: \.offset) { _, step in
                    Capsule()
                        .fill(fill(step))
                        .frame(height: 4)
                }
            }
            HStack(spacing: 6) {
                Text(stepLine(steps)).lineLimit(1)
                Spacer(minLength: 4)
                Text(steps.jobCount > 1 ? "\(steps.jobName) · \(L10n.t("\(steps.jobCount) job", "\(steps.jobCount) jobs"))" : steps.jobName)
                    .lineLimit(1)
            }
            .font(.system(size: 9))
            .foregroundStyle(.white.opacity(0.5))
        }
    }

    private func fill(_ step: RunSteps.Step) -> AnyShapeStyle {
        switch step.state {
        case .done:    return AnyShapeStyle(amber)
        case .failed:  return AnyShapeStyle(red)
        case .running: return AnyShapeStyle(LinearGradient(colors: [amber, amber2], startPoint: .leading, endPoint: .trailing))
        case .pending: return AnyShapeStyle(Color.white.opacity(0.1))
        }
    }

    private func stepLine(_ steps: RunSteps) -> String {
        let total = steps.steps.count
        guard let i = steps.currentIndex else { return L10n.t("\(total) langkah", "\(total) steps") }
        return "\(L10n.t("Langkah", "Step")) \(i + 1)/\(total) · \(steps.steps[i].name)"
    }
}
