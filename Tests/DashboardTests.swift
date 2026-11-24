// ABOUTME: Tests the dashboard's data: the snapshot of every tab across every window and how it
// ABOUTME: is ordered, the event feed and orchestrator panel, and what survives a restart.
import Foundation
import Testing
@testable import montty_unit

@Suite struct DashboardTests {
    private struct Fixture {
        let useCases: WindowUseCases
        let first: WindowModel
        let second: WindowModel
        let boss: Tab
        let alpha: Tab
        let beta: Tab
    }

    private func pane(_ tab: Tab, _ monttyID: String) {
        tab.surfaceToMonttyID[tab.allSurfaceIDs[0]] = monttyID
    }

    /// Window one holds the orchestrator and tab A; window two holds tab B.
    private func makeFixture() -> Fixture {
        let useCases = WindowUseCases(registry: WindowRegistry())
        let first = useCases.registry.add(WindowModel())
        let second = useCases.registry.add(WindowModel())
        let boss = Tab(name: "boss", position: 0, surfaceID: UUID())
        let alpha = Tab(name: "alpha", position: 1, surfaceID: UUID())
        let beta = Tab(name: "beta", position: 0, surfaceID: UUID())
        first.tabStore.append(tab: boss)
        first.tabStore.append(tab: alpha)
        second.tabStore.append(tab: beta)
        pane(boss, "BOSS")
        pane(alpha, "A")
        pane(beta, "B")
        boss.isOrchestrator = true
        return Fixture(useCases: useCases, first: first, second: second, boss: boss, alpha: alpha, beta: beta)
    }

    private let noGit: (String) -> GitInfo? = { _ in nil }
    private let now = Date(timeIntervalSince1970: 10_000)

    private func snapshot(
        _ fixture: Fixture, colorHex: @escaping (Tab) -> String? = { _ in nil }
    ) -> DashboardSnapshot {
        fixture.useCases.dashboardSnapshot(colorHex: colorHex, gitInfoProvider: noGit, now: now)
    }

    // MARK: rows

    @Test func hasARowForEveryTabInEveryWindow() {
        let rows = snapshot(makeFixture()).tabs
        #expect(Set(rows.map(\.name)) == ["boss", "alpha", "beta"])
    }

    @Test func aRowCarriesTheTabsWindowNumberStartingAtOne() throws {
        let rows = snapshot(makeFixture()).tabs
        #expect(try #require(rows.first { $0.name == "alpha" }).windowNumber == 1)
        #expect(try #require(rows.first { $0.name == "beta" }).windowNumber == 2)
    }

    @Test func aRowCarriesTheTabsTextAndRole() throws {
        let fixture = makeFixture()
        fixture.alpha.mission = "Write the ticket"
        fixture.alpha.statusText = "Drafting"

        let row = try #require(snapshot(fixture).tabs.first { $0.name == "alpha" })

        #expect(row.tabID == fixture.alpha.id.uuidString)
        #expect(row.mission == "Write the ticket")
        #expect(row.statusText == "Drafting")
        #expect(row.isOrchestrator == false)
        #expect(try #require(snapshot(fixture).tabs.first { $0.name == "boss" }).isOrchestrator)
    }

    @Test func aRowCarriesTheColorTheShellResolvedForItsTab() throws {
        let fixture = makeFixture()
        let rows = snapshot(fixture) { $0.name == "alpha" ? "#3b82f6" : nil }.tabs

        #expect(try #require(rows.first { $0.name == "alpha" }).colorHex == "#3b82f6")
        #expect(try #require(rows.first { $0.name == "beta" }).colorHex == nil)
    }

    @Test func aWaitingRowSaysSinceWhenAndWhy() throws {
        let fixture = makeFixture()
        let since = Date(timeIntervalSince1970: 9_000)
        fixture.alpha.activityStates["A"] = .waiting
        fixture.alpha.activityWaitingSince["A"] = since
        fixture.alpha.waitingReasons["A"] = "Needs permission to use Bash"

        let row = try #require(snapshot(fixture).tabs.first { $0.name == "alpha" })

        #expect(row.activity == "waiting")
        #expect(row.waitingSince == since)
        #expect(row.waitingReason == "Needs permission to use Bash")
    }

    // MARK: ordering

