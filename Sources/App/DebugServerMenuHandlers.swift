// ABOUTME: Debug HTTP handlers for the View menu: read its checkmarks and click its items.
// ABOUTME: Serves /menu-state and /menu-invoke so menu behavior can be verified at runtime.
#if DEBUG
import AppKit
import Network

extension DebugServer {
    /// Every item of the View menu, with its checkmark. Menus are updated first, as AppKit does when one opens, so
    /// this reports what a user would see.
    static func handleMenuState(connection: NWConnection) {
        DispatchQueue.main.async {
            guard let menu = NSApp.mainMenu?.items.first(where: { $0.submenu?.title == "View" })?.submenu else {
                sendJSON(["error": "No View menu"], status: 404, connection: connection)
                return
            }
            menu.update()
            let items = menu.items.filter { !$0.isSeparatorItem }.map {
                ["title": $0.title, "checked": $0.state == .on] as [String: Any]
            }
            sendJSON(["items": items], connection: connection)
        }
    }

    /// Click a View menu item by `?title=`, through the same action a user's
    /// click runs.
    static func handleMenuInvoke(query: [String: String], connection: NWConnection) {
        DispatchQueue.main.async {
            let menu = NSApp.mainMenu?.items.first(where: { $0.submenu?.title == "View" })?.submenu
            guard let title = query["title"],
                  let item = menu?.items.first(where: { $0.title == title }),
                  let action = item.action else {
                sendJSON(["error": "No such menu item"], status: 404, connection: connection)
                return
            }
            NSApp.sendAction(action, to: item.target, from: item)
            sendJSON(["ok": true], connection: connection)
        }
    }
}
#endif
