// ABOUTME: Debug HTTP handlers that act on a tab the way its context menu does.
// ABOUTME: Serves /orchestrator so the role the menu grants can be checked at runtime.
#if DEBUG
import AppKit
import Network

extension DebugServer {
    /// The routes for the menu, tab roles and the dashboard. Returns whether `request` was one of them,
    /// so the main router stays short.
    static func routeAuxiliary(_ request: HTTPRequest, connection: NWConnection) -> Bool {
        switch (request.method, request.path) {
        case ("GET", "/menu-state"):
            handleMenuState(connection: connection)
        case ("POST", "/menu-invoke"):
            handleMenuInvoke(query: request.query, connection: connection)
        case ("POST", "/orchestrator"):
            handleOrchestrator(query: request.query, connection: connection)
        case ("GET", "/dashboard"):
            handleDashboard(connection: connection)
        case ("POST", "/dashboard-open"):
            handleDashboardOpen(connection: connection)
        case ("POST", "/dashboard-click"):
            handleDashboardClick(query: request.query, connection: connection)
        case ("GET", "/dashboard-screenshot"):
            handleDashboardScreenshot(connection: connection)
        case ("POST", "/dashboard-eval"):
            handleDashboardEval(body: request.body, connection: connection)
        default:
            return false
        }
        return true
    }

    /// Make `?tab=<tab id>` an orchestrator, or with `&on=0` take the role away,
    /// through the same call the tab context menu makes.
    static func handleOrchestrator(query: [String: String], connection: NWConnection) {
        DispatchQueue.main.async {
            guard let appDelegate = AppDelegate.shared(),
                  let tabID = query["tab"].flatMap(UUID.init(uuidString:)),
                  appDelegate.registry.locate(tabID: tabID) != nil else {
                sendJSON(["error": "No such tab"], status: 404, connection: connection)
                return
            }
            appDelegate.setOrchestrator(tabID: tabID, query["on"] != "0")
            sendJSON(["ok": true], connection: connection)
        }
    }
}
#endif
