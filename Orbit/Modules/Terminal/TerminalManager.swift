import AppKit
import Foundation
import Observation

enum TerminalLaunchMode: String, CaseIterable, Identifiable, Sendable {
    case embedded
    case ghostty
    case terminal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .embedded: "内嵌终端 (hc)"
        case .ghostty: "Ghostty"
        case .terminal: "macOS Terminal"
        }
    }
}

@MainActor @Observable
final class TerminalSession: Identifiable {
    enum Kind: Sendable {
        case kube
        case local
    }

    enum State: Equatable, Sendable {
        case connecting
        case online
        case disconnected
    }

    let id: String
    let address: String
    let title: String
    let source: String
    let detail: String
    let kind: Kind
    var state: State = .connecting
    var isClosing = false

    init(id: String, address: String, title: String, source: String, detail: String, kind: Kind) {
        self.id = id
        self.address = address
        self.title = title
        self.source = source
        self.detail = detail
        self.kind = kind
    }

    var badgeText: String { "\(source) · \(address)" }

    var fullTitle: String {
        state == .disconnected ? "已断开 · \(detail) · \(address)" : "\(detail) · \(address)"
    }
}

@MainActor @Observable
final class TerminalManager {
    static let shared = TerminalManager()

    private(set) var sessions: [TerminalSession] = []
    var selectedSessionID: String?
    var errorMessage: String?

    var hcPath: String? { KubeCLI.executablePath("hc") }
    var hasHC: Bool { hcPath != nil }

    var activeCount: Int {
        sessions.filter { $0.state != .disconnected }.count
    }

    var selectedSession: TerminalSession? {
        if let id = selectedSessionID, let match = sessions.first(where: { $0.id == id }) {
            return match
        }
        return sessions.first
    }

    func select(_ id: String?) {
        if let id, sessions.contains(where: { $0.id == id }) {
            selectedSessionID = id
        } else {
            selectedSessionID = sessions.first?.id
        }
    }

    /// Opens a Kubernetes container terminal. When `hc` is not installed, automatically falls back to an external terminal.
    func openKubeTerminal(target: KubeTarget, mode: TerminalLaunchMode) async throws {
        errorMessage = nil
        if mode == .ghostty {
            try await KubeCLI.openExternalTerminal(target: target, terminal: .ghostty)
            return
        }
        if mode == .terminal {
            try await KubeCLI.openExternalTerminal(target: target, terminal: .terminal)
            return
        }

        // Embedded mode requested: fall back to external terminal if hc is unavailable.
        guard let hc = hcPath else {
            try await KubeCLI.openExternalTerminal(target: target, terminal: ExternalTerminal.preferred)
            return
        }

        let key = "kube:\(UUID().uuidString.lowercased())"
        let (execArgs, _) = try KubeCLI.buildExecArgs(target: target)
        let kubectl = try KubeCLI.kubectlPath()
        let hcArgs = ["run", "--bg", "--json", "--rm", "--no-parent", "--label", "orbit=\(key)", kubectl] + execArgs
        let address = try await Self.startHC(hcPath: hc, args: hcArgs, cwd: nil)

        let session = TerminalSession(
            id: key,
            address: address,
            title: target.pod,
            source: target.context,
            detail: target.displayLabel,
            kind: .kube
        )
        sessions.append(session)
        selectedSessionID = session.id
        MainWindow.show(.terminal)
    }

    /// Opens a local shell terminal in `cwd` (defaults to user home). Falls back to external terminal if `hc` is unavailable.
    func openLocalTerminal(cwd: URL? = nil, preferredExternal: ExternalTerminal? = nil) async throws {
        errorMessage = nil
        let targetDir = cwd ?? FileManager.default.homeDirectoryForCurrentUser
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: targetDir.path, isDirectory: &isDir), isDir.boolValue else {
            throw KubeError("本机终端工作目录不可用：\(targetDir.path)")
        }

        guard let hc = hcPath else {
            try await KubeCLI.openExternalLocalTerminal(cwd: targetDir, terminal: preferredExternal ?? ExternalTerminal.preferred)
            return
        }