    private func names(_ snapshot: DashboardSnapshot) -> [String] { snapshot.tabs.map(\.name) }

    @Test func waitingComesBeforeIdleBeforeWorkingBeforeNoSession() {
        let fixture = makeFixture()
        fixture.boss.activityStates["BOSS"] = .working
        fixture.alpha.activityStates["A"] = .idle
        fixture.beta.activityStates["B"] = .waiting

        #expect(names(snapshot(fixture)) == ["beta", "alpha", "boss"])
    }

    @Test func tabsWithNoSessionComeLast() {
        let fixture = makeFixture()
        fixture.beta.activityStates["B"] = .working

        #expect(names(snapshot(fixture)) == ["beta", "boss", "alpha"])
    }

    @Test func amongTiesWindowThenTabOrderHolds() {
        let fixture = makeFixture()
        #expect(names(snapshot(fixture)) == ["boss", "alpha", "beta"])
    }

    @Test func theLongestWaitingComesFirstAmongTheWaiting() {
        let fixture = makeFixture()
        fixture.boss.activityStates["BOSS"] = .waiting
        fixture.boss.activityWaitingSince["BOSS"] = Date(timeIntervalSince1970: 9_900)
        fixture.beta.activityStates["B"] = .waiting
        fixture.beta.activityWaitingSince["B"] = Date(timeIntervalSince1970: 9_000)

        #expect(names(snapshot(fixture)).prefix(2) == ["beta", "boss"])
    }

    // MARK: counts

    @Test func countsTabsByTheirMostUrgentActivity() {
        let fixture = makeFixture()
        fixture.boss.activityStates["BOSS"] = .working
        fixture.alpha.activityStates["A"] = .waiting
        fixture.beta.activityStates["B"] = .waiting

        let counts = snapshot(fixture).counts

        #expect(counts == DashboardSnapshot.Counts(waiting: 2, idle: 0, working: 1, none: 0))
    }

    @Test func countsTabsWithNoSessionApart() {
        #expect(snapshot(makeFixture()).counts == DashboardSnapshot.Counts(waiting: 0, idle: 0, working: 0, none: 3))
    }

    // MARK: encoding

    @Test func encodesToSnakeCaseJsonWithDatesAsText() throws {
        let fixture = makeFixture()
        fixture.alpha.activityStates["A"] = .waiting
        fixture.alpha.activityWaitingSince["A"] = Date(timeIntervalSince1970: 0)
        fixture.useCases.dashboard.panelHTML = "<p>hi</p>"

        let data = try snapshot(fixture).encoded()
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let tabs = try #require(root["tabs"] as? [[String: Any]])

        #expect(root["panel_html"] as? String == "<p>hi</p>")
        #expect(root["generated_at"] as? String == "1970-01-01T02:46:40Z")
        #expect(tabs[0]["tab_id"] as? String == fixture.alpha.id.uuidString)
        #expect(tabs[0]["waiting_since"] as? String == "1970-01-01T00:00:00Z")
        #expect((root["counts"] as? [String: Int])?["waiting"] == 1)
    }

    // MARK: events

    @Test func eventsKeepTheNewestFiftyNewestFirst() {
        let state = DashboardState()
        for index in 1...60 { state.record("event \(index)", at: Date(timeIntervalSince1970: Double(index))) }

        #expect(state.events.count == DashboardState.maxEvents)
        #expect(state.events.first?.text == "event 60")
        #expect(state.events.last?.text == "event 11")
    }

    @Test func eventTextIsOneLineAndCapped() {
        let state = DashboardState()
        state.record("two\nlines")
        state.record(String(repeating: "x", count: 500))

        #expect(state.events[1].text == "two lines")
        #expect(state.events[0].text.count == TabText.maxCharacters)
    }

    @Test func anEmptyEventIsDropped() {
        let state = DashboardState()
        state.record("  \n ")
        #expect(state.events.isEmpty)
    }

    @Test func openingATabRecordsAnEvent() {
        let fixture = makeFixture()
        _ = fixture.useCases.openTab(NewTab(name: "ABC-1-plan"), fromMonttyID: "BOSS")

        #expect(fixture.useCases.dashboard.events.first?.text == "Opened tab ABC-1-plan")
    }

