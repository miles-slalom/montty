// ABOUTME: Trimming a terminal's text down to its last lines, and the reply that carries it,
// ABOUTME: for an orchestrator reading another tab's pane.

import Foundation

enum ScreenText {
    /// What `tab read` returns when no count is given: enough to see what a
    /// session just did without paging through its whole scrollback.
    static let defaultLines = 200
    /// The most a caller may ask for. The reply travels over a local socket in
    /// one piece, and a session's whole scrollback can run to megabytes.
    static let maxLines = 5000

    /// The last `count` lines of `text`. A terminal grid pads the screen below
    /// the cursor with blank rows, which are not output, so those are dropped
    /// before counting; blank lines between output are kept.
    static func lastLines(_ text: String, count: Int) -> String {
        var lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        while let last = lines.last, last.allSatisfy(\.isWhitespace) {
            lines.removeLast()
        }
        return lines.suffix(count).joined(separator: "\n")
    }
}

/// What a read of another tab's pane found, and where it found it.
struct ScreenRead: Equatable {
    let tabID: String
    let surfaceID: String
    let text: String
}
