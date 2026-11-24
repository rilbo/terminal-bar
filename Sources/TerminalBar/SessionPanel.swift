import AppKit
import SwiftUI

// MARK: - Design tokens

enum Theme {
    static let panelWidth: CGFloat = 360
    static let outerPadding: CGFloat = 6
    static let rowPadding = EdgeInsets(top: 7, leading: 8, bottom: 7, trailing: 8)
    static let rowRadius: CGFloat = 8
    static let iconSize: CGFloat = 26
    static let running = Color(nsColor: .systemGreen)
    static let hoverFill = Color.primary.opacity(0.07)
    static let insetFill = Color.primary.opacity(0.045)
    static let hairline = Color.primary.opacity(0.08)
}

/// Lets the snapshot tool force hover/expanded states.
struct SnapshotState: Equatable {
    var hovered: String?
    var expanded: Set<String> = []
}

private struct SnapshotStateKey: EnvironmentKey { static let defaultValue: SnapshotState? = nil }
extension EnvironmentValues {
    var snapshotState: SnapshotState? {
        get { self[SnapshotStateKey.self] }
        set { self[SnapshotStateKey.self] = newValue }
    }
}

// MARK: - Panel

struct SessionPanel: View {
    @EnvironmentObject private var store: SessionStore

    var body: some View {
        let busy = store.sessions.filter(\.isBusy)
        let idle = store.sessions.filter { !$0.isBusy }

        VStack(spacing: 0) {
            header
            Rectangle().fill(Theme.hairline).frame(height: 1)

            if busy.isEmpty && (idle.isEmpty || !store.showIdle) {
                emptyState
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        if !busy.isEmpty {
                            SectionHeader(title: "En cours", count: busy.count)
                            ForEach(busy) { SessionRow(session: $0) }
                        }
                        if store.showIdle && !idle.isEmpty {
                            SectionHeader(title: "Inactifs", count: idle.count)
                                .padding(.top, busy.isEmpty ? 0 : 6)
                            ForEach(idle) { IdleRow(session: $0) }
                        }
                    }
                    .padding(Theme.outerPadding)
                }
                .frame(maxHeight: 560)
                .fixedSize(horizontal: false, vertical: true)
            }

            Rectangle().fill(Theme.hairline).frame(height: 1)
            footer
        }
        .frame(width: Theme.panelWidth)
        .onAppear { store.refresh() }
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Terminaux")
                    .font(.system(size: 13, weight: .semibold))
                Text(summary)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button { store.refresh() } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .help("Rafraîchir")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var summary: String {
        let busy = store.busyCount, total = store.sessions.count
        let running = busy == 0 ? "Aucune commande en cours" : "\(busy) commande\(busy > 1 ? "s" : "") en cours"
        return "\(running) · \(total) session\(total > 1 ? "s" : "")"
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "terminal")
                .font(.system(size: 22, weight: .light))
                .foregroundStyle(.tertiary)
            Text("Aucune commande en cours")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.secondary)
            Text("Les serveurs et scripts lancés dans un terminal apparaîtront ici.")
                .font(.system(size: 11))
                .foregroundStyle(.tertiary)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 32)
        .padding(.vertical, 28)
        .frame(maxWidth: .infinity)
    }

    private var footer: some View {
        HStack(spacing: 4) {
            Menu {
                Toggle("Afficher les shells inactifs", isOn: $store.showIdle)
                Toggle("Lancer au démarrage", isOn: $store.launchAtLogin)
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 12))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .foregroundStyle(.secondary)
            .help("Réglages")

            Spacer()

            Button { NSApp.terminate(nil) } label: {
                HStack(spacing: 6) {
                    Text("Quitter")
                    Text("⌘Q").foregroundStyle(.tertiary)
                }
                .font(.system(size: 11))
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .keyboardShortcut("q")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }
}

private struct SectionHeader: View {
    let title: String
    let count: Int

    var body: some View {
        HStack(spacing: 5) {
            Text(title)
            Text("\(count)").foregroundStyle(.tertiary)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .padding(.bottom, 3)
    }
}

// MARK: - Running session row

struct SessionRow: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.snapshotState) private var snapshot
    let session: TerminalSession
    @State private var hoveringState = false
    @State private var expandedState = false

    private var hovering: Bool { snapshot.map { $0.hovered == session.id } ?? hoveringState }
    private var expanded: Bool { snapshot.map { $0.expanded.contains(session.id) } ?? expandedState }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                HostIcon(session: session, size: Theme.iconSize, running: true)

                VStack(alignment: .leading, spacing: 2) {
                    Text(session.projectName)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                    Text(session.title)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(session.foregroundLeader?.args ?? "")
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                ZStack(alignment: .trailing) {
                    trailingInfo.opacity(hovering ? 0 : 1)
                    actions.opacity(hovering ? 1 : 0)
                }
                .fixedSize()
            }

            if expanded {
                ProcessTree(session: session)
                    .padding(.leading, Theme.iconSize + 10)
            }
        }
        .padding(Theme.rowPadding)
        .background(
            RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
                .fill(hovering || expanded ? Theme.hoverFill : .clear)
        )
        .contentShape(Rectangle())
        .onHover { hoveringState = $0 }
        .onTapGesture { withAnimation(.snappy(duration: 0.22)) { expandedState.toggle() } }
        .contextMenu { SessionContextMenu(session: session) }
    }

    private var trailingInfo: some View {
        HStack(spacing: 6) {
            ForEach(session.ports.prefix(2), id: \.self) { PortChip(port: $0) }
            if session.ports.count > 2 {
                Text("+\(session.ports.count - 2)")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.tertiary)
            }
            Text(formatDuration(session.elapsedSeconds))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(minWidth: 34, alignment: .trailing)
        }
    }

    private var actions: some View {
        HStack(spacing: 0) {
            if session.hostAppPID != nil {
                RowIconButton(symbol: "macwindow", help: "Afficher dans \(session.hostApp ?? "le terminal")") {
                    activateHost(session)
                }
            }
            if let cwd = session.cwd {
                RowIconButton(symbol: "folder", help: "Ouvrir dans le Finder") {
                    NSWorkspace.shared.open(URL(fileURLWithPath: cwd))
                }
            }
            RowIconButton(symbol: "stop.fill", help: "Interrompre (Ctrl-C)") { store.signal(session, SIGINT) }
            RowIconButton(symbol: "xmark", help: "Forcer l'arrêt (SIGKILL)", role: .destructive) {
                store.signal(session, SIGKILL)
            }
        }
    }
}

