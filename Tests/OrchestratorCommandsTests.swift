// ABOUTME: Tests what an orchestrator tab may do to the others: list every tab across every
// ABOUTME: window, pick the pane to read, and decide which tab may be closed.
import Foundation
import Testing
@testable import montty_unit

@Suite struct OrchestratorCommandsTests {
    private struct Fixture {
        let useCases: WindowUseCases
        let first: WindowModel
        let second: WindowModel
        let boss: Tab
        let ticket: Tab
        let plan: Tab
    }

    private func pane(_ tab: Tab, _ monttyID: String) -> UUID {
        let surfaceID = tab.allSurfaceIDs[0]
        tab.surfaceToMonttyID[surfaceID] = monttyID
        return surfaceID
    }

    /// Window one holds the orchestrator and a ticket tab; window two holds a plan tab.
    private func makeFixture() -> Fixture {
        let useCases = WindowUseCases(registry: WindowRegistry())
        let first = useCases.registry.add(WindowModel())
        let second = useCases.registry.add(WindowModel())
        let boss = Tab(name: "boss", position: 0, surfaceID: UUID())
        let ticket = Tab(name: "ABC-1-ticket", position: 1, surfaceID: UUID())
        let plan = Tab(name: "ABC-2-plan", position: 0, surfaceID: UUID())
        first.tabStore.append(tab: boss)
        first.tabStore.append(tab: ticket)
        second.tabStore.append(tab: plan)
        _ = pane(boss, "BOSS")
        _ = pane(ticket, "TICKET")
        _ = pane(plan, "PLAN")
        boss.isOrchestrator = true
        return Fixture(useCases: useCases, first: first, second: second, boss: boss, ticket: ticket, plan: plan)
    }

    private let noGit: (String) -> GitInfo? = { _ in nil }

    // MARK: who may ask

    @Test func aPlainTabMayNotListReadOrClose() {
        let fixture = makeFixture()
        let useCases = fixture.useCases

        #expect(useCases.listTabs(callerMonttyID: "TICKET", gitInfoProvider: noGit).error == .notOrchestrator)
        #expect(useCases.readTarget(callerMonttyID: "TICKET", TabReadRequest(tab: "boss")).error == .notOrchestrator)
        #expect(useCases.closeTarget(callerMonttyID: "TICKET", TabCloseRequest(tab: "boss")).error == .notOrchestrator)
    }

    // MARK: list

    @Test func listsEveryTabInEveryWindowInWindowThenTabOrder() throws {
        let fixture = makeFixture()

        let entries = try fixture.useCases.listTabs(callerMonttyID: "BOSS", gitInfoProvider: noGit).get()

        #expect(entries.map(\.name) == ["boss", "ABC-1-ticket", "ABC-2-plan"])
        #expect(entries[0].windowID == fixture.first.id.uuidString)
        #expect(entries[2].windowID == fixture.second.id.uuidString)
    }

    @Test func anEntryCarriesTheTabsIdentityAndText() throws {
        let fixture = makeFixture()
        fixture.ticket.mission = "Write the ticket"
        fixture.ticket.statusText = "Drafting"

        let entries = try fixture.useCases.listTabs(callerMonttyID: "BOSS", gitInfoProvider: noGit).get()
        let entry = try #require(entries.first { $0.name == "ABC-1-ticket" })

        #expect(entry.tabID == fixture.ticket.id.uuidString)
        #expect(entry.mission == "Write the ticket")
        #expect(entry.statusText == "Drafting")
        #expect(entry.surfaces == ["TICKET"])
        #expect(entry.isOrchestrator == false)
        #expect(entries[0].isOrchestrator)
    }

    @Test func emptyTextIsReportedAsAbsent() throws {
        let fixture = makeFixture()
        let entries = try fixture.useCases.listTabs(callerMonttyID: "BOSS", gitInfoProvider: noGit).get()
        #expect(entries[1].mission == nil)
        #expect(entries[1].statusText == nil)
    }

    @Test func activityIsTheMostUrgentStateAmongThePanes() throws {
        let fixture = makeFixture()
        let second = SurfaceLeaf()
        fixture.ticket.splitRoot = .split(SplitBranch(
            orientation: .horizontal,
            first: fixture.ticket.splitRoot, second: .leaf(second)
        ))
        fixture.ticket.surfaceToMonttyID[second.surfaceID] = "TICKET-2"
        fixture.ticket.activityStates["TICKET"] = .working
        fixture.ticket.activityStates["TICKET-2"] = .waiting

        let entries = try fixture.useCases.listTabs(callerMonttyID: "BOSS", gitInfoProvider: noGit).get()
        let entry = try #require(entries.first { $0.name == "ABC-1-ticket" })

        #expect(entry.activity == "waiting")
        #expect(entry.surfaces == ["TICKET", "TICKET-2"])
    }

