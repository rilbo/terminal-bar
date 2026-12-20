import AppKit
import SwiftUI

// MARK: - Design tokens

enum Theme {
    static let panelWidth: CGFloat = 372
    static let outerPadding: CGFloat = 6
    static let rowPadding = EdgeInsets(top: 6, leading: 8, bottom: 6, trailing: 8)
    static let rowRadius: CGFloat = 8
    static let insetRadius: CGFloat = 5
    static let iconSize: CGFloat = 26
    static let running = Color(nsColor: .systemGreen)
    static let hairline = Color.primary.opacity(0.1)
    static let hairlineWidth: CGFloat = 0.5

    static func hoverFill(_ scheme: ColorScheme) -> Color { .primary.opacity(scheme == .dark ? 0.12 : 0.07) }
    static func expandedFill(_ scheme: ColorScheme) -> Color { .primary.opacity(scheme == .dark ? 0.055 : 0.04) }
    static func insetFill(_ scheme: ColorScheme) -> Color { scheme == .dark ? .black.opacity(0.18) : .primary.opacity(0.035) }
    /// Small metadata (commands, durations, PIDs, action glyphs): a touch darker than .secondary in light mode.
    static func meta(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color.secondary : Color.primary.opacity(0.7) }
    /// Quiet labels (header summary, section titles, idle metadata): slightly firmer than .secondary in light mode.
    static func subtle(_ scheme: ColorScheme) -> Color { scheme == .dark ? Color.secondary : Color.primary.opacity(0.62) }
    /// Neutral utility glyphs (row actions, refresh, settings).
    static func glyph(_ scheme: ColorScheme) -> Color { .primary.opacity(scheme == .dark ? 0.76 : 0.7) }
    static func chipText(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.55, green: 0.76, blue: 1.0) : Color(red: 0.0, green: 0.34, blue: 0.72)
    }
    static func chipFill(_ scheme: ColorScheme) -> Color { .accentColor.opacity(scheme == .dark ? 0.22 : 0.1) }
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
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let busy = store.sessions.filter { $0.isBusy && !$0.isBackground }
        let background = store.sessions.filter(\.isBackground)
        let idle = store.sessions.filter { !$0.isBusy }

        VStack(spacing: 0) {
            header
            Rectangle().fill(Theme.hairline).frame(height: Theme.hairlineWidth)

            if busy.isEmpty && background.isEmpty && (idle.isEmpty || !store.showIdle) {
                emptyState
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        if !busy.isEmpty {
                            SectionHeader(title: "Running", count: busy.count)
                            ForEach(busy) { SessionRow(session: $0) }
                        }
                        if !background.isEmpty {
                            SectionHeader(title: "Background", count: background.count)
                                .padding(.top, busy.isEmpty ? 0 : 8)
                                .help("Servers with no terminal: started by an AI agent, or detached")
                            ForEach(background) { SessionRow(session: $0) }
                        }
                        if store.showIdle && !idle.isEmpty {
                            SectionHeader(title: "Idle", count: idle.count)
                                .padding(.top, busy.isEmpty && background.isEmpty ? 0 : 8)
                            ForEach(idle) { IdleRow(session: $0) }
                        }
                    }
                    .padding(Theme.outerPadding)
                }
                .frame(maxHeight: 560)
                .fixedSize(horizontal: false, vertical: true)
            }

            Rectangle().fill(Theme.hairline).frame(height: Theme.hairlineWidth)
            footer
        }
        .frame(width: Theme.panelWidth)
    }

    private var header: some View {
        HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("Terminals")
                    .font(.system(size: 14, weight: .semibold))
                Text(summary)
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.subtle(scheme))
            }
            Spacer()
            Button { store.refresh() } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 13, weight: .regular))
                    .frame(width: 24, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .foregroundStyle(Theme.glyph(scheme))
            .help("Refresh")
        }
        .padding(.leading, 14)
        .padding(.trailing, 8)
        .padding(.vertical, 10)
    }

    private var summary: String {
        let busy = store.busyCount, total = store.sessions.count
        let running = busy == 0 ? String(localized: "No commands running")
            : busy == 1 ? String(localized: "1 command running") : String(localized: "\(busy) commands running")
        let sessions = total == 1 ? String(localized: "1 session") : String(localized: "\(total) sessions")
        return "\(running) · \(sessions)"
    }

    private var emptyState: some View {
        VStack(spacing: 8) {
            Image(systemName: "terminal")
                .font(.system(size: 24, weight: .regular))
                .foregroundStyle(scheme == .dark ? AnyShapeStyle(Color.secondary.opacity(0.85)) : AnyShapeStyle(.tertiary))
                .padding(.bottom, 2)
            Text("No commands running")
                .font(.system(size: 13, weight: .semibold))
            Text("Servers and scripts you start in a terminal will show up here.")
                .font(.system(size: 11))
                .foregroundStyle(Theme.meta(scheme))
                .lineSpacing(1.5)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 180)
        }
        .padding(.horizontal, 32)
        .padding(.top, 32)
        .padding(.bottom, 30)
        .frame(maxWidth: .infinity)
    }

    private var footer: some View {
        HStack(spacing: 4) {
            Menu {
                Toggle("Show Idle Shells", isOn: $store.showIdle)
                Toggle("Launch at Login", isOn: $store.launchAtLogin)
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 13))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .foregroundStyle(Theme.glyph(scheme))
            .opacity(scheme == .dark ? 0.85 : 0.8) // borderless menus ignore foregroundStyle; match refresh
            .help("Settings")

            Spacer()

            Button { NSApp.terminate(nil) } label: {
                HStack(spacing: 6) {
                    Text("Quit").foregroundStyle(Theme.glyph(scheme))
                    Text("⌘Q").foregroundStyle(Theme.subtle(scheme))
                }
                .font(.system(size: 11))
            }
            .buttonStyle(.borderless)
            .keyboardShortcut("q")
        }
        .padding(.leading, 10)
        .padding(.trailing, 14)
        .padding(.vertical, 8)
    }
}