// MARK: - Idle shell row

private struct IdleRow: View {
    let session: TerminalSession
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            HostIcon(session: session, size: 18, running: false)
                .frame(width: Theme.iconSize)
            Text(session.projectName)
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Text(session.shell.name)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.tertiary)
            Spacer()
            Text(formatDuration(session.elapsedSeconds))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
                .fill(hovering ? Theme.hoverFill : .clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { activateHost(session) }
        .contextMenu { SessionContextMenu(session: session) }
        .help("Afficher dans \(session.hostApp ?? "le terminal")")
    }
}

// MARK: - Pieces

private struct HostIcon: View {
    let session: TerminalSession
    let size: CGFloat
    let running: Bool

    var body: some View {
        Group {
            if let path = session.hostBundlePath {
                Image(nsImage: NSWorkspace.shared.icon(forFile: path))
                    .resizable()
                    .interpolation(.high)
            } else {
                Image(systemName: "terminal")
                    .font(.system(size: size * 0.55))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .saturation(running ? 1 : 0)
        .opacity(running ? 1 : 0.7)
        .overlay(alignment: .bottomTrailing) {
            if running {
                Circle()
                    .fill(Theme.running)
                    .frame(width: 9, height: 9)
                    .overlay(Circle().strokeBorder(Color(nsColor: .windowBackgroundColor), lineWidth: 2).padding(-2))
                    .offset(x: 2, y: 2)
            }
        }
        .help(session.hostApp ?? "")
    }
}

private struct PortChip: View {
    let port: Int

    var body: some View {
        Button {
            if let url = URL(string: "http://localhost:\(port)") { NSWorkspace.shared.open(url) }
        } label: {
            Text(":" + String(port))
                .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                .foregroundStyle(Color.accentColor)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(Capsule().fill(Color.accentColor.opacity(0.12)))
        }
        .buttonStyle(.plain)
        .help("Ouvrir http://localhost:\(port)")
    }
}

private struct RowIconButton: View {
    let symbol: String
    let help: String
    var role: ButtonRole?
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(role: role, action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(role == .destructive ? Color(nsColor: .systemRed) : .secondary)
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(hovering ? Color.primary.opacity(0.08) : .clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
    }
}

private struct ProcessTree: View {
    @EnvironmentObject private var store: SessionStore
    let session: TerminalSession

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(session.processes) { proc in
                let depth = session.depth(of: proc)
                HStack(spacing: 8) {
                    Text(proc.shortCommand)
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(depth == 0 ? .secondary : .primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.leading, CGFloat(depth) * 10)
                        .help(proc.args)
                    Spacer(minLength: 8)
                    Text(formatMemory(proc.rssKB))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.tertiary)
                    Text(String(proc.pid))
                        .font(.system(size: 10.5).monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .frame(width: 40, alignment: .trailing)
                }
                .padding(.vertical, 2.5)
                .contextMenu {
                    Button("Terminer \(proc.pid) (SIGTERM)") { store.signal(pid: proc.pid, SIGTERM) }
                    Button("Forcer l'arrêt \(proc.pid) (SIGKILL)") { store.signal(pid: proc.pid, SIGKILL) }
                    Button("Copier la commande") { copy(proc.args) }
                }
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous).fill(Theme.insetFill)
        )
    }
}

private struct SessionContextMenu: View {
    @EnvironmentObject private var store: SessionStore
    let session: TerminalSession

    var body: some View {
        if session.isBusy {
            Button("Interrompre (Ctrl-C)") { store.signal(session, SIGINT) }
            Button("Terminer (SIGTERM)") { store.signal(session, SIGTERM) }
            Button("Forcer l'arrêt (SIGKILL)") { store.signal(session, SIGKILL) }
            Divider()
        }
        if session.hostAppPID != nil {
            Button("Afficher dans \(session.hostApp ?? "le terminal")") { activateHost(session) }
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
        Divider()
        Button("Fermer la session (SIGHUP)") { store.closeSession(session) }
    }
}

private func activateHost(_ session: TerminalSession) {
    guard let pid = session.hostAppPID else { return }
    NSRunningApplication(processIdentifier: pid)?.activate()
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