    @Test func aTabWithNoSessionHasNoActivity() throws {
        let fixture = makeFixture()
        let entries = try fixture.useCases.listTabs(callerMonttyID: "BOSS", gitInfoProvider: noGit).get()
        #expect(entries[1].activity == nil)
    }

    @Test func aWaitingTabReportsSinceWhenAndWhy() throws {
        let fixture = makeFixture()
        let since = Date(timeIntervalSince1970: 5_000)
        fixture.plan.activityStates["PLAN"] = .waiting
        fixture.plan.activityWaitingSince["PLAN"] = since
        fixture.plan.waitingReasons["PLAN"] = "Needs permission to use Bash"

        let entries = try fixture.useCases.listTabs(callerMonttyID: "BOSS", gitInfoProvider: noGit).get()
        let entry = try #require(entries.first { $0.name == "ABC-2-plan" })

        #expect(entry.waitingSince == since)
        #expect(entry.waitingReason == "Needs permission to use Bash")
    }

    @Test func aTabThatIsNotWaitingReportsNeither() throws {
        let fixture = makeFixture()
        fixture.plan.activityStates["PLAN"] = .working
        fixture.plan.waitingReasons["PLAN"] = "stale"

        let entries = try fixture.useCases.listTabs(callerMonttyID: "BOSS", gitInfoProvider: noGit).get()
        let entry = try #require(entries.first { $0.name == "ABC-2-plan" })

        #expect(entry.waitingSince == nil)
        #expect(entry.waitingReason == nil)
    }

    @Test func gitComesFromTheFocusedPanesDirectory() throws {
        let fixture = makeFixture()
        let surfaceID = fixture.plan.allSurfaceIDs[0]
        fixture.plan.surfaceDirectories[surfaceID] = "/work/alpha"
        fixture.plan.focusedLeafID = SplitTree.allLeaves(node: fixture.plan.splitRoot).first?.id
        let git: (String) -> GitInfo? = { path in
            path == "/work/alpha"
                ? GitInfo(repoName: "alpha", branchName: "abc-2", worktreeName: "wt", repoPath: "/work/alpha")
                : nil
        }

        let entries = try fixture.useCases.listTabs(callerMonttyID: "BOSS", gitInfoProvider: git).get()
        let entry = try #require(entries.first { $0.name == "ABC-2-plan" })

        #expect(entry.directory == "/work/alpha")
        #expect(entry.git == TabListEntry.Git(repoName: "alpha", branch: "abc-2", worktree: "wt"))
        #expect(entries[0].git == nil)
    }

    // MARK: naming a tab

    private func target(_ useCases: WindowUseCases, _ ref: String) -> Result<ReadTarget, ControlError> {
        useCases.readTarget(callerMonttyID: "BOSS", TabReadRequest(tab: ref))
    }

    @Test func aTabIsNamedByItsId() throws {
        let fixture = makeFixture()
        let found = try target(fixture.useCases, fixture.plan.id.uuidString).get()
        #expect(found.tabID == fixture.plan.id)
    }

    @Test func anIdIsCaseInsensitive() throws {
        let fixture = makeFixture()
        let found = try target(fixture.useCases, fixture.plan.id.uuidString.lowercased()).get()
        #expect(found.tabID == fixture.plan.id)
    }

    @Test func aTabIsNamedByAUniqueIdPrefixOfEightOrMoreCharacters() throws {
        let fixture = makeFixture()
        let prefix = String(fixture.plan.id.uuidString.prefix(8))
        #expect(try target(fixture.useCases, prefix).get().tabID == fixture.plan.id)
    }

    @Test func aTabIsNamedByItsExactName() throws {
        let fixture = makeFixture()
        #expect(try target(fixture.useCases, "ABC-2-plan").get().tabID == fixture.plan.id)
    }

    @Test func aNameIsMatchedExactlyNotByPrefix() {
        let fixture = makeFixture()
        #expect(target(fixture.useCases, "ABC-2").error == .unknownTab)
    }

    @Test func aTabThatDoesNotExistIsUnknown() {
        let fixture = makeFixture()
        #expect(target(fixture.useCases, "nope").error == .unknownTab)
        #expect(target(fixture.useCases, UUID().uuidString).error == .unknownTab)
    }

