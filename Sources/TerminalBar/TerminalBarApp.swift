import AppKit
import ServiceManagement
import SwiftUI

@main
enum TerminalBarApp {
    @MainActor
    static func main() {
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            Snapshot.run(outputDirectory: CommandLine.arguments[i + 1])
            exit(0)
        }
        if let i = CommandLine.arguments.firstIndex(of: "--frames"), i + 1 < CommandLine.arguments.count {
            Snapshot.runFrames(outputDirectory: CommandLine.arguments[i + 1])
            exit(0)
        }
        if CommandLine.arguments.contains("--dump") { // print what the panel would list
            for s in ProcessScanner.scan() {
                let kind = s.isBackground ? "bg  " : s.isBusy ? "busy" : "idle"
                print(kind, s.projectName, "|", s.title, "|", s.launcher ?? s.hostApp ?? "-", "|", s.ports, "|", formatDuration(s.elapsedSeconds))
            }
            exit(0)
        }
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }
}

/// Plain AppKit entry point: the status item and panel are owned by `StatusBarController`
/// (custom panel so we control the gap under the menu bar and the corner radius).
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var controller: StatusBarController?

    @MainActor
    func applicationDidFinishLaunching(_ notification: Notification) {
        controller = StatusBarController(store: SessionStore())
    }
}

/// Terminal symbol + count drawn into one template image
/// (MenuBarExtra labels drop images embedded in Text).
enum MenuBarIcon {
    static func make(count: Int) -> NSImage {
        let config = NSImage.SymbolConfiguration(pointSize: 14, weight: .regular)
        let symbol = NSImage(systemSymbolName: count > 0 ? "terminal.fill" : "terminal",
                             accessibilityDescription: "Terminal")?
            .withSymbolConfiguration(config) ?? NSImage()
        let text = count > 0 ? NSAttributedString(string: "\(count)", attributes: [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular),
            .foregroundColor: NSColor.black,
        ]) : nil

        let gap: CGFloat = 3
        let textSize = text?.size() ?? .zero
        let height: CGFloat = 18
        let width = symbol.size.width + (text == nil ? 0 : gap + ceil(textSize.width))

        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            symbol.draw(in: NSRect(x: 0, y: (height - symbol.size.height) / 2,
                                   width: symbol.size.width, height: symbol.size.height))
            text?.draw(at: NSPoint(x: symbol.size.width + gap, y: (height - textSize.height) / 2))
            return true
        }
        image.isTemplate = true // adapts to light/dark menu bar
        image.accessibilityDescription = String(localized: "\(count) commands running")
        return image
    }
}

@MainActor
final class SessionStore: ObservableObject {
    @Published private(set) var sessions: [TerminalSession] = []
    @Published private(set) var lastUpdate: Date?
    @Published var showIdle: Bool {
        didSet { UserDefaults.standard.set(showIdle, forKey: "showIdle") }
    }
    @Published var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled {
        didSet { setLaunchAtLogin(launchAtLogin) }
    }

    private var timer: Timer?
    private var isScanning = false
    private var rescanPending = false
    /// The panel is on screen: scan fast and include ports. Closed: scan slowly, skip `lsof`.
    private var panelOpen = false
    private var closedScans = 0

    static let openInterval: TimeInterval = 1
    static let closedInterval: TimeInterval = 5

    var busyCount: Int { sessions.filter(\.isBusy).count }
    var visibleSessions: [TerminalSession] { showIdle ? sessions : sessions.filter(\.isBusy) }

    /// `fixture` = static data for snapshots (no scanning, no timer).
    init(fixture: [TerminalSession]? = nil) {
        showIdle = UserDefaults.standard.object(forKey: "showIdle") as? Bool ?? true
        if let fixture {
            sessions = fixture
            isScanning = true // blocks refresh()
            return
        }
        refresh()
        schedule()
    }

    func setPanelOpen(_ open: Bool) {
        guard open != panelOpen else { return }
        panelOpen = open
        schedule()
        if open { refresh() }
    }

    private func schedule() {
        timer?.invalidate()
        let interval = panelOpen ? Self.openInterval : Self.closedInterval
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timer?.tolerance = interval * 0.2 // lets macOS batch wakeups
    }

    func refresh() {
        guard !isScanning else { rescanPending = true; return }
        isScanning = true
        // Ports (and background jobs, found through them) every scan while the panel is open,
        // every 3rd scan (~15s) while closed.
        closedScans = panelOpen ? 0 : closedScans + 1
        let withPorts = panelOpen || closedScans % 3 == 1
        Task.detached(priority: .utility) {
            let scanned = ProcessScanner.scan(includePorts: withPorts)
            await MainActor.run {
                var result = scanned
                if !withPorts {
                    // Keep the last known ports so chips don't flash when the panel opens.
                    let known = Dictionary(self.sessions.map { ($0.tty, $0.ports) }, uniquingKeysWith: { a, _ in a })
                    for i in result.indices { result[i].ports = known[result[i].tty] ?? [] }
                    result += self.sessions.filter(\.isBackground) // refreshed on the next lsof scan
                }
                self.sessions = result
                self.lastUpdate = Date()
                self.isScanning = false
                if self.rescanPending {
                    self.rescanPending = false
                    self.refresh()
                }
            }
        }
    }

    /// Signal the whole foreground job (like the terminal does for Ctrl-C).
    func signal(_ session: TerminalSession, _ sig: Int32) {
        if session.isBackground {
            // No terminal job control here: signal the whole tree, children first.
            for p in session.processes.reversed() { kill(p.pid, sig) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.refresh() }
            return
        }
        guard let leader = session.foregroundLeader else { return }
        if kill(-leader.pgid, sig) != 0 { kill(leader.pid, sig) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.refresh() }
    }

    func signal(pid: Int32, _ sig: Int32) {
        kill(pid, sig)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.refresh() }
    }

    func closeSession(_ session: TerminalSession) {
        if session.isBackground { return signal(session, SIGTERM) }
        kill(session.shell.pid, SIGHUP)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.refresh() }
    }

    private func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("TerminalBar: launch at login failed: \(error)")
        }
    }
}
