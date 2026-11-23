// ABOUTME: Debug HTTP handlers that act on a tab the way its context menu does.
// ABOUTME: Serves /orchestrator so the role the menu grants can be checked at runtime.
#if DEBUG
import AppKit
import Network

extension DebugServer {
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
