import AppKit
import Combine
import SwiftUI

/// Menu bar item + floating panel styled like a system menu on recent macOS:
/// detached from the menu bar by a small gap, continuous rounded corners, glass background.
@MainActor
final class StatusBarController: NSObject {
    /// Measured on a system menu (Tailscale, macOS 26+): ~10pt under the menu bar, ~12pt radius.
    static let gapBelowMenuBar: CGFloat = 10
    static let cornerRadius: CGFloat = 12
    /// Panel's left edge sits this far left of the status item, like NSMenu.
    static let leadingInset: CGFloat = 4
    static let screenMargin: CGFloat = 8

    private let store: SessionStore
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let panel: MenuPanel
    private var cancellables: Set<AnyCancellable> = []
    private var eventMonitors: [Any] = []
    private var activationObserver: NSObjectProtocol?

    init(store: SessionStore) {
        self.store = store
        let hosting = NSHostingController(rootView: PanelChrome(radius: Self.cornerRadius) {
            SessionPanel().environmentObject(store)
        })
        hosting.sizingOptions = [.preferredContentSize]
        panel = MenuPanel(contentViewController: hosting)
        super.init()

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(toggle)
            button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        }
        store.$sessions
            .map { $0.filter(\.isBusy).count }
            .removeDuplicates()
            .sink { [weak self] count in self?.statusItem.button?.image = MenuBarIcon.make(count: count) }
            .store(in: &cancellables)
        statusItem.button?.image = MenuBarIcon.make(count: 0)
    }

    @objc private func toggle() {
        panel.isVisible ? close() : open()
    }

    private func open() {
        guard let button = statusItem.button, let buttonWindow = button.window,
              let screen = buttonWindow.screen ?? NSScreen.main else { return }
        store.setPanelOpen(true)

        let size = panel.contentViewController?.preferredContentSize ?? panel.frame.size
        let item = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        // Real menu bar edge (the status item's window is taller than the bar itself).
        let barHeight = screen.frame.maxY - screen.visibleFrame.maxY
        let menuBarBottom = barHeight > 0 ? screen.visibleFrame.maxY
                                          : screen.frame.maxY - max(NSStatusBar.system.thickness, 24) // auto-hidden bar
        let visible = screen.frame
        var x = item.minX - Self.leadingInset
        x = min(x, visible.maxX - Self.screenMargin - size.width)
        x = max(x, visible.minX + Self.screenMargin)
        let top = menuBarBottom - Self.gapBelowMenuBar
        panel.topAnchorY = top
        panel.setFrame(NSRect(x: x, y: top - size.height, width: size.width, height: size.height), display: false)

        panel.alphaValue = 0
        panel.makeKeyAndOrderFront(nil)
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.12
            panel.animator().alphaValue = 1
        }
        button.highlight(true)
        installMonitors()
    }

    private func close() {
        removeMonitors()
        statusItem.button?.highlight(false)
        store.setPanelOpen(false)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.1
            panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            Task { @MainActor in self?.panel.orderOut(nil) }
        })
    }

    private func installMonitors() {
        // Click anywhere outside our app closes the panel, like a menu.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown], handler: { [weak self] _ in
            Task { @MainActor in self?.close() }
        }) { eventMonitors.append(m) }
        // Esc closes.
        if let m = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            if event.keyCode == 53 { Task { @MainActor in self?.close() }; return nil }
            return event
        }) { eventMonitors.append(m) }
        // Jumping to a terminal ("Afficher dans…") closes it too.
        activationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            guard app?.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
            Task { @MainActor in self?.close() }
        }
    }

    private func removeMonitors() {
        eventMonitors.forEach(NSEvent.removeMonitor)
        eventMonitors.removeAll()
        if let obs = activationObserver { NSWorkspace.shared.notificationCenter.removeObserver(obs) }
        activationObserver = nil
    }
}

/// Borderless floating panel that can take keyboard focus without activating the app,
/// and grows/shrinks downwards (top edge pinned under the menu bar).
final class MenuPanel: NSPanel {
    var topAnchorY: CGFloat?

    init(contentViewController: NSViewController) {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: true)
        self.contentViewController = contentViewController
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = false
    }

    override var canBecomeKey: Bool { true }

    override func setFrame(_ frameRect: NSRect, display flag: Bool) {
        var rect = frameRect
        if let top = topAnchorY { rect.origin.y = top - rect.height }
        super.setFrame(rect, display: flag)
        invalidateShadow()
    }
}

/// Glass (macOS 26+) or menu material background, clipped to continuous rounded corners.
struct PanelChrome<Content: View>: View {
    let radius: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        if #available(macOS 26, *) {
            content
                .clipShape(shape)
                .glassEffect(.regular, in: shape)
        } else {
            content
                .background(VisualEffect().clipShape(shape))
                .clipShape(shape)
                .overlay(shape.strokeBorder(Color.primary.opacity(0.12), lineWidth: 0.5))
        }
    }
}

private struct VisualEffect: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let v = NSVisualEffectView()
        v.material = .menu
        v.blendingMode = .behindWindow
        v.state = .active
        return v
    }
    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}
