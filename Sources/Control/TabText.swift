// ABOUTME: The one-line text a tab carries for its mission and its status: how a client's
// ABOUTME: text is normalized into a single line, and how long that line may be.

import Foundation

enum TabText {
    /// A mission or status is a line in a sidebar and a cell in a dashboard
    /// row. Past this it is a paragraph, and every character is re-encoded
    /// into the session file on each autosave.
    static let maxCharacters = 200

    /// Collapses every run of whitespace, newlines and tabs included, to one
    /// space and trims the ends. An empty result means the text is cleared.
    static func normalized(_ text: String) -> String {
        text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Like `normalized`, but text past the cap is cut and ends in an ellipsis
    /// rather than being refused. For text a client does not choose, such as
    /// the message in a hook payload, where there is nobody to tell it to
    /// shorten it.
    static func truncated(_ text: String) -> String {
        let line = normalized(text)
        guard line.count > maxCharacters else { return line }
        return String(line.prefix(maxCharacters - 1)) + "…"
    }

    /// The sidebar row's hover text, one line per field that is set, or nil
    /// when the tab has neither.
    static func tooltip(mission: String, status: String) -> String? {
        let lines = [("Mission", mission), ("Status", status)]
            .filter { !$0.1.isEmpty }
            .map { "\($0.0): \($0.1)" }
        return lines.isEmpty ? nil : lines.joined(separator: "\n")
    }

    static func isWithinLimit(_ text: String) -> Bool {
        text.count <= maxCharacters
    }
}
