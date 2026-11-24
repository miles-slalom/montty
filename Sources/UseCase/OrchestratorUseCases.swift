// ABOUTME: What an orchestrator tab may do to the others, and who may be one. The user
// ABOUTME: grants the role; every command that reaches other tabs checks it here first.

import Foundation

/// The pane of a tab an orchestrator asked to read. The use case picks it; the
/// shell reads its text, which only the main actor can do.
struct ReadTarget: Equatable {
    let tabID: UUID
    let surfaceID: UUID
    let monttyID: String
}

extension WindowUseCases {
    /// The user made a tab an orchestrator, or took the role away. A tab that
    /// is not there changes nothing and saves nothing.
    func setOrchestrator(tabID: UUID, _ isOrchestrator: Bool) -> WindowOutcome {
        guard let tab = registry.windows.lazy
            .flatMap(\.tabStore.tabs)
            .first(where: { $0.id == tabID }) else { return WindowOutcome() }
        tab.isOrchestrator = isOrchestrator
        var outcome = WindowOutcome()
        outcome.save = true
        return outcome
    }

    /// The pane `callerMonttyID` names, when it sits in an orchestrator tab.
    /// Checked on every request rather than remembered, so a tab the user
    /// demotes loses the authority at once.
    func requireOrchestrator(callerMonttyID: String) -> Result<SurfaceLocation, ControlError> {
        guard let caller = registry.locate(monttyID: callerMonttyID) else {
            return .failure(.unknownSurface)
        }
        guard caller.tab.isOrchestrator else { return .failure(.notOrchestrator) }
        return .success(caller)
    }
}

// MARK: - Acting on other tabs

extension WindowUseCases {
    /// Every tab in every window, in window order and then tab order.
    func listTabs(
        callerMonttyID: String,
        gitInfoProvider: (String) -> GitInfo? = GitInfo.from(path:)
    ) -> Result<[TabListEntry], ControlError> {
        requireOrchestrator(callerMonttyID: callerMonttyID).map { _ in
            registry.windows.flatMap { window in
                window.tabStore.tabs.map { TabListEntry.make(tab: $0, in: window, gitInfoProvider: gitInfoProvider) }
            }
        }
    }

    /// Which pane of which tab to read: the named pane, or else the focused one.
    func readTarget(
        callerMonttyID: String, _ request: TabReadRequest
    ) -> Result<ReadTarget, ControlError> {
        requireOrchestrator(callerMonttyID: callerMonttyID)
            .flatMap { _ in resolveTab(request.tab) }
            .flatMap { found in
                let tab = found.tab
                let surfaceID = request.surface.map { monttyID in
                    tab.allSurfaceIDs.first { tab.surfaceToMonttyID[$0] == monttyID }
                } ?? tab.focusedSurfaceID ?? tab.allSurfaceIDs.first
                guard let surfaceID, let monttyID = tab.surfaceToMonttyID[surfaceID] else {
                    return .failure(.unknownSurface)
                }
                return .success(ReadTarget(tabID: tab.id, surfaceID: surfaceID, monttyID: monttyID))
            }
    }

    /// The tab to close, or why not. It decides and changes nothing: tearing a
    /// tab down is the shell's work, as for a close from the sidebar.
    func closeTarget(
        callerMonttyID: String, _ request: TabCloseRequest
    ) -> Result<UUID, ControlError> {
        requireOrchestrator(callerMonttyID: callerMonttyID).flatMap { caller in
            resolveTab(request.tab).flatMap { found in
                guard found.tab.id != caller.tab.id else { return .failure(.cannotCloseOwnTab) }
                if !request.force, found.tab.hasWorkingPane { return .failure(.tabIsWorking) }
                return .success(found.tab.id)
            }
        }
    }

    /// A tab named by id, by an id prefix of eight or more characters, or by
    /// its exact name. A name two tabs share names neither.
    private func resolveTab(_ reference: String) -> Result<(window: WindowModel, tab: Tab), ControlError> {
        let all = registry.windows.flatMap { window in window.tabStore.tabs.map { (window: window, tab: $0) } }
        let lowered = reference.lowercased()
        let byID = all.filter { pair in
            let id = pair.tab.id.uuidString.lowercased()
            return id == lowered || (lowered.count >= 8 && id.hasPrefix(lowered))
        }
        let matches = byID.isEmpty ? all.filter { $0.tab.displayName == reference } : byID
        switch matches.count {
        case 0: return .failure(.unknownTab)
        case 1: return .success(matches[0])
        default: return .failure(.ambiguousTab)
        }
    }
}

private extension Tab {
    /// A session in any pane is working, so the tab is not safe to close.
    var hasWorkingPane: Bool {
        allSurfaceIDs.contains { surfaceToMonttyID[$0].flatMap { activityStates[$0] } == .working }
    }
}

// MARK: - A tab as the list and the dashboard report it

extension TabListEntry {
    static func make(
        tab: Tab, in window: WindowModel, gitInfoProvider: (String) -> GitInfo?
    ) -> TabListEntry {
        let panes = tab.allSurfaceIDs.compactMap { tab.surfaceToMonttyID[$0] }
        // Of the panes waiting, the one that has waited longest says why.
        let longestWaiting = panes.filter { tab.activityStates[$0] == .waiting }
            .min { (tab.activityWaitingSince[$0] ?? .distantFuture) < (tab.activityWaitingSince[$1] ?? .distantFuture) }
        let directory = tab.focusedSurfaceID.flatMap { tab.effectiveSurfaceDirectories[$0] }
        return TabListEntry(
            tabID: tab.id.uuidString,
            windowID: window.id.uuidString,
            name: tab.displayName,
            mission: tab.mission.isEmpty ? nil : tab.mission,
            statusText: tab.statusText.isEmpty ? nil : tab.statusText,
            activity: ActivityStatus.State.mostUrgent(of: panes.compactMap { tab.activityStates[$0] })?.wireName,
            waitingSince: longestWaiting.flatMap { tab.activityWaitingSince[$0] },
            waitingReason: longestWaiting.flatMap { tab.waitingReasons[$0] },
            isOrchestrator: tab.isOrchestrator,
            directory: directory,
            git: directory.flatMap(gitInfoProvider).map {
                TabListEntry.Git(repoName: $0.repoName, branch: $0.branchName, worktree: $0.worktreeName)
            },
            surfaces: panes
        )
    }
}