    @Test func aRefusedOpenRecordsNothing() {
        let fixture = makeFixture()
        _ = fixture.useCases.openTab(NewTab(name: "x"), fromMonttyID: "NOBODY")
        #expect(fixture.useCases.dashboard.events.isEmpty)
    }

    // MARK: the orchestrator's panel and feed

    @Test func anOrchestratorSetsThePanelAndTheSessionIsSaved() throws {
        let fixture = makeFixture()

        let outcome = try fixture.useCases.setDashboardPanel(callerMonttyID: "BOSS", html: "<h1>Plan</h1>").get()

        #expect(fixture.useCases.dashboard.panelHTML == "<h1>Plan</h1>")
        #expect(outcome.save)
    }

    @Test func aPlainTabMayNotSetThePanel() {
        let fixture = makeFixture()
        let result = fixture.useCases.setDashboardPanel(callerMonttyID: "A", html: "x")

        #expect(result.failure == .notOrchestrator)
        #expect(fixture.useCases.dashboard.panelHTML == "")
    }

    @Test func aPanelOverTheLimitIsRefusedAndTheOldOneKept() {
        let fixture = makeFixture()
        fixture.useCases.dashboard.panelHTML = "old"
        let big = String(repeating: "a", count: DashboardState.maxPanelBytes + 1)

        #expect(fixture.useCases.setDashboardPanel(callerMonttyID: "BOSS", html: big).failure == .panelTooLarge)
        #expect(fixture.useCases.dashboard.panelHTML == "old")
    }

    @Test func thePanelLimitCountsBytesNotCharacters() {
        let fixture = makeFixture()
        let emoji = String(repeating: "🚀", count: DashboardState.maxPanelBytes / 4 + 1)
        #expect(fixture.useCases.setDashboardPanel(callerMonttyID: "BOSS", html: emoji).failure == .panelTooLarge)
    }

    @Test func clearingEmptiesThePanel() throws {
        let fixture = makeFixture()
        fixture.useCases.dashboard.panelHTML = "x"

        let outcome = try fixture.useCases.clearDashboardPanel(callerMonttyID: "BOSS").get()

        #expect(fixture.useCases.dashboard.panelHTML == "")
        #expect(outcome.save)
    }

    @Test func anOrchestratorAddsAnEventAPlainTabMayNot() throws {
        let fixture = makeFixture()
        _ = try fixture.useCases.addDashboardEvent(callerMonttyID: "BOSS", text: "ABC-1 moved to review").get()

        #expect(fixture.useCases.dashboard.events.first?.text == "ABC-1 moved to review")
        #expect(fixture.useCases.addDashboardEvent(callerMonttyID: "A", text: "x").failure == .notOrchestrator)
    }

    @Test func anOrchestratorOpensTheDashboardAPlainTabMayNot() throws {
        let fixture = makeFixture()

        let outcome = try fixture.useCases.openDashboard(callerMonttyID: "BOSS").get()

        #expect(outcome.openDashboard)
        #expect(fixture.useCases.dashboard.isOpen)
        #expect(fixture.useCases.openDashboard(callerMonttyID: "A").failure == .notOrchestrator)
    }

    @Test func theUserOpensItFromTheMenuWithNoRoleNeeded() {
        let fixture = makeFixture()
        let outcome = fixture.useCases.showDashboard()

        #expect(outcome.openDashboard)
        #expect(fixture.useCases.dashboard.isOpen)
    }

    @Test func closingTheWindowRemembersWhereItStoodAndSaves() {
        let fixture = makeFixture()
        _ = fixture.useCases.showDashboard()
        let frame = WindowFrame(x: 10, y: 20, width: 800, height: 600)

        let outcome = fixture.useCases.dashboardWindowDidClose(frame: frame)

        #expect(fixture.useCases.dashboard.isOpen == false)
        #expect(fixture.useCases.dashboard.frame == frame)
        #expect(outcome.save)
    }

    // MARK: staying current

    @Test func twoSnapshotsOfTheSameStateDifferOnlyInTheirTimestamp() {
        let fixture = makeFixture()
        let earlier = fixture.useCases.dashboardSnapshot(colorHex: { _ in nil }, gitInfoProvider: noGit, now: now)
        let later = fixture.useCases.dashboardSnapshot(
            colorHex: { _ in nil }, gitInfoProvider: noGit, now: now.addingTimeInterval(60)
        )

        #expect(earlier != later)
        #expect(earlier.sameContent(as: later))
    }

