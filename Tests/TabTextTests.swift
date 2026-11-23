// ABOUTME: Tests the one-line normalizer for a tab's mission and status text: whitespace
// ABOUTME: collapses to single spaces, an empty result means clear, and length has a cap.
import Testing

struct TabTextTests {
    @Test func plainTextPassesThrough() {
        #expect(TabText.normalized("Writing the ticket") == "Writing the ticket")
    }

    @Test func newlinesAndRunsOfWhitespaceCollapseToOneSpace() {
        #expect(TabText.normalized("line one\nline two\r\n\tline   three") == "line one line two line three")
    }

    @Test func edgesAreTrimmed() {
        #expect(TabText.normalized("  \n waiting on review \n ") == "waiting on review")
    }

    @Test func textThatIsAllWhitespaceIsEmpty() {
        #expect(TabText.normalized(" \n\t ") == "")
        #expect(TabText.normalized("") == "")
    }

    @Test func exactlyTheCapIsAllowed() {
        let text = String(repeating: "a", count: TabText.maxCharacters)
        #expect(TabText.isWithinLimit(text))
    }

    @Test func pastTheCapIsNotAllowed() {
        let text = String(repeating: "a", count: TabText.maxCharacters + 1)
        #expect(!TabText.isWithinLimit(text))
    }

    @Test func theCapCountsCharactersNotBytes() {
        // Each of these is several UTF-8 bytes but one character.
        let text = String(repeating: "🚀", count: TabText.maxCharacters)
        #expect(TabText.isWithinLimit(text))
    }
}

struct TabTextTooltipTests {
    @Test func showsBothLinesWhenBothAreSet() {
        #expect(TabText.tooltip(mission: "Write the ticket", status: "Waiting on review")
            == "Mission: Write the ticket\nStatus: Waiting on review")
    }

    @Test func showsOnlyTheLineThatIsSet() {
        #expect(TabText.tooltip(mission: "Write the ticket", status: "") == "Mission: Write the ticket")
        #expect(TabText.tooltip(mission: "", status: "Idle") == "Status: Idle")
    }

    @Test func hasNoTooltipWhenNeitherIsSet() {
        #expect(TabText.tooltip(mission: "", status: "") == nil)
    }
}
