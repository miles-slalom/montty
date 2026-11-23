// ABOUTME: Tests what a waiting pane says it is waiting for: captured from the Notification
// ABOUTME: hook's message, kept only while the pane waits, and reported by info and the tab.
import Foundation
import Testing

struct WaitingReasonTests {
    // MARK: parsing the hook payload

    @Test func aNotificationCarriesItsMessage() {
        let message = ClaudeHookMessage.parse(json: """
        {"event":"notification","surface":"s1","message":"Claude needs your permission to use Bash"}
        """)
        #expect(message?.notificationMessage == "Claude needs your permission to use Bash")
    }

    @Test func aMessageIsCollapsedToOneLine() {
        let message = ClaudeHookMessage.parse(json: """
        {"event":"notification","surface":"s1","message":"Needs permission\\nto run  rm"}
        """)
        #expect(message?.notificationMessage == "Needs permission to run rm")
    }

    @Test func aLongMessageIsTruncatedNotDropped() throws {
        let long = String(repeating: "a", count: TabText.maxCharacters * 2)
        let message = ClaudeHookMessage.parse(json: """
        {"event":"notification","surface":"s1","message":"\(long)"}
        """)
        let text = try #require(message?.notificationMessage)
        #expect(text.count == TabText.maxCharacters)
        #expect(text.hasSuffix("…"))
    }

    @Test func noMessageMeansNone() {
        let message = ClaudeHookMessage.parse(json: #"{"event":"notification","surface":"s1"}"#)
        #expect(message?.notificationMessage == nil)
    }

    // MARK: tracking it

    private func notification(_ text: String?) -> ClaudeHookMessage {
        ClaudeHookMessage(event: .notification, surface: "s1", notificationMessage: text)
    }

    @Test func aNotificationRecordsWhyThePaneIsWaiting() {
        var reasons: [String: String] = [:]
        WaitingReasonTracker.apply(notification("Needs permission to use Bash"), to: &reasons)
        #expect(reasons["s1"] == "Needs permission to use Bash")
    }

    @Test func aNotificationWithoutAMessageForgetsTheLastReason() {
        var reasons = ["s1": "Needs permission to use Bash"]
        WaitingReasonTracker.apply(notification(nil), to: &reasons)
        #expect(reasons["s1"] == nil)
    }

    @Test func aNewNotificationReplacesTheOldReason() {
        var reasons = ["s1": "old"]
        WaitingReasonTracker.apply(notification("new"), to: &reasons)
        #expect(reasons["s1"] == "new")
    }

    @Test(arguments: [ClaudeHookEvent.promptSubmit, .preToolUse, .stop, .sessionStart, .sessionEnd])
    func anyOtherEventEndsTheReason(event: ClaudeHookEvent) {
        var reasons = ["s1": "Needs permission", "s2": "other pane"]
        WaitingReasonTracker.apply(ClaudeHookMessage(event: event, surface: "s1"), to: &reasons)
        #expect(reasons["s1"] == nil)
        #expect(reasons["s2"] == "other pane")
    }

    // MARK: on the tab

    @Test func typingAnswersTheWaitAndEndsTheReason() {
        let surfaceID = UUID()
        let tab = Tab(surfaceID: surfaceID)
        tab.surfaceToMonttyID[surfaceID] = "s1"
        tab.activityStates["s1"] = .waiting
        tab.waitingReasons["s1"] = "Needs permission"

        tab.clearWaitingOnUserInput(for: surfaceID)

        #expect(tab.waitingReasons["s1"] == nil)
    }

    // MARK: through control

    private let surfaceID = UUID()

    private func target() -> SurfaceRef {
        SurfaceRef(monttyID: "s1", surfaceID: surfaceID, leafID: UUID(), tabID: UUID(), directory: nil)
    }

    private func state(waiting: Bool, reason: String?) -> ControlState {
        var state = ControlState(
            tabName: "", displayName: "montty/", surfaceColorOverrides: [:],
            tabColorOverride: nil, repoColorOverrides: [:],
            activityStates: waiting ? ["s1": .waiting] : ["s1": .working],
            activityWaitingSince: [:], surfaceResumeCommands: [:]
        )
        state.waitingReasons = reason.map { ["s1": $0] } ?? [:]
        return state
    }

    private func info(_ state: inout ControlState) -> ControlInfo? {
        guard case .read(let info) = ControlService.apply(.info, target: target(), to: &state) else { return nil }
        return info
    }

    @Test func infoReportsTheReasonWhileWaiting() {
        var subject = state(waiting: true, reason: "Needs permission")
        #expect(info(&subject)?.waitingReason == "Needs permission")
    }

    @Test func infoHidesAReasonThePaneIsNoLongerWaitingOn() {
        var subject = state(waiting: false, reason: "Needs permission")
        #expect(info(&subject)?.waitingReason == nil)
    }

    @Test func settingStatusThroughTheCLIForgetsTheReason() {
        var subject = state(waiting: true, reason: "Needs permission")
        _ = ControlService.apply(.setStatus(.waiting), target: target(), to: &subject)
        #expect(subject.waitingReasons["s1"] == nil)
    }
}
