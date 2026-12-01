// ABOUTME: Which build of montty this is, as far as the files it owns go. A build's display name
// ABOUTME: decides its session directory and control socket, so a renamed build never shares them.

import Foundation

struct AppIdentity: Equatable {
    /// What the app calls itself in its menu, its windows and its About panel.
    let displayName: String

    /// The stock app. Its paths are the ones montty has always used, so a build that keeps the name
    /// keeps its session and its socket.
    static let stock = AppIdentity(displayName: "Montty")

    init(displayName: String?) {
        let trimmed = displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        self.displayName = trimmed.isEmpty ? "Montty" : trimmed
    }

    /// The name as a file name: lowercase letters and digits, with every other run of characters
    /// collapsed to one `-`. The name ends up in a path, so nothing in it can name another directory.
    /// A name with no usable characters falls back to the stock name rather than to nothing.
    private var slug: String {
        var parts: [String] = []
        var current = ""
        for scalar in displayName.lowercased().unicodeScalars {
            if scalar.isASCII, CharacterSet.alphanumerics.contains(scalar) {
                current.unicodeScalars.append(scalar)
            } else if !current.isEmpty {
                parts.append(current)
                current = ""
            }
        }
        if !current.isEmpty { parts.append(current) }
        return parts.isEmpty ? "montty" : parts.joined(separator: "-")
    }

    /// The folder under Application Support that holds this build's session.
    var sessionDirectoryName: String { slug }

    var socketFileName: String { "\(slug)-hook.sock" }

    /// Where this build's control socket is: `MONTTY_SOCKET` when set, else a file in the temporary
    /// directory named for the build. Every pane is handed the answer in its environment, so the CLI
    /// finds the socket of the app that owns its pane, never another running build's.
    func socketPath(environment: [String: String], temporaryDirectory: String) -> String {
        if let override = environment["MONTTY_SOCKET"], !override.isEmpty { return override }
        return temporaryDirectory + socketFileName
    }
}
