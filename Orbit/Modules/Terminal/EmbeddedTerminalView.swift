import AppKit
import SwiftTerm
import SwiftUI

/// Hosts one `LocalProcessTerminalView` per live `hc` session so switching tabs is instant without
/// re-attaching. When the Orbit window closes, dismantling this view cleanly detaches the clients
/// while the underlying `hc` sessions keep running in the background.
struct TerminalPaneHost: NSViewRepresentable {
    let sessions: [TerminalSession]
    let selectedSessionID: String?

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let container = TerminalContainerView()
        container.wantsLayer = true
        container.layer?.backgroundColor = Coordinator.terminalBackground.cgColor
        return container
    }

    func updateNSView(_ container: NSView, context: Context) {
        context.coordinator.sync(
            in: container,
            sessions: sessions,
            selectedSessionID: selectedSessionID
        )
    }

    static func dismantleNSView(_ container: NSView, coordinator: Coordinator) {
        coordinator.teardownAll()
    }

    @MainActor
    final class Coordinator: NSObject, LocalProcessTerminalViewDelegate {
        static let terminalBackground = NSColor(srgbRed: 0x0C / 255.0, green: 0x0D / 255.0, blue: 0x0F / 255.0, alpha: 1)
        static let terminalForeground = NSColor(srgbRed: 0xD3 / 255.0, green: 0xD6 / 255.0, blue: 0xDB / 255.0, alpha: 1)
        static let terminalCursor = NSColor(srgbRed: 0xFF / 255.0, green: 0x73 / 255.0, blue: 0x38 / 255.0, alpha: 1)

        private var views: [String: LocalProcessTerminalView] = [:]
        private var sessionByView: [ObjectIdentifier: TerminalSession] = [:]
        private var lastFocusedID: String?
        private var isTearingDown = false

        func sync(in container: NSView, sessions: [TerminalSession], selectedSessionID: String?) {
            let validIDs = Set(sessions.map(\.id))

            // Remove terminal views whose sessions were closed.
            for (id, view) in views where !validIDs.contains(id) {
                detachView(view, id: id)
            }

            // Ensure the selected session has an attached terminal view.
            if let selectedID = selectedSessionID,
               let session = sessions.first(where: { $0.id == selectedID }),
               views[selectedID] == nil,
               let hcPath = TerminalManager.shared.hcPath {
                attach(session: session, hcPath: hcPath, in: container)
            }

            // Toggle visibility and focus the selected terminal.
            for (id, view) in views {
                view.isHidden = (id != selectedSessionID)
            }

            if let selectedID = selectedSessionID,
               let activeView = views[selectedID],
               lastFocusedID != selectedID {
                lastFocusedID = selectedID
                DispatchQueue.main.async {
                    activeView.window?.makeFirstResponder(activeView)
                }
            } else if selectedSessionID == nil {
                lastFocusedID = nil
            }
        }

        private func attach(session: TerminalSession, hcPath: String, in container: NSView) {
            let view = LocalProcessTerminalView(frame: container.bounds)
            view.translatesAutoresizingMaskIntoConstraints = false
            view.processDelegate = self
            view.font = NSFont(name: "Menlo", size: 13) ?? NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
            view.nativeForegroundColor = Self.terminalForeground
            view.nativeBackgroundColor = Self.terminalBackground
            view.caretColor = Self.terminalCursor

            container.addSubview(view)
            NSLayoutConstraint.activate([
                view.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 8),
                view.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -8),
                view.topAnchor.constraint(equalTo: container.topAnchor, constant: 6),
                view.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -6),
            ])

            views[session.id] = view
            sessionByView[ObjectIdentifier(view)] = session

            if session.state == .disconnected {
                view.feed(text: "\r\n终端已断开\r\n")
                return
            }

            var envDict = ProcessInfo.processInfo.environment
            envDict["TERM"] = "xterm-256color"
            envDict["COLORTERM"] = "truecolor"
            envDict["PATH"] = KubeCLI.enrichedPath()
            if envDict["LANG"] == nil {
                envDict["LANG"] = "en_US.UTF-8"
            }
            let environment = envDict.map { "\($0.key)=\($0.value)" }

            session.state = .connecting
            view.startProcess(
                executable: hcPath,
                args: ["attach", "--history", "1000", session.address],
                environment: environment,
                execName: nil
            )
            session.state = .online
        }

        private func detachView(_ view: LocalProcessTerminalView, id: String) {
            sessionByView.removeValue(forKey: ObjectIdentifier(view))
            views.removeValue(forKey: id)
            view.processDelegate = nil
            view.terminate()
            view.removeFromSuperview()
        }

        func teardownAll() {
            isTearingDown = true
            let snapshot = views
            views.removeAll()
            sessionByView.removeAll()
            for (_, view) in snapshot {
                view.processDelegate = nil
                view.terminate()
                view.removeFromSuperview()
            }
        }

        // MARK: - LocalProcessTerminalViewDelegate

        nonisolated func sizeChanged(source: LocalProcessTerminalView, newCols: Int, newRows: Int) {}
        nonisolated func setTerminalTitle(source: LocalProcessTerminalView, title: String) {}
        nonisolated func hostCurrentDirectoryUpdate(source: TerminalView, directory: String?) {}

        nonisolated func processTerminated(source: TerminalView, exitCode: Int32?) {
            Task { @MainActor [weak self] in
                guard let self, !self.isTearingDown,
                      let session = self.sessionByView[ObjectIdentifier(source)] else { return }
                if let tv = source as? LocalProcessTerminalView {
                    tv.feed(text: "\r\n终端已断开\r\n")
                }
                TerminalManager.shared.checkSessionAfterDetach(session)
            }
        }
    }
}

private final class TerminalContainerView: NSView {
    override var mouseDownCanMoveWindow: Bool { false }
}
