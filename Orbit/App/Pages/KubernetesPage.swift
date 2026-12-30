import AppKit
import SwiftUI

struct KubernetesPage: View {
    private var store: KubeStore { .shared }
    private var terminalManager: TerminalManager { .shared }

    private enum ActiveSheet: Identifiable {
        case logs(context: String, pod: KubePod)
        case exec(context: String, pod: KubePod)
        case upload(context: String, pod: KubePod)
        case download(context: String, pod: KubePod)

        var id: String {
            switch self {
            case .logs(let c, let p): "logs:\(c):\(p.id)"
            case .exec(let c, let p): "exec:\(c):\(p.id)"
            case .upload(let c, let p): "upload:\(c):\(p.id)"
            case .download(let c, let p): "download:\(c):\(p.id)"
            }
        }
    }

    @State private var activeSheet: ActiveSheet?
    @State private var busyPodID: String?
    @State private var selectedPodID: String?
    @FocusState private var searchFocused: Bool

    var body: some View {
        HStack(spacing: 0) {
            contextsRail
                .frame(width: 210)
            Rectangle().fill(Palette.hairline).frame(width: 1)
            mainContent
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Palette.page)
        .background {
            Button("") { openSelectedOrFirstPod() }
                .keyboardShortcut(.return, modifiers: .command)
                .opacity(0)
                .allowsHitTesting(false)
        }
        .onAppear { store.loadIfNeeded() }
        .sheet(item: $activeSheet) { sheet in
            switch sheet {
            case .logs(let context, let pod):
                KubeLogsSheet(context: context, pod: pod)
            case .exec(let context, let pod):
                KubeExecSheet(context: context, pod: pod) { target, mode in
                    Task { await launchTerminal(target: target, mode: mode) }
                }
            case .upload(let context, let pod):
                KubeTransferSheet(context: context, pod: pod, isUpload: true)
            case .download(let context, let pod):
                KubeTransferSheet(context: context, pod: pod, isUpload: false)
            }
        }
    }

    // MARK: - Contexts Rail