private struct SectionHeader: View {
    @Environment(\.colorScheme) private var scheme
    let title: LocalizedStringKey
    let count: Int

    var body: some View {
        HStack(spacing: 5) {
            Text(title)
            Text("\(count)").fontWeight(.regular)
        }
        .font(.system(size: 11, weight: .semibold))
        .foregroundStyle(Theme.subtle(scheme))
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .padding(.bottom, 3)
    }
}

// MARK: - Running session row

struct SessionRow: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.snapshotState) private var snapshot
    @Environment(\.colorScheme) private var scheme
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
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(session.projectName)
                            .font(.system(size: 13, weight: .medium))
                            .lineLimit(1)
                        if session.isBackground {
                            Text(session.launcher.map { String(localized: "via \($0)") } ?? String(localized: "detached"))
                                .font(.system(size: 11))
                                .foregroundStyle(Theme.subtle(scheme))
                                .lineLimit(1)
                                .help(session.launcher.map { String(localized: "Started by \($0), no terminal") }
                                      ?? String(localized: "Process detached from its terminal"))
                        }
                    }
                    Text(session.title)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(Theme.meta(scheme))
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(session.foregroundLeader?.args ?? "")
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Group {
                    if hovering { actions } else { trailingInfo }
                }
                .fixedSize()
            }

            if expanded {
                ProcessTree(session: session)
                    .padding(.leading, Theme.iconSize + 10)
            }
        }
        .padding(Theme.rowPadding)
        .padding(.bottom, expanded ? 2 : 0)
        .background(
            RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
                .fill(hovering ? Theme.hoverFill(scheme) : expanded ? Theme.expandedFill(scheme) : .clear)
        )
        .padding(.bottom, expanded ? 2 : 0) // keeps the expanded block apart from the next row
        .contentShape(Rectangle())
        .onHover { hoveringState = $0 }
        .onTapGesture { withAnimation(.snappy(duration: 0.22)) { expandedState.toggle() } }
        .contextMenu { SessionContextMenu(session: session) }
    }

    private var trailingInfo: some View {
        HStack(spacing: 5) {
            ForEach(session.ports.prefix(2), id: \.self) { PortChip(port: $0) }
            if session.ports.count > 2 {
                Text("+\(session.ports.count - 2)")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(Color.primary.opacity(0.06)))
            }
            Text(formatDuration(session.elapsedSeconds))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(Theme.meta(scheme))
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: 50, alignment: .trailing)
        }
    }

    private var actions: some View {
        HStack(spacing: 0) {
            if session.hostAppPID != nil {
                RowIconButton(symbol: "macwindow", help: showInLabel(session)) {
                    activateHost(session)
                }
            }
            if let cwd = session.cwd {
                RowIconButton(symbol: "folder", help: String(localized: "Open in Finder")) {
                    NSWorkspace.shared.open(URL(fileURLWithPath: cwd))
                }
            }
            RowIconButton(symbol: "stop.circle", help: session.isBackground ? String(localized: "Stop (SIGTERM)") : String(localized: "Interrupt (Ctrl-C)")) {
                store.signal(session, session.isBackground ? SIGTERM : SIGINT)
            }
            RowIconButton(symbol: "xmark", help: String(localized: "Force Kill (SIGKILL)"), role: .destructive) {
                store.signal(session, SIGKILL)
            }
        }
        .padding(.trailing, -6) // glyphs end on the 14pt content edge
    }
}

