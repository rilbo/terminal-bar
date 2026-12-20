import AppKit
import SwiftUI

/// `TerminalBar --snapshot <dir>` renders the panel with fixture data to PNGs
/// (light + dark), for design reviews. No screen-recording permission needed.
@MainActor
enum Snapshot {
    static func run(outputDirectory: String) {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let dir = URL(fileURLWithPath: outputDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let sessions = fixtures()
        let surfaces: [(String, [TerminalSession], SnapshotState)] = [
            ("list", sessions, SnapshotState()),
            ("interaction", sessions, SnapshotState(hovered: sessions[1].id, expanded: [sessions[0].id])),
            ("empty", [], SnapshotState()),
        ]

        for (name, data, state) in surfaces {
            for (mode, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let store = SessionStore(fixture: data)
                store.showIdle = true
                let busy = data.filter(\.isBusy).count
                let scene = SnapshotScene(count: busy) {
                    SessionPanel()
                        .environmentObject(store)
                        .environment(\.snapshotState, state)
                }
                render(scene, appearance: appearance,
                       to: dir.appendingPathComponent("terminalbar-\(name)-\(mode).png"))
            }
        }
        print("Snapshots written to \(dir.path)")
    }

    /// `TerminalBar --frames <dir>` renders the bare panel (transparent background, no chrome)
    /// through a short story, plus the menu bar icon, for the demo GIF and video in `marketing/`.
    static func runFrames(outputDirectory: String) {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.prohibited)
        let dir = URL(fileURLWithPath: outputDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let sessions = fixtures()
        let acme = sessions[0].id, docs = sessions[3].id
        // After "stop": the docs job is gone, its shell is idle.
        var stopped = sessions
        let docsShell = sessions[3].shell
        stopped[3] = TerminalSession(tty: sessions[3].tty, shell: docsShell, processes: [docsShell],
                                     foregroundLeader: nil, hostApp: sessions[3].hostApp, hostAppPID: 999,
                                     hostBundlePath: sessions[3].hostBundlePath, cwd: sessions[3].cwd, ports: [])

        let frames: [(String, [TerminalSession], SnapshotState)] = [
            ("1-list", sessions, SnapshotState()),
            ("2-hover-acme", sessions, SnapshotState(hovered: acme)),
            ("3-expanded-acme", sessions, SnapshotState(hovered: acme, expanded: [acme])),
            ("4-hover-docs", sessions, SnapshotState(hovered: docs)),
            ("5-stopped", stopped, SnapshotState()),
        ]
        for (name, data, state) in frames {
            for (mode, appearance) in [("light", NSAppearance.Name.aqua), ("dark", .darkAqua)] {
                let store = SessionStore(fixture: data)
                store.showIdle = true
                let panel = SessionPanel()
                    .environmentObject(store)
                    .environment(\.snapshotState, state)
                render(panel, appearance: appearance, transparent: true,
                       to: dir.appendingPathComponent("panel-\(name)-\(mode).png"))
            }
        }
        for count in [sessions, stopped].map({ $0.filter(\.isBusy).count }) {
            for (mode, color) in [("light", NSColor.black), ("dark", NSColor.white)] {
                writeTinted(MenuBarIcon.make(count: count), color: color, scale: 2,
                            to: dir.appendingPathComponent("menubar-icon-\(count)-\(mode).png"))
            }
        }
        print("Frames written to \(dir.path)")
    }

    private static func writeTinted(_ image: NSImage, color: NSColor, scale: CGFloat, to url: URL) {
        let size = image.size
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale),
                                         pixelsHigh: Int(size.height * scale), bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: size))
        color.set()
        NSRect(origin: .zero, size: size).fill(using: .sourceAtop)
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    private static func render<V: View>(_ view: V, appearance: NSAppearance.Name,
                                        transparent: Bool = false, to url: URL) {
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: appearance)
        let size = host.fittingSize
        host.frame = NSRect(origin: .zero, size: size)

        let window = NSWindow(contentRect: NSRect(x: -20_000, y: -20_000, width: size.width, height: size.height),
                              styleMask: .borderless, backing: .buffered, defer: false)
        if transparent {
            window.backgroundColor = .clear
            window.isOpaque = false
        }
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        window.orderBack(nil)
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))

        guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
        host.cacheDisplay(in: host.bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
        window.orderOut(nil)
    }

    // MARK: - Fixture data (fictional projects)

    private static func fixtures() -> [TerminalSession] {
        let home = NSHomeDirectory()
        let t3 = "/Applications/T3 Code (Beta).app"
        let warp = "/Applications/Warp.app"
        let terminal = "/System/Applications/Utilities/Terminal.app"
        let vscode = "/Applications/Visual Studio Code.app"
        var nextPID: Int32 = 41_200

        func session(_ tty: String, cwd: String, app: (String, String), shellAge: Int,
                     job: [(String, Int)] = [], jobAge: Int = 0, ports: [Int] = []) -> TerminalSession {
            nextPID += 37
            let shellPID = nextPID
            let shell = proc(shellPID, ppid: 1, pgid: shellPID, tpgid: job.isEmpty ? shellPID : shellPID + 1,
                             tty: tty, age: shellAge, args: "/bin/zsh", rss: 1_100)
            var procs = [shell]
            var parent = shellPID
            for (i, (args, rss)) in job.enumerated() {
                let pid = shellPID + Int32(i) + 1
                procs.append(proc(pid, ppid: parent, pgid: shellPID + 1, tpgid: shellPID + 1,
                                  tty: tty, age: jobAge, args: args, rss: rss, cpu: i == job.count - 1 ? 1.4 : 0.2))
                parent = pid
            }
            return TerminalSession(
                tty: tty, shell: shell, processes: procs,
                foregroundLeader: job.isEmpty ? nil : procs[1],
                hostApp: (app.0 as NSString).deletingPathExtension, hostAppPID: 999,
                hostBundlePath: FileManager.default.fileExists(atPath: app.1) ? app.1 : nil,
                cwd: cwd.isEmpty ? home : "\(home)/Code/\(cwd)", ports: ports)
        }

        var agentJob = session("bg", cwd: "storefront", app: ("T3 Code", t3), shellAge: 260,
                               job: [("mise run dev", 2_400), ("node vite dev", 150_000)], jobAge: 260, ports: [5174, 9292])
        agentJob = TerminalSession(tty: "bg-1", shell: agentJob.processes[1], processes: Array(agentJob.processes.dropFirst()),
                                   foregroundLeader: agentJob.processes[1], hostApp: "T3 Code", hostAppPID: 999,
                                   hostBundlePath: agentJob.hostBundlePath, cwd: agentJob.cwd, ports: agentJob.ports,
                                   isBackground: true, launcher: "Claude")

        return [
            session("ttys002", cwd: "acme-web", app: ("T3 Code", t3), shellAge: 30_000,
                    job: [("pnpm dev", 6_000), ("node /Users/dev/acme-web/node_modules/.bin/vite", 182_000),
                          ("/Users/dev/acme-web/node_modules/@esbuild/darwin-arm64/bin/esbuild --service=0.25.12", 9_800)],
                    jobAge: 8_040, ports: [5173]),
            session("ttys004", cwd: "billing-api", app: ("Warp", warp), shellAge: 70_000,
                    job: [("/opt/homebrew/bin/php artisan serve", 4_700), ("/opt/homebrew/Cellar/php/8.5.1/bin/php -S 127.0.0.1:8000", 31_000)],
                    jobAge: 59_460, ports: [8000]),
            session("ttys005", cwd: "mobile-app", app: ("Terminal", terminal), shellAge: 4_000,
                    job: [("flutter run -d \"iPhone 17 Pro\"", 3_600), ("dart run", 412_000)], jobAge: 2_890),
            session("ttys007", cwd: "docs", app: ("Visual Studio Code", vscode), shellAge: 900,
                    job: [("npm run dev", 3_200), ("node astro dev", 240_000)], jobAge: 312, ports: [4321, 9229, 24678]),
            agentJob,
            session("ttys001", cwd: "marketing-site", app: ("Warp", warp), shellAge: 101_000),
            session("ttys003", cwd: "", app: ("T3 Code", t3), shellAge: 1_320),
            session("ttys006", cwd: "billing-api", app: ("T3 Code", t3), shellAge: 260_000),
        ]
    }

    private static func proc(_ pid: Int32, ppid: Int32, pgid: Int32, tpgid: Int32, tty: String,
                             age: Int, args: String, rss: Int, cpu: Double = 0) -> ProcInfo {
        ProcInfo(pid: pid, ppid: ppid, pgid: pgid, tpgid: tpgid, stat: "S+", cpu: cpu, rssKB: rss,
                 elapsedSeconds: age, tty: tty, args: args)
    }
}

