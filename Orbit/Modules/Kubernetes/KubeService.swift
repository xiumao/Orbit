import AppKit
import Foundation

struct KubeTarget: Equatable, Hashable, Sendable {
    let context: String
    let namespace: String
    let pod: String
    var container: String = ""

    func baseArgs() throws -> [String] {
        try KubeCLI.validateArg("context", context)
        try KubeCLI.validateArg("namespace", namespace)
        try KubeCLI.validateArg("pod", pod)
        if pod.contains("/") || pod.contains(":") {
            throw KubeError("无效的 Pod 名称")
        }
        if !container.isEmpty {
            try KubeCLI.validateArg("container", container)
        }
        return ["--context", context, "--namespace", namespace]
    }

    var containerArgs: [String] {
        container.isEmpty ? [] : ["-c", container]
    }

    var displayLabel: String {
        [context, namespace, pod, container].filter { !$0.isEmpty }.joined(separator: " / ")
    }
}

struct KubePod: Identifiable, Equatable, Sendable {
    var id: String { "\(namespace)/\(name)" }
    let name: String
    let namespace: String
    let status: String
    let restarts: Int
    let createdRaw: String
    let createdAt: Date?
    let node: String
    let ready: Int
    let total: Int
    let containers: [String]

    var displayStatus: String {
        status == "Running" && ready < total ? "NotReady" : status
    }

    var isAbnormal: Bool {
        displayStatus != "Running" && displayStatus != "Succeeded"
    }

    func ageText(now: Date = Date()) -> String {
        guard let createdAt else { return "—" }
        let seconds = max(0, Int(now.timeIntervalSince(createdAt)))
        if seconds < 60 { return "\(seconds)s" }
        if seconds < 3600 { return "\(seconds / 60)m" }
        if seconds < 86400 { return "\(seconds / 3600)h" }
        return "\(seconds / 86400)d"
    }

    static func parsePods(from data: Data) throws -> [KubePod] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw KubeError("无法解析 kubectl 返回的 JSON")
        }
        let items = root["items"] as? [[String: Any]] ?? []
        let formatter = ISO8601DateFormatter()
        let fracFormatter = ISO8601DateFormatter()
        fracFormatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        return items.compactMap { pod in
            let meta = pod["metadata"] as? [String: Any] ?? [:]
            guard let name = meta["name"] as? String else { return nil }
            let namespace = meta["namespace"] as? String ?? ""
            let createdRaw = meta["creationTimestamp"] as? String ?? ""
            let createdAt = formatter.date(from: createdRaw) ?? fracFormatter.date(from: createdRaw)

            let spec = pod["spec"] as? [String: Any] ?? [:]
            let node = spec["nodeName"] as? String ?? ""
            let specContainers = spec["containers"] as? [[String: Any]] ?? []
            let initSpecContainers = spec["initContainers"] as? [[String: Any]] ?? []
            let ephemeralContainers = spec["ephemeralContainers"] as? [[String: Any]] ?? []
            let containers = (specContainers + initSpecContainers + ephemeralContainers)
                .compactMap { $0["name"] as? String }

            let statusObj = pod["status"] as? [String: Any] ?? [:]
            let regularStatuses = statusObj["containerStatuses"] as? [[String: Any]] ?? []
            let initStatuses = statusObj["initContainerStatuses"] as? [[String: Any]] ?? []
            let restarts = (regularStatuses + initStatuses)
                .reduce(0) { $0 + ($1["restartCount"] as? Int ?? 0) }
            let ready = regularStatuses.filter { ($0["ready"] as? Bool) == true }.count

            return KubePod(
                name: name,
                namespace: namespace,
                status: Self.computeStatus(meta: meta, status: statusObj),
                restarts: restarts,
                createdRaw: createdRaw,
                createdAt: createdAt,
                node: node,
                ready: ready,
                total: specContainers.count,
                containers: containers
            )
        }
    }

    private static func computeStatus(meta: [String: Any], status: [String: Any]) -> String {
        if meta["deletionTimestamp"] != nil, !(meta["deletionTimestamp"] is NSNull) {
            return "Terminating"
        }
        for (key, prefix) in [("initContainerStatuses", "Init:"), ("containerStatuses", "")] {
            let list = status[key] as? [[String: Any]] ?? []
            for item in list {
                let state = item["state"] as? [String: Any] ?? [:]
                if let waiting = state["waiting"] as? [String: Any],
                   let reason = waiting["reason"] as? String, !reason.isEmpty {
                    return "\(prefix)\(reason)"
                }
                if let terminated = state["terminated"] as? [String: Any],
                   let exitCode = terminated["exitCode"] as? Int, exitCode != 0 {
                    let reason = (terminated["reason"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "Error"
                    return "\(prefix)\(reason)"
                }
            }
        }
        return status["phase"] as? String ?? "Unknown"
    }
}

struct KubeError: LocalizedError, Sendable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum ExternalTerminal: String, CaseIterable, Identifiable, Sendable {
    case ghostty
    case terminal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ghostty: "Ghostty"
        case .terminal: "macOS Terminal"
        }
    }

    static var isGhosttyInstalled: Bool {
        if NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.mitchellh.ghostty") != nil {
            return true
        }
        let fm = FileManager.default
        return fm.fileExists(atPath: "/Applications/Ghostty.app")
            || fm.fileExists(atPath: NSHomeDirectory() + "/Applications/Ghostty.app")
    }

    static var preferred: ExternalTerminal {
        isGhosttyInstalled ? .ghostty : .terminal
    }
}