    @Test func aChangeToATabIsNotTheSameContent() {
        let fixture = makeFixture()
        let before = snapshot(fixture)
        fixture.alpha.statusText = "Now reviewing"

        #expect(!before.sameContent(as: snapshot(fixture)))
    }

    @Test func aNewEventOrPanelIsNotTheSameContent() {
        let fixture = makeFixture()
        let before = snapshot(fixture)
        fixture.useCases.dashboard.record("something happened")
        let withEvent = snapshot(fixture)
        fixture.useCases.dashboard.panelHTML = "<p>new</p>"

        #expect(!before.sameContent(as: withEvent))
        #expect(!withEvent.sameContent(as: snapshot(fixture)))
    }

    @Test func quittingWithTheDashboardOpenDoesNotRecordItAsClosed() {
        let fixture = makeFixture()
        _ = fixture.useCases.showDashboard()
        _ = fixture.useCases.applicationShouldTerminate()

        // AppKit closes every window as part of quitting, this one included.
        let outcome = fixture.useCases.dashboardWindowDidClose(frame: WindowFrame(x: 0, y: 0, width: 1, height: 1))

        #expect(fixture.useCases.dashboard.isOpen)
        #expect(outcome == WindowOutcome())
    }

    // MARK: restart

    private func saved(_ useCases: WindowUseCases) -> SessionSnapshot {
        useCases.snapshot(
            surfaceTint: SurfaceTintSettings(enabled: true, strength: SurfaceTintStrength.default),
            compactTabs: false, repoColorOverrides: [:], frames: [:], directories: [:]
        )
    }

    @Test func theSessionKeepsWhetherItWasOpenWhereItStoodAndThePanel() throws {
        let fixture = makeFixture()
        _ = fixture.useCases.showDashboard()
        fixture.useCases.dashboard.frame = WindowFrame(x: 1, y: 2, width: 300, height: 400)
        fixture.useCases.dashboard.panelHTML = "<p>kept</p>"
        fixture.useCases.dashboard.record("not kept")

        let decoded = try JSONDecoder().decode(
            SessionSnapshot.self, from: JSONEncoder().encode(saved(fixture.useCases))
        )

        #expect(decoded.dashboard == DashboardSession(
            isOpen: true, frame: WindowFrame(x: 1, y: 2, width: 300, height: 400), panelHTML: "<p>kept</p>"
        ))
    }

    @Test func aSessionSavedBeforeTheDashboardExistedLoadsWithNone() throws {
        let json = #"{"version":4,"windows":[]}"#
        #expect(try JSONDecoder().decode(SessionSnapshot.self, from: Data(json.utf8)).dashboard == nil)
    }

    @Test func restoreReopensItAndGivesBackThePanel() {
        let leaf = SurfaceLeaf()
        let tab = TabSnapshot(
            tabID: UUID(), name: "t", position: 0, focusedLeafID: leaf.id,
            splitLayout: .leaf(leaf), leafDirectories: [:]
        )
        let window = WindowSnapshot(
            windowID: UUID(), frame: WindowFrame(x: 0, y: 0, width: 800, height: 600),
            sidebarWidth: 200, activeTabID: tab.tabID, tabs: [tab]
        )
        var snapshot = SessionSnapshot(windows: [window])
        snapshot.dashboard = DashboardSession(
            isOpen: true, frame: WindowFrame(x: 5, y: 6, width: 700, height: 500), panelHTML: "<p>back</p>"
        )
        let useCases = WindowUseCases(registry: WindowRegistry())

        let outcome = useCases.restore(snapshot)

        #expect(outcome.openDashboard)
        #expect(useCases.dashboard.panelHTML == "<p>back</p>")
        #expect(useCases.dashboard.frame == WindowFrame(x: 5, y: 6, width: 700, height: 500))
    }

    @Test func restoreLeavesAClosedDashboardClosed() {
        let useCases = WindowUseCases(registry: WindowRegistry())
        var snapshot = SessionSnapshot()
        snapshot.dashboard = DashboardSession(isOpen: false, frame: nil, panelHTML: "")

        #expect(useCases.restore(snapshot).openDashboard == false)
    }
}

private extension Result {
    var failure: Failure? {
        if case .failure(let error) = self { return error }
        return nil
    }
}