    private var contextsRail: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("集群上下文")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.inkSecondary)
                Spacer()
                Text("\(store.contexts.count)")
                    .font(.system(size: 11, weight: .semibold).monospacedDigit())
                    .foregroundStyle(Palette.inkSecondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(Palette.raised))
            }
            .padding(.horizontal, 14)
            .padding(.top, 28)
            .padding(.bottom, 10)

            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(store.contexts, id: \.self) { ctx in
                        let selected = ctx == store.selectedContext
                        Button {
                            store.switchContext(ctx)
                        } label: {
                            HStack(spacing: 8) {
                                Image(systemName: "server.rack")
                                    .font(.system(size: 12, weight: .medium))
                                    .frame(width: 16)
                                Text(verbatim: ctx)
                                    .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer(minLength: 0)
                            }
                            .foregroundStyle(selected ? Palette.ink : Palette.inkSecondary)
                            .padding(.horizontal, 10)
                            .frame(height: 32)
                            .background {
                                if selected {
                                    RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                                        .fill(Palette.surface)
                                        .overlay(
                                            RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                                                .strokeBorder(Palette.hairline, lineWidth: 1)
                                        )
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help(ctx)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 12)
            }
            .scrollIndicators(.automatic)

            Divider()
            Text("仅读取本机 kubeconfig，切换不会修改当前上下文。")
                .font(.system(size: 11))
                .foregroundStyle(Palette.inkSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
        }
        .background(Palette.sidebar)
    }

    // MARK: - Main Content

    private var mainContent: some View {
        VStack(spacing: 0) {
            headerBar
            filterBar
            if let error = store.errorMessage {
                errorBanner(error)
            }
            podTable
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var headerBar: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "shippingbox")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(Palette.ink)
                Text("Pods")
                    .font(.orbitSection)
                    .foregroundStyle(Palette.ink)
                Text(countLabel)
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Palette.inkSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Palette.surface))
            }

            if !store.isLoading, store.errorMessage == nil, !store.pods.isEmpty {
                let failures = store.abnormalCount
                Button {
                    if failures > 0 {
                        store.resetFilters(onlyAbnormal: !store.onlyAbnormal)
                    }
                } label: {
                    HStack(spacing: 5) {
                        Circle()
                            .fill(failures > 0 ? Palette.brand : Palette.deepGreen)
                            .frame(width: 6, height: 6)
                        Text(store.onlyAbnormal
                             ? "\(failures) 个异常 · 显示全部"
                             : (failures > 0 ? "\(failures) 个异常" : "状态正常"))
                            .font(.orbitCaption.weight(.medium))
                    }
                    .foregroundStyle(failures > 0 ? Palette.brand : Palette.inkSecondary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 4)
                    .background(
                        Capsule().fill(store.onlyAbnormal
                                       ? Palette.brand.opacity(0.14)
                                       : Palette.surface)
                    )
                    .overlay(
                        Capsule().strokeBorder(
                            failures > 0 ? Palette.brand.opacity(0.35) : Palette.hairline,
                            lineWidth: 1
                        )
                    )
                }
                .buttonStyle(.plain)
                .disabled(failures == 0)
            }

            Spacer(minLength: 0)

            if let updated = store.updatedAt {
                Text("更新于 \(updated.formatted(date: .omitted, time: .standard))")
                    .font(.orbitMicro.monospacedDigit())
                    .foregroundStyle(Palette.inkSecondary)
            }

            Button {
                store.refresh(readConfig: true)
            } label: {
                HStack(spacing: 5) {
                    if store.isLoading {
                        ProgressView().controlSize(.mini)
                    } else {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    Text("刷新")
                }
            }
            .buttonStyle(PillButtonStyle(prominent: false))
            .disabled(store.isLoading)
        }
        .padding(.horizontal, 20)
        .padding(.top, 22)
        .padding(.bottom, 12)
        .overlay(alignment: .bottom) { Divider() }
    }

    private var countLabel: String {
        if store.isLoading { return "加载中…" }
        if store.errorMessage != nil { return "加载失败" }
        return "\(store.filteredPods.count) / \(store.pods.count)"
    }

    private var filterBar: some View {
        @Bindable var bindableStore = store
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 12))
                        .foregroundStyle(Palette.inkSecondary)
                    TextField("搜索 Pod、命名空间、节点或状态", text: $bindableStore.searchText)
                        .textFieldStyle(.plain)
                        .font(.orbitBody)
                        .focused($searchFocused)
                        .onSubmit { openSelectedOrFirstPod() }
                    if !store.searchText.isEmpty {
                        Button { store.searchText = "" } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(Palette.inkSecondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.row, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: Radius.row, style: .continuous)
                        .strokeBorder(Palette.hairline, lineWidth: 1)
                )

                Picker("命名空间", selection: $bindableStore.selectedNamespace) {
                    Text("全部命名空间").tag("")
                    ForEach(store.namespaces, id: \.self) { ns in
                        Text(verbatim: ns).tag(ns)
                    }
                }
                .labelsHidden()
                .frame(width: 155)

                Picker("状态", selection: Binding(
                    get: { store.selectedStatus },
                    set: {
                        store.onlyAbnormal = false
                        store.selectedStatus = $0
                    }
                )) {
                    Text("全部状态").tag("")
                    ForEach(store.statuses, id: \.self) { st in
                        Text(verbatim: st).tag(st)
                    }
                }
                .labelsHidden()
                .frame(width: 125)

                if store.hasActiveFilters {
                    Button("清除筛选") {
                        store.resetFilters(onlyAbnormal: false)
                    }
                    .buttonStyle(.plain)
                    .font(.orbitCaption.weight(.medium))
                    .foregroundStyle(Palette.inkSecondary)
                    .padding(.horizontal, 8)
                    .frame(height: 28)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.smallControl))
                }
            }

            HStack(spacing: 6) {
                ForEach(KubeStore.quickFilters, id: \.self) { term in
                    let active = store.searchText == term
                    Chip(title: "# \(term)", isOn: active) {
                        store.searchText = active ? "" : term
                    }
                }
                Spacer(minLength: 0)
                if !store.filteredPods.isEmpty {
                    Text("双击行 · 搜索框 ↩ 或 ⌘↩ 打开终端")
                        .font(.orbitMicro)
                        .foregroundStyle(Palette.inkSecondary.opacity(0.8))
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(Palette.brand)
            Text(message)
                .font(.orbitCaption)
                .foregroundStyle(Palette.ink)
                .textSelection(.enabled)
            Spacer(minLength: 0)
            Button { store.errorMessage = nil } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Palette.inkSecondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(Palette.brand.opacity(0.10))
        .overlay(alignment: .bottom) { Rectangle().fill(Palette.brand.opacity(0.25)).frame(height: 1) }
    }

    private var podTable: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text("Pod 名称").frame(maxWidth: .infinity, alignment: .leading)
                Text("状态 / 就绪").frame(width: 148, alignment: .leading)
                Text("重启").frame(width: 48, alignment: .trailing)
                Text("存活").frame(width: 52, alignment: .trailing)
                Text("操作").frame(width: 128, alignment: .trailing)
            }
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Palette.inkSecondary)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .background(Palette.surface.opacity(0.6))
            .overlay(alignment: .bottom) { Divider() }

            if store.filteredPods.isEmpty {
                VStack(spacing: 10) {
                    if store.isLoading {
                        ProgressView().controlSize(.regular)
                        Text("正在读取集群数据…")
                            .font(.orbitBody)
                            .foregroundStyle(Palette.inkSecondary)
                    } else if store.errorMessage == nil {
                        Image(systemName: "shippingbox")
                            .font(.system(size: 28, weight: .light))
                            .foregroundStyle(Palette.inkSecondary.opacity(0.6))
                        Text(store.pods.isEmpty ? "此集群暂无 Pod" : "没有匹配的 Pod，请调整或清除筛选。")
                            .font(.orbitBody)
                            .foregroundStyle(Palette.inkSecondary)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                TimelineView(.periodic(from: .now, by: 30)) { timeline in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(store.filteredPods) { pod in
                                PodRowView(
                                    pod: pod,
                                    now: timeline.date,
                                    hasHC: terminalManager.hasHC,
                                    isSelected: selectedPodID == pod.id,
                                    isBusy: busyPodID == pod.id,
                                    onSelect: { selectedPodID = pod.id },
                                    onCopy: {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString(pod.name, forType: .string)
                                        Toast.show("已复制 Pod 名称", detail: pod.name)
                                    },
                                    onDirectExec: { openPodTerminal(pod) },
                                    onOpenExecSheet: {
                                        activeSheet = .exec(context: store.selectedContext, pod: pod)
                                    },
                                    onExecWith: { container, mode in
                                        let target = KubeTarget(
                                            context: store.selectedContext,
                                            namespace: pod.namespace,
                                            pod: pod.name,
                                            container: container
                                        )
                                        Task { await launchTerminal(target: target, mode: mode, podID: pod.id) }
                                    },
                                    onLogs: { activeSheet = .logs(context: store.selectedContext, pod: pod) },
                                    onUpload: { activeSheet = .upload(context: store.selectedContext, pod: pod) },
                                    onDownload: { activeSheet = .download(context: store.selectedContext, pod: pod) }
                                )
                                Divider().padding(.leading, 20)
                            }
                        }
                    }
                    .scrollIndicators(.automatic)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func openSelectedOrFirstPod() {
        guard activeSheet == nil else { return }
        let pod = store.filteredPods.first(where: { $0.id == selectedPodID }) ?? store.filteredPods.first
        guard let pod else { return }
        openPodTerminal(pod)
    }

    private func openPodTerminal(_ pod: KubePod) {
        selectedPodID = pod.id
        if NSEvent.modifierFlags.contains(.shift) {
            activeSheet = .exec(context: store.selectedContext, pod: pod)
            return
        }
        let target = KubeTarget(
            context: store.selectedContext,
            namespace: pod.namespace,
            pod: pod.name,
            container: pod.containers.first ?? ""
        )
        let mode: TerminalLaunchMode = terminalManager.hasHC
            ? .embedded
            : (ExternalTerminal.preferred == .ghostty ? .ghostty : .terminal)
        Task { await launchTerminal(target: target, mode: mode, podID: pod.id) }
    }

    private func launchTerminal(target: KubeTarget, mode: TerminalLaunchMode, podID: String? = nil) async {
        store.errorMessage = nil
        busyPodID = podID
        defer { busyPodID = nil }
        do {
            try await terminalManager.openKubeTerminal(target: target, mode: mode)
        } catch {
            store.errorMessage = "操作失败：\(error.localizedDescription)"
        }
    }
}

// MARK: - Pod Row

private struct PodRowView: View {
    let pod: KubePod
    let now: Date
    let hasHC: Bool
    let isSelected: Bool
    let isBusy: Bool
    let onSelect: () -> Void
    let onCopy: () -> Void
    let onDirectExec: () -> Void
    let onOpenExecSheet: () -> Void
    let onExecWith: (String, TerminalLaunchMode) -> Void
    let onLogs: () -> Void
    let onUpload: () -> Void
    let onDownload: () -> Void

    @State private var hovering = false

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(verbatim: pod.name)
                        .font(.orbitBodyEmphasized)
                        .foregroundStyle(Palette.ink)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Button(action: onCopy) {
                        Image(systemName: "doc.on.doc")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Palette.inkSecondary)
                    }
                    .buttonStyle(.plain)
                    .opacity(hovering ? 1 : 0.45)
                    .help("复制 Pod 名称")
                    Button(action: onDirectExec) {
                        Image(systemName: "terminal")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(hovering ? Palette.ink : Palette.inkSecondary)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 2)
                            .background(
                                RoundedRectangle(cornerRadius: Radius.keycap, style: .continuous)
                                    .fill(hovering ? Palette.raised : Color.clear)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(isBusy)
                    .opacity(hovering || isSelected ? 1 : 0.55)
                    .help(hasHC ? "快速打开内嵌终端（或双击整行）" : "快速在外置终端打开（或双击整行）")
                }
                Text(verbatim: [pod.namespace, pod.node].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.orbitMicro)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HStack(spacing: 6) {
                statusBadge
                Text("\(pod.ready)/\(pod.total)")
                    .font(.orbitMicro.monospacedDigit())
                    .foregroundStyle(Palette.inkSecondary)
            }
            .frame(width: 148, alignment: .leading)

            Text("\(pod.restarts)")
                .font(.orbitCaption.monospacedDigit().weight(pod.restarts > 0 ? .semibold : .regular))
                .foregroundStyle(pod.restarts > 0 ? Palette.brand : Palette.inkSecondary)
                .frame(width: 48, alignment: .trailing)

            Text(pod.ageText(now: now))
                .font(.orbitCaption.monospacedDigit())
                .foregroundStyle(Palette.inkSecondary)
                .frame(width: 52, alignment: .trailing)
                .help(pod.createdRaw)

            HStack(spacing: 2) {
                IconButton(
                    symbol: "terminal",
                    help: hasHC ? "打开内嵌终端（右键或 Shift+点击选择容器与终端）" : "在外置终端打开（右键或 Shift+点击选择容器与终端）",
                    action: onDirectExec
                )
                .disabled(isBusy)
                IconButton(symbol: "doc.text", help: "查看日志", action: onLogs)
                IconButton(symbol: "arrow.up.doc", help: "上传文件到容器", action: onUpload)
                IconButton(symbol: "arrow.down.doc", help: "从容器下载文件", action: onDownload)
            }
            .frame(width: 128, alignment: .trailing)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 9)
        .background(isSelected ? Palette.surface : (hovering ? Palette.surface.opacity(0.65) : Color.clear))
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture(count: 2) { onDirectExec() }
        .simultaneousGesture(TapGesture(count: 1).onEnded { onSelect() })
        .contextMenu {
            let defaultContainer = pod.containers.first ?? ""
            Button("打开终端", systemImage: "terminal") { onDirectExec() }
            Menu("选择终端方式", systemImage: "slider.horizontal.3") {
                if hasHC {
                    Button("内嵌终端 (hc)") { onExecWith(defaultContainer, .embedded) }
                }
                Button("Ghostty") { onExecWith(defaultContainer, .ghostty) }
                Button("macOS Terminal") { onExecWith(defaultContainer, .terminal) }
                if pod.containers.count > 1 {
                    Divider()
                    ForEach(pod.containers, id: \.self) { container in
                        Menu("容器：\(container)") {
                            if hasHC {
                                Button("内嵌终端 (hc)") { onExecWith(container, .embedded) }
                            }
                            Button("Ghostty") { onExecWith(container, .ghostty) }
                            Button("macOS Terminal") { onExecWith(container, .terminal) }
                        }
                    }
                }
                Divider()
                Button("选择容器与终端…") { onOpenExecSheet() }
            }
            Divider()
            Button("查看日志", systemImage: "doc.text") { onLogs() }
            Button("上传文件到容器", systemImage: "arrow.up.doc") { onUpload() }
            Button("从容器下载文件", systemImage: "arrow.down.doc") { onDownload() }
            Divider()
            Button("复制 Pod 名称", systemImage: "doc.on.doc") { onCopy() }
        }
    }

    private var statusBadge: some View {
        let status = pod.displayStatus
        let color: Color = switch status {
        case "Running", "Succeeded": Palette.deepGreen
        case "Pending", "NotReady", "Terminating", "ContainerCreating": Palette.brand
        default: .red
        }
        return Text(verbatim: status)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(color)
            .lineLimit(1)
            .padding(.horizontal, 7)
            .padding(.vertical, 2)
            .background(Capsule().fill(color.opacity(0.12)))
    }
}

