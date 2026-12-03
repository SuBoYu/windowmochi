import Cocoa

/// AppKit coordinates, including secondary screens with negative origins.
enum NotchGeometry {
    static func frame(screen: CGRect, visible: CGRect, topInset: CGFloat, left: CGRect?, right: CGRect?) -> CGRect {
        var center = screen.midX
        var width: CGFloat = 156
        if topInset > 0 {
            if let left = left, let right = right, right.minX > left.maxX {
                center = (left.maxX + right.minX) / 2
                width = max(156, min(260, right.minX - left.maxX + 16))
            } else { width = 200 }
        }
        width = min(width, max(32, screen.width - 16))
        let height: CGFloat = 44
        let top = min(screen.maxY - max(0, topInset), visible.maxY) - (topInset > 0 ? 0 : 4)
        return CGRect(x: max(screen.minX + 8, min(center - width / 2, screen.maxX - width - 8)), y: max(screen.minY, top - height), width: width, height: height)
    }
}

private final class MochiNotchPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private final class MochiNotchButton: NSButton {
    override var isFlipped: Bool { false }
    private var tracking: NSTrackingArea?
    private var hovering = false
    var showingMenu = false { didSet { needsDisplay = true } }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking = tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: .zero, options: [.activeAlways, .inVisibleRect, .mouseEnteredAndExited], owner: self)
        addTrackingArea(area); tracking = area
    }
    override func mouseEntered(with event: NSEvent) { hovering = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { hovering = false; needsDisplay = true }
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds.insetBy(dx: 1, dy: 1), xRadius: 19, yRadius: 19)
        (hovering || showingMenu ? NSColor(white: 0.12, alpha: 1) : NSColor(white: 0.025, alpha: 1)).setFill()
        path.fill()
        NSColor(white: 1, alpha: hovering || showingMenu ? 0.25 : 0.1).setStroke(); path.lineWidth = 1; path.stroke()
        let start = (bounds.width - 118) / 2
        image?.draw(in: NSRect(x: start, y: 4, width: 36, height: 36), from: .zero, operation: .sourceOver, fraction: 1)
        ("Mochi" as NSString).draw(at: NSPoint(x: start + 43, y: 14), withAttributes: [.font: NSFont.systemFont(ofSize: 14, weight: .semibold), .foregroundColor: NSColor.white])
        let arrow = NSBezierPath()
        let x = start + 105
        arrow.move(to: NSPoint(x: x, y: showingMenu ? 18 : 24))
        arrow.line(to: NSPoint(x: x + 5, y: showingMenu ? 23 : 19))
        arrow.line(to: NSPoint(x: x + 10, y: showingMenu ? 18 : 24))
        arrow.lineWidth = 1.5; NSColor(white: 1, alpha: 0.8).setStroke(); arrow.stroke()
    }
}

/// A small independent panel beneath the camera housing. No menu-bar status item is created.
final class NotchController: NSObject {
    private let panel: NSPanel
    private let button: MochiNotchButton
    private let menuProvider: () -> NSMenu?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var isOpeningMenu = false
    init(menuProvider: @escaping () -> NSMenu?) {
        self.menuProvider = menuProvider
        panel = MochiNotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        button = MochiNotchButton(frame: NSRect(x: 0, y: 0, width: 200, height: 44))
        super.init()
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.hidesOnDeactivate = false; panel.isFloatingPanel = true; panel.becomesKeyOnlyIfNeeded = true
        panel.isExcludedFromWindowsMenu = true
        button.isBordered = false; button.title = "Mochi"; button.focusRingType = .none
        button.image = Bundle.main.url(forResource: "MochiMascot", withExtension: "png")
            .flatMap { NSImage(contentsOf: $0) } ?? NSApp.applicationIconImage
        button.target = self; button.action = #selector(clicked)
        button.autoresizingMask = [.width, .height]
        panel.contentView = button
        localize()
        observe(.default, NSApplication.didChangeScreenParametersNotification)
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.activeSpaceDidChangeNotification)
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.sessionDidBecomeActiveNotification)
    }
    deinit { for (center, token) in observers { center.removeObserver(token) } }
    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self?.show() }
        }
        observers.append((center, token))
    }
    func localize() {
        panel.title = "WindowMochi"
        button.setAccessibilityLabel(L("notch_open"))
        button.toolTip = L("notch_hint")
    }
    func show() {
        let screens = NSScreen.screens
        let builtIn = screens.first { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
            return CGDisplayIsBuiltin(id.uint32Value) != 0
        }
        guard let screen = screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? builtIn ?? screens.first else { panel.orderOut(nil); return }
        let rect = NotchGeometry.frame(screen: screen.frame, visible: screen.visibleFrame, topInset: screen.safeAreaInsets.top, left: screen.auxiliaryTopLeftArea, right: screen.auxiliaryTopRightArea)
        panel.setFrame(rect, display: true)
        panel.orderFrontRegardless()
    }
    @objc private func clicked() { openMenu() }
    func openMenu() {
        guard !isOpeningMenu else { return }
        show()
        guard panel.isVisible, let menu = menuProvider() else { return }
        isOpeningMenu = true; button.showingMenu = true
        defer { isOpeningMenu = false; button.showingMenu = false }
        menu.minimumWidth = 280
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: -6), in: button)
    }
}
