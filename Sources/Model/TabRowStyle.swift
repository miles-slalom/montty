// ABOUTME: How strongly a sidebar row paints its tab color, as plain opacities so the
// ABOUTME: rule is testable without SwiftUI.

/// Opacities for the two places a row shows its tab color.
struct TabRowStyle: Equatable {
    /// Fill behind the whole row.
    let backgroundOpacity: Double
    /// The 4pt bar on the row's leading edge.
    let barOpacity: Double

    /// A normal row also draws a minimap in the tab's color, so an inactive one
    /// needs no wash and can dim its bar. A compact row drops the minimap, which
    /// leaves the wash and the bar as the only color it has: every row gets a
    /// wash, the active one stronger, and the bar is always solid.
    static func style(compact: Bool, isActive: Bool) -> TabRowStyle {
        if compact {
            return TabRowStyle(backgroundOpacity: isActive ? 0.30 : 0.12, barOpacity: 1.0)
        }
        return TabRowStyle(backgroundOpacity: isActive ? 0.15 : 0, barOpacity: isActive ? 1.0 : 0.3)
    }
}