        let key = "local:\(UUID().uuidString.lowercased())"
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let hcArgs = ["run", "--bg", "--json", "--rm", "--no-parent", "--cwd", targetDir.path, "--label", "orbit=\(key)", shell, "-l"]
        let address = try await Self.startHC(hcPath: hc, args: hcArgs, cwd: targetDir.path)

        let folderName = targetDir.lastPathComponent.isEmpty ? "/" : targetDir.lastPathComponent
        let session = TerminalSession(
            id: key,
            address: address,
            title: folderName,
            source: "本机",
            detail: "本机 · \(targetDir.path)",
            kind: .local
        )
        sessions.append(session)
        selectedSessionID = session.id
    }

    func disconnect(_ session: TerminalSession) async {
        guard !session.isClosing else { return }
        session.isClosing = true
        let address = session.address
        let key = session.id
        if let hc = hcPath {
            do {
                try await Self.killHC(hcPath: hc, address: address, key: key)
            } catch {
                session.isClosing = false
                errorMessage = error.localizedDescription
                return
            }
        }
        sessions.removeAll { $0.id == key }
        if selectedSessionID == key {
            selectedSessionID = sessions.first?.id
        }
    }

    func refreshLiveness() async {
        guard let hc = hcPath else { return }
        let snapshot = sessions
        for session in snapshot where session.state != .disconnected {
            let alive = await Self.isSessionAlive(hcPath: hc, address: session.address, key: session.id)
            if !alive {
                session.state = .disconnected
            }
        }
    }

    func checkSessionAfterDetach(_ session: TerminalSession) {
        guard let hc = hcPath else {
            session.state = .disconnected
            return
        }
        let address = session.address
        let key = session.id
        Task {
            // Brief settle time in case hc is updating exit state after remote process exited.
            try? await Task.sleep(for: .milliseconds(150))
            let alive = await Self.isSessionAlive(hcPath: hc, address: address, key: key)
            if !alive {
                session.state = .disconnected
            }
        }
    }

    // MARK: - hc CLI helpers

    private nonisolated static func isValidAddress(_ address: String) -> Bool {
        address.hasPrefix("t") && address.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    private nonisolated static func startHC(hcPath: String, args: [String], cwd: String?) async throws -> String {
        try await Task.detached(priority: .userInitiated) {
            let res = try KubeCLI.runProcess(hcPath, args: args, cwd: cwd, timeout: 15)
            guard res.status == 0 else {
                let err = String(decoding: res.stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                throw KubeError(err.isEmpty ? "无法启动 hc 终端" : err)
            }
            guard let json = try JSONSerialization.jsonObject(with: res.stdout) as? [String: Any],
                  let address = json["address"] as? String, !address.isEmpty else {
                throw KubeError("hc 未返回终端地址")
            }
            return address
        }.value
    }

    nonisolated static func isSessionAlive(hcPath: String, address: String, key: String) async -> Bool {
        guard isValidAddress(address) else { return false }
        return await Task.detached(priority: .utility) {
            guard let res = try? KubeCLI.runProcess(hcPath, args: ["get", "--json", address], timeout: 5),
                  res.status == 0,
                  let json = try? JSONSerialization.jsonObject(with: res.stdout) as? [String: Any],
                  let labels = json["labels"] as? [String: Any],
                  labels["orbit"] as? String == key,
                  json["state"] as? String == "live" else {
                return false
            }
            return true
        }.value
    }

    private nonisolated static func killHC(hcPath: String, address: String, key: String) async throws {
        guard isValidAddress(address) else { return }
        guard await isSessionAlive(hcPath: hcPath, address: address, key: key) else { return }
        let status = try await Task.detached(priority: .userInitiated) {
            try KubeCLI.runProcess(hcPath, args: ["kill", address], timeout: 10).status
        }.value
        if status != 0, await isSessionAlive(hcPath: hcPath, address: address, key: key) {
            throw KubeError("无法关闭终端 \(address)")
        }
    }
}
