import AppKit
import ServiceManagement
import SwiftUI

@main
struct TerminalBarApp: App {
    @StateObject private var store = SessionStore()

    init() {
        if let i = CommandLine.arguments.firstIndex(of: "--snapshot"), i + 1 < CommandLine.arguments.count {
            Snapshot.run(outputDirectory: CommandLine.arguments[i + 1])
            exit(0)
        }
    }

    var body: some Scene {
        MenuBarExtra {
            SessionPanel()
                .environmentObject(store)
        } label: {
            Image(nsImage: MenuBarIcon.make(count: store.busyCount))
        }
        .menuBarExtraStyle(.window)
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
        image.accessibilityDescription = "\(count) commandes en cours"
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
        timer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        guard !isScanning else { return }
        isScanning = true
        Task.detached(priority: .utility) {
            let result = ProcessScanner.scan()
            await MainActor.run {
                self.sessions = result
                self.lastUpdate = Date()
                self.isScanning = false
            }
        }
    }

    /// Signal the whole foreground job (like the terminal does for Ctrl-C).
    func signal(_ session: TerminalSession, _ sig: Int32) {
        guard let leader = session.foregroundLeader else { return }
        if kill(-leader.pgid, sig) != 0 { kill(leader.pid, sig) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.refresh() }
    }

    func signal(pid: Int32, _ sig: Int32) {
        kill(pid, sig)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in self?.refresh() }
    }

    func closeSession(_ session: TerminalSession) {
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
