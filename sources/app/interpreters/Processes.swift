import Darwin
import Foundation
import TiroCore

/// The process table, read from the kernel (no subprocess, no permission).
struct Processes {
    struct Entry {
        var pid: pid_t
        var parent: pid_t
        var group: pid_t
        /// The group in front on its terminal, and the terminal; 0 without one.
        var frontGroup: pid_t
        var terminal: dev_t
        var name: String
    }

    private let byPID: [pid_t: Entry]
    private let children: [pid_t: [pid_t]]

    init() {
        var byPID: [pid_t: Entry] = [:], children: [pid_t: [pid_t]] = [:]
        // Not libproc: it won't say anything about `login`, which is root's and sits between a
        // terminal and its shells.
        var mib = [CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0]
        var size = 0
        let stride = MemoryLayout<kinfo_proc>.stride
        if sysctl(&mib, 4, nil, &size, nil, 0) == 0 {
            // Room for whatever starts meanwhile.
            var list = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 64)
            size = list.count * stride
            if sysctl(&mib, 4, &list, &size, nil, 0) == 0 {
                for info in list.prefix(size / stride) {
                    let name = withUnsafeBytes(of: info.kp_proc.p_comm) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
                    let terminal = info.kp_eproc.e_tdev
                    let entry = Entry(pid: info.kp_proc.p_pid, parent: info.kp_eproc.e_ppid, group: info.kp_eproc.e_pgid,
                                      frontGroup: info.kp_eproc.e_tpgid, terminal: terminal == -1 ? 0 : terminal, name: name)
                    byPID[entry.pid] = entry
                    children[entry.parent, default: []].append(entry.pid)
                }
            }
        }
        self.byPID = byPID
        self.children = children
    }

    func named(_ name: String) -> [pid_t] { byPID.values.filter { $0.name == name }.map(\.pid) }

    /// Everything below a process.
    func descendants(of pid: pid_t) -> [Entry] {
        var out: [Entry] = [], queue = children[pid] ?? [], seen: Set<pid_t> = [pid]
        while let next = queue.popLast() {
            guard seen.insert(next).inserted, let entry = byPID[next] else { continue }
            out.append(entry)
            queue += children[next] ?? []
        }
        return out
    }

    // MARK: - One process

    static func directory(of pid: pid_t) -> String? {
        var info = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &info, size) == size else { return nil }
        let path = withUnsafeBytes(of: info.pvi_cdir.vip_path) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return path.isEmpty ? nil : path
    }

    static func path(of pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: 4096)
        return proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 ? String(cString: buffer) : nil
    }

    /// Its arguments (never its environment, which is where secrets live).
    static func arguments(of pid: pid_t) -> [String]? {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return nil }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buffer, &size, nil, 0) == 0, size > 4 else { return nil }
        let count = buffer.withUnsafeBytes { $0.load(as: Int32.self) }
        guard count > 0, count < 4096 else { return nil }
        // argc, the executable's path, padding, then the arguments, each ended by a zero.
        var i = 4
        while i < size, buffer[i] != 0 { i += 1 }
        while i < size, buffer[i] == 0 { i += 1 }
        var out: [String] = []
        while out.count < Int(count), i < size {
            let start = i
            while i < size, buffer[i] != 0 { i += 1 }
            out.append(String(decoding: buffer[start..<i], as: UTF8.self))
            i += 1
        }
        return out.isEmpty ? nil : out
    }

    // MARK: - Terminals

    /// The terminals run by these processes: what's in front on each, where, and when it was last typed in.
    func panes(under roots: [pid_t]) -> [TerminalPane] {
        var byTerminal: [dev_t: [Entry]] = [:]
        for root in roots { for entry in descendants(of: root) where entry.terminal != 0 { byTerminal[entry.terminal, default: []].append(entry) } }
        return byTerminal.compactMap { terminal, entries in
            guard let name = devname(terminal, S_IFCHR).map({ String(cString: $0) }) else { return nil }
            var info = stat()
            guard stat("/dev/" + name, &info) == 0 else { return nil }
            let usedAt = Date(timeIntervalSince1970: Double(info.st_atimespec.tv_sec) + Double(info.st_atimespec.tv_nsec) / 1e9)
            let front = entries.filter { $0.group == $0.frontGroup }
            // The group's leader is what was typed; its children are how it works.
            let leader = front.first { $0.pid == $0.group } ?? front.min { $0.pid < $1.pid }
            let shell = entries.filter { Terminals.isShell($0.name) && $0.name != "login" }.min { $0.pid < $1.pid }
            let directory = (leader ?? shell).flatMap { Self.directory(of: $0.pid) } ?? shell.flatMap { Self.directory(of: $0.pid) }
            let command = leader.flatMap { Terminals.isShell($0.name) ? nil : (Self.arguments(of: $0.pid) ?? [$0.name]) }
            return TerminalPane(tty: name, usedAt: usedAt, directory: directory, command: command)
        }
    }
}

/// The repository around a folder, read from its files.
enum Repository {
    struct Found { var root: String; var branch: String?; var remote: String? }

    static func around(_ directory: String) -> Found? {
        // Looking in a guarded folder makes macOS ask, which isn't worth a branch's name.
        guard !Paths.isGuarded(directory) else { return nil }
        let fm = FileManager.default
        var folder = URL(fileURLWithPath: directory).standardizedFileURL
        for _ in 0..<24 {
            let git = folder.appendingPathComponent(".git")
            var isFolder: ObjCBool = false
            if fm.fileExists(atPath: git.path, isDirectory: &isFolder) {
                var gitFolder = git
                if !isFolder.boolValue {
                    // A worktree or submodule: a file that says where.
                    guard let line = try? String(contentsOf: git, encoding: .utf8), line.hasPrefix("gitdir: ") else { return nil }
                    gitFolder = URL(fileURLWithPath: line.dropFirst(8).trimmingCharacters(in: .whitespacesAndNewlines), relativeTo: folder)
                }
                func read(_ url: URL) -> String? { try? String(contentsOf: url, encoding: .utf8) }
                var common = gitFolder
                if let path = read(gitFolder.appendingPathComponent("commondir"))?.trimmingCharacters(in: .whitespacesAndNewlines) {
                    common = URL(fileURLWithPath: path, relativeTo: gitFolder)
                }
                return Found(root: folder.path, branch: read(gitFolder.appendingPathComponent("HEAD")).flatMap { Git.branch(head: $0) },
                             remote: read(common.appendingPathComponent("config")).flatMap { Git.remote(config: $0) })
            }
            let parent = folder.deletingLastPathComponent()
            if parent.path == folder.path || parent.path.isEmpty { return nil }
            folder = parent
        }
        return nil
    }
}
