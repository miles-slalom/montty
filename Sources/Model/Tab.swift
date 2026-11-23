// ABOUTME: Model state for one tab: split tree, focused pane, name, color overrides,
// ABOUTME: and per-surface titles, directories, and Claude activity from hook events.
import Foundation

@Observable
final class Tab: Identifiable {
    let id: UUID
    var name: String
    var autoName: String
    var position: Int
    var splitRoot: SplitNode
    var focusedLeafID: UUID?
    /// Per-surface terminal titles, keyed by surfaceID.
    var surfaceTitles: [UUID: String] = [:]
    /// Per-surface activity state populated by hook events, keyed by MONTTY_SURFACE_ID.
    var activityStates: [String: ActivityStatus.State] = [:]
    /// Timestamps for when each surface entered `.waiting`, keyed by MONTTY_SURFACE_ID.
    /// Reported by the debug server as how long a surface has waited.
    var activityWaitingSince: [String: Date] = [:]
    /// What each waiting surface says it is waiting for, keyed by
    /// MONTTY_SURFACE_ID. Not persisted: it describes a moment.
    var waitingReasons: [String: String] = [:]
    /// Maps Ghostty surfaceID -> MONTTY_SURFACE_ID for hook routing.
    var surfaceToMonttyID: [UUID: String] = [:]
    /// Per-surface working directories, keyed by surfaceID.
    /// These come from the parent shell via Ghostty's PWD action (OSC 7 / chpwd).
    var surfaceDirectories: [UUID: String] = [:]
    /// Per-surface cwd as reported by Claude Code's hooks, keyed by MONTTY_SURFACE_ID.
    /// Set on every hook event with a cwd; cleared on session-end. Wins over the
    /// shell pwd because Claude can `cd` into a worktree without the parent shell
    /// noticing (no chpwd fires from a subprocess).
    var claudeDirectories: [String: String] = [:]
    /// Per-surface color override, keyed by surfaceID. Beats the tab override.
    var surfaceColorOverrides: [UUID: PaneTint] = [:]
    /// Per-surface resume command, keyed by surfaceID. Typed at the surface's
    /// prompt, unexecuted, when a relaunch restores it.
    var resumeCommands: [UUID: String] = [:]
    /// Tab-level color override. Beats repo/worktree colors for all surfaces in this tab.
    var colorOverride: PaneTint?
    /// One line on what this tab is for, written by the session running in it.
    var mission = ""
    /// One line on what it is doing now and, when it is stuck, what it waits for.
    var statusText = ""
    /// When `statusText` was last set. Not persisted: after a restart the text
    /// is still true, but how long ago it was written is not known.
    var statusUpdatedAt: Date?
    /// Whether this tab may list, read and close the others. Only the user
    /// grants it, through the tab's context menu: no control command sets it,
    /// because reading other tabs' terminals is a privilege a person hands out.
    var isOrchestrator = false

    var displayName: String {
        name.isEmpty ? autoName : name
    }

    /// Per-surface effective directory: Claude's reported cwd if active, else the shell pwd.
    var effectiveSurfaceDirectories: [UUID: String] {
        var dirs = surfaceDirectories
        for (uuid, monttyID) in surfaceToMonttyID {
            if let claudeCwd = claudeDirectories[monttyID] {
                dirs[uuid] = claudeCwd
            }
        }
        return dirs
    }

    /// The effective color for this tab. Priority: surface > tab > repo > git hash > gray.
    func effectiveColor(overrides: [String: PaneTint] = [:]) -> TintStop {
        effectivePaneTint(overrides: overrides).primary
    }

    /// The effective tint for this tab, including the worktree-gradient secondary
    /// stop when the focused pane is in a linked worktree. Falls back to a solid
    /// gray tint when there's no git info.
    func effectivePaneTint(overrides: [String: PaneTint] = [:]) -> PaneTint {
        let dirs = effectiveSurfaceDirectories
        let surfaceID = focusedSurfaceID
        let dir = surfaceID.flatMap { dirs[$0] }
        return TabColor.resolvedPaneTint(
            surfaceOverride: surfaceID.flatMap { surfaceColorOverrides[$0] },
            tabColorOverride: colorOverride,
            surfaceDirectory: dir,
            repoColorOverrides: overrides
        ) ?? PaneTint(stops: [.named(.gray)])
    }

