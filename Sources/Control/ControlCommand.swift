// ABOUTME: The driving port: every mutation an outside actor can ask montty
// ABOUTME: for, plus the result and info payload those actors read back.

import Foundation

/// Which layer of the color precedence a command targets.
enum ControlScope: String, Codable, CaseIterable {
    case surface, tab, repo
}

/// Opacity of the surface tint overlay, app-wide rather than scoped to any
/// surface, tab, or repo.
enum SurfaceTintStrength {
    static let `default`: Double = 0.12
    /// 0 hides the tint entirely. Capped at 0.5, not 1: the overlay is a flat
    /// fill, so opacity 1 replaces every pixel and hides the pane's content
    /// completely rather than just tinting it.
    static let range: ClosedRange<Double> = 0...0.5
}

/// The complete set of mutations available to the CLI, the context menu, and
/// the Claude Code hooks.
enum ControlCommand: Equatable {
    case setColor(scope: ControlScope, tint: PaneTint)
    case clearColor(scope: ControlScope)
    case setName(String)
    case clearName
    /// nil clears the entry, matching a hook session-end.
    case setStatus(ActivityStatus.State?)
    /// What the calling surface's tab is for, as one line. nil clears it.
    case setMission(String?)
    /// What the tab is doing now, as one line. nil clears it. Not the activity
    /// state `setStatus` sets: this is free text a session writes about itself.
    case setStatusText(String?)
    /// App-wide, not scoped to the calling surface's tab or repo.
    case setTintStrength(Double)
    /// What the calling surface types at its prompt on the next restore. nil
    /// clears it.
    case setResumeCommand(String?)
    /// Opens a tab in the window of the pane that asked. App-wide in the same
    /// way `setTintStrength` is: it touches no tab's state, so `AppDelegate`
    /// handles it before a command reaches `ControlService`.
    case newTab(NewTab)
    /// Every tab in every window. Orchestrator tabs only.
    case listTabs
    /// Another tab's terminal text. Orchestrator tabs only.
    case readTab(TabReadRequest)
    /// Close another tab. Orchestrator tabs only.
    case closeTab(TabCloseRequest)
    /// Open the dashboard, or change its panel or event feed. Orchestrator tabs only.
    case dashboard(DashboardCommand)
    case info
}

enum ControlError: String, Codable, Equatable, Error {
    case unknownSurface = "unknown surface"
    case notInRepo = "surface is not inside a git repository"
    /// The command reads or changes other tabs, and the tab it came from has
    /// not been made an orchestrator by the user.
    case notOrchestrator = "not an orchestrator tab"
    case unknownTab = "unknown tab"
    case ambiguousTab = "ambiguous tab name; use the tab id from `montty tab list`"
    case cannotCloseOwnTab = "an orchestrator cannot close its own tab"
    case tabIsWorking = "tab is working; pass --force to close it anyway"
    case panelTooLarge = "dashboard panel is larger than 256 KB"
}

/// Tints are reported as explicit arrays rather than the compact
/// string-or-array session form, so consumers can index without branching.
struct TintPayload: Codable, Equatable {
    let stops: [String]

    init(_ tint: PaneTint) {
        stops = tint.stops.map(\.text)
    }
}

struct RepoTintPayload: Codable, Equatable {
    let identity: String
    let stops: [String]
}

struct ControlInfo: Codable, Equatable {
    struct Scopes: Codable, Equatable {
        let surface: TintPayload?
        let tab: TintPayload?
        let repo: RepoTintPayload?
    }

    struct Git: Codable, Equatable {
        let repoName: String
        let branch: String?
        let worktree: String?
        let repoPath: String
    }

    let surfaceID: String
    let leafID: String
    let tabID: String
    let tabName: String
    let tabNameIsOverride: Bool
    let scopes: Scopes
    let effective: TintPayload?
    let git: Git?
    let status: String?
    let resumeCommand: String?
    var mission: String?
    var statusText: String?
    /// What the pane is waiting for, only while its status is waiting.
    var waitingReason: String?
    var isOrchestrator = false
}

enum ControlResult: Equatable {
    case applied
    case read(ControlInfo)
    case tabs([TabListEntry])
    case screen(ScreenRead)
    case closed(tabID: String)
    /// The tab `new-tab` opened and the pane in it, as the CLI sees that pane.
    case opened(tabID: String, surfaceID: String)
    case rejected(ControlError)
}
