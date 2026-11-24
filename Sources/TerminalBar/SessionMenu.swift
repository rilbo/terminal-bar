import AppKit
import SwiftUI

/// Native drop-down menu: one entry per terminal session, each with a submenu of actions.
struct SessionMenu: View {
    @ObservedObject var store: SessionStore

    var body: some View {
        let busy = store.sessions.filter(\.isBusy)
        let idle = store.sessions.filter { !$0.isBusy }

        if busy.isEmpty {
            Text("Aucune commande en cours")
        } else {
            Section("En cours (\(busy.count))") {
                ForEach(busy) { SessionItem(store: store, session: $0) }
            }
        }

        if store.showIdle, !idle.isEmpty {
            Divider()
            Section("Shells inactifs (\(idle.count))") {
                ForEach(idle) { SessionItem(store: store, session: $0) }
            }
        }

        Divider()
        Toggle("Afficher les shells inactifs", isOn: $store.showIdle)
        Toggle("Lancer au démarrage", isOn: $store.launchAtLogin)
        Button("Rafraîchir") { store.refresh() }.keyboardShortcut("r")
        Button("Quitter Terminal Bar") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
}

private struct SessionItem: View {
    let store: SessionStore
    let session: TerminalSession

    private var title: String {
        var parts = ["\(session.isBusy ? "●" : "○")  \(session.projectName) — \(session.title)"]
        if !session.ports.isEmpty { parts.append(session.ports.map { ":\($0)" }.joined(separator: " ")) }
        parts.append(formatDuration(session.elapsedSeconds))
        return parts.joined(separator: "   ·   ")
    }

    var body: some View {
        Menu(title) {
            if let cwd = session.cwd {
                Text(abbreviate(cwd))
            }
            Text([session.hostApp, session.tty, session.isBusy ? "\(String(format: "%.0f", session.totalCPU))% CPU · \(formatMemory(session.totalRSSKB))" : nil]
                .compactMap { $0 }.joined(separator: " · "))

            Divider()
            if let pid = session.hostAppPID {
                Button("Afficher dans \(session.hostApp ?? "le terminal")") {
                    NSRunningApplication(processIdentifier: pid)?.activate()
                }
            }
            ForEach(session.ports, id: \.self) { port in
                Button("Ouvrir http://localhost:\(port)") {
                    if let url = URL(string: "http://localhost:\(port)") { NSWorkspace.shared.open(url) }
                }
            }
            if let cwd = session.cwd {
                Button("Ouvrir le dossier dans le Finder") { NSWorkspace.shared.open(URL(fileURLWithPath: cwd)) }
                Button("Copier le chemin") { copy(cwd) }
            }
            Button("Copier la commande") { copy(session.foregroundLeader?.args ?? session.shell.args) }

            if session.isBusy {
                Divider()
                Button("Interrompre (Ctrl-C)") { store.signal(session, SIGINT) }
                Button("Terminer (SIGTERM)") { store.signal(session, SIGTERM) }
                Button("Forcer l'arrêt (SIGKILL)") { store.signal(session, SIGKILL) }
            }

            Divider()
            Menu("Processus (\(session.processes.count))") {
                ForEach(session.processes) { proc in
                    Menu(String(repeating: "   ", count: session.depth(of: proc)) + "\(proc.shortCommand.prefix(60))   [\(proc.pid) · \(formatMemory(proc.rssKB))]") {
                        Button("Copier la commande") { copy(proc.args) }
                        Button("Copier le PID") { copy(String(proc.pid)) }
                        Button("Terminer (SIGTERM)") { store.signal(pid: proc.pid, SIGTERM) }
                        Button("Forcer l'arrêt (SIGKILL)") { store.signal(pid: proc.pid, SIGKILL) }
                    }
                }
            }
            Button("Fermer la session (SIGHUP au shell)") { store.closeSession(session) }
        }
    }
}

// MARK: - Formatting

func formatDuration(_ seconds: Int) -> String {
    let d = seconds / 86_400, h = (seconds % 86_400) / 3600, m = (seconds % 3600) / 60
    if d > 0 { return "\(d)j \(h)h" }
    if h > 0 { return "\(h)h \(m)m" }
    if m > 0 { return "\(m)m" }
    return "\(seconds)s"
}

func formatMemory(_ kb: Int) -> String {
    let mb = Double(kb) / 1024
    return mb >= 1024 ? String(format: "%.1f Go", mb / 1024) : String(format: "%.0f Mo", mb)
}

func abbreviate(_ path: String) -> String {
    let home = NSHomeDirectory()
    return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
}

func copy(_ string: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(string, forType: .string)
}
