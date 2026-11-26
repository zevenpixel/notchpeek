import Foundation

/// Keeps `ssh -L port:localhost:port target` running while the app runs, so a Kuma bound to the
/// server's localhost is reachable. Authentication is whatever the user's ssh already does (key,
/// agent, ~/.ssh/config): `BatchMode` means no password is ever asked for or stored.
@MainActor
final class SSHTunnel: ObservableObject {
    enum State: Equatable { case off, connecting, connected, failed(String) }

    @Published private(set) var state: State = .off
    var onConnected: (() -> Void)?

    private var loop: Task<Void, Never>?
    private var process: Process?

    /// Accepts "host", "user@host" or a ~/.ssh/config alias. A leading "-" would be read as an option.
    nonisolated static func isValid(target: String) -> Bool {
        !target.hasPrefix("-") && target.range(of: #"^[A-Za-z0-9._@:\[\]%-]+$"#, options: .regularExpression) != nil
    }

    /// (Re)starts the tunnel. An empty target or no port turns it off.
    func configure(target: String, port: Int?) {
        loop?.cancel()
        process?.terminate()
        process = nil
        state = .off
        guard Self.isValid(target: target), let port else { return }

        state = .connecting
        loop = Task { [weak self] in
            var delay: UInt64 = 5
            while !Task.isCancelled {
                guard let result = await self?.run(target: target, port: port), !Task.isCancelled else { return }
                // The reason stays on screen while retrying.
                self?.state = .failed(result.reason)
                if result.wasUp { delay = 5 }
                try? await Task.sleep(nanoseconds: delay * 1_000_000_000)
                delay = min(delay * 2, 60)
            }
        }
    }

    /// Runs ssh until it exits.
    private func run(target: String, port: Int) async -> (reason: String, wasUp: Bool) {
        // The shell stops ssh when it is told to, or when the app is gone (even if force-killed).
        let watchdog = """
        "$@" </dev/null & s=$!
        trap 'kill $s $t 2>/dev/null' EXIT
        trap 'exit 0' TERM INT HUP
        while kill -0 $s 2>/dev/null && kill -0 $0 2>/dev/null; do sleep 1 >/dev/null 2>&1 & t=$!; wait $t; done
        """
        let options = [
            "BatchMode=yes", "StrictHostKeyChecking=yes", "ExitOnForwardFailure=yes",
            "ConnectTimeout=10", "ServerAliveInterval=30", "ServerAliveCountMax=3",
            "ControlMaster=no", "ControlPath=none",
            // ssh -N prints nothing on success; this runs once logged in and the port is forwarded.
            "PermitLocalCommand=yes", "LocalCommand=echo notchpeek-up",
        ]
        let ssh = Process()
        ssh.executableURL = URL(fileURLWithPath: "/bin/sh")
        ssh.arguments = ["-c", watchdog, "\(ProcessInfo.processInfo.processIdentifier)",
                         "/usr/bin/ssh", "-N", "-T", "-a", "-x"]
            + options.flatMap { ["-o", $0] }
            + ["-L", "\(port):localhost:\(port)", "--", target]

        // One pipe for both outputs, drained as it comes so ssh never blocks on a full buffer.
        let pipe = Pipe()
        ssh.standardOutput = pipe
        ssh.standardError = pipe
        let output = AsyncStream<Data> { stream in
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    stream.finish()
                } else {
                    stream.yield(data)
                }
            }
        }
        do { try ssh.run() } catch {
            pipe.fileHandleForReading.readabilityHandler = nil
            return (error.localizedDescription, false)
        }
        process = ssh

        var wasUp = false
        var lines: [String] = []
        for await data in output {
            guard !Task.isCancelled else { break }
            for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init) {
                if line == "notchpeek-up" {
                    wasUp = true
                    state = .connected
                    onConnected?()
                } else {
                    lines = Array((lines + [line]).suffix(8))
                }
            }
        }
        return (Self.reason(lines, port: port), wasUp)
    }

    /// The useful line of ssh's error output, without the "user@host:" prefix.
    private static func reason(_ lines: [String], port: Int) -> String {
        if lines.contains(where: { $0.contains("Address already in use") }) {
            return L10n.t("Port \(port) sudah dipakai", "Port \(port) is already in use")
        }
        guard var line = lines.last else { return L10n.t("Koneksi terputus", "Connection lost") }
        if line.hasPrefix("ssh: ") { line.removeFirst(5) }
        if let colon = line.range(of: ": "), line[..<colon.lowerBound].contains("@") { line = String(line[colon.upperBound...]) }
        return line.trimmingCharacters(in: CharacterSet(charactersIn: ". "))
    }
}