enum KubeCLI {
    static let maxTransferBytes: Int64 = 100 * 1024 * 1024
    static let kubectlTimeout: TimeInterval = 90

    private static let ghosttyWindowLock = NSLock()
    private nonisolated(unsafe) static var preferredGhosttyWindowID: String = ""
    private static let seqLock = NSLock()
    private nonisolated(unsafe) static var scriptSeq: UInt64 = 0

    private static let ghosttyAppleScript = #"""
on run argv
    set launchCommand to item 1 of argv
    set tabTitle to item 2 of argv
    set preferredWindowID to item 3 of argv
    tell application "Ghostty"
        set surfaceConfig to new surface configuration
        set command of surfaceConfig to launchCommand
        set targetWindow to missing value
        repeat with candidate in windows
            if id of candidate is preferredWindowID then
                set targetWindow to contents of candidate
                exit repeat
            end if
        end repeat
        if targetWindow is missing value and (count of windows) > 0 then
            set targetWindow to front window
        end if
        if targetWindow is missing value then
            set targetWindow to new window with configuration surfaceConfig
            set targetTab to selected tab of targetWindow
        else
            set targetTab to new tab in targetWindow with configuration surfaceConfig
        end if
        set name override of targetTab to tabTitle
        set name override of focused terminal of targetTab to tabTitle
        select tab targetTab
        activate window targetWindow
        activate
        return id of targetWindow
    end tell
end run
"""#

    nonisolated static func validateArg(_ name: String, _ value: String) throws {
        if value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            || value.hasPrefix("-")
            || value.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }) {
            throw KubeError("无效的 \(name)")
        }
    }

    nonisolated static func validateContainerPath(_ path: String) throws {
        let forbidden: [Character] = ["\0", "\n", "\r", ":"]
        if !path.hasPrefix("/")
            || path.hasSuffix("/")
            || path.contains(where: { forbidden.contains($0) })
            || path.split(separator: "/").contains(where: { $0 == "." || $0 == ".." }) {
            throw KubeError("请输入容器内文件的绝对路径，例如 /tmp/report.txt")
        }
    }

    nonisolated static func enrichedPath() -> String {
        let existing = (ProcessInfo.processInfo.environment["PATH"] ?? "")
            .split(separator: ":")
            .map(String.init)
            .filter { !$0.isEmpty }
        var dirs = existing
        let home = NSHomeDirectory()
        let extras = [
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "\(home)/.local/bin",
            "\(home)/.cargo/bin",
        ]
        for dir in extras where !dirs.contains(dir) {
            dirs.append(dir)
        }
        return dirs.joined(separator: ":")
    }

    nonisolated static func executablePath(_ name: String) -> String? {
        let fm = FileManager.default
        for dir in enrichedPath().split(separator: ":").map(String.init) {
            let candidate = (dir as NSString).appendingPathComponent(name)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: candidate, isDirectory: &isDir), !isDir.boolValue,
               fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }
        return nil
    }

    nonisolated static func kubectlPath() throws -> String {
        guard let path = executablePath("kubectl") else {
            throw KubeError("PATH 中未找到 kubectl，请确认已安装 kubectl")
        }
        return path
    }

    nonisolated static func shellQuote(_ value: String) -> String {
        "'\(value.replacingOccurrences(of: "'", with: "'\\''"))'"
    }

    nonisolated static func runProcess(
        _ executable: String,
        args: [String],
        extraEnv: [String: String] = [:],
        cwd: String? = nil,
        timeout: TimeInterval = kubectlTimeout
    ) throws -> (status: Int32, stdout: Data, stderr: Data) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = enrichedPath()
        for (k, v) in extraEnv { env[k] = v }
        process.environment = env
        if let cwd { process.currentDirectoryURL = URL(fileURLWithPath: cwd) }

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = outPipe
        process.standardError = errPipe

        let done = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in done.signal() }

        do {
            try process.run()
        } catch {
            throw KubeError("无法运行 \(URL(fileURLWithPath: executable).lastPathComponent)：\(error.localizedDescription)")
        }

        // Read stdout and stderr concurrently to avoid pipe-buffer deadlocks on large JSON output.
        final class Box: @unchecked Sendable { var data = Data() }
        let outBox = Box()
        let errBox = Box()
        let group = DispatchGroup()
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            outBox.data = outPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            errBox.data = errPipe.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }

        let waitResult = done.wait(timeout: .now() + timeout)
        if waitResult == .timedOut {
            process.terminate()
            _ = done.wait(timeout: .now() + 2)
            throw KubeError("命令执行超时，请检查集群连接")
        }
        group.wait()
        return (process.terminationStatus, outBox.data, errBox.data)
    }

    nonisolated static func runKubectl(_ args: [String]) async throws -> Data {
        try await Task.detached(priority: .userInitiated) {
            let kubectl = try kubectlPath()
            let res = try runProcess(kubectl, args: args, timeout: kubectlTimeout)
            if res.status == 0 {
                return res.stdout
            }
            let errText = String(decoding: res.stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
            throw KubeError(errText.isEmpty ? "kubectl 退出状态：\(res.status)" : errText)
        }.value
    }

    nonisolated static func fetchContexts() async throws -> (contexts: [String], current: String?) {
        let data = try await runKubectl(["config", "view", "-o", "json"])
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw KubeError("无法解析 kubeconfig")
        }
        let items = root["contexts"] as? [[String: Any]] ?? []
        let names = items.compactMap { $0["name"] as? String }
        let current = root["current-context"] as? String
        return (names, current)
    }

    nonisolated static func fetchPods(context: String) async throws -> [KubePod] {
        try validateArg("context", context)
        let data = try await runKubectl([
            "--context", context,
            "get", "pods", "--all-namespaces", "-o", "json",
        ])
        return try KubePod.parsePods(from: data)
    }

    nonisolated static func fetchLogs(target: KubeTarget, previous: Bool) async throws -> String {
        var args = try target.baseArgs()
        args += [
            "logs", target.pod,
            "--tail=500",
            "--timestamps=true",
            "--limit-bytes=1048576",
        ]
        args += target.containerArgs
        if previous { args.append("--previous") }
        let data = try await runKubectl(args)
        return String(decoding: data, as: UTF8.self)
    }

    nonisolated static func buildExecArgs(target: KubeTarget) throws -> (args: [String], title: String) {
        var args = try target.baseArgs()
        args += ["exec", "-it", target.pod]
        args += target.containerArgs
        args += [
            "--", "sh", "-c",
            "if command -v bash >/dev/null 2>&1; then exec bash; else exec sh; fi",
        ]
        let title = target.container.isEmpty
            ? "\(target.namespace)/\(target.pod)"
            : "\(target.container) · \(target.namespace)/\(target.pod)"
        return (args, title)
    }

    nonisolated static func uploadFile(target: KubeTarget, remotePath: String, localURL: URL) async throws {
        try await transfer(target: target, remotePath: remotePath, localURL: localURL, upload: true)
    }

    nonisolated static func downloadFile(target: KubeTarget, remotePath: String, localURL: URL) async throws {
        try await transfer(target: target, remotePath: remotePath, localURL: localURL, upload: false)
    }

    private nonisolated static func transfer(
        target: KubeTarget,
        remotePath: String,
        localURL: URL,
        upload: Bool
    ) async throws {
        var args = try target.baseArgs()
        try validateContainerPath(remotePath)

        let fm = FileManager.default
        let tempDir = fm.temporaryDirectory.appendingPathComponent("orbit-k8s-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tempDir) }

        let staged = tempDir.appendingPathComponent("transfer")
        let remote = "\(target.pod):\(remotePath)"

        func checkRegularFileSize(_ url: URL) throws {
            let attrs = try fm.attributesOfItem(atPath: url.path)
            let type = attrs[.type] as? FileAttributeType
            let size = (attrs[.size] as? NSNumber)?.int64Value ?? -1
            if type != .typeRegular || size < 0 || size > maxTransferBytes {
                throw KubeError("仅支持不超过 100 MiB 的单个普通文件")
            }
        }

        if upload {
            try checkRegularFileSize(localURL)
            try fm.copyItem(at: localURL, to: staged)
            try checkRegularFileSize(staged)
            args += ["cp", staged.path, remote]
        } else {
            args += ["cp", remote, staged.path]
        }
        args += target.containerArgs
        _ = try await runKubectl(args)

        if !upload {
            try checkRegularFileSize(staged)
            if fm.fileExists(atPath: localURL.path) {
                try fm.removeItem(at: localURL)
            }
            try fm.copyItem(at: staged, to: localURL)
        }
    }

    nonisolated static func openExternalTerminal(target: KubeTarget, terminal: ExternalTerminal) async throws {
        let (execArgs, title) = try buildExecArgs(target: target)
        let kubectl = try kubectlPath()
        let command = ([kubectl] + execArgs).map(shellQuote).joined(separator: " ")
        try await launchExternalScript(command: command, title: title, terminal: terminal, waitOnError: true)
    }

    nonisolated static func openExternalLocalTerminal(cwd: URL, terminal: ExternalTerminal) async throws {
        let shell = ProcessInfo.processInfo.environment["SHELL"] ?? "/bin/zsh"
        let command = "cd -- \(shellQuote(cwd.path)) && exec \(shellQuote(shell)) -l"
        let title = cwd.lastPathComponent.isEmpty ? "/" : cwd.lastPathComponent
        try await launchExternalScript(command: command, title: title, terminal: terminal, waitOnError: false)
    }

    private nonisolated static func launchExternalScript(
        command: String,
        title: String,
        terminal: ExternalTerminal,
        waitOnError: Bool
    ) async throws {
        try await Task.detached(priority: .userInitiated) {
            let seq: UInt64 = seqLock.withLock {
                scriptSeq += 1
                return scriptSeq
            }

            let scriptURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("orbit-k8s-\(ProcessInfo.processInfo.processIdentifier)-\(seq).sh")

            var lines = [
                "#!/bin/sh",
                "/bin/rm -f -- \"$0\"",
                "printf '\\033]0;%s\\007' \(shellQuote(title))",
                "export PATH=\(shellQuote(enrichedPath()))",
            ]
            if let kubeconfig = ProcessInfo.processInfo.environment["KUBECONFIG"] {
                lines.append("export KUBECONFIG=\(shellQuote(kubeconfig))")
            } else {
                lines.append("unset KUBECONFIG")
            }
            if waitOnError {
                lines.append(command)
                lines.append("result=$?")
                lines.append("if [ \"$result\" -ne 0 ]; then printf '\\n连接结束（退出码 %s），按 Enter 关闭…' \"$result\"; read -r answer; fi")
                lines.append("exit \"$result\"")
            } else {
                lines.append(command)
            }

            let content = lines.joined(separator: "\n") + "\n"
            let fd = open(scriptURL.path, O_WRONLY | O_CREAT | O_EXCL, S_IRUSR | S_IWUSR)
            if fd < 0 {
                throw KubeError("无法创建临时启动脚本")
            }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            do {
                try handle.write(contentsOf: Data(content.utf8))
            } catch {
                try? FileManager.default.removeItem(at: scriptURL)
                throw KubeError("写入启动脚本失败：\(error.localizedDescription)")
            }

            let launchCmd = "/bin/sh \(shellQuote(scriptURL.path))"
            let res: (status: Int32, stdout: Data, stderr: Data)
            if terminal == .ghostty {
                let winID = ghosttyWindowLock.withLock { preferredGhosttyWindowID }
                res = try runProcess(
                    "/usr/bin/osascript",
                    args: ["-e", ghosttyAppleScript, "--", launchCmd, title, winID],
                    timeout: 15
                )
                if res.status == 0 {
                    let returnedID = String(decoding: res.stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !returnedID.isEmpty {
                        ghosttyWindowLock.withLock { preferredGhosttyWindowID = returnedID }
                    }
                }
            } else {
                let script = """
                on run argv
                    set launchCommand to item 1 of argv
                    tell application "Terminal"
                        activate
                        do script launchCommand
                    end tell
                end run
                """
                res = try runProcess("/usr/bin/osascript", args: ["-e", script, "--", launchCmd], timeout: 15)
            }

            if res.status != 0 {
                try? FileManager.default.removeItem(at: scriptURL)
                let detail = String(decoding: res.stderr, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                let hint = terminal == .ghostty
                    ? "请检查系统设置 → 隐私与安全性 → 自动化，允许 Orbit 控制 Ghostty，并确认 Ghostty 未禁用 macos-applescript。"
                    : "请确认已安装 Terminal，并允许 Orbit 控制 Terminal。"
                throw KubeError("无法打开 \(terminal.title)：\(detail)。\(hint)")
            }
        }.value
    }
}
