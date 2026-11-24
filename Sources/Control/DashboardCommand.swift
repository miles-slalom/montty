// ABOUTME: What an orchestrator can ask of the dashboard, and where the HTML for its panel comes
// ABOUTME: from. The commands cross the control socket; reading the panel happens in the CLI.

import Foundation

enum DashboardCommand: Equatable {
    case open
    /// Empties the panel.
    case clear
    /// Replaces the panel with `html`.
    case set(html: String)
    /// Adds a line to the recent-events feed.
    case event(String)
}

/// Where `montty dashboard set` reads the panel's HTML from.
enum PanelSource: Equatable {
    case file(String)
    case standardInput

    enum ReadError: Error, Equatable {
        case tooLarge(bytes: Int)
        case notText
    }

    /// The text of what was read, or why it cannot be a panel. Checked in the CLI as well as in the
    /// app so the person typing gets the size and the reason, not just a refusal.
    static func validate(_ data: Data) -> Result<String, ReadError> {
        guard data.count <= DashboardState.maxPanelBytes else { return .failure(.tooLarge(bytes: data.count)) }
        guard let text = String(data: data, encoding: .utf8) else { return .failure(.notText) }
        return .success(text)
    }
}