    /// Computed metadata for tab display, decoupled from AppKit/Ghostty.
    var tabInfo: TabInfo {
        TabInfo.from(tab: TabProperties(
            name: name,
            autoName: autoName,
            splitRoot: splitRoot,
            focusedLeafID: focusedLeafID,
            surfaceDirectories: effectiveSurfaceDirectories,
            surfaceTitles: surfaceTitles,
            activityStates: activityStates,
            surfaceToMonttyID: surfaceToMonttyID
        ))
    }

    /// The surfaceID of the focused leaf, or the first leaf if none focused.
    var focusedSurfaceID: UUID? {
        if let focusedLeafID = focusedLeafID,
           let leaves = Optional(SplitTree.allLeaves(node: splitRoot)),
           let leaf = leaves.first(where: { $0.id == focusedLeafID }) {
            return leaf.surfaceID
        }
        return SplitTree.allLeaves(node: splitRoot).first?.surfaceID
    }

    /// The shell's working directory for the focused pane -- the directory the
    /// tab is in. The shell pwd rather than the effective one, matching what a
    /// restored pane actually opens in.
    var focusedDirectory: String? {
        focusedSurfaceID.flatMap { surfaceDirectories[$0] }
    }

    /// All surface IDs in this tab's split tree.
    var allSurfaceIDs: [UUID] {
        SplitTree.allLeaves(node: splitRoot).map(\.surfaceID)
    }

    /// Point each leaf at the surface created for it. Leaves not named in
    /// `bindings` keep the surface they already have. A monttyID or resume
    /// command already recorded for the leaf's placeholder surface carries
    /// over to the new id; a monttyID already recorded under the new id (the
    /// shell may have registered it before this call) is left untouched.
    func bindSurfaces(_ bindings: [UUID: UUID]) {
        splitRoot = SplitTree.mapLeaves(node: splitRoot) { leaf in
            guard let surfaceID = bindings[leaf.id] else { return leaf }
            if let monttyID = surfaceToMonttyID.removeValue(forKey: leaf.surfaceID) {
                surfaceToMonttyID[surfaceID] = monttyID
            }
            if let command = resumeCommands.removeValue(forKey: leaf.surfaceID) {
                resumeCommands[surfaceID] = command
            }
            return SurfaceLeaf(id: leaf.id, surfaceID: surfaceID)
        }
    }

    /// The user typed into this surface. A `.waiting` state is a session waiting
    /// on the user, so typing is the answer and nothing else ends it: not time,
    /// not a title change. It becomes `.idle` -- if Claude carries on, its next
    /// hook says `.working`, and if the user interrupted it, no hook comes and
    /// idle is what it is. Returns true if the state changed.
    @discardableResult
    func clearWaitingOnUserInput(for surfaceID: UUID) -> Bool {
        guard let monttyID = surfaceToMonttyID[surfaceID],
              activityStates[monttyID] == .waiting else { return false }
        activityStates[monttyID] = .idle
        activityWaitingSince.removeValue(forKey: monttyID)
        waitingReasons.removeValue(forKey: monttyID)
        return true
    }

    init(
        id: UUID = UUID(),
        name: String = "",
        autoName: String = "",
        position: Int = 0,
        surfaceID: UUID = UUID()
    ) {
        self.id = id
        self.name = name
        self.autoName = autoName
        self.position = position
        let leaf = SurfaceLeaf(surfaceID: surfaceID)
        self.splitRoot = .leaf(leaf)
        self.focusedLeafID = leaf.id
    }

    /// Init for session restoration with a pre-built split tree.
    init(
        id: UUID,
        name: String,
        position: Int
    ) {
        self.id = id
        self.name = name
        self.autoName = ""
        self.position = position
        self.splitRoot = .leaf(SurfaceLeaf())
        self.focusedLeafID = nil
    }
}
