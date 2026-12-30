import AppKit
import SwiftUI

struct TerminalPage: View {
    private var manager: TerminalManager { .shared }
    @State private var isOpeningLocal = false

    var body: some View {
        HStack(spacing: 0) {
            sessionsRail
                .frame(width: 224)
            Rectangle().fill(Palette.hairline).frame(width: 1)
            workspacePane
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.page)
        .onAppear {
            Task { await manager.refreshLiveness() }
        }
    }

    // MARK: - Sessions Rail

    private var sessionsRail: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text("终端会话")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.inkSecondary)
                Text("\(manager.sessions.count)")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Palette.inkSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Palette.raised))
                Spacer(minLength: 0)
                IconButton(symbol: "plus", help: "新建本机终端（用户主目录）") {
                    openLocal(chooseFolder: false)
                }
                .disabled(isOpeningLocal)
                IconButton(symbol: "folder", help: "选择目录打开终端") {
                    openLocal(chooseFolder: true)
                }
                .disabled(isOpeningLocal)
            }
            .padding(.horizontal, 12)
            .padding(.top, 26)
            .padding(.bottom, 10)

            if !manager.hasHC {
                VStack(alignment: .leading, spacing: 8) {
                    Label("外置终端模式", systemImage: "arrow.up.forward.app")
                        .font(.orbitCaption.weight(.semibold))
                        .foregroundStyle(Palette.ink)
                    Text("未检测到 hc，点击新建本机终端或 Pod 终端将直接通过 \(ExternalTerminal.preferred.title) 打开。")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.inkSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(12)
                .background(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).fill(Palette.surface))
                .overlay(RoundedRectangle(cornerRadius: Radius.row, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))
                .padding(.horizontal, 10)
                .padding(.bottom, 10)
            }

            if let error = manager.errorMessage {
                HStack(alignment: .top, spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.brand)
                    Text(error)
                        .font(.system(size: 11))
                        .foregroundStyle(Palette.ink)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                    Button { manager.errorMessage = nil } label: {
                        Image(systemName: "xmark").font(.system(size: 10))
                    }
                    .buttonStyle(.plain)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: Radius.row).fill(Palette.brand.opacity(0.12)))
                .padding(.horizontal, 10)
                .padding(.bottom, 8)
            }

            ScrollView {
                LazyVStack(spacing: 3) {
                    ForEach(manager.sessions) { session in
                        SessionRow(
                            session: session,
                            isSelected: manager.selectedSession?.id == session.id,
                            onSelect: { manager.select(session.id) },
                            onClose: { Task { await manager.disconnect(session) } }
                        )
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.automatic)

            Spacer(minLength: 0)

            Divider()
            HStack(spacing: 6) {
                Circle()
                    .fill(manager.hasHC ? Palette.deepGreen : Palette.inkSecondary.opacity(0.5))
                    .frame(width: 6, height: 6)
                Text(manager.hasHC ? "hc 会话托管已就绪" : "hc 未安装 · 外置终端降级")
                    .font(.system(size: 11))
                    .foregroundStyle(Palette.inkSecondary)
                Spacer(minLength: 0)
            }
            .padding(12)
        }
        .background(Palette.sidebar)
    }

    // MARK: - Terminal Workspace

    private var workspacePane: some View {
        VStack(spacing: 0) {
            if manager.hasHC, let active = manager.selectedSession {
                HStack(spacing: 10) {
                    Circle()
                        .fill(statusColor(active.state))
                        .frame(width: 7, height: 7)
                    Text(verbatim: active.fullTitle)
                        .font(.orbitCaption.weight(.medium))
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer(minLength: 0)
                    Button {
                        Task { await manager.disconnect(active) }
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "xmark")
                                .font(.system(size: 10.5, weight: .semibold))
                            Text("关闭会话")
                        }
                        .font(.orbitCaption.weight(.medium))
                        .foregroundStyle(Palette.inkSecondary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.smallControl))
                        .overlay(
                            RoundedRectangle(cornerRadius: Radius.smallControl)
                                .strokeBorder(Palette.hairline, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(active.isClosing)
                }
                .padding(.horizontal, 16)
                .padding(.top, 20)
                .padding(.bottom, 10)
                .background(Palette.page)
                .overlay(alignment: .bottom) { Divider() }

                TerminalPaneHost(
                    sessions: manager.sessions,
                    selectedSessionID: active.id
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                emptyState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "terminal")
                .font(.system(size: 32, weight: .light))
                .foregroundStyle(Palette.inkSecondary)
                .frame(width: 64, height: 64)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Palette.surface))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Palette.hairline, lineWidth: 1))

            VStack(spacing: 4) {
                Text(manager.hasHC ? "暂无活跃终端会话" : "外置终端模式")
                    .font(.orbitSection)
                    .foregroundStyle(Palette.ink)
                Text(manager.hasHC
                     ? "可新建本机 Shell，或在 Kubernetes 页面点击 Pod 终端图标直接连接容器。"
                     : "当前环境未安装 hc，将直接通过 Ghostty 或 macOS Terminal 启动会话。")
                    .font(.orbitCaption)
                    .foregroundStyle(Palette.inkSecondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 360)
            }

            HStack(spacing: 10) {
                Button {
                    openLocal(chooseFolder: false)
                } label: {
                    Label("新建本机终端", systemImage: "terminal")
                }
                .buttonStyle(PillButtonStyle(prominent: true))
                .disabled(isOpeningLocal)

                Button {
                    openLocal(chooseFolder: true)
                } label: {
                    Label("选择目录…", systemImage: "folder")
                }
                .buttonStyle(PillButtonStyle(prominent: false))
                .disabled(isOpeningLocal)

                Button {
                    MainWindow.show(.kubernetes)
                } label: {
                    Label("Kubernetes", systemImage: "shippingbox")
                }
                .buttonStyle(PillButtonStyle(prominent: false))
            }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func openLocal(chooseFolder: Bool) {
        var chosenURL: URL?
        if chooseFolder {
            let panel = NSOpenPanel()
            panel.title = "选择终端启动目录"
            panel.canChooseFiles = false
            panel.canChooseDirectories = true
            panel.allowsMultipleSelection = false
            guard panel.runModal() == .OK, let url = panel.url else { return }
            chosenURL = url
        }
        isOpeningLocal = true
        Task {
            defer { isOpeningLocal = false }
            do {
                try await manager.openLocalTerminal(cwd: chosenURL)
            } catch {
                manager.errorMessage = "无法打开本机终端：\(error.localizedDescription)"
            }
        }
    }

    private func statusColor(_ state: TerminalSession.State) -> Color {
        switch state {
        case .online: Palette.deepGreen
        case .connecting: Palette.brand
        case .disconnected: Palette.inkSecondary
        }
    }
}

