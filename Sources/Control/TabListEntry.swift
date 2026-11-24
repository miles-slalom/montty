// ABOUTME: One tab as `tab list` reports it, and the table that prints a list of them.
// ABOUTME: The entry is the wire shape; the table is only what the CLI shows a person.

import Foundation

struct TabListEntry: Codable, Equatable {
    struct Git: Codable, Equatable {
        let repoName: String
        let branch: String?
        let worktree: String?
    }

    let tabID: String
    let windowID: String
    let name: String
    let mission: String?
    let statusText: String?
    /// The most urgent state among the tab's panes: waiting, idle or working.
    let activity: String?
    let waitingSince: Date?
    let waitingReason: String?
    let isOrchestrator: Bool
    let directory: String?
    let git: Git?
    /// The MONTTY_SURFACE_ID of each pane, in layout order.
    let surfaces: [String]

    /// Spelled out rather than left to a snake-case strategy: converting `tabID`
    /// to `tab_id` and back gives `tabId`, so the two ends would not agree.
    private enum CodingKeys: String, CodingKey {
        case tabID = "tab_id", windowID = "window_id", name, mission
        case statusText = "status_text", activity
        case waitingSince = "waiting_since", waitingReason = "waiting_reason"
        case isOrchestrator = "is_orchestrator", directory, git, surfaces
    }
}

extension TabListEntry.Git {
    private enum CodingKeys: String, CodingKey {
        case repoName = "repo_name", branch, worktree
    }
}

extension TabListEntry {
    /// The entries in a `list-tabs` reply, or nil when it is not one.
    static func decodeReply(_ data: Data) -> [TabListEntry]? {
        struct Reply: Decodable { let tabs: [TabListEntry] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode(Reply.self, from: data))?.tabs
    }
}

enum TabListFormatter {
    /// A header and one row per tab, columns padded to line up. The id is cut
    /// to the eight characters a tab reference accepts as a prefix.
    static func table(_ entries: [TabListEntry]) -> String {
        let header = ["ID", "NAME", "ACTIVITY", "STATUS", "MISSION"]
        let rows = entries.map { entry in
            [
                String(entry.tabID.prefix(8)),
                entry.name,
                entry.activity ?? "-",
                entry.statusText ?? entry.waitingReason ?? "-",
                entry.mission ?? "-"
            ]
        }
        let all = [header] + rows
        // The last column is free text and runs to the end of the line.
        let widths = (0..<header.count - 1).map { column in all.map { $0[column].count }.max() ?? 0 }
        return all.map { row in
            row.enumerated().map { index, cell in
                index < widths.count ? cell.padding(toLength: widths[index], withPad: " ", startingAt: 0) : cell
            }.joined(separator: " ")
        }.joined(separator: "\n")
    }
}
