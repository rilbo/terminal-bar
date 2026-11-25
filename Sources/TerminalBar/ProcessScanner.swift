import AppKit
import Darwin
import Foundation

/// One row of `ps` output.
struct ProcInfo: Identifiable, Hashable, Sendable {
    let pid: Int32
    let ppid: Int32
    let pgid: Int32
    let tpgid: Int32
    let stat: String
    let cpu: Double
    let rssKB: Int
    let elapsedSeconds: Int
    let tty: String
    let args: String

    var id: Int32 { pid }

    /// `"/opt/homebrew/bin/php artisan serve"` -> `"php artisan serve"`.
    var shortCommand: String {
        let parts = args.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
        guard let first = parts.first else { return args }
        var name = (String(first) as NSString).lastPathComponent
        if name.hasPrefix("-") { name.removeFirst() } // login shells: "-zsh"
        guard parts.count > 1 else { return name }
        // Hide noisy `--flag=/long/path` args (e.g. dartvm launched by `flutter run`).
        let rest = parts[1].split(separator: " ").filter { !($0.hasPrefix("--") && $0.contains("=/")) }
        return ([name] + rest.map(String.init)).joined(separator: " ")
    }

    var name: String {
        String(shortCommand.split(separator: " ").first ?? "")
    }
}

/// Everything running in one terminal tab/window (one TTY).
struct TerminalSession: Identifiable, Hashable, Sendable {
    let tty: String
    let shell: ProcInfo
    let processes: [ProcInfo]        // every process on this TTY, tree order
    let foregroundLeader: ProcInfo?  // job currently in the foreground (nil = shell idle)
    let hostApp: String?
    let hostAppPID: Int32?
    let hostBundlePath: String?
    let cwd: String?
    var ports: [Int]
    /// Dev server running with no terminal (started by an AI agent, or detached).
    var isBackground = false
    /// Who started a background job ("Claude Code", "Codex"…), nil if detached.
    var launcher: String? = nil

    var id: String { tty }
    var isBusy: Bool { foregroundLeader != nil }
    var totalCPU: Double { processes.reduce(0) { $0 + $1.cpu } }
    var totalRSSKB: Int { processes.reduce(0) { $0 + $1.rssKB } }
    var title: String { foregroundLeader?.shortCommand ?? shell.name }
    var elapsedSeconds: Int { (foregroundLeader ?? shell).elapsedSeconds }
    /// Folder name of the cwd ("timewave-front"), or the command if unknown / home.
    var projectName: String {
        guard let cwd, cwd != "/" else { return foregroundLeader?.name ?? shell.name }
        if cwd == NSHomeDirectory() { return "~" }
        let name = (cwd as NSString).lastPathComponent
        return name.count > 22 ? String(name.prefix(21)) + "…" : name
    }

    /// Depth of each process in the TTY's tree, for indentation.
    func depth(of proc: ProcInfo) -> Int {
        let byPID = Dictionary(uniqueKeysWithValues: processes.map { ($0.pid, $0) })
        var depth = 0
        var current = proc
        while let parent = byPID[current.ppid], depth < 20 {
            depth += 1
            current = parent
        }
        return depth
    }
}

enum ProcessScanner {
    /// `includePorts: false` skips `lsof` (the costlier half of a scan); sessions then have no ports.
    static func scan(includePorts: Bool = true) -> [TerminalSession] {
        let procs = readProcesses()
        let ttyProcs = procs.filter { $0.tty != "??" && !$0.tty.isEmpty }
        let allByPID = Dictionary(uniqueKeysWithValues: procs.map { ($0.pid, $0) })
        let ports = includePorts ? listeningPorts() : [:]

        let grouped = Dictionary(grouping: ttyProcs, by: \.tty)
        var sessions: [TerminalSession] = []

        for (tty, list) in grouped {
            let pidsOnTTY = Set(list.map(\.pid))
            // Roots = processes whose parent is not on the same TTY.
            let roots = list.filter { !pidsOnTTY.contains($0.ppid) }.sorted { $0.pid < $1.pid }
            guard var shell = roots.first else { continue }
            // `login -> zsh`: use the real shell.
            if shell.name == "login", let child = list.first(where: { $0.ppid == shell.pid }) {
                shell = child
            }

            let ordered = treeOrder(list)
            let leader: ProcInfo? = {
                let fg = shell.tpgid
                guard fg > 0, fg != shell.pgid else { return nil }
                return list.first(where: { $0.pid == fg }) ?? list.first(where: { $0.pgid == fg })
            }()

            let (hostName, hostPID, hostPath) = hostApp(for: shell, allByPID: allByPID)
            let cwd = workingDirectory(of: leader?.pid ?? shell.pid) ?? workingDirectory(of: shell.pid)
            let sessionPorts = Array(Set(list.flatMap { ports[$0.pid] ?? [] })).sorted()

            sessions.append(TerminalSession(
                tty: tty,
                shell: shell,
                processes: ordered,
                foregroundLeader: leader,
                hostApp: hostName,
                hostAppPID: hostPID,
                hostBundlePath: hostPath,
                cwd: cwd,
                ports: sessionPorts
            ))
        }

        sessions.sort {
            if $0.isBusy != $1.isBusy { return $0.isBusy }
            return $0.tty.localizedStandardCompare($1.tty) == .orderedAscending
        }
        // Background jobs are found through their listening ports, so they need `lsof`.
        if includePorts {
            sessions += backgroundSessions(procs: procs, allByPID: allByPID, ports: ports)
        }
        return sessions
    }

