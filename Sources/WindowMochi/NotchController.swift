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
    static func activationRegion(tab: CGRect, screen: CGRect) -> CGRect {
        // Include the notch itself plus a thin strip beneath it; hidden windows do not intercept clicks.
        CGRect(x: tab.minX - 12, y: tab.maxY - 12, width: tab.width + 24, height: max(12, screen.maxY - tab.maxY + 12))
    }
    static func drawerFrame(tab: CGRect, visible: CGRect, desiredHeight: CGFloat) -> CGRect {
        let width = max(32, min(380, visible.width - 24))
        let top = tab.minY - 4
        let height = min(max(160, desiredHeight), max(100, min(560, top - visible.minY - 12)))
        return CGRect(x: max(visible.minX + 12, min(tab.midX - width / 2, visible.maxX - width - 12)), y: top - height, width: width, height: height)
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

private final class MochiDrawerPanel: NSPanel {
    var onEscape: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
    override func cancelOperation(_ sender: Any?) { onEscape?() }
}
private final class NotchMenuDocument: NSView { override var isFlipped: Bool { true } }
private final class NotchActionButton: NSButton {
    let item: NSMenuItem
    init(item: NSMenuItem, target: AnyObject, action: Selector) {
        self.item = item
        super.init(frame: .zero)
        title = (item.state == .on ? "✓  " : "") + item.title + (item.submenu == nil ? "" : "   ›")
        self.target = target; self.action = action
        isBordered = false; alignment = .left; font = .systemFont(ofSize: 13)
        contentTintColor = .white; lineBreakMode = .byTruncatingMiddle
        isEnabled = item.isEnabled; toolTip = item.title
        if let selector = item.action { identifier = NSUserInterfaceItemIdentifier(NSStringFromSelector(selector)) }
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

/// Hover detection reads pointer position only; no global input-event capture is installed.
final class NotchController: NSObject {
    private let panel: NSPanel
    private let button: MochiNotchButton
    private let drawer = MochiDrawerPanel(contentRect: NSRect(x: 0, y: 0, width: 360, height: 500), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    private let menuProvider: () -> NSMenu?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    private var timer: Timer?
    private var interaction = NotchInteraction()
    private var lastMode: NotchInteraction.Mode?
    private var tabFrame = CGRect.zero
    private var hotZone = CGRect.zero
    private var screenVisible = CGRect.zero
    private var menuStack: [(menu: NSMenu, title: String)] = []
    init(menuProvider: @escaping () -> NSMenu?) {
        self.menuProvider = menuProvider
        panel = MochiNotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        button = MochiNotchButton(frame: NSRect(x: 0, y: 0, width: 200, height: 44))
        super.init()
        for window in [panel, drawer] {
            window.isReleasedWhenClosed = false; window.isOpaque = false
            window.backgroundColor = .clear; window.hasShadow = true; window.level = .statusBar
            window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            window.hidesOnDeactivate = false; window.isFloatingPanel = true; window.isExcludedFromWindowsMenu = true
        }
        panel.becomesKeyOnlyIfNeeded = true
        drawer.appearance = NSAppearance(named: .darkAqua)
        drawer.onEscape = { [weak self] in self?.dismiss() }
        button.isBordered = false; button.title = "Mochi"; button.focusRingType = .none
        button.image = Bundle.main.url(forResource: "MochiMascot", withExtension: "png").flatMap { NSImage(contentsOf: $0) } ?? NSApp.applicationIconImage
        button.target = self; button.action = #selector(clicked); button.autoresizingMask = [.width, .height]
        panel.contentView = button
        localize()
        observe(.default, NSApplication.didChangeScreenParametersNotification)
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.activeSpaceDidChangeNotification)
        observe(NSWorkspace.shared.notificationCenter, NSWorkspace.sessionDidBecomeActiveNotification)
    }
    deinit {
        timer?.invalidate()
        for (center, token) in observers { center.removeObserver(token) }
    }
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }
    private func observe(_ center: NotificationCenter, _ name: Notification.Name) {
        let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self?.show() }
        }
        observers.append((center, token))
    }
    func localize() {
        panel.title = "WindowMochi"; drawer.title = L("notch_menu_title")
        button.setAccessibilityLabel(L("notch_open")); button.toolTip = L("notch_hint")
        if interaction.mode == .expanded, let menu = menuProvider() {
            menuStack = [(menu, "Mochi")]; renderMenu()
        }
    }
    func show() {
        let screens = NSScreen.screens
        let builtIn = screens.first { screen in
            guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else { return false }
            return CGDisplayIsBuiltin(id.uint32Value) != 0
        }
        guard let screen = screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? builtIn ?? screens.first else {
            dismiss(); tabFrame = .zero; hotZone = .null; screenVisible = .zero
            timer?.invalidate(); timer = nil
            return
        }
        tabFrame = NotchGeometry.frame(screen: screen.frame, visible: screen.visibleFrame, topInset: screen.safeAreaInsets.top, left: screen.auxiliaryTopLeftArea, right: screen.auxiliaryTopRightArea)
        hotZone = NotchGeometry.activationRegion(tab: tabFrame, screen: screen.frame)
        screenVisible = screen.visibleFrame
        panel.setFrame(tabFrame, display: true)
        if interaction.mode == .expanded { renderMenu() }
        if timer == nil {
            let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.pollPointer() }
            RunLoop.main.add(timer, forMode: .common); self.timer = timer
        }
        pollPointer()
    }
    private func pollPointer() {
        interaction.update(pointer: NSEvent.mouseLocation, hotZone: hotZone, tab: tabFrame,
                           drawer: drawer.isVisible ? drawer.frame : nil, now: now)
        applyVisibility()
    }
    private func applyVisibility() {
        guard interaction.mode != lastMode else { return }
        lastMode = interaction.mode
        switch interaction.mode {
        case .hidden:
            drawer.orderOut(nil); panel.orderOut(nil); menuStack = []
        case .revealed:
            drawer.orderOut(nil); menuStack = []
            revealTab()
        case .expanded:
            revealTab()
            renderMenu()
            NSApp.activate(ignoringOtherApps: true)
            drawer.makeKeyAndOrderFront(nil)
        }
        button.showingMenu = interaction.mode == .expanded
    }
    private func revealTab() {
        guard !panel.isVisible else { return }
        panel.alphaValue = 0; panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.14; panel.animator().alphaValue = 1
        }
    }
    @objc private func clicked() { toggleMenu(keyboard: false) }
    func openMenu() { toggleMenu(keyboard: true) }
    private func toggleMenu(keyboard: Bool) {
        if tabFrame.isEmpty { show() }
        guard !tabFrame.isEmpty, let menu = menuProvider() else { return }
        if interaction.mode != .expanded { menuStack = [(menu, "Mochi")] }
        interaction.toggleMenu(now: now, keyboard: keyboard)
        applyVisibility()
    }
    private func dismiss() {
        interaction.hide(); applyVisibility()
    }
    @objc private func closeMenu() { dismiss() }
    @objc private func goBack() {
        guard menuStack.count > 1 else { return }
        menuStack.removeLast(); renderMenu()
    }
    @objc private func activateItem(_ sender: NotchActionButton) {
        let item = sender.item
        if let submenu = item.submenu {
            menuStack.append((submenu, item.title)); renderMenu(); return
        }
        guard item.isEnabled, let action = item.action else { return }
        dismiss()
        // Dispatch after the drawer closes so dialogs do not inherit menu tracking or focus.
        DispatchQueue.main.async { NSApp.sendAction(action, to: item.target, from: item) }
    }
    private func renderMenu() {
        guard let entry = menuStack.last else { return }
        let root = NSView(); root.wantsLayer = true
        root.layer?.backgroundColor = NSColor(white: 0.08, alpha: 0.99).cgColor; root.layer?.cornerRadius = 18
        let stack = NSStackView(); stack.orientation = .vertical; stack.alignment = .leading; stack.spacing = 10; stack.translatesAutoresizingMaskIntoConstraints = false
        root.addSubview(stack)
        NSLayoutConstraint.activate([stack.leadingAnchor.constraint(equalTo: root.leadingAnchor, constant: 14), stack.trailingAnchor.constraint(equalTo: root.trailingAnchor, constant: -14), stack.topAnchor.constraint(equalTo: root.topAnchor, constant: 12), stack.bottomAnchor.constraint(equalTo: root.bottomAnchor, constant: -12)])
        let title = NSTextField(labelWithString: entry.title); title.font = .systemFont(ofSize: 16, weight: .semibold); title.textColor = .white
        let close = NSButton(image: NSImage(systemSymbolName: "xmark", accessibilityDescription: L("notch_close"))!, target: self, action: #selector(closeMenu))
        close.isBordered = false; close.contentTintColor = .white; close.toolTip = L("notch_close")
        close.setAccessibilityLabel(L("notch_close"))
        let header = NSStackView(); header.spacing = 8
        if menuStack.count > 1 {
            let back = NSButton(title: L("notch_back"), target: self, action: #selector(goBack)); back.isBordered = false; back.contentTintColor = .white; header.addArrangedSubview(back)
        }
        header.addArrangedSubview(title)
        let spacer = NSView(); spacer.setContentHuggingPriority(.defaultLow, for: .horizontal); header.addArrangedSubview(spacer)
        header.addArrangedSubview(close); stack.addArrangedSubview(header)
        header.widthAnchor.constraint(equalTo: stack.widthAnchor).isActive = true
        let scroll = NSScrollView(); scroll.hasVerticalScroller = true; scroll.drawsBackground = false
        scroll.setContentHuggingPriority(.defaultLow, for: .vertical)
        let document = NotchMenuDocument(); document.translatesAutoresizingMaskIntoConstraints = false
        let rows = NSStackView(); rows.orientation = .vertical; rows.alignment = .leading; rows.spacing = 4; rows.translatesAutoresizingMaskIntoConstraints = false
        document.addSubview(rows); scroll.documentView = document
        stack.addArrangedSubview(scroll)
        NSLayoutConstraint.activate([scroll.widthAnchor.constraint(equalTo: stack.widthAnchor), scroll.heightAnchor.constraint(greaterThanOrEqualToConstant: 80), document.widthAnchor.constraint(equalTo: scroll.contentView.widthAnchor), rows.leadingAnchor.constraint(equalTo: document.leadingAnchor), rows.trailingAnchor.constraint(equalTo: document.trailingAnchor), rows.topAnchor.constraint(equalTo: document.topAnchor), rows.bottomAnchor.constraint(equalTo: document.bottomAnchor)])
        for item in entry.menu.items where !item.isHidden {
            if item.isSeparatorItem {
                let separator = NSBox(); separator.boxType = .separator; rows.addArrangedSubview(separator)
                separator.widthAnchor.constraint(equalTo: rows.widthAnchor).isActive = true; separator.heightAnchor.constraint(equalToConstant: 8).isActive = true
            } else {
                let row = NotchActionButton(item: item, target: self, action: #selector(activateItem(_:)))
                rows.addArrangedSubview(row)
                NSLayoutConstraint.activate([row.widthAnchor.constraint(equalTo: rows.widthAnchor), row.heightAnchor.constraint(equalToConstant: 32)])
            }
        }
        drawer.contentView = root
        let count = entry.menu.items.filter { !$0.isHidden && !$0.isSeparatorItem }.count
        let separators = entry.menu.items.filter { !$0.isHidden && $0.isSeparatorItem }.count
        drawer.setFrame(NotchGeometry.drawerFrame(tab: tabFrame, visible: screenVisible, desiredHeight: CGFloat(count * 36 + separators * 12 + 62)), display: true)
        root.layoutSubtreeIfNeeded()
    }
}
