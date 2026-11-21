// ABOUTME: Tests how strongly a sidebar row paints its tab color: the row wash and the left bar,
// ABOUTME: for compact and normal rows, active and inactive.
import Testing

struct TabRowStyleTests {
    @Test func compactRowsAreAlwaysWashedInTheirColor() {
        let active = TabRowStyle.style(compact: true, isActive: true)
        let inactive = TabRowStyle.style(compact: true, isActive: false)

        #expect(active.backgroundOpacity == 0.30)
        #expect(inactive.backgroundOpacity == 0.12)
    }

    @Test func compactBarIsSolidOnEveryRow() {
        #expect(TabRowStyle.style(compact: true, isActive: true).barOpacity == 1.0)
        #expect(TabRowStyle.style(compact: true, isActive: false).barOpacity == 1.0)
    }

    @Test func activeCompactRowIsStrongerThanInactive() {
        let active = TabRowStyle.style(compact: true, isActive: true)
        let inactive = TabRowStyle.style(compact: true, isActive: false)

        #expect(active.backgroundOpacity > inactive.backgroundOpacity)
        #expect(inactive.backgroundOpacity > 0)
    }

    @Test func normalRowsKeepTheirCurrentLook() {
        let active = TabRowStyle.style(compact: false, isActive: true)
        let inactive = TabRowStyle.style(compact: false, isActive: false)

        #expect(active.backgroundOpacity == 0.15)
        #expect(active.barOpacity == 1.0)
        // The minimap carries an inactive normal row's color, so it gets no wash
        // and a dimmed bar.
        #expect(inactive.backgroundOpacity == 0)
        #expect(inactive.barOpacity == 0.3)
    }
}
