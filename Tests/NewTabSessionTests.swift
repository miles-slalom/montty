// ABOUTME: Tests what `tab new` gains for an orchestrator: a mission set at birth, a Claude session
// ABOUTME: named after the tab, and a reply that says which tab and pane it opened.
import Foundation
import Testing
@testable import montty_unit

@Suite struct NewTabSessionTests {
    // MARK: argv

    private func newTab(_ args: [String]) -> NewTab? {
        guard case .success(.openTab(let spec, _)) = ControlArgs.parse(["tab", "new"] + args)
        else { return nil }
        return spec
    }

    private func failure(_ args: [String]) -> ControlArgs.UsageError? {
        guard case .failure(let error) = ControlArgs.parse(["tab", "new"] + args) else { return nil }
        return error
    }

    @Test func missionIsAFlag() {
        #expect(newTab(["--mission", "Write the ticket"])?.mission == "Write the ticket")
        #expect(failure(["--mission"]) == .missingValue("--mission"))
    }

    @Test func sessionNameIsAFlagAndCanBeTurnedOff() {
        #expect(newTab(["--session-name", "alpha"])?.sessionName == "alpha")
        #expect(newTab(["--no-session-name"])?.unnamedSession == true)
        #expect(failure(["--session-name"]) == .missingValue("--session-name"))
    }

    @Test func aNameAndNoNameAtOnceIsRefused() {
        #expect(failure(["--session-name", "a", "--no-session-name"]) == .unexpectedArgument("--no-session-name"))
        #expect(failure(["--no-session-name", "--session-name", "a"]) == .unexpectedArgument("--session-name"))
    }