/// Wallpaper + menu bar strip + panel, approximating how the popover looks on screen.
private struct SnapshotScene<Panel: View>: View {
    let count: Int
    @ViewBuilder let panel: Panel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .trailing, spacing: StatusBarController.gapBelowMenuBar) {
            HStack(spacing: 18) {
                Spacer()
                Image(nsImage: MenuBarIcon.make(count: count))
                    .renderingMode(.template)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.12)))
                Image(systemName: "wifi")
                Image(systemName: "battery.75percent")
                Text(verbatim: "Tue Nov 24  2:32 PM").font(.system(size: 13, weight: .medium))
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 14)
            .frame(height: 30)
            .background(.bar)

            panel
                .background(
                    RoundedRectangle(cornerRadius: StatusBarController.cornerRadius, style: .continuous)
                        .fill(Color(nsColor: .windowBackgroundColor))
                )
                .clipShape(RoundedRectangle(cornerRadius: StatusBarController.cornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: StatusBarController.cornerRadius, style: .continuous)
                        .strokeBorder(Color.primary.opacity(scheme == .dark ? 0.18 : 0.1), lineWidth: 1)
                )
                .padding(.trailing, 150)
                .padding(.bottom, 40)
        }
        .frame(width: 640)
        .background(
            LinearGradient(colors: scheme == .dark
                           ? [Color(red: 0.10, green: 0.12, blue: 0.20), Color(red: 0.22, green: 0.12, blue: 0.24)]
                           : [Color(red: 0.62, green: 0.74, blue: 0.95), Color(red: 0.93, green: 0.70, blue: 0.78)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        )
    }
}
