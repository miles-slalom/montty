// ABOUTME: Tests a tab's mission and status text through every layer a command passes:
// ABOUTME: argv, the wire, the control service, and the info payload.
import Foundation
import Testing

@Suite struct TabMissionControlTests {
    // MARK: argv

    @Test func tabMissionSetsAndResets() {
        #expect(ControlArgs.parse(["tab", "mission", "Write the ticket"])
            == .success(.control(.setMission("Write the ticket"))))
        #expect(ControlArgs.parse(["tab", "mission", "--reset"])
            == .success(.control(.setMission(nil))))
    }

    @Test func tabStatusSetsAndResets() {
        #expect(ControlArgs.parse(["tab", "status", "Waiting on review"])
            == .success(.control(.setStatusText("Waiting on review"))))
        #expect(ControlArgs.parse(["tab", "status", "--reset"])
            == .success(.control(.setStatusText(nil))))
    }

    @Test func withNoValueTheyPrintInsteadOfSetting() {
        #expect(ControlArgs.parse(["tab", "mission"]) == .success(.showTabText(.mission)))
        #expect(ControlArgs.parse(["tab", "status"]) == .success(.showTabText(.status)))
    }

    @Test func surfaceStatusStillMeansActivity() {
        #expect(ControlArgs.parse(["surface", "status", "waiting"])
            == .success(.control(.setStatus(.waiting))))
    }

    @Test func missionBelongsToTheTabNotTheSurface() {
        #expect(ControlArgs.parse(["surface", "mission", "x"]) == .failure(.unknownProperty("mission")))
    }

    @Test func anUnquotedValueIsRefused() {
        #expect(ControlArgs.parse(["tab", "mission", "two", "words"])
            == .failure(.unexpectedArgument("words")))
    }

    // MARK: wire

    private func decode(_ json: String) throws -> ControlCommand {
        try ControlRequest.decode(Data(json.utf8)).command
    }

    @Test func decodesMissionAndStatusText() throws {
        #expect(try decode(#"{"v":1,"cmd":"set","surface":"M1","prop":"mission","value":"Plan FOO-1"}"#)
            == .setMission("Plan FOO-1"))
        #expect(try decode(#"{"v":1,"cmd":"set","surface":"M1","prop":"statusText","value":"Reading the diff"}"#)
            == .setStatusText("Reading the diff"))
    }

    @Test func aNullValueClearsThem() throws {
        #expect(try decode(#"{"v":1,"cmd":"set","surface":"M1","prop":"mission","value":null}"#)
            == .setMission(nil))
        #expect(try decode(#"{"v":1,"cmd":"set","surface":"M1","prop":"statusText","value":null}"#)
            == .setStatusText(nil))
    }

    @Test func newlinesCollapseOnTheWayIn() throws {
        #expect(try decode(#"{"v":1,"cmd":"set","surface":"M1","prop":"statusText","value":"one\ntwo"}"#)
            == .setStatusText("one two"))
    }

    @Test func textThatNormalizesToNothingClears() throws {
        #expect(try decode(#"{"v":1,"cmd":"set","surface":"M1","prop":"mission","value":"  \n "}"#)
            == .setMission(nil))
    }

    @Test func textPastTheCapIsRejectedRatherThanTruncated() {
        let long = String(repeating: "a", count: TabText.maxCharacters + 1)
        #expect(throws: ControlRequest.DecodeFailure.textTooLong) {
            try decode(#"{"v":1,"cmd":"set","surface":"M1","prop":"mission","value":"\#(long)"}"#)
        }
    }

    @Test func aNonStringValueIsMalformed() {
        #expect(throws: ControlRequest.DecodeFailure.malformed) {
            try decode(#"{"v":1,"cmd":"set","surface":"M1","prop":"mission","value":7}"#)
        }
    }

    @Test func encodesAndDecodesBack() throws {
        for command in [
            ControlCommand.setMission("m"), .setMission(nil), .setStatusText("s"), .setStatusText(nil)
        ] {
            let data = try ControlRequest(surface: "M1", command: command).encoded()
            #expect(try ControlRequest.decode(data).command == command)
        }
    }

    // MARK: service

    private let surfaceID = UUID()
    private let target: SurfaceRef

    init() {
        target = SurfaceRef(
            monttyID: "M1", surfaceID: surfaceID, leafID: UUID(), tabID: UUID(), directory: nil
        )
    }

    private func state() -> ControlState {
        ControlState(
            tabName: "", displayName: "montty/", surfaceColorOverrides: [:],
            tabColorOverride: nil, repoColorOverrides: [:],
            activityStates: [:], activityWaitingSince: [:], surfaceResumeCommands: [:]
        )
    }

    @Test func setsAndClearsTheMission() {
        var subject = state()
        #expect(ControlService.apply(.setMission("Write the ticket"), target: target, to: &subject) == .applied)
        #expect(subject.mission == "Write the ticket")

        _ = ControlService.apply(.setMission(nil), target: target, to: &subject)
        #expect(subject.mission == "")
    }

    @Test func settingStatusTextStampsWhenItChanged() {
        var subject = state()
        let now = Date(timeIntervalSince1970: 1_000)
        _ = ControlService.apply(.setStatusText("Reading the diff"), target: target, to: &subject, now: now)

        #expect(subject.statusText == "Reading the diff")
        #expect(subject.statusUpdatedAt == now)
    }

    @Test func clearingStatusTextClearsItsStamp() {
        var subject = state()
        _ = ControlService.apply(.setStatusText("x"), target: target, to: &subject)
        _ = ControlService.apply(.setStatusText(nil), target: target, to: &subject)

        #expect(subject.statusText == "")
        #expect(subject.statusUpdatedAt == nil)
    }

    @Test func settingTheMissionLeavesTheStatusAlone() {
        var subject = state()
        _ = ControlService.apply(.setStatusText("s"), target: target, to: &subject)
        _ = ControlService.apply(.setMission("m"), target: target, to: &subject)
        #expect(subject.statusText == "s")
    }

    @Test func infoReportsBothAndOmitsEmptyOnes() {
        var subject = state()
        guard case .read(let bare) = ControlService.apply(.info, target: target, to: &subject) else {
            Issue.record("info should read")
            return
        }
        #expect(bare.mission == nil)
        #expect(bare.statusText == nil)

        _ = ControlService.apply(.setMission("m"), target: target, to: &subject)
        _ = ControlService.apply(.setStatusText("s"), target: target, to: &subject)
        guard case .read(let info) = ControlService.apply(.info, target: target, to: &subject) else {
            Issue.record("info should read")
            return
        }
        #expect(info.mission == "m")
        #expect(info.statusText == "s")
    }

    @Test func infoEncodesStatusTextInSnakeCase() throws {
        var subject = state()
        _ = ControlService.apply(.setStatusText("s"), target: target, to: &subject)
        guard case .read(let info) = ControlService.apply(.info, target: target, to: &subject) else {
            Issue.record("info should read")
            return
        }
        let data = try ControlResponse.info(info).encoded()
        let root = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(root["status_text"] as? String == "s")
        #expect(root["mission"] == nil)
    }
}
