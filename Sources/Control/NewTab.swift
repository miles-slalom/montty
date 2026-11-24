// ABOUTME: A request to open a new tab: where it opens, what it is called, whether it runs
// ABOUTME: Claude, and the pure checks and path resolution that make the request safe to act on.

import Foundation

/// What `montty tab new` asks for. A tab opens in the window of the pane that
/// asked, behind whatever is in front unless `focus` says otherwise, so a
/// session that spawns tabs does not pull the user off the one they are in.
struct NewTab: Equatable {
    /// Where the tab's shell starts. Absolute once it crosses the socket; nil
    /// inherits the directory of the pane that asked.
    var directory: String?
    var name: String?
    /// nil opens a plain shell. Anything else runs `claude` in it, seeded with
    /// this text as its first message, and the empty string runs it unseeded.
    var claudePrompt: String?
    var focus = false
    /// One line on what the tab is for, set before its session starts.
    var mission: String?
    /// What the Claude session is called, when not the tab's name.
    var sessionName: String?
    /// Leave the session unnamed even though the tab has a name.
    var unnamedSession = false

    /// What `claude -n` is given: the explicit session name, else the tab's own,
    /// so another session can address this one by the name the sidebar shows.
    /// nil when opted out, when there is no name, or when the name could not be
    /// a one-line label.
    var effectiveSessionName: String? {
        guard !unnamedSession else { return nil }
        let candidate = sessionName ?? name
        guard let candidate, Self.isValidSessionName(candidate) else { return nil }
        return candidate
    }

    /// A session name is shown as a label and passed in the environment, so it
    /// must be non-empty, no longer than a tab name, and free of control
    /// characters, NUL included.
    static func isValidSessionName(_ text: String) -> Bool {
        !text.isEmpty && text.count <= ControlWire.maxNameCharacters
            && !text.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F }
    }

    /// Room for a long brief with pasted context. The prompt travels in an
    /// environment variable, which the system bounds well above this, so the
    /// cap is about sanity, not about fitting.
    static let maxPromptCharacters = 100_000

    /// An environment variable cannot hold a NUL byte, and past the cap the text
    /// is no longer something a person or a session meant to type.
    static func isValidPrompt(_ prompt: String) -> Bool {
        prompt.count <= maxPromptCharacters && !prompt.unicodeScalars.contains { $0.value == 0 }
    }

    /// A tab's directory is handed to the new shell as a working directory, so it
    /// must be a plain absolute path.
    static func isValidDirectory(_ path: String) -> Bool {
        path.hasPrefix("/") && !path.unicodeScalars.contains { $0.value < 0x20 || $0.value == 0x7F }
    }

    /// The same request with `directory` made absolute against the directory the
    /// caller ran from, which only the CLI knows -- the app's own is unrelated.
    /// `~` is the home directory, and `.` and `..` are resolved.
    func resolvingDirectory(cwd: String, home: String) -> NewTab {
        guard let raw = directory else { return self }
        var resolved = self
        resolved.directory = Self.absolute(raw, cwd: cwd, home: home)
        return resolved
    }

    private static func absolute(_ raw: String, cwd: String, home: String) -> String {
        let joined: String
        if raw == "~" {
            joined = home
        } else if raw.hasPrefix("~/") {
            joined = home + "/" + raw.dropFirst(2)
        } else if raw.hasPrefix("/") {
            joined = raw
        } else {
            joined = cwd + "/" + raw
        }
        var parts: [Substring] = []
        for part in joined.split(separator: "/", omittingEmptySubsequences: true) {
            if part == "." { continue }
            if part == ".." { _ = parts.popLast(); continue }
            parts.append(part)
        }
        return "/" + parts.joined(separator: "/")
    }
}
