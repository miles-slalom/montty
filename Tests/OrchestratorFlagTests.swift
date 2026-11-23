// ABOUTME: Tests the orchestrator flag on a tab: only the user sets it, it is saved with the
// ABOUTME: session, it is reported by info, and a command that needs it checks it.
import Foundation
import Testing
@testable import montty_unit

@Suite struct OrchestratorFlagTests {
    private struct Fixture {
        let useCases: WindowUseCases
        let plain: Tab
        let boss: Tab
    }

    /// Two tabs in one window, each with a pane the CLI can speak for.
    private func makeFixture() -> Fixture {
        let useCases = WindowUseCases(registry: WindowRegistry())
        let window = useCases.registry.add(WindowModel())
        let plain = Tab(position: 0, surfaceID: UUID())
        let boss = Tab(position: 1, surfaceID: UUID())
        window.tabStore.append(tab: plain)
        window.tabStore.append(tab: boss)
        plain.surfaceToMonttyID[plain.allSurfaceIDs[0]] = "PLAIN"
        boss.surfaceToMonttyID[boss.allSurfaceIDs[0]] = "BOSS"
        return Fixture(useCases: useCases, plain: plain, boss: boss)
    }

    // MARK: setting it

    @Test func aTabIsNotAnOrchestratorUntilMadeOne() {
        #expect(Tab().isOrchestrator == false)
    }

    @Test func makingATabAnOrchestratorSavesTheSession() {
        let fixture = makeFixture()

        let outcome = fixture.useCases.setOrchestrator(tabID: fixture.boss.id, true)

        #expect(fixture.boss.isOrchestrator)
        #expect(outcome.save)
    }

    @Test func itCanBeTurnedBackOff() {
        let fixture = makeFixture()
        _ = fixture.useCases.setOrchestrator(tabID: fixture.boss.id, true)

        _ = fixture.useCases.setOrchestrator(tabID: fixture.boss.id, false)

        #expect(fixture.boss.isOrchestrator == false)
    }

    @Test func aTabThatIsNotThereChangesNothingAndSavesNothing() {
        let fixture = makeFixture()

        let outcome = fixture.useCases.setOrchestrator(tabID: UUID(), true)

        #expect(outcome == WindowOutcome())
        #expect(fixture.plain.isOrchestrator == false)
    }

    @Test func settingItOnlyTouchesThatTab() {
        let fixture = makeFixture()
        _ = fixture.useCases.setOrchestrator(tabID: fixture.boss.id, true)
        #expect(fixture.plain.isOrchestrator == false)
    }

    // MARK: checking it

    @Test func anOrchestratorsPaneIsAuthorizedAndGetsItsTab() throws {
        let fixture = makeFixture()
        _ = fixture.useCases.setOrchestrator(tabID: fixture.boss.id, true)

        let caller = try fixture.useCases.requireOrchestrator(callerMonttyID: "BOSS").get()

        #expect(caller.tab.id == fixture.boss.id)
    }

    @Test func aPlainTabsPaneIsRefused() {
        let fixture = makeFixture()
        #expect(fixture.useCases.requireOrchestrator(callerMonttyID: "PLAIN").error == .notOrchestrator)
    }

    @Test func aPaneThatIsGoneIsRefusedAsUnknown() {
        let fixture = makeFixture()
        #expect(fixture.useCases.requireOrchestrator(callerMonttyID: "GONE").error == .unknownSurface)
    }

    @Test func aTabThatStopsBeingAnOrchestratorLosesTheAuthority() {
        let fixture = makeFixture()
        _ = fixture.useCases.setOrchestrator(tabID: fixture.boss.id, true)
        _ = fixture.useCases.setOrchestrator(tabID: fixture.boss.id, false)

        #expect(fixture.useCases.requireOrchestrator(callerMonttyID: "BOSS").error == .notOrchestrator)
    }

    @Test func theRefusalReadsAsAMessageForTheCaller() {
        #expect(ControlError.notOrchestrator.rawValue == "not an orchestrator tab")
    }

    // MARK: saved with the session

    @Test func itRoundTripsThroughTheSnapshot() throws {
        let leaf = SurfaceLeaf()
        let saved = TabSnapshot(
            tabID: UUID(), name: "t", position: 0, focusedLeafID: leaf.id,
            splitLayout: .leaf(leaf), leafDirectories: [:], isOrchestrator: true
        )
        let decoded = try JSONDecoder().decode(TabSnapshot.self, from: JSONEncoder().encode(saved))
        #expect(decoded.isOrchestrator)
    }

    @Test func aTabSavedBeforeTheFlagExistedIsNotAnOrchestrator() throws {
        let leaf = SurfaceLeaf()
        let layout = try String(data: JSONEncoder().encode(SplitNode.leaf(leaf)), encoding: .utf8) ?? ""
        let json = """
        {"tabID":"\(UUID().uuidString)","name":"old","position":0,
         "splitLayout":\(layout),"leafDirectories":[]}
        """
        let decoded = try JSONDecoder().decode(TabSnapshot.self, from: Data(json.utf8))
        #expect(decoded.isOrchestrator == false)
    }

    @Test func restoreGivesTheFlagBack() {
        let leaf = SurfaceLeaf()
        let saved = TabSnapshot(
            tabID: UUID(), name: "t", position: 0, focusedLeafID: leaf.id,
            splitLayout: .leaf(leaf), leafDirectories: [:], isOrchestrator: true
        )
        let window = WindowSnapshot(
            windowID: UUID(), frame: WindowFrame(x: 0, y: 0, width: 800, height: 600),
            sidebarWidth: 200, activeTabID: saved.tabID, tabs: [saved]
        )
        let useCases = WindowUseCases(registry: WindowRegistry())
        _ = useCases.restore(SessionSnapshot(windows: [window]))

        #expect(useCases.registry.windows.first?.tabStore.tabs.first?.isOrchestrator == true)
    }

    @Test func buildingASnapshotCarriesTheFlag() {
        let fixture = makeFixture()
        _ = fixture.useCases.setOrchestrator(tabID: fixture.boss.id, true)

        let snapshot = SessionSnapshotBuilder.snapshot(
            windows: fixture.useCases.registry.windows, keyWindowID: nil,
            surfaceTint: SurfaceTintSettings(enabled: true, strength: SurfaceTintStrength.default),
            repoColorOverrides: [:],
            environment: SessionEnvironment(
                frame: { _ in WindowFrame(x: 0, y: 0, width: 0, height: 0) },
                directory: { _ in nil }
            )
        )
        let tabs = snapshot.windows[0].tabs
        #expect(tabs.map(\.isOrchestrator) == [false, true])
    }

    // MARK: reported by info

    @Test func infoReportsWhetherTheTabIsAnOrchestrator() {
        let target = SurfaceRef(monttyID: "M", surfaceID: UUID(), leafID: UUID(), tabID: UUID(), directory: nil)
        var state = ControlState(
            tabName: "", displayName: "t", surfaceColorOverrides: [:], tabColorOverride: nil,
            repoColorOverrides: [:], activityStates: [:], activityWaitingSince: [:],
            surfaceResumeCommands: [:]
        )
        state.isOrchestrator = true

        guard case .read(let info) = ControlService.apply(.info, target: target, to: &state) else {
            Issue.record("info should read")
            return
        }
        #expect(info.isOrchestrator)
    }
}

private extension Result {
    var error: Failure? {
        if case .failure(let error) = self { return error }
        return nil
    }
}