private struct SessionRow: View {
    let session: TerminalSession
    let isSelected: Bool
    let onSelect: () -> Void
    let onClose: () -> Void

    @State private var hovering = false

    var body: some View {
        Button(action: onSelect) {
            HStack(spacing: 8) {
                Image(systemName: session.kind == .kube ? "terminal" : "desktopcomputer")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(isSelected ? Palette.ink : Palette.inkSecondary)
                    .frame(width: 18)

                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: session.title)
                        .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                        .foregroundStyle(session.state == .disconnected ? Palette.inkSecondary : Palette.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: 5) {
                        Circle()
                            .fill(dotColor)
                            .frame(width: 5, height: 5)
                        Text(verbatim: session.badgeText)
                            .font(.system(size: 10.5, design: .monospaced))
                            .foregroundStyle(Palette.inkSecondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                Spacer(minLength: 0)

                if hovering || isSelected {
                    Button(action: onClose) {
                        Image(systemName: "xmark")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Palette.inkSecondary)
                            .frame(width: 18, height: 18)
                    }
                    .buttonStyle(.plain)
                    .disabled(session.isClosing)
                    .help("关闭终端")
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                        .fill(Palette.surface)
                        .overlay(
                            RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                                .strokeBorder(Palette.hairline, lineWidth: 1)
                        )
                } else if hovering {
                    RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                        .fill(Palette.ink.opacity(0.04))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(session.fullTitle)
        .onHover { hovering = $0 }
    }

    private var dotColor: Color {
        switch session.state {
        case .online: Palette.deepGreen
        case .connecting: Palette.brand
        case .disconnected: Palette.inkSecondary.opacity(0.5)
        }
    }
}
