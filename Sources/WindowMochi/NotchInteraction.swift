import Foundation
import CoreGraphics

/// Shared by pointer polling, click actions, and regression tests.
struct NotchInteraction {
    enum Mode { case hidden, revealed, expanded }
    private(set) var mode: Mode = .hidden
    private var lastInside: TimeInterval = 0
    private var keyboardPinned = false
    mutating func update(pointer: CGPoint, hotZone: CGRect, tab: CGRect, drawer: CGRect?, now: TimeInterval) {
        let inHotZone = hotZone.contains(pointer)
        let inTab = mode != .hidden && tab.insetBy(dx: -6, dy: -6).contains(pointer)
        let inDrawer = mode == .expanded && (drawer?.insetBy(dx: -8, dy: -8).contains(pointer) ?? false)
        if inHotZone || inTab || inDrawer {
            lastInside = now
            if mode == .hidden { mode = .revealed }
        } else if mode != .hidden && !keyboardPinned && now - lastInside >= 0.65 {
            hide()
        }
    }
    mutating func toggleMenu(now: TimeInterval, keyboard: Bool) {
        lastInside = now
        if mode == .expanded { mode = .revealed; keyboardPinned = false }
        else { mode = .expanded; keyboardPinned = keyboard }
    }
    mutating func hide() { mode = .hidden; keyboardPinned = false }
}
