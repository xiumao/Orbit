import Foundation
import Observation

@MainActor @Observable
final class KubeStore {
    static let shared = KubeStore()

    static let quickFilters = ["video-tools-v2-default", "video-tools-v2-script-default", "biz"]

    private(set) var contexts: [String] = []
    var selectedContext: String = ""
    private(set) var pods: [KubePod] = []
    private(set) var isLoading = false
    var errorMessage: String?
    private(set) var updatedAt: Date?

    var searchText = ""
    var selectedNamespace = ""
    var selectedStatus = "Running"
    var onlyAbnormal = false

    @ObservationIgnored private var requestVersion = 0
    @ObservationIgnored private var hasLoadedOnce = false

    var namespaces: [String] {
        Array(Set(pods.map(\.namespace).filter { !$0.isEmpty })).sorted()
    }

    var statuses: [String] {
        Array(Set(["Running"] + pods.map(\.status).filter { !$0.isEmpty })).sorted()
    }

    var abnormalCount: Int {
        pods.filter(\.isAbnormal).count
    }

    var filteredPods: [KubePod] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return pods.filter { pod in
            if !selectedNamespace.isEmpty, pod.namespace != selectedNamespace { return false }
            if !selectedStatus.isEmpty, pod.status != selectedStatus { return false }
            if onlyAbnormal, !pod.isAbnormal { return false }
            if !query.isEmpty {
                let haystacks = [pod.name, pod.namespace, pod.node, pod.displayStatus]
                if !haystacks.contains(where: { $0.lowercased().contains(query) }) { return false }
            }
            return true
        }
    }

    var hasActiveFilters: Bool {
        !searchText.isEmpty || !selectedNamespace.isEmpty || !selectedStatus.isEmpty || onlyAbnormal
    }

    func loadIfNeeded() {
        guard !hasLoadedOnce else { return }
        hasLoadedOnce = true
        refresh(readConfig: true)
    }

    func switchContext(_ context: String) {
        guard !context.isEmpty, context != selectedContext else { return }
        selectedContext = context
        refresh(readConfig: false)
    }

    func resetFilters(onlyAbnormal: Bool = false) {
        self.onlyAbnormal = onlyAbnormal
        searchText = ""
        selectedNamespace = ""
        selectedStatus = ""
    }

    func refresh(readConfig: Bool = true) {
        requestVersion += 1
        let version = requestVersion
        isLoading = true
        errorMessage = nil
        pods = []
        updatedAt = nil

        Task {
            do {
                if readConfig {
                    let result = try await KubeCLI.fetchContexts()
                    guard version == requestVersion else { return }
                    contexts = result.contexts
                    if contexts.isEmpty {
                        selectedContext = ""
                        throw KubeError("未找到集群上下文，请先配置 kubectl。")
                    }
                    if !contexts.contains(selectedContext) {
                        if let current = result.current, contexts.contains(current) {
                            selectedContext = current
                        } else {
                            selectedContext = contexts[0]
                        }
                    }
                }
                guard !selectedContext.isEmpty else {
                    isLoading = false
                    return
                }
                let fetched = try await KubeCLI.fetchPods(context: selectedContext)
                guard version == requestVersion else { return }
                pods = fetched
                if !selectedNamespace.isEmpty, !namespaces.contains(selectedNamespace) {
                    selectedNamespace = ""
                }
                if !selectedStatus.isEmpty, !statuses.contains(selectedStatus) {
                    selectedStatus = ""
                }
                if !pods.contains(where: \.isAbnormal) {
                    onlyAbnormal = false
                }
                updatedAt = Date()
            } catch {
                guard version == requestVersion else { return }
                errorMessage = error.localizedDescription
            }
            if version == requestVersion {
                isLoading = false
            }
        }
    }
}
