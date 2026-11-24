// ABOUTME: Runs the commands an orchestrator tab sends about the other tabs. The use cases
// ABOUTME: decide what is allowed and which tab or pane it names; this reads and closes.

import Foundation

extension AppDelegate {
    /// Handles `command` when it is one an orchestrator sends, and returns nil
    /// for every other command so the caller carries on with it.
    func applyOrchestratorCommand(_ command: ControlCommand, callerMonttyID: String) -> ControlResult? {
        switch command {
        case .listTabs:
            return outcome(useCases.listTabs(callerMonttyID: callerMonttyID)) { .tabs($0) }
        case .readTab(let request):
            return outcome(useCases.readTarget(callerMonttyID: callerMonttyID, request)) { target in
                // Reading a pane goes through Ghostty, which is main-actor only. The
                // control socket's handler already hopped to main to get here.
                guard let view = surfaceView(for: target.surfaceID) else { return .rejected(.unknownSurface) }
                let text = ScreenText.lastLines(view.cachedScreenContents.get(), count: request.lines)
                return .screen(ScreenRead(tabID: target.tabID.uuidString, surfaceID: target.monttyID, text: text))
            }
        case .closeTab(let request):
            return outcome(useCases.closeTarget(callerMonttyID: callerMonttyID, request)) { tabID in
                // No confirm prompt: the orchestrator made the decision, and the
                // use case has already refused a tab that is working.
                let caller = registry.locate(monttyID: callerMonttyID)?.tab.displayName
                closeTab(id: tabID, closedBy: caller)
                return .closed(tabID: tabID.uuidString)
            }
        case .dashboard(let command):
            return outcome(dashboardResult(command, callerMonttyID: callerMonttyID)) { outcome in
                apply(outcome)
                return .applied
            }
        default:
            return nil
        }
    }

    private func dashboardResult(
        _ command: DashboardCommand, callerMonttyID: String
    ) -> Result<WindowOutcome, ControlError> {
        switch command {
        case .open: return useCases.openDashboard(callerMonttyID: callerMonttyID)
        case .clear: return useCases.clearDashboardPanel(callerMonttyID: callerMonttyID)
        case .set(let html): return useCases.setDashboardPanel(callerMonttyID: callerMonttyID, html: html)
        case .event(let text): return useCases.addDashboardEvent(callerMonttyID: callerMonttyID, text: text)
        }
    }

    private func outcome<Value>(
        _ result: Result<Value, ControlError>, _ onSuccess: (Value) -> ControlResult
    ) -> ControlResult {
        switch result {
        case .success(let value): return onSuccess(value)
        case .failure(let error): return .rejected(error)
        }
    }
}