// MARK: - Idle shell row

private struct IdleRow: View {
    let session: TerminalSession
    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 10) {
            HostIcon(session: session, size: 18, running: false)
                .frame(width: Theme.iconSize)
            HStack(spacing: 6) {
                Text(session.projectName)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Color.primary.opacity(0.78))
                    .lineLimit(1)
                Text(session.shell.name)
                    .font(.system(size: 11, design: .monospaced))
                    .foregroundStyle(Theme.subtle(scheme))
            }
            Spacer()
            Text(formatDuration(session.elapsedSeconds))
                .font(.system(size: 11).monospacedDigit())
                .foregroundStyle(Theme.subtle(scheme))
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: Theme.rowRadius, style: .continuous)
                .fill(hovering ? Theme.hoverFill(scheme) : .clear)
        )
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .onTapGesture { activateHost(session) }
        .contextMenu { SessionContextMenu(session: session) }
        .help(showInLabel(session))
    }
}

// MARK: - Pieces

private struct HostIcon: View {
    @Environment(\.colorScheme) private var scheme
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
        .opacity(running ? 1 : scheme == .dark ? 0.85 : 0.8)
        // Status dot punched out of the icon (no halo on hover fills or vibrancy).
        .overlay(alignment: .bottomTrailing) {
            if running {
                Circle().frame(width: 11, height: 11)
                    .offset(x: 1.5 + 1.5, y: 1.5 + 1.5)
                    .blendMode(.destinationOut)
            }
        }
        .compositingGroup()
        .overlay(alignment: .bottomTrailing) {
            if running {
                Circle()
                    .fill(Theme.running)
                    .frame(width: 8, height: 8)
                    .offset(x: 1.5, y: 1.5)
            }
        }
        .help(session.hostApp ?? "")
    }
}

private struct PortChip: View {
    let port: Int
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button {
            if let url = URL(string: "http://localhost:\(port)") { NSWorkspace.shared.open(url) }
        } label: {
            Text(":" + String(port))
                .font(.system(size: 11, weight: .medium).monospacedDigit())
                .foregroundStyle(Theme.chipText(scheme))
                .padding(.horizontal, 6)
                .padding(.vertical, 2.5)
                .background(Capsule().fill(Theme.chipFill(scheme)))
        }
        .buttonStyle(.plain)
        .help("Open http://localhost:\(port)")
    }
}

private struct RowIconButton: View {
    let symbol: String
    let help: String
    var role: ButtonRole?
    let action: () -> Void
    @Environment(\.colorScheme) private var scheme
    @State private var hovering = false

