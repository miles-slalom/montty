// ABOUTME: What an orchestrator tab may do to the others, and who may be one. The user
// ABOUTME: grants the role; every command that reaches other tabs checks it here first.

import Foundation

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
