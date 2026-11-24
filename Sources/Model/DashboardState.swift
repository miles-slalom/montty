// ABOUTME: What the dashboard holds that no tab does: whether its window is open and where it
// ABOUTME: stands, the HTML panel an orchestrator writes, and the feed of recent events.

import Foundation

struct DashboardEvent: Codable, Equatable {
    let time: Date
    let text: String
}

/// What of the dashboard outlives a restart: whether it was open, where it
/// stood, and the orchestrator's panel. The event feed does not -- it is a log
/// of this run.
struct DashboardSession: Codable, Equatable {
    var isOpen: Bool
    var frame: WindowFrame?
    var panelHTML: String
}

@Observable
final class DashboardState {
    /// The panel an orchestrator writes. It travels over the control socket in
    /// one request, JSON-escaped, which can inflate it; this leaves room.
    static let maxPanelBytes = 256 * 1024
    static let maxEvents = 50

    var isOpen = false
    var frame: WindowFrame?
    var panelHTML = ""
    /// Newest first.
    private(set) var events: [DashboardEvent] = []

    /// Adds a one-line event. Text that is empty once collapsed is dropped.
    func record(_ text: String, at time: Date = Date()) {
        let line = TabText.truncated(text)
        guard !line.isEmpty else { return }
        events.insert(DashboardEvent(time: time, text: line), at: 0)
        if events.count > Self.maxEvents { events.removeLast(events.count - Self.maxEvents) }
    }

    var session: DashboardSession {
        DashboardSession(isOpen: isOpen, frame: frame, panelHTML: panelHTML)
    }

    func restore(_ session: DashboardSession) {
        isOpen = session.isOpen
        frame = session.frame
        panelHTML = session.panelHTML
    }
}
