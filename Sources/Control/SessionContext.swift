// ABOUTME: What montty tells a Claude session when it starts in one of its tabs: which tab it is
// ABOUTME: in, how to keep that tab's mission and status current, and for orchestrators their commands.

import Foundation

struct SessionContext: Equatable {
    let tabName: String
    let mission: String?
    let isOrchestrator: Bool

    /// The context a `montty info` reply describes, or nil when it names no tab.
    init?(info: [String: Any]) {
        guard let name = info["tab_name"] as? String else { return nil }
        self.init(
            tabName: name,
            mission: info["mission"] as? String,
            isOrchestrator: info["is_orchestrator"] as? Bool ?? false
        )
    }

    init(tabName: String, mission: String?, isOrchestrator: Bool) {
        self.tabName = tabName
        self.mission = mission
        self.isOrchestrator = isOrchestrator
    }

    /// The text Claude Code adds to the session's context. The tab name is
    /// user-chosen, so it is cut to one line and cannot start a new paragraph of
    /// instructions.
    var text: String {
        let name = TabText.truncated(tabName)
        var lines = ["You are running in the montty terminal, in the tab \"\(name)\"."]
        if let mission, !mission.isEmpty {
            lines.append("This tab's mission: \(mission)")
        } else {
            lines.append("This tab has no mission yet; set one once you know what the tab is for.")
        }
        lines.append(contentsOf: [
            "Keep it current for the person watching all their tabs, one short line each:",
            "- `montty tab mission \"<what this tab is for>\"` when the goal is set or changes.",
            "- `montty tab status \"<what you are doing now>\"` as the work moves on. When you are "
                + "blocked or waiting on someone or something, say exactly what for.",
            "Both accept `--reset`, and with no value print the current text."
        ])
        if isOrchestrator { lines.append(contentsOf: Self.orchestratorLines) }
        return lines.joined(separator: "\n")
    }

    private static let orchestratorLines = [
        "",
        "This tab is an orchestrator: the user has allowed it to see and manage their other tabs, "
            + "in every window.",
        "- `montty tab list [--json]` lists every tab with its mission, status, activity and what it waits for.",
        "- `montty tab read <tab> [--lines N]` prints the last lines of a tab's terminal.",
        "- `montty tab new --name <name> --mission \"...\" --claude \"<prompt>\"` opens a tab and prints its id; "
            + "the Claude session is named after the tab.",
        "- `montty tab close <tab>` closes a tab. It refuses one whose session is working unless "
            + "`--force`; do not force it unless you know the work is finished or abandoned.",
        "A <tab> is an id, an id prefix of eight or more characters, or an exact name."
    ]
}