    @Test func jsonIsParsedApartFromTheRequest() {
        #expect(ControlArgs.parse(["tab", "new", "--json"]) == .success(.openTab(NewTab(), json: true)))
        #expect(ControlArgs.parse(["tab", "new", "--name", "x"])
            == .success(.openTab(NewTab(name: "x"), json: false)))
    }

    // MARK: which name the session gets

    @Test func theSessionTakesTheTabsName() {
        #expect(NewTab(name: "ABC-1-plan", claudePrompt: "go").effectiveSessionName == "ABC-1-plan")
    }

    @Test func anExplicitSessionNameBeatsTheTabsName() {
        let spec = NewTab(name: "ABC-1-plan", claudePrompt: "go", sessionName: "planner")
        #expect(spec.effectiveSessionName == "planner")
    }

    @Test func optingOutLeavesTheSessionUnnamed() {
        let spec = NewTab(name: "ABC-1-plan", claudePrompt: "go", unnamedSession: true)
        #expect(spec.effectiveSessionName == nil)
    }

    @Test func aTabWithNoNameLeavesTheSessionUnnamed() {
        #expect(NewTab(claudePrompt: "go").effectiveSessionName == nil)
        #expect(NewTab(name: "", claudePrompt: "go").effectiveSessionName == nil)
    }

    @Test func aNameWithAControlCharacterIsNotUsedForTheSession() {
        #expect(NewTab(name: "a\nb", claudePrompt: "go").effectiveSessionName == nil)
    }

    // MARK: the launch

    @Test func aNamedLaunchPassesTheNameThroughTheEnvironmentToo() {
        let launch = ClaudeLaunch.launch(prompt: "fix it", sessionName: "ABC-1-plan")

        #expect(launch.commandLine == "claude -n \"$MONTTY_SESSION_NAME\" -- \"$MONTTY_SEED\"")
        #expect(launch.environment == ["MONTTY_SEED": "fix it", "MONTTY_SESSION_NAME": "ABC-1-plan"])
    }

    @Test func aNamedBareLaunchStillNamesTheSession() {
        let launch = ClaudeLaunch.launch(prompt: "", sessionName: "ABC-1-plan")

        #expect(launch.commandLine == "claude -n \"$MONTTY_SESSION_NAME\"")
        #expect(launch.environment == ["MONTTY_SESSION_NAME": "ABC-1-plan"])
    }

    @Test func theTypedLineIsFixedWhateverTheName() {
        let plain = ClaudeLaunch.launch(prompt: "p", sessionName: "plan").commandLine
        let hostile = ClaudeLaunch.launch(prompt: "p", sessionName: "x\"; rm -rf ~; echo \"").commandLine
        #expect(plain == hostile)
    }

    @Test func anUnnamedLaunchIsWhatItWasBefore() {
        #expect(ClaudeLaunch.launch(prompt: "fix it") == ClaudeLaunch.launch(prompt: "fix it", sessionName: nil))
        #expect(ClaudeLaunch.launch(prompt: "fix it").commandLine == "claude -- \"$MONTTY_SEED\"")
    }

    // MARK: wire

    private func roundTrip(_ spec: NewTab) throws -> NewTab? {
        let data = try ControlRequest(surface: "M1", command: .newTab(spec)).encoded()
        guard case .newTab(let decoded) = try ControlRequest.decode(data).command else { return nil }
        return decoded
    }

    @Test func missionAndSessionSettingsRoundTrip() throws {
        let spec = NewTab(
            name: "ABC-1-plan", claudePrompt: "go", mission: "Plan ABC-1", sessionName: "planner"
        )
        #expect(try roundTrip(spec) == spec)
        #expect(try roundTrip(NewTab(name: "x", claudePrompt: "", unnamedSession: true))?.unnamedSession == true)
    }

    @Test func aMissionIsCollapsedToOneLineLikeAnyOther() throws {
        let json = Data(#"{"v":1,"cmd":"new-tab","surface":"M1","mission":"one\ntwo"}"#.utf8)
        guard case .newTab(let spec) = try ControlRequest.decode(json).command else {
            Issue.record("not a new-tab command"); return
        }
        #expect(spec.mission == "one two")
    }

    @Test func aMissionPastTheCapIsRefused() {
        let long = String(repeating: "m", count: TabText.maxCharacters + 1)
        let json = Data(#"{"v":1,"cmd":"new-tab","surface":"M1","mission":"\#(long)"}"#.utf8)
        #expect(throws: ControlRequest.DecodeFailure.textTooLong) { try ControlRequest.decode(json) }
    }

    @Test func aSessionNameWithAControlCharacterOrPastTheCapIsRefused() {
        let tooLong = String(repeating: "s", count: ControlWire.maxNameCharacters + 1)
        for bad in ["a\\nb", "a\\u0000b", tooLong, ""] {
            let json = Data(#"{"v":1,"cmd":"new-tab","surface":"M1","session":"\#(bad)"}"#.utf8)
            #expect(throws: ControlRequest.DecodeFailure.invalidNewTab) { try ControlRequest.decode(json) }
        }
    }

    // MARK: the tab that opens

    private func makeUseCases() -> (WindowUseCases, String) {
        let useCases = WindowUseCases(registry: WindowRegistry())
        let window = useCases.registry.add(WindowModel())
        let caller = Tab(position: 0, surfaceID: UUID())
        window.tabStore.append(tab: caller)
        caller.surfaceToMonttyID[caller.allSurfaceIDs[0]] = "CALLER"
        return (useCases, "CALLER")
    }

    @Test func theNewTabStartsWithItsMission() throws {
        let (useCases, caller) = makeUseCases()

        let outcome = useCases.openTab(NewTab(mission: "Plan ABC-1"), fromMonttyID: caller)

        let plan = try #require(outcome.createSurfaces.first)
        let tab = useCases.registry.windows[0].tabStore.tabs.first { $0.id == plan.tabID }
        #expect(tab?.mission == "Plan ABC-1")
    }

    @Test func aTabWithNoMissionHasNone() throws {
        let (useCases, caller) = makeUseCases()
        let outcome = useCases.openTab(NewTab(), fromMonttyID: caller)
        let plan = try #require(outcome.createSurfaces.first)
        #expect(useCases.registry.windows[0].tabStore.tabs.first { $0.id == plan.tabID }?.mission == "")
    }

    @Test func aClaudeTabIsLaunchedWithTheTabsNameAsItsSessionName() throws {
        let (useCases, caller) = makeUseCases()

        let outcome = useCases.openTab(
            NewTab(name: "ABC-1-plan", claudePrompt: "go"), fromMonttyID: caller
        )

        let launch = try #require(outcome.createSurfaces.first?.launch)
        #expect(launch == ClaudeLaunch.launch(prompt: "go", sessionName: "ABC-1-plan"))
    }

    @Test func aPlainShellTabGetsNoLaunchEvenWithAName() throws {
        let (useCases, caller) = makeUseCases()
        let outcome = useCases.openTab(NewTab(name: "ABC-1-plan"), fromMonttyID: caller)
        #expect(outcome.createSurfaces.first?.launch == nil)
    }

    // MARK: the reply

    @Test func theReplyNamesTheTabAndPane() throws {
        let data = try ControlResponse.opened(tabID: "T", surfaceID: "S").encoded()
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(root["ok"] as? Bool == true)
        #expect(root["tab_id"] as? String == "T")
        #expect(root["surface_id"] as? String == "S")
    }
}
