import AppKit
import SwiftUI

/// Floats above other windows, or sits below them, without ever taking the focus from the app in use.
final class NotePanel: NSPanel {
    var makeMenu: () -> NSMenu = { NSMenu() }

    init() {
        super.init(contentRect: CGRect(x: 0, y: 0, width: Style.width, height: 60),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        title = "Todo Note"
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        hasShadow = true
        backgroundColor = .clear
        isOpaque = false
        // Light even in dark mode, so that the dialog's popover, arrow included, stays light.
        appearance = NSAppearance(named: .aqua)
    }

    // Borderless windows refuse the keyboard by default, and the dialog needs it to copy text.
    override var canBecomeKey: Bool { true }

    // Caught here because SwiftUI's views would take the click before the window's own menu.
    override func sendEvent(_ event: NSEvent) {
        let isMenuClick = event.type == .rightMouseDown
            || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
        if isMenuClick, let contentView {
            NSMenu.popUpContextMenu(makeMenu(), with: event, for: contentView)
        } else {
            super.sendEvent(event)
        }
    }
}

/// Puts the note where the user wants it: on top, on the desktop, or under a menu bar icon.
@MainActor
final class NoteWindow: NSObject, NSWindowDelegate {
    let panel = NotePanel()
    private let model: NoteModel
    private let makeMenu: () -> NSMenu
    private var statusItem: NSStatusItem?
    private var clicksElsewhere: Any?

    init(model: NoteModel, makeMenu: @escaping () -> NSMenu) {
        self.model = model
        self.makeMenu = makeMenu
        super.init()
        panel.makeMenu = makeMenu
        panel.delegate = self
        let host = NSHostingView(rootView: NoteView(model: model) { [weak self] in self?.resize(to: $0) })
        host.sizingOptions = []
        panel.contentView = host
        panel.setContentSize(host.fittingSize)
    }

    /// Call after the user picks another place.
    func applyPlace() {
        hideAttached()
        if model.settings.place == .menuBar {
            panel.level = .popUpMenu
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.orderOut(nil)
            if statusItem == nil { statusItem = newStatusItem() }
            updateCount()
        } else {
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
            statusItem = nil
            let isOnTop = model.settings.place == .onTop
            // One level below normal windows: above the desktop's icons, and still clickable.
            panel.level = isOnTop ? .floating : NSWindow.Level(NSWindow.Level.normal.rawValue - 1)
            panel.collectionBehavior = isOnTop
                ? [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle] : [.canJoinAllSpaces, .stationary, .ignoresCycle]
            moveToCorner()
            panel.orderFrontRegardless()
        }
    }

    /// For when the user opens the app again while it is running.
    func show() {
        if model.settings.place == .menuBar { showAttached() } else { moveToCorner(); panel.orderFrontRegardless() }
    }

    func updateCount() {
        guard let button = statusItem?.button else { return }
        let count = model.waitingCount
        let title = count == 0 ? "" : " \(count)"
        if button.title != title { button.title = title }
        button.setAccessibilityLabel("Todo Note, \(count) waiting")
    }

    // MARK: Position

    /// Keeps the top left corner still while the note grows and shrinks.
    private func resize(to size: CGSize) {
        guard size.width > 0, size.height > 0, size != panel.frame.size else { return }
        let top = panel.frame.maxY
        panel.setFrame(CGRect(x: panel.frame.minX, y: top - size.height, width: size.width, height: size.height), display: true)
        panel.invalidateShadow()
        if model.settings.place == .menuBar { placeUnderIcon() } else { moveToCorner() }
    }

    private func moveToCorner() {
        let screens = NSScreen.screens.map(\.visibleFrame)
        panel.setFrameOrigin(Self.origin(corner: model.settings.corner, size: panel.frame.size, screens: screens))
    }

    /// The bottom left corner for a note whose top left is at `corner`. Without one, or if that screen is gone,
    /// the note goes to the top right of the main screen. A note that would hang off the screen is moved back.
    static func origin(corner: CGPoint?, size: CGSize, screens: [CGRect]) -> CGPoint {
        guard let main = screens.first else { return .zero }
        let saved = corner.flatMap { corner in
            screens.first { $0.insetBy(dx: -1, dy: -1).contains(corner) }.map { (corner, $0) }
        }
        let (corner, screen) = saved ?? (CGPoint(x: main.maxX - size.width - 20, y: main.maxY - 20), main)
        let x = min(max(corner.x, screen.minX), max(screen.minX, screen.maxX - size.width))
        let y = min(max(corner.y - size.height, screen.minY), screen.maxY - size.height)
        return CGPoint(x: x, y: y)
    }

    /// Only the user's own drags are remembered, not the moves made to keep a tall note on the screen.
    func windowDidMove(_ notification: Notification) {
        guard model.settings.place != .menuBar, NSEvent.pressedMouseButtons & 1 == 1 else { return }
        let corner = CGPoint(x: panel.frame.minX, y: panel.frame.maxY)
        if model.settings.corner != corner { model.settings.corner = corner }
    }

    // MARK: Menu bar

    private func newStatusItem() -> NSStatusItem {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "note.text", accessibilityDescription: nil)
        item.button?.imagePosition = .imageLeading
        item.button?.target = self
        item.button?.action = #selector(clickedIcon)
        item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])
        return item
    }

    @objc private func clickedIcon(_ button: NSStatusBarButton) {
        if NSApp.currentEvent?.type == .rightMouseDown {
            hideAttached()
            makeMenu().popUp(positioning: nil, at: CGPoint(x: 0, y: button.bounds.maxY + 4), in: button)
        } else if panel.isVisible {
            hideAttached()
        } else {
            showAttached()
        }
    }

    private func showAttached() {
        placeUnderIcon()
        panel.orderFrontRegardless()
        if clicksElsewhere == nil {
            clicksElsewhere = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                MainActor.assumeIsolated { self?.hideAttached() }
            }
        }
    }

    private func hideAttached() {
        if let clicksElsewhere { NSEvent.removeMonitor(clicksElsewhere) }
        clicksElsewhere = nil
        if statusItem != nil { panel.orderOut(nil) }
    }

    private func placeUnderIcon() {
        guard let icon = statusItem?.button?.window, let screen = icon.screen ?? NSScreen.main else { return }
        let size = panel.frame.size
        let x = min(max(icon.frame.minX, screen.visibleFrame.minX), screen.visibleFrame.maxX - size.width)
        panel.setFrameOrigin(CGPoint(x: x, y: icon.frame.minY - 4 - size.height))
    }
}
