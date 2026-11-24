// ABOUTME: The single-pane-of-glass view of every tab in every window, as data: one row per tab
// ABOUTME: ordered by who needs attention, with counts, the orchestrator panel and recent events.

import Foundation

struct DashboardRow: Encodable, Equatable {
    let tabID: String
    /// 1-based, in the order the windows were opened.
    let windowNumber: Int
    let name: String
    /// The tab's resolved color as `#rrggbb`, which only the shell can resolve.
    let colorHex: String?
    let mission: String?
    let statusText: String?
    let activity: String?
    let waitingSince: Date?
    let waitingReason: String?
    let isOrchestrator: Bool
    let repoName: String?
    let branch: String?
    let directory: String?
}

struct DashboardSnapshot: Encodable, Equatable {
    /// Tabs by their most urgent activity.
    struct Counts: Encodable, Equatable {
        let waiting: Int
        let idle: Int
        let working: Int
        let none: Int
    }

    let generatedAt: Date
    let counts: Counts
    let tabs: [DashboardRow]
    let panelHTML: String
    let events: [DashboardEvent]

    /// Whether `other` shows the same thing, ignoring when it was taken, so a
    /// page that already shows this is not pushed it again.
    func sameContent(as other: DashboardSnapshot) -> Bool {
        counts == other.counts && tabs == other.tabs && panelHTML == other.panelHTML && events == other.events
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.keyEncodingStrategy = .convertToSnakeCase
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(self)
    }
}

extension WindowUseCases {
    /// Every tab across every window. Rows with a session that wants the user
    /// come first -- waiting, then idle, then working -- then tabs with no
    /// session; the longest-waiting leads the waiting, and ties keep window then
    /// tab order.
    func dashboardSnapshot(
        colorHex: (Tab) -> String?,
        gitInfoProvider: (String) -> GitInfo? = GitInfo.from(path:),
        now: Date = Date()
    ) -> DashboardSnapshot {
        var ranked: [(row: DashboardRow, order: Int)] = []
        for (windowIndex, window) in registry.windows.enumerated() {
            for tab in window.tabStore.tabs {
                let entry = TabListEntry.make(tab: tab, in: window, gitInfoProvider: gitInfoProvider)
                ranked.append((
                    DashboardRow(
                        tabID: entry.tabID, windowNumber: windowIndex + 1, name: entry.name,
                        colorHex: colorHex(tab), mission: entry.mission, statusText: entry.statusText,
                        activity: entry.activity, waitingSince: entry.waitingSince,
                        waitingReason: entry.waitingReason, isOrchestrator: entry.isOrchestrator,
                        repoName: entry.git?.repoName, branch: entry.git?.branch, directory: entry.directory
                    ),
                    ranked.count
                ))
            }
        }
        let rows = ranked.sorted { lhs, rhs in
            let (left, right) = (Self.attentionRank(lhs.row.activity), Self.attentionRank(rhs.row.activity))
            if left != right { return left < right }
            if left == 0, lhs.row.waitingSince != rhs.row.waitingSince {
                return (lhs.row.waitingSince ?? .distantFuture) < (rhs.row.waitingSince ?? .distantFuture)
            }
            return lhs.order < rhs.order
        }.map(\.row)

        func count(_ activity: String?) -> Int { rows.filter { $0.activity == activity }.count }
        return DashboardSnapshot(
            generatedAt: now,
            counts: DashboardSnapshot.Counts(
                waiting: count("waiting"), idle: count("idle"), working: count("working"), none: count(nil)
            ),
            tabs: rows,
            panelHTML: dashboard.panelHTML,
            events: dashboard.events
        )
    }

    private static func attentionRank(_ activity: String?) -> Int {
        switch activity {
        case "waiting": return 0
        case "idle": return 1
        case "working": return 2
        default: return 3
        }
    }
}