    // MARK: - Background dev servers (no TTY)

    /// Parent process names of coding agents that run commands without a terminal.
    static let agents: [String: String] = [
        "claude": "Claude", "codex": "Codex", "opencode": "OpenCode",
        "cursor-agent": "Cursor", "gemini": "Gemini", "amp": "Amp", "aider": "Aider",
    ]
    private static let shells: Set<String> = ["sh", "zsh", "bash", "fish", "dash"]

    /// Processes with no terminal that listen on a TCP port and run inside a folder of the
    /// user's home (dev servers). Grouped by the command that started them.
    private static func backgroundSessions(procs: [ProcInfo], allByPID: [Int32: ProcInfo],
                                           ports: [Int32: [Int]]) -> [TerminalSession] {
        let home = NSHomeDirectory()
        let me = ProcessInfo.processInfo.processIdentifier
        let children = Dictionary(grouping: procs, by: \.ppid)
        var seenRoots = Set<Int32>()
        var result: [TerminalSession] = []

        for pid in ports.keys.sorted() {
            guard let proc = allByPID[pid], proc.tty == "??", proc.pid != me else { continue }
            let exe = String(proc.args.split(separator: " ").first ?? "")
            // Skip apps, system services and simulators.
            guard !exe.contains(".app/"), !exe.hasPrefix("/System/"), !exe.hasPrefix("/usr/"),
                  !exe.contains("/Library/") else { continue }
            guard let cwd = workingDirectory(of: pid), cwd.hasPrefix(home + "/") else { continue }

            // Climb to the command that was launched (stop at launchd, an app or an agent).
            var root = proc
            while let parent = allByPID[root.ppid], parent.pid > 1, parent.tty == "??",
                  !parent.args.contains(".app/"), agents[parent.name] == nil {
                root = parent
            }
            guard seenRoots.insert(root.pid).inserted else { continue }

            var tree: [ProcInfo] = []
            func visit(_ p: ProcInfo) {
                tree.append(p)
                for c in (children[p.pid] ?? []).sorted(by: { $0.pid < $1.pid }) { visit(c) }
            }
            visit(root)

            // Show the real command, not the `zsh -c …` wrapper an agent runs it through.
            var leader = root
            while shells.contains(leader.name),
                  let child = (children[leader.pid] ?? []).min(by: { $0.pid < $1.pid }) {
                leader = child
            }

            let launcherProc = allByPID[root.ppid]
            let launcher = launcherProc.flatMap { agents[$0.name] }
            let (hostName, hostPID, hostPath) = root.ppid > 1
                ? hostApp(for: root, allByPID: allByPID) : (nil, nil, nil)
            let treePIDs = Set(tree.map(\.pid))
            let sessionPorts = Array(Set(treePIDs.flatMap { ports[$0] ?? [] })).sorted()

            result.append(TerminalSession(
                tty: "bg-\(root.pid)", shell: root, processes: tree, foregroundLeader: leader,
                hostApp: hostPID == nil ? nil : hostName, hostAppPID: hostPID, hostBundlePath: hostPath,
                cwd: workingDirectory(of: leader.pid) ?? cwd, ports: sessionPorts,
                isBackground: true, launcher: launcher
            ))
        }
        return result.sorted { $0.elapsedSeconds < $1.elapsedSeconds }
    }

