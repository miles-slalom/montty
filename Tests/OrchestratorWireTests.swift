// ABOUTME: Tests the orchestrator commands at the edges: argv, the wire, the reply shapes, the
// ABOUTME: screen text trimming, the list table, and writing a large reply whole.
import Foundation
import Testing

@Suite struct OrchestratorWireTests {
    // MARK: argv

    @Test func tabListTakesAnOptionalJsonFlag() {
        #expect(ControlArgs.parse(["tab", "list"]) == .success(.listTabs(json: false)))
        #expect(ControlArgs.parse(["tab", "list", "--json"]) == .success(.listTabs(json: true)))
    }

    @Test func tabListRefusesAnythingElse() {
        #expect(ControlArgs.parse(["tab", "list", "--yaml"]) == .failure(.unknownFlag("--yaml")))
        #expect(ControlArgs.parse(["tab", "list", "x"]) == .failure(.unexpectedArgument("x")))
    }

    @Test func tabReadNeedsATabAndTakesFlagsInAnyOrder() {
        #expect(ControlArgs.parse(["tab", "read", "plan"])
            == .success(.control(.readTab(TabReadRequest(tab: "plan")))))
        #expect(ControlArgs.parse(["tab", "read", "plan", "--lines", "50", "--surface", "S2"])
            == .success(.control(.readTab(TabReadRequest(tab: "plan", surface: "S2", lines: 50)))))
        #expect(ControlArgs.parse(["tab", "read", "--lines", "5", "plan"])
            == .success(.control(.readTab(TabReadRequest(tab: "plan", lines: 5)))))
        #expect(ControlArgs.parse(["tab", "read"]) == .failure(.missingValue("tab")))
    }

    @Test func tabReadRefusesABadLineCount() {
        #expect(ControlArgs.parse(["tab", "read", "plan", "--lines", "0"]) == .failure(.badLineCount("0")))
        #expect(ControlArgs.parse(["tab", "read", "plan", "--lines", "many"]) == .failure(.badLineCount("many")))
        #expect(ControlArgs.parse(["tab", "read", "plan", "--lines", "\(ScreenText.maxLines + 1)"])
            == .failure(.badLineCount("\(ScreenText.maxLines + 1)")))
        #expect(ControlArgs.parse(["tab", "read", "plan", "--lines"]) == .failure(.missingValue("--lines")))
    }

    @Test func tabCloseTakesATabAndAForceFlag() {
        #expect(ControlArgs.parse(["tab", "close", "plan"])
            == .success(.control(.closeTab(TabCloseRequest(tab: "plan")))))
        #expect(ControlArgs.parse(["tab", "close", "plan", "--force"])
            == .success(.control(.closeTab(TabCloseRequest(tab: "plan", force: true)))))
        #expect(ControlArgs.parse(["tab", "close"]) == .failure(.missingValue("tab")))
        #expect(ControlArgs.parse(["tab", "close", "a", "b"]) == .failure(.unexpectedArgument("b")))
    }

    // MARK: wire

    private func decode(_ json: String) throws -> ControlCommand {
        try ControlRequest.decode(Data(json.utf8)).command
    }

    @Test func decodesListReadAndClose() throws {
        #expect(try decode(#"{"v":1,"cmd":"list-tabs","surface":"M"}"#) == .listTabs)
        #expect(try decode(#"{"v":1,"cmd":"read-tab","surface":"M","tab":"plan","lines":50,"pane":"S2"}"#)
            == .readTab(TabReadRequest(tab: "plan", surface: "S2", lines: 50)))
        #expect(try decode(#"{"v":1,"cmd":"close-tab","surface":"M","tab":"plan","force":true}"#)
            == .closeTab(TabCloseRequest(tab: "plan", force: true)))
    }

    @Test func readDefaultsTheLineCount() throws {
        #expect(try decode(#"{"v":1,"cmd":"read-tab","surface":"M","tab":"plan"}"#)
            == .readTab(TabReadRequest(tab: "plan")))
        #expect(TabReadRequest(tab: "x").lines == ScreenText.defaultLines)
    }

    @Test func aMissingOrEmptyTabIsRefused() {
        #expect(throws: ControlRequest.DecodeFailure.invalidTabRequest) {
            try decode(#"{"v":1,"cmd":"close-tab","surface":"M"}"#)
        }
        #expect(throws: ControlRequest.DecodeFailure.invalidTabRequest) {
            try decode(#"{"v":1,"cmd":"read-tab","surface":"M","tab":""}"#)
        }
    }

    @Test func aLineCountOutOfRangeIsRefused() {
        for bad in [0, -1, ScreenText.maxLines + 1] {
            #expect(throws: ControlRequest.DecodeFailure.invalidTabRequest) {
                try decode(#"{"v":1,"cmd":"read-tab","surface":"M","tab":"p","lines":\#(bad)}"#)
            }
        }
    }

    @Test func encodesAndDecodesBack() throws {
        let commands: [ControlCommand] = [
            .listTabs,
            .readTab(TabReadRequest(tab: "plan", surface: "S2", lines: 7)),
            .readTab(TabReadRequest(tab: "plan")),
            .closeTab(TabCloseRequest(tab: "plan", force: true)),
            .closeTab(TabCloseRequest(tab: "plan"))
        ]
        for command in commands {
            let data = try ControlRequest(surface: "M", command: command).encoded()
            #expect(try ControlRequest.decode(data).command == command)
        }
    }

    // MARK: replies

    private func root(_ response: ControlResponse) throws -> [String: Any] {
        try #require(try JSONSerialization.jsonObject(with: response.encoded()) as? [String: Any])
    }

    private func entry(
        name: String, activity: String? = nil, statusText: String? = nil,
        waitingReason: String? = nil, mission: String? = nil, waitingSince: Date? = nil
    ) -> TabListEntry {
        TabListEntry(
            tabID: "2F6B7C1E-0000-0000-0000-000000000001", windowID: "W", name: name,
            mission: mission, statusText: statusText, activity: activity,
            waitingSince: waitingSince, waitingReason: waitingReason, isOrchestrator: false,
            directory: nil, git: nil, surfaces: ["S"]
        )
    }

    @Test func aTabListReplyIsSnakeCaseWithDatesAsText() throws {
        let when = Date(timeIntervalSince1970: 0)
        let waiting = entry(name: "plan", activity: "waiting", waitingReason: "why", waitingSince: when)
        let reply = try root(.tabs([waiting]))

        #expect(reply["ok"] as? Bool == true)
        let tabs = try #require(reply["tabs"] as? [[String: Any]])
        #expect(tabs[0]["tab_id"] as? String == "2F6B7C1E-0000-0000-0000-000000000001")
        #expect(tabs[0]["waiting_reason"] as? String == "why")
        #expect(tabs[0]["waiting_since"] as? String == "1970-01-01T00:00:00Z")
        #expect(tabs[0]["is_orchestrator"] as? Bool == false)
        #expect(tabs[0]["mission"] == nil)
    }

    @Test func aTabListReplyReadsBackIntoTheSameEntries() throws {
        let entries = [
            TabListEntry(
                tabID: "2F6B7C1E-0000-0000-0000-000000000001", windowID: "W1", name: "plan",
                mission: "Plan it", statusText: "Drafting", activity: "waiting",
                waitingSince: Date(timeIntervalSince1970: 1_700_000_000), waitingReason: "Needs permission",
                isOrchestrator: true, directory: "/work/alpha",
                git: TabListEntry.Git(repoName: "alpha", branch: "abc-2", worktree: "wt"),
                surfaces: ["S1", "S2"]
            ),
            entry(name: "bare")
        ]

        let reply = try ControlResponse.tabs(entries).encoded()

        #expect(TabListEntry.decodeReply(reply) == entries)
    }

    @Test func aScreenReplyCarriesTheTextAndWhereItCameFrom() throws {
        let reply = try root(.screen(ScreenRead(tabID: "T", surfaceID: "S", text: "$ ls\nfile")))
        #expect(reply["ok"] as? Bool == true)
        #expect(reply["text"] as? String == "$ ls\nfile")
        #expect(reply["tab_id"] as? String == "T")
        #expect(reply["surface_id"] as? String == "S")
    }

    @Test func aCloseReplyNamesTheTab() throws {
        let reply = try root(.closed(tabID: "T"))
        #expect(reply["ok"] as? Bool == true)
        #expect(reply["tab_id"] as? String == "T")
    }

    @Test func theNewRefusalsReadAsMessages() {
        #expect(ControlError.unknownTab.rawValue == "unknown tab")
        #expect(ControlError.ambiguousTab.rawValue.hasPrefix("ambiguous tab name"))
        #expect(ControlError.cannotCloseOwnTab.rawValue.contains("own tab"))
        #expect(ControlError.tabIsWorking.rawValue.contains("--force"))
    }

    // MARK: screen text

    @Test func keepsOnlyTheLastLines() {
        #expect(ScreenText.lastLines("a\nb\nc\nd", count: 2) == "c\nd")
    }

    @Test func returnsEverythingWhenThereAreFewerLines() {
        #expect(ScreenText.lastLines("a\nb", count: 50) == "a\nb")
    }

    @Test func theBlankRowsBelowTheCursorDoNotCountAsLines() {
        #expect(ScreenText.lastLines("a\nb\nc\n\n   \n\n", count: 2) == "b\nc")
    }

    @Test func blankLinesInTheMiddleAreKept() {
        #expect(ScreenText.lastLines("a\n\nb", count: 3) == "a\n\nb")
    }

    @Test func anEmptyScreenIsEmpty() {
        #expect(ScreenText.lastLines("", count: 10) == "")
        #expect(ScreenText.lastLines("\n\n", count: 10) == "")
    }

    @Test func theDefaultAndMaximumLineCounts() {
        #expect(ScreenText.defaultLines == 200)
        #expect(ScreenText.maxLines == 5000)
    }

    // MARK: the list table

    @Test func theTableHasAHeaderAndARowPerTab() {
        let table = TabListFormatter.table([entry(name: "plan"), entry(name: "dev")])
        let lines = table.split(separator: "\n").map(String.init)
        #expect(lines.count == 3)
        #expect(lines[0].hasPrefix("ID"))
    }

    @Test func rowsStartWithAShortIdThatNamesTheTab() {
        let lines = TabListFormatter.table([entry(name: "plan")]).split(separator: "\n").map(String.init)
        #expect(lines[1].hasPrefix("2F6B7C1E "))
    }

    @Test func columnsLineUp() {
        let table = TabListFormatter.table([
            entry(name: "a", activity: "working"), entry(name: "a-much-longer-name", activity: "idle")
        ])
        let lines = table.split(separator: "\n").map(String.init)
        let column = try? #require(lines[0].range(of: "ACTIVITY")).lowerBound.utf16Offset(in: lines[0])
        for row in lines.dropFirst() {
            let word = row.contains("working") ? "working" : "idle"
            #expect(row.range(of: word)?.lowerBound.utf16Offset(in: row) == column)
        }
    }

    @Test func statusShowsTheTextOrElseWhatItWaitsFor() {
        let table = TabListFormatter.table([
            entry(name: "a", activity: "idle", statusText: "Reading the diff"),
            entry(name: "b", activity: "waiting", waitingReason: "Needs permission"),
            entry(name: "c")
        ])
        #expect(table.contains("Reading the diff"))
        #expect(table.contains("Needs permission"))
    }

    @Test func aMissingFieldShowsADash() {
        let lines = TabListFormatter.table([entry(name: "plan")]).split(separator: "\n").map(String.init)
        #expect(lines[1].contains(" - "))
    }

    // MARK: writing a reply whole

    @Test func aLargeReplyArrivesWholeThroughASmallSocketBuffer() {
        var pair: [Int32] = [0, 0]
        #expect(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
        defer { close(pair[0]); close(pair[1]) }
        let reply = Data(repeating: UInt8(ascii: "x"), count: 3 << 20)

        let writer = Thread { _ = ControlTransport.writeAll(reply, to: pair[1]); shutdown(pair[1], SHUT_WR) }
        writer.start()

        var received = 0
        var buffer = [UInt8](repeating: 0, count: 65_536)
        while true {
            let count = read(pair[0], &buffer, buffer.count)
            if count <= 0 { break }
            received += count
        }
        #expect(received == reply.count)
    }

    @Test func writingToAClosedPeerReportsFailureInsteadOfHanging() {
        var pair: [Int32] = [0, 0]
        #expect(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
        var enabled: Int32 = 1
        setsockopt(pair[1], SOL_SOCKET, SO_NOSIGPIPE, &enabled, socklen_t(MemoryLayout<Int32>.size))
        close(pair[0])
        defer { close(pair[1]) }

        #expect(ControlTransport.writeAll(Data(repeating: 1, count: 1 << 20), to: pair[1]) == false)
    }
}