    var body: some View {
        let destructive = role == .destructive
        Button(role: role, action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: symbol == "stop.circle" ? .light : .regular))
                .foregroundStyle(destructive && hovering ? Color(nsColor: .systemRed) : Theme.glyph(scheme))
                .frame(width: 24, height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(hovering ? (destructive ? Color(nsColor: .systemRed).opacity(0.12) : Color.primary.opacity(0.08)) : .clear)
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
    @Environment(\.colorScheme) private var scheme
    let session: TerminalSession

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(session.processes) { proc in
                let depth = session.depth(of: proc)
                HStack(spacing: 6) {
                    Text(proc.shortCommand)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(depth == 0 ? .secondary : .primary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .padding(.leading, CGFloat(depth) * 8)
                        .help(proc.args)
                    Spacer(minLength: 2)
                    Text(formatMemory(proc.rssKB))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(depth == 0 ? Theme.meta(scheme) : .primary)
                    Text(String(proc.pid))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(Theme.meta(scheme))
                        .frame(minWidth: 38, alignment: .trailing)
                        .padding(.leading, 4)
                }
                .padding(.vertical, 2.5)
                .contextMenu {
                    Button("Terminate \(String(proc.pid)) (SIGTERM)") { store.signal(pid: proc.pid, SIGTERM) }
                    Button("Force Kill \(String(proc.pid)) (SIGKILL)") { store.signal(pid: proc.pid, SIGKILL) }
                    Button("Copy Command") { copy(proc.args) }
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: Theme.insetRadius, style: .continuous)
                .fill(Theme.insetFill(scheme))
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.insetRadius, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: Theme.hairlineWidth)
                )
        )
    }
}

private struct SessionContextMenu: View {
    @EnvironmentObject private var store: SessionStore
    let session: TerminalSession

    var body: some View {
        if session.isBusy {
            Button("Interrupt (Ctrl-C)") { store.signal(session, SIGINT) }
            Button("Terminate (SIGTERM)") { store.signal(session, SIGTERM) }
            Button("Force Kill (SIGKILL)") { store.signal(session, SIGKILL) }
            Divider()
        }
        if session.hostAppPID != nil {
            Button(showInLabel(session)) { activateHost(session) }
        }
        ForEach(session.ports, id: \.self) { port in
            Button("Open http://localhost:\(port)") {
                if let url = URL(string: "http://localhost:\(port)") { NSWorkspace.shared.open(url) }
            }
        }
        if let cwd = session.cwd {
            Button("Open Folder in Finder") { NSWorkspace.shared.open(URL(fileURLWithPath: cwd)) }
            Button("Copy Path") { copy(cwd) }
        }
        Button("Copy Command") { copy(session.foregroundLeader?.args ?? session.shell.args) }
        Divider()
        if !session.isBackground {
            Button("Close Session (SIGHUP)") { store.closeSession(session) }
        }
    }
}

private func showInLabel(_ session: TerminalSession) -> String {
    String(localized: "Show in \(session.hostApp ?? String(localized: "the terminal"))")
}

private func activateHost(_ session: TerminalSession) {
    guard let pid = session.hostAppPID else { return }
    NSRunningApplication(processIdentifier: pid)?.activate()
}

// MARK: - Formatting

func formatDuration(_ seconds: Int) -> String {
    let d = seconds / 86_400, h = (seconds % 86_400) / 3600, m = (seconds % 3600) / 60
    if d > 0 { return String(localized: "duration.days", defaultValue: "\(d)d \(h)h") }
    if h > 0 { return "\(h)h \(m)m" }
    if m > 0 { return "\(m)m" }
    return "\(seconds)s"
}

func formatMemory(_ kb: Int) -> String {
    let mb = Double(kb) / 1024
    return mb >= 1024
        ? String(localized: "memory.gb", defaultValue: "\(String(format: "%.1f", mb / 1024)) GB")
        : String(localized: "memory.mb", defaultValue: "\(String(format: "%.0f", mb)) MB")
}

func abbreviate(_ path: String) -> String {
    let home = NSHomeDirectory()
    return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
}

func copy(_ string: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(string, forType: .string)
}