    @Test func twoTabsWithTheSameNameAreAmbiguousEvenAcrossWindows() {
        let fixture = makeFixture()
        let twin = Tab(name: "ABC-2-plan", position: 1, surfaceID: UUID())
        fixture.first.tabStore.append(tab: twin)

        #expect(target(fixture.useCases, "ABC-2-plan").error == .ambiguousTab)
    }

    // MARK: read

    @Test func readsTheFocusedPaneByDefault() throws {
        let fixture = makeFixture()
        let focused = fixture.plan.allSurfaceIDs[0]
        fixture.plan.focusedLeafID = SplitTree.allLeaves(node: fixture.plan.splitRoot).first?.id

        let found = try target(fixture.useCases, "ABC-2-plan").get()

        #expect(found.surfaceID == focused)
        #expect(found.monttyID == "PLAN")
    }

    @Test func readsANamedPaneOfThatTab() throws {
        let fixture = makeFixture()
        let second = SurfaceLeaf()
        fixture.plan.splitRoot = .split(SplitBranch(
            orientation: .horizontal,
            first: fixture.plan.splitRoot, second: .leaf(second)
        ))
        fixture.plan.surfaceToMonttyID[second.surfaceID] = "PLAN-2"

        let request = TabReadRequest(tab: "ABC-2-plan", surface: "PLAN-2")
        let found = try fixture.useCases.readTarget(callerMonttyID: "BOSS", request).get()

        #expect(found.surfaceID == second.surfaceID)
    }

    @Test func aPaneOfAnotherTabIsNotReadThroughThisOne() {
        let fixture = makeFixture()
        let request = TabReadRequest(tab: "ABC-2-plan", surface: "TICKET")
        #expect(fixture.useCases.readTarget(callerMonttyID: "BOSS", request).error == .unknownSurface)
    }

    @Test func anOrchestratorMayReadItself() throws {
        let fixture = makeFixture()
        #expect(try target(fixture.useCases, "boss").get().tabID == fixture.boss.id)
    }

    // MARK: close

    private func closing(_ ref: String, force: Bool = false, in fixture: Fixture) -> Result<UUID, ControlError> {
        fixture.useCases.closeTarget(callerMonttyID: "BOSS", TabCloseRequest(tab: ref, force: force))
    }

    @Test func closesAnIdleTabInAnotherWindow() throws {
        let fixture = makeFixture()
        fixture.plan.activityStates["PLAN"] = .idle
        #expect(try closing("ABC-2-plan", in: fixture).get() == fixture.plan.id)
    }

    @Test func closesATabWithNoSessionAtAll() throws {
        let fixture = makeFixture()
        #expect(try closing("ABC-1-ticket", in: fixture).get() == fixture.ticket.id)
    }

    @Test func closesAWaitingTab() throws {
        let fixture = makeFixture()
        fixture.plan.activityStates["PLAN"] = .waiting
        #expect(try closing("ABC-2-plan", in: fixture).get() == fixture.plan.id)
    }

    @Test func refusesAWorkingTabUnlessForced() throws {
        let fixture = makeFixture()
        fixture.plan.activityStates["PLAN"] = .working

        #expect(closing("ABC-2-plan", in: fixture).error == .tabIsWorking)
        #expect(try closing("ABC-2-plan", force: true, in: fixture).get() == fixture.plan.id)
    }

    @Test func aTabIsWorkingWhenAnyPaneIs() {
        let fixture = makeFixture()
        let second = SurfaceLeaf()
        fixture.plan.splitRoot = .split(SplitBranch(
            orientation: .horizontal,
            first: fixture.plan.splitRoot, second: .leaf(second)
        ))
        fixture.plan.surfaceToMonttyID[second.surfaceID] = "PLAN-2"
        fixture.plan.activityStates["PLAN"] = .idle
        fixture.plan.activityStates["PLAN-2"] = .working

        #expect(closing("ABC-2-plan", in: fixture).error == .tabIsWorking)
    }

    @Test func refusesToCloseItsOwnTabEvenForced() {
        let fixture = makeFixture()
        #expect(closing("boss", force: true, in: fixture).error == .cannotCloseOwnTab)
    }

    @Test func refusesAnUnknownOrAmbiguousTab() {
        let fixture = makeFixture()
        #expect(closing("nope", in: fixture).error == .unknownTab)
    }

    @Test func decidingToCloseChangesNothingItself() {
        let fixture = makeFixture()
        _ = closing("ABC-2-plan", in: fixture)
        #expect(fixture.second.tabStore.tabs.count == 1)
    }
}

private extension Result {
    var error: Failure? {
        if case .failure(let error) = self { return error }
        return nil
    }
}
