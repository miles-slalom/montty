// ABOUTME: Opens and closes the dashboard window and answers what it asks: the snapshot to show
// ABOUTME: and which tab to go to. The decisions are in the use cases.

import Cocoa

extension AppDelegate {
    /// Shows the dashboard window, creating it if needed. A window that restores or that an
    /// orchestrator opens is ordered in front without taking the keyboard from the terminal.
    func openDashboardWindow(makeKey: Bool) {
        if dashboardController == nil {
            dashboardController = DashboardWindowController(
                appDelegate: self, frame: useCases.dashboard.frame
            )
        }
        guard let window = dashboardController?.window else { return }
        if makeKey {
            window.makeKeyAndOrderFront(nil)
        } else {
            window.orderFront(nil)
        }
    }

    /// The Window menu's Dashboard item.
    func openDashboardFromMenu() {
        apply(useCases.showDashboard())
        openDashboardWindow(makeKey: true)
    }

    func dashboardWindowDidClose(frame: WindowFrame) {
        dashboardController = nil
        apply(useCases.dashboardWindowDidClose(frame: frame))
    }

    func dashboardSnapshot() -> DashboardSnapshot {
        useCases.dashboardSnapshot(colorHex: { [repoColorOverrides] tab in
            NSColor(tab.effectivePaneTint(overrides: repoColorOverrides).leading.swiftUIColor).hexString
        })
    }

    /// Goes to a tab from a click in the dashboard: raises its window and focuses the pane it was in.
    func focusTab(id: UUID) {
        guard let owner = registry.locate(tabID: id),
              let tab = owner.tabStore.tabs.first(where: { $0.id == id }),
              let leafID = tab.focusedLeafID ?? SplitTree.allLeaves(node: tab.splitRoot).first?.id else { return }
        jumpToSurface(tabID: id, leafID: leafID)
    }
}
