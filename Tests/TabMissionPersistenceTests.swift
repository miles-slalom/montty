// ABOUTME: Tests that a tab's mission and status text survive a session save and restore,
// ABOUTME: and that a session written before they existed still loads.
import Foundation
import Testing

@Suite struct TabMissionPersistenceTests {
    @Test func roundTripsThroughTheSnapshot() throws {
        let leaf = SurfaceLeaf()
        let tab = TabSnapshot(
            tabID: UUID(), name: "t", position: 0, focusedLeafID: leaf.id,
            splitLayout: .leaf(leaf), leafDirectories: [:],
            mission: "Write the ticket", statusText: "Waiting on the reviewer"
        )
        let decoded = try JSONDecoder().decode(TabSnapshot.self, from: JSONEncoder().encode(tab))

        #expect(decoded.mission == "Write the ticket")
        #expect(decoded.statusText == "Waiting on the reviewer")
    }

    @Test func aTabWrittenBeforeTheyExistedLoadsWithBothEmpty() throws {
        let leaf = SurfaceLeaf()
        let layout = try String(data: JSONEncoder().encode(SplitNode.leaf(leaf)), encoding: .utf8) ?? ""
        let json = """
        {"tabID":"\(UUID().uuidString)","name":"old","position":0,
         "splitLayout":\(layout),"leafDirectories":[]}
        """
        let decoded = try JSONDecoder().decode(TabSnapshot.self, from: Data(json.utf8))

        #expect(decoded.mission == "")
        #expect(decoded.statusText == "")
    }

    @Test func buildingASnapshotCarriesThemFromTheTab() {
        let tab = Tab(name: "t")
        tab.mission = "Plan it"
        tab.statusText = "Drafting"
        let window = WindowModel()
        window.tabStore.append(tab: tab)

        let snapshot = SessionSnapshotBuilder.snapshot(
            windows: [window], keyWindowID: window.id,
            surfaceTint: SurfaceTintSettings(enabled: true, strength: SurfaceTintStrength.default),
            repoColorOverrides: [:],
            environment: SessionEnvironment(
                frame: { _ in WindowFrame(x: 0, y: 0, width: 0, height: 0) },
                directory: { _ in nil }
            )
        )
        let saved = snapshot.windows[0].tabs[0]
        #expect(saved.mission == "Plan it")
        #expect(saved.statusText == "Drafting")
    }

    @Test func restoreGivesThemBackToTheTab() {
        let leaf = SurfaceLeaf()
        let saved = TabSnapshot(
            tabID: UUID(), name: "t", position: 0, focusedLeafID: leaf.id,
            splitLayout: .leaf(leaf), leafDirectories: [:],
            mission: "Plan it", statusText: "Drafting"
        )
        let window = WindowSnapshot(
            windowID: UUID(), frame: WindowFrame(x: 0, y: 0, width: 800, height: 600),
            sidebarWidth: 200, activeTabID: saved.tabID, tabs: [saved]
        )
        let useCases = WindowUseCases(registry: WindowRegistry())
        _ = useCases.restore(SessionSnapshot(windows: [window]))

        let tab = useCases.registry.windows.first?.tabStore.tabs.first
        #expect(tab?.mission == "Plan it")
        #expect(tab?.statusText == "Drafting")
    }
}