    // MARK: - ps

    private static func readProcesses() -> [ProcInfo] {
        let output = run("/bin/ps", ["-axww", "-o", "pid=,ppid=,pgid=,tpgid=,stat=,%cpu=,rss=,etime=,tty=,args="])
        var result: [ProcInfo] = []
        for line in output.split(separator: "\n") {
            let fields = line.split(separator: " ", maxSplits: 9, omittingEmptySubsequences: true)
            guard fields.count == 10,
                  let pid = Int32(fields[0]), let ppid = Int32(fields[1]),
                  let pgid = Int32(fields[2]), let tpgid = Int32(fields[3]) else { continue }
            result.append(ProcInfo(
                pid: pid, ppid: ppid, pgid: pgid, tpgid: tpgid,
                stat: String(fields[4]),
                cpu: Double(fields[5].replacingOccurrences(of: ",", with: ".")) ?? 0,
                rssKB: Int(fields[6]) ?? 0,
                elapsedSeconds: parseElapsed(String(fields[7])),
                tty: String(fields[8]),
                args: String(fields[9]).trimmingCharacters(in: .whitespaces)
            ))
        }
        return result
    }

    /// `[[dd-]hh:]mm:ss` -> seconds.
    static func parseElapsed(_ s: String) -> Int {
        var days = 0
        var rest = Substring(s)
        if let dash = rest.firstIndex(of: "-") {
            days = Int(rest[..<dash]) ?? 0
            rest = rest[rest.index(after: dash)...]
        }
        let parts = rest.split(separator: ":").compactMap { Int($0) }
        let hms = parts.reduce(0) { $0 * 60 + $1 }
        return days * 86_400 + hms
    }

    private static func treeOrder(_ list: [ProcInfo]) -> [ProcInfo] {
        let pids = Set(list.map(\.pid))
        let children = Dictionary(grouping: list, by: \.ppid)
        var out: [ProcInfo] = []
        func visit(_ p: ProcInfo) {
            out.append(p)
            for c in (children[p.pid] ?? []).sorted(by: { $0.pid < $1.pid }) { visit(c) }
        }
        for root in list.filter({ !pids.contains($0.ppid) }).sorted(by: { $0.pid < $1.pid }) { visit(root) }
        return out
    }

    // MARK: - Host app (Terminal, iTerm, Ghostty, VS Code…)

    private static func hostApp(for shell: ProcInfo, allByPID: [Int32: ProcInfo]) -> (String?, Int32?, String?) {
        var pid = shell.ppid
        for _ in 0..<8 {
            guard pid > 1 else { break }
            if let app = NSRunningApplication(processIdentifier: pid), let name = app.localizedName,
               app.activationPolicy == .regular {
                return (name, pid, app.bundleURL?.path)
            }
            guard let parent = allByPID[pid] else { break }
            pid = parent.ppid
        }
        if let parent = allByPID[shell.ppid] {
            return (parent.name, nil, nil)
        }
        return (nil, nil, nil)
    }

    // MARK: - cwd via libproc

    static func workingDirectory(of pid: Int32) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: &info.pvi_cdir.vip_path) { raw in
            String(cString: raw.bindMemory(to: CChar.self).baseAddress!)
        }
        return path.isEmpty ? nil : path
    }

    // MARK: - Listening TCP ports via lsof

    private static func listeningPorts() -> [Int32: [Int]] {
        let output = run("/usr/sbin/lsof", ["-nP", "-iTCP", "-sTCP:LISTEN", "-Fpn"])
        var result: [Int32: Set<Int>] = [:]
        var currentPID: Int32?
        for line in output.split(separator: "\n") {
            if line.hasPrefix("p") {
                currentPID = Int32(line.dropFirst())
            } else if line.hasPrefix("n"), let pid = currentPID,
                      let colon = line.lastIndex(of: ":"), let port = Int(line[line.index(after: colon)...]) {
                result[pid, default: []].insert(port)
            }
        }
        return result.mapValues { Array($0) }
    }

    // MARK: - Helpers

    private static func run(_ path: String, _ args: [String]) -> String {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: path)
        task.arguments = args
        let pipe = Pipe()
        task.standardOutput = pipe
        task.standardError = FileHandle.nullDevice
        do { try task.run() } catch { return "" }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        return String(decoding: data, as: UTF8.self)
    }
}
