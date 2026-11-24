// ABOUTME: The requests an orchestrator tab makes of the others: read a pane's text, close a
// ABOUTME: tab. Each names its target tab by id or exact name.

import Foundation

struct TabReadRequest: Equatable {
    /// A tab id, an id prefix of at least eight characters, or an exact name.
    var tab: String
    /// A MONTTY_SURFACE_ID within that tab. nil reads the focused pane.
    var surface: String?
    var lines = ScreenText.defaultLines
}

struct TabCloseRequest: Equatable {
    var tab: String
    /// Close the tab even when a session in it is working.
    var force = false
}
