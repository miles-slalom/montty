// ABOUTME: Tests the `montty dashboard` commands at the edges: the argv grammar, where a panel's
// ABOUTME: HTML comes from, and the wire that carries each command to the app.
import Foundation
import Testing

@Suite struct DashboardControlTests {
    // MARK: argv

    @Test func openAndClearTakeNothingElse() {
        #expect(ControlArgs.parse(["dashboard", "open"]) == .success(.control(.dashboard(.open))))
        #expect(ControlArgs.parse(["dashboard", "clear"]) == .success(.control(.dashboard(.clear))))
        #expect(ControlArgs.parse(["dashboard", "open", "x"]) == .failure(.unexpectedArgument("x")))
        #expect(ControlArgs.parse(["dashboard", "clear", "x"]) == .failure(.unexpectedArgument("x")))
    }

    @Test func eventTakesOneQuotedLine() {
        #expect(ControlArgs.parse(["dashboard", "event", "ABC-1 moved to review"])
            == .success(.control(.dashboard(.event("ABC-1 moved to review")))))
        #expect(ControlArgs.parse(["dashboard", "event"]) == .failure(.missingValue("event")))
        #expect(ControlArgs.parse(["dashboard", "event", "two", "words"]) == .failure(.unexpectedArgument("words")))
    }

    @Test func setReadsAFileOrStandardInput() {
        #expect(ControlArgs.parse(["dashboard", "set", "--file", "panel.html"])
            == .success(.setDashboardPanel(.file("panel.html"))))
        #expect(ControlArgs.parse(["dashboard", "set", "-"]) == .success(.setDashboardPanel(.standardInput)))
    }

    @Test func setNeedsExactlyOneSource() {
        #expect(ControlArgs.parse(["dashboard", "set"]) == .failure(.missingValue("--file or -")))
        #expect(ControlArgs.parse(["dashboard", "set", "--file"]) == .failure(.missingValue("--file")))
        #expect(ControlArgs.parse(["dashboard", "set", "-", "x"]) == .failure(.unexpectedArgument("x")))
        #expect(ControlArgs.parse(["dashboard", "set", "<p>hi</p>"]) == .failure(.unexpectedArgument("<p>hi</p>")))
    }

    @Test func anUnknownVerbIsRefused() {
        #expect(ControlArgs.parse(["dashboard", "show"]) == .failure(.unknownProperty("show")))
        #expect(ControlArgs.parse(["dashboard"]) == .failure(.missingValue("dashboard")))
    }

    // MARK: wire

    private func decode(_ json: String) throws -> ControlCommand {
        try ControlRequest.decode(Data(json.utf8)).command
    }

    @Test func everyCommandRoundTrips() throws {
        let commands: [DashboardCommand] = [.open, .clear, .set(html: "<p>\"hi\"</p>\n"), .event("moved to review")]
        for command in commands {
            let data = try ControlRequest(surface: "M", command: .dashboard(command)).encoded()
            #expect(try ControlRequest.decode(data).command == .dashboard(command))
        }
    }

    @Test func aPanelKeepsEveryCharacterIncludingMarkupAndNewlines() throws {
        let html = "<style>p{color:red}</style>\n<p>é 🚀 \"quoted\" & <b>bold</b></p>\n"
        let data = try ControlRequest(surface: "M", command: .dashboard(.set(html: html))).encoded()
        #expect(try ControlRequest.decode(data).command == .dashboard(.set(html: html)))
    }

    @Test func aMissingOrUnknownActionIsRefused() {
        for json in [
            #"{"v":1,"cmd":"dashboard","surface":"M"}"#,
            #"{"v":1,"cmd":"dashboard","surface":"M","action":"explode"}"#
        ] {
            #expect(throws: ControlRequest.DecodeFailure.invalidDashboard) { try decode(json) }
        }
    }

    @Test func setAndEventNeedAStringValue() {
        for action in ["set", "event"] {
            #expect(throws: ControlRequest.DecodeFailure.invalidDashboard) {
                try decode(#"{"v":1,"cmd":"dashboard","surface":"M","action":"\#(action)"}"#)
            }
            #expect(throws: ControlRequest.DecodeFailure.invalidDashboard) {
                try decode(#"{"v":1,"cmd":"dashboard","surface":"M","action":"\#(action)","value":7}"#)
            }
        }
    }

    @Test func aPanelOverTheLimitIsRefusedBeforeItReachesTheUseCase() {
        let big = String(repeating: "a", count: DashboardState.maxPanelBytes + 1)
        #expect(throws: ControlRequest.DecodeFailure.panelTooLarge) {
            try decode(#"{"v":1,"cmd":"dashboard","surface":"M","action":"set","value":"\#(big)"}"#)
        }
    }

    @Test func aMaximumSizePanelFitsInOneRequest() throws {
        // The worst case for JSON inflation is a panel of nothing but characters that must be escaped.
        let worst = String(repeating: "\"", count: DashboardState.maxPanelBytes)
        let data = try ControlRequest(surface: "M", command: .dashboard(.set(html: worst))).encoded()
        #expect(data.count <= ControlTransport.maxRequestBytes)
        #expect(try ControlRequest.decode(data).command == .dashboard(.set(html: worst)))
    }

    @Test func theRefusalsReadAsMessages() {
        #expect(ControlError.panelTooLarge.rawValue.contains("256 KB"))
    }

    // MARK: reading the panel

    @Test func aFileOverTheLimitIsRefusedWithItsSize() {
        let big = Data(repeating: UInt8(ascii: "a"), count: DashboardState.maxPanelBytes + 1)
        #expect(PanelSource.validate(big) == .failure(.tooLarge(bytes: big.count)))
    }

    @Test func aPanelThatIsNotTextIsRefused() {
        #expect(PanelSource.validate(Data([0xFF, 0xFE, 0x00])) == .failure(.notText))
    }

    @Test func aValidPanelBecomesItsText() {
        #expect(PanelSource.validate(Data("<p>hi</p>".utf8)) == .success("<p>hi</p>"))
        #expect(PanelSource.validate(Data()) == .success(""))
    }
}