// MARK: - Exec Options Sheet

private struct KubeExecSheet: View {
    let context: String
    let pod: KubePod
    let onLaunch: (KubeTarget, TerminalLaunchMode) -> Void

    @Environment(\.dismiss) private var dismiss
    @AppStorage("kube.terminalMode") private var savedModeRaw = TerminalLaunchMode.embedded.rawValue
    @State private var selectedContainer: String
    @State private var selectedMode: TerminalLaunchMode

    private var hasHC: Bool { TerminalManager.shared.hasHC }

    init(context: String, pod: KubePod, onLaunch: @escaping (KubeTarget, TerminalLaunchMode) -> Void) {
        self.context = context
        self.pod = pod
        self.onLaunch = onLaunch
        _selectedContainer = State(initialValue: pod.containers.first ?? "")
        let raw = UserDefaults.standard.string(forKey: "kube.terminalMode") ?? TerminalLaunchMode.embedded.rawValue
        let initial = TerminalLaunchMode(rawValue: raw) ?? .embedded
        if initial == .embedded && !TerminalManager.shared.hasHC {
            _selectedMode = State(initialValue: ExternalTerminal.preferred == .ghostty ? .ghostty : .terminal)
        } else {
            _selectedMode = State(initialValue: initial)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 4) {
                Text("打开容器终端")
                    .font(.orbitTitle)
                    .foregroundStyle(Palette.ink)
                Text(verbatim: "\(context) / \(pod.namespace) / \(pod.name)")
                    .font(.orbitCaption)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            VStack(alignment: .leading, spacing: 12) {
                if !pod.containers.isEmpty {
                    Picker("容器", selection: $selectedContainer) {
                        ForEach(pod.containers, id: \.self) { name in
                            Text(verbatim: name).tag(name)
                        }
                    }
                }

                Picker("终端", selection: $selectedMode) {
                    if hasHC {
                        Text(TerminalLaunchMode.embedded.title).tag(TerminalLaunchMode.embedded)
                    }
                    Text(TerminalLaunchMode.ghostty.title).tag(TerminalLaunchMode.ghostty)
                    Text(TerminalLaunchMode.terminal.title).tag(TerminalLaunchMode.terminal)
                }

                if !hasHC {
                    Text("未检测到 hc，已切换为外置终端模式。")
                        .font(.orbitMicro)
                        .foregroundStyle(Palette.inkSecondary)
                }
            }

            HStack {
                Spacer()
                Button("取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("打开终端") {
                    savedModeRaw = selectedMode.rawValue
                    let target = KubeTarget(
                        context: context,
                        namespace: pod.namespace,
                        pod: pod.name,
                        container: selectedContainer
                    )
                    dismiss()
                    onLaunch(target, selectedMode)
                }
                .buttonStyle(PillButtonStyle())
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(22)
        .frame(width: 420)
    }
}

// MARK: - Logs Sheet

private struct KubeLogsSheet: View {
    let context: String
    let pod: KubePod

    @Environment(\.dismiss) private var dismiss
    @State private var selectedContainer: String
    @State private var previous = false
    @State private var autoRefresh = false
    @State private var logs = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var requestID = 0
    @State private var autoTask: Task<Void, Never>?

    init(context: String, pod: KubePod) {
        self.context = context
        self.pod = pod
        _selectedContainer = State(initialValue: pod.containers.first ?? "")
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("容器日志")
                        .font(.orbitSection)
                        .foregroundStyle(Palette.ink)
                    Text(verbatim: "\(context) / \(pod.namespace) / \(pod.name)")
                        .font(.orbitMicro)
                        .foregroundStyle(Palette.inkSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer(minLength: 0)
                if pod.containers.count > 1 {
                    Picker("容器", selection: $selectedContainer) {
                        ForEach(pod.containers, id: \.self) { name in
                            Text(verbatim: name).tag(name)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 150)
                }
                Toggle("上一轮", isOn: $previous)
                    .toggleStyle(.checkbox)
                    .font(.orbitCaption)
                Toggle("自动刷新 · 3s", isOn: $autoRefresh)
                    .toggleStyle(.checkbox)
                    .font(.orbitCaption)
                Button("刷新") { load(reset: false) }
                    .disabled(isLoading)
                Button("复制") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(logs, forType: .string)
                    Toast.show("已复制日志")
                }
                .disabled(logs.isEmpty)
                Button("关闭") { dismiss() }
                    .keyboardShortcut(.cancelAction)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
            .overlay(alignment: .bottom) { Divider() }

            if let errorMessage {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(Palette.brand)
                    Text(errorMessage).font(.orbitCaption)
                    Spacer()
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 8)
                .background(Palette.brand.opacity(0.10))
            }

            ScrollViewReader { proxy in
                ScrollView([.vertical, .horizontal]) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text(logs.isEmpty ? (isLoading ? "正在读取日志…" : "该容器暂无日志") : logs)
                            .font(.system(size: 12, design: .monospaced))
                            .foregroundStyle(Color(nsColor: NSColor(srgbRed: 0.85, green: 0.87, blue: 0.90, alpha: 1)))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                        Color.clear.frame(height: 1).id("logs-bottom")
                    }
                }
                .background(Color(nsColor: NSColor(srgbRed: 0x0C / 255.0, green: 0x0D / 255.0, blue: 0x0F / 255.0, alpha: 1)))
                .onChange(of: logs) {
                    proxy.scrollTo("logs-bottom", anchor: .bottom)
                }
            }
        }
        .frame(minWidth: 780, minHeight: 520)
        .onAppear { load(reset: true) }
        .onDisappear { autoTask?.cancel() }
        .onChange(of: selectedContainer) { load(reset: true) }
        .onChange(of: previous) { load(reset: true) }
        .onChange(of: autoRefresh) { scheduleAutoRefresh() }
    }

    private func load(reset: Bool) {
        autoTask?.cancel()
        requestID += 1
        let current = requestID
        isLoading = true
        errorMessage = nil
        if reset { logs = "" }

        let target = KubeTarget(
            context: context,
            namespace: pod.namespace,
            pod: pod.name,
            container: selectedContainer
        )
        let prev = previous

        Task {
            do {
                let text = try await KubeCLI.fetchLogs(target: target, previous: prev)
                guard current == requestID else { return }
                logs = text
            } catch {
                guard current == requestID else { return }
                errorMessage = "读取日志失败：\(error.localizedDescription)"
            }
            if current == requestID {
                isLoading = false
                scheduleAutoRefresh()
            }
        }
    }

    private func scheduleAutoRefresh() {
        autoTask?.cancel()
        guard autoRefresh, !isLoading else { return }
        autoTask = Task {
            try? await Task.sleep(for: .seconds(3))
            guard !Task.isCancelled, autoRefresh else { return }
            load(reset: false)
        }
    }
}

