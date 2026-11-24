// ABOUTME: Who may drive the dashboard and what that does to its state: the user opens it from a
// ABOUTME: menu, and an orchestrator tab opens it, writes its panel and adds to its event feed.

import Foundation

extension WindowUseCases {
    /// The user asked for the dashboard, from the menu. No role is needed: it
    /// shows nothing the sidebar does not.
    func showDashboard() -> WindowOutcome {
        dashboard.isOpen = true
        var outcome = WindowOutcome()
        outcome.openDashboard = true
        outcome.save = true
        return outcome
    }

    func openDashboard(callerMonttyID: String) -> Result<WindowOutcome, ControlError> {
        requireOrchestrator(callerMonttyID: callerMonttyID).map { _ in showDashboard() }
    }

    /// Replaces the panel. One over the size limit is refused whole and the
    /// previous panel stays, so a bad write never blanks what was showing.
    func setDashboardPanel(callerMonttyID: String, html: String) -> Result<WindowOutcome, ControlError> {
        requireOrchestrator(callerMonttyID: callerMonttyID).flatMap { _ in
            guard html.utf8.count <= DashboardState.maxPanelBytes else { return .failure(.panelTooLarge) }
            dashboard.panelHTML = html
            return .success(savingOutcome())
        }
    }

    func clearDashboardPanel(callerMonttyID: String) -> Result<WindowOutcome, ControlError> {
        setDashboardPanel(callerMonttyID: callerMonttyID, html: "")
    }

    func addDashboardEvent(callerMonttyID: String, text: String) -> Result<WindowOutcome, ControlError> {
        requireOrchestrator(callerMonttyID: callerMonttyID).map { _ in
            dashboard.record(text)
            return WindowOutcome()
        }
    }

    /// The dashboard window closed. `frame` is where it stood, which only the
    /// shell can read.
    ///
    /// While quitting, AppKit closes every window, but the user did not close
    /// this one: the session was saved with it open, and it should come back.
    func dashboardWindowDidClose(frame: WindowFrame) -> WindowOutcome {
        guard !isTerminating else { return WindowOutcome() }
        dashboard.isOpen = false
        dashboard.frame = frame
        return savingOutcome()
    }

    private func savingOutcome() -> WindowOutcome {
        var outcome = WindowOutcome()
        outcome.save = true
        return outcome
    }
}
