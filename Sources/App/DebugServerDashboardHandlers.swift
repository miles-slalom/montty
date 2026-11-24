// ABOUTME: Debug HTTP handlers for the dashboard: its snapshot, opening it, clicking a row in the
// ABOUTME: page, and capturing the window. Serves /dashboard* so it can be checked at runtime.
#if DEBUG
import AppKit
import Network

extension DebugServer {
    /// The snapshot the dashboard would show right now, as JSON, with or without its window.
    static func handleDashboard(connection: NWConnection) {
        DispatchQueue.main.async {
            guard let appDelegate = AppDelegate.shared(),
                  let data = try? appDelegate.dashboardSnapshot().encoded() else {
                sendJSON(["error": "No snapshot"], status: 500, connection: connection)
                return
            }
            sendRaw(data: data, contentType: "application/json", connection: connection)
        }
    }

    static func handleDashboardOpen(connection: NWConnection) {
        DispatchQueue.main.async {
            guard let appDelegate = AppDelegate.shared() else {
                sendJSON(["error": "No app"], status: 500, connection: connection)
                return
            }
            appDelegate.apply(appDelegate.useCases.showDashboard())
            sendJSON(["ok": true], connection: connection)
        }
    }

    /// Clicks row `?index=` of the dashboard's table, in the page.
    static func handleDashboardClick(query: [String: String], connection: NWConnection) {
        DispatchQueue.main.async {
            guard let controller = AppDelegate.shared()?.dashboardController,
                  let index = query["index"].flatMap(Int.init) else {
                sendJSON(["error": "Dashboard is not open, or no index"], status: 404, connection: connection)
                return
            }
            controller.clickRow(index) { clicked in
                if clicked {
                    sendJSON(["ok": true], connection: connection)
                } else {
                    sendJSON(["error": "No such row"], status: 404, connection: connection)
                }
            }
        }
    }

    static func handleDashboardScreenshot(connection: NWConnection) {
        DispatchQueue.main.async {
            guard let window = AppDelegate.shared()?.dashboardController?.window else {
                sendJSON(["error": "Dashboard is not open"], status: 404, connection: connection)
                return
            }
            window.orderFront(nil)
            guard let image = CGWindowListCreateImage(
                .null, .optionIncludingWindow, CGWindowID(window.windowNumber),
                [.boundsIgnoreFraming, .bestResolution]
            ), let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else {
                sendJSON(["error": "Window capture failed"], status: 500, connection: connection)
                return
            }
            sendRaw(data: png, contentType: "image/png", connection: connection)
        }
    }
}
#endif