// MARK: - Upload / Download Sheet

private struct KubeTransferSheet: View {
    let context: String
    let pod: KubePod
    let isUpload: Bool

    @Environment(\.dismiss) private var dismiss
    @State private var selectedContainer: String
    @State private var remotePath = ""
    @State private var localURL: URL?
    @State private var isBusy = false
    @State private var statusMessage: String?
    @State private var isSuccess = false

    init(context: String, pod: KubePod, isUpload: Bool) {
        self.context = context
        self.pod = pod
        self.isUpload = isUpload
        _selectedContainer = State(initialValue: pod.containers.first ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(isUpload ? "上传文件到容器" : "从容器下载文件")
                    .font(.orbitTitle)
                    .foregroundStyle(Palette.ink)
                Text(verbatim: "\(context) / \(pod.namespace) / \(pod.name)")
                    .font(.orbitCaption)
                    .foregroundStyle(Palette.inkSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            VStack(alignment: .leading, spacing: 12) {
                if !pod.containers.isEmpty {
                    Picker("容器", selection: $selectedContainer) {
                        ForEach(pod.containers, id: \.self) { name in
                            Text(verbatim: name).tag(name)
                        }
                    }
                    .disabled(isBusy || isSuccess)
                }

                if isUpload {
                    HStack(spacing: 10) {
                        Button("选择本地文件…") { pickUploadFile() }
                            .disabled(isBusy || isSuccess)
                        Text(localURL?.lastPathComponent ?? "未选择文件")
                            .font(.orbitCaption)
                            .foregroundStyle(localURL == nil ? Palette.inkSecondary : Palette.ink)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("容器内文件绝对路径")
                        .font(.orbitCaption.weight(.medium))
                        .foregroundStyle(Palette.inkSecondary)
                    TextField("/tmp/report.txt", text: $remotePath)
                        .textFieldStyle(.roundedBorder)
                        .disabled(isBusy || isSuccess)
                }

                Text(isUpload
                     ? "仅支持单个普通文件，最大 100 MiB，容器需安装 tar。同名文件将被覆盖。"
                     : "仅支持单个普通文件，最大 100 MiB，容器需安装 tar。")
                    .font(.orbitMicro)
                    .foregroundStyle(Palette.inkSecondary)

                if let statusMessage {
                    Text(statusMessage)
                        .font(.orbitCaption)
                        .foregroundStyle(isSuccess ? Palette.deepGreen : Palette.brand)
                }
            }

            HStack {
                Spacer()
                Button(isSuccess ? "完成" : "取消") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(isBusy)
                if !isSuccess {
                    Button(isBusy ? "处理中…" : (isUpload ? "上传" : "下载")) {
                        submit()
                    }
                    .buttonStyle(PillButtonStyle())
                    .disabled(isBusy)
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(22)
        .frame(width: 460)
    }

    private func pickUploadFile() {
        let panel = NSOpenPanel()
        panel.title = "选择要上传的文件"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let oldName = localURL?.lastPathComponent
        if remotePath.isEmpty || (oldName != nil && remotePath == "/tmp/\(oldName!)") {
            remotePath = "/tmp/\(url.lastPathComponent)"
        }
        localURL = url
        statusMessage = nil
    }

    private func submit() {
        let trimmed = remotePath.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try KubeCLI.validateContainerPath(trimmed)
        } catch {
            statusMessage = error.localizedDescription
            return
        }

        let target = KubeTarget(
            context: context,
            namespace: pod.namespace,
            pod: pod.name,
            container: selectedContainer
        )

        if isUpload {
            guard let localURL else {
                statusMessage = "请先选择要上传的本地文件"
                return
            }
            isBusy = true
            statusMessage = nil
            Task {
                defer { isBusy = false }
                do {
                    try await KubeCLI.uploadFile(target: target, remotePath: trimmed, localURL: localURL)
                    isSuccess = true
                    statusMessage = "文件上传成功"
                } catch {
                    statusMessage = error.localizedDescription
                }
            }
        } else {
            let panel = NSSavePanel()
            panel.title = "保存下载文件"
            panel.nameFieldStringValue = (trimmed as NSString).lastPathComponent
            guard panel.runModal() == .OK, let saveURL = panel.url else { return }
            isBusy = true
            statusMessage = nil
            Task {
                defer { isBusy = false }
                do {
                    try await KubeCLI.downloadFile(target: target, remotePath: trimmed, localURL: saveURL)
                    isSuccess = true
                    statusMessage = "文件已保存"
                } catch {
                    statusMessage = error.localizedDescription
                }
            }
        }
    }
}
