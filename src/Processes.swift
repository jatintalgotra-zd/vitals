import AppKit

/// Pid plus start time. A pid alone can be reused by an unrelated process once the first exits.
struct ProcID: Hashable {
    let pid: pid_t
    let start: UInt64
}

/// A process plus everything it spawned, shown as one row. A `go test` run is the go command,
/// its compile steps and each test binary: killing only `go` leaves the test binary running.
struct ProcGroup: Identifiable {
    let id: ProcID          // the group's top process
    let name: String        // app name, or the tool's name for a command line ("claude")
    let detail: String      // the rest of a command line ("--resume ac6d…"); empty for apps
    let appPath: String?    // the .app bundle, for its icon; nil for command-line tools
    let command: String     // full command line, for the tooltip
    let count: Int
    let memory: UInt64      // physical footprint in bytes, the figure Activity Monitor shows
    let cpu: Double?        // share of the whole Mac, 0-100; nil until a second scan gives a baseline
    let killable: Bool
}

/// The process macOS holds responsible for `pid`. For a service launchd starts on an app's
/// behalf, such as Docker's virtual machine, that is the app. Private but stable: Activity
/// Monitor and the privacy prompts rely on the same attribution.
@_silgen_name("responsibility_get_pid_responsible_for_pid")
private func responsiblePid(_ pid: pid_t) -> pid_t

/// Lists this user's processes grouped by tree, and stops a group.
///
/// Called only from the sampler queue, and only while the detail menu is open: one scan
/// reads every process (~2 ms), so it never runs in the background.
///
/// Root and system processes cannot be read without privileges. That is also exactly the set
/// we could not signal anyway, so nothing that could be killed is hidden.
final class Processes {
    private struct Proc {
        let id: ProcID
        let ppid: pid_t
        let name: String
        let memory: UInt64
        let cpu: UInt64     // user + system time, in mach ticks
    }

    /// Never offered a kill button: loginwindow runs as the user, and killing it logs out.
    private static let protected: Set<String> = ["loginwindow"]

    /// A process started from one of these heads its own group, so `go test` run from a
    /// terminal is its own row rather than part of the shell or the terminal app.
    private static let shells: Set<String> = [
        "zsh", "bash", "sh", "fish", "dash", "tcsh", "csh", "ksh", "login", "tmux", "screen",
    ]

    /// Rows the detail menu shows.
    static let rows = 7

    private let me = getpid()
    private let cores = Double(max(sysctlInt("hw.logicalcpu"), 1))
    private var paths: [ProcID: String] = [:]
    private var responsible: [ProcID: pid_t] = [:]
    private var apps: [ProcID: AppInfo?] = [:]

    private struct AppInfo { let name: String; let path: String }
    private var commands: [ProcID: String] = [:]
    private var prevCPU: [ProcID: UInt64] = [:]
    private var prevAt: UInt64 = 0
    private var members: [ProcID: [ProcID]] = [:]

    /// The heaviest groups: up to `limit` by memory plus up to `limit` by CPU, unsorted, so
    /// the detail menu can switch its sort order without waiting for a scan.
    func scan(limit: Int = Processes.rows) -> [ProcGroup] {
        let now = mach_absolute_time()
        let procs = Processes.list()
        var byPid: [pid_t: Proc] = [:]
        byPid.reserveCapacity(procs.count)
        for p in procs { byPid[p.id.pid] = p }

        // Paths are only needed for parents and group heads. Cached by ProcID, and the cache
        // is rebuilt from what this scan used, so exited processes drop out on their own.
        var usedPaths: [ProcID: String] = [:]
        func path(_ p: Proc) -> String {
            if let hit = usedPaths[p.id] { return hit }
            let v = paths[p.id] ?? Processes.path(p.id.pid)
            usedPaths[p.id] = v
            return v
        }

        // launchd (pid 1) parents every app and service, so for those the responsible
        // process is the real owner. Cached by ProcID: it never changes for a process.
        var usedResponsible: [ProcID: pid_t] = [:]
        /// The parent to group under, and whether it came from the responsibility lookup.
        func owner(of p: Proc) -> (pid: pid_t, adopted: Bool) {
            if p.ppid > 1 { return (p.ppid, false) }
            let r = usedResponsible[p.id] ?? responsible[p.id] ?? responsiblePid(p.id.pid)
            usedResponsible[p.id] = r
            return r > 1 && r != p.id.pid && byPid[r] != nil ? (r, true) : (p.ppid, false)
        }

        /// True when `child` heads its own group instead of joining its parent's.
        func startsGroup(_ child: Proc) -> Bool {
            let up = owner(of: child)
            guard up.pid > 1, let parent = byPid[up.pid] else { return true }
            // A service started on an app's behalf belongs to that app (Docker's VM to Docker).
            if up.adopted { return false }
            if Processes.shells.contains(parent.name) { return true }
            // An app's own helpers stay with it. Anything else an app launched, such as a
            // test run from an IDE, is a separate thing to look at and stop.
            guard let app = Processes.bundle(path(parent)) else { return false }
            return Processes.bundle(path(child)) != app
        }

        var rootOf: [pid_t: pid_t] = [:]
        for p in procs {
            var chain: [pid_t] = []
            var cur = p
            var root = p.id.pid
            while true {
                if let r = rootOf[cur.id.pid] { root = r; break }
                chain.append(cur.id.pid)
                // The depth cap only guards against a malformed parent chain.
                if chain.count > 64 || startsGroup(cur) { root = cur.id.pid; break }
                guard let parent = byPid[owner(of: cur).pid] else { root = cur.id.pid; break }
                cur = parent
            }
            for pid in chain { rootOf[pid] = root }
        }

        struct Acc { var memory: UInt64 = 0; var cpu: UInt64 = 0; var ids: [ProcID] = [] }
        var acc: [pid_t: Acc] = [:]
        var nextCPU: [ProcID: UInt64] = [:]
        nextCPU.reserveCapacity(procs.count)
        for p in procs {
            let root = rootOf[p.id.pid] ?? p.id.pid
            var a = acc[root, default: Acc()]
            a.memory += p.memory
            // A process that started since the last scan did all its work inside the window.
            if let before = prevCPU[p.id] {
                a.cpu += p.cpu >= before ? p.cpu - before : 0
            } else if p.id.start > prevAt {
                a.cpu += p.cpu
            }
            a.ids.append(p.id)
            acc[root] = a
            nextCPU[p.id] = p.cpu
        }

        // Members of every killable group, head first, so terminate() can act on any row.
        var nextMembers: [ProcID: [ProcID]] = [:]
        var killable: Set<pid_t> = []
        for (rootPid, a) in acc {
            guard let root = byPid[rootPid], !Processes.protected.contains(root.name),
                  !a.ids.contains(where: { $0.pid == me }) else { continue }
            killable.insert(rootPid)
            nextMembers[root.id] = [root.id] + a.ids.filter { $0 != root.id }
        }

        // CPU time and mach_absolute_time are both in mach ticks, so the ratio needs no timebase.
        let elapsed = prevAt > 0 && now > prevAt ? Double(now - prevAt) : 0
        var nextCommands: [ProcID: String] = [:]
        var nextApps: [ProcID: AppInfo?] = [:]
        // CPU ticks rank the same as CPU %, so no division is needed to pick the top.
        let byMemory = acc.sorted { $0.value.memory > $1.value.memory }.prefix(limit)
        let byCPU = acc.sorted { $0.value.cpu > $1.value.cpu }.prefix(limit)
        var picked: Set<pid_t> = []
        let top = (byMemory + byCPU).filter { picked.insert($0.key).inserted }
        let groups: [ProcGroup] = top.compactMap { rootPid, a in
            guard let root = byPid[rootPid] else { return nil }
            let command = commands[root.id] ?? Processes.commandLine(root.id.pid) ?? root.name
            nextCommands[root.id] = command
            let app: AppInfo?
            if let cached = apps[root.id] { app = cached } else { app = Processes.appInfo(root.id.pid, path(root)) }
            nextApps[root.id] = .some(app)
            // A command line shows as its tool's name, with the arguments as detail.
            let words = command.split(separator: " ", maxSplits: 1)
            return ProcGroup(
                id: root.id,
                name: app?.name ?? words.first.map(String.init) ?? command,
                detail: app == nil && words.count > 1 ? String(words[1]) : "",
                appPath: app?.path,
                command: command,
                count: a.ids.count,
                memory: a.memory,
                // Per-core % divided by the core count: the same scale as the CPU row.
                cpu: elapsed > 0 ? Double(a.cpu) / elapsed * 100 / cores : nil,
                killable: killable.contains(rootPid))
        }

        paths = usedPaths
        responsible = usedResponsible
        commands = nextCommands
        apps = nextApps
        prevCPU = nextCPU
        prevAt = now
        members = nextMembers
        return groups
    }

    /// SIGTERM to every process in the group, then SIGKILL to whatever is still alive 2 s
    /// later. Scans first, so children spawned since the row was drawn are included.
    func terminate(_ id: ProcID) {
        _ = scan()
        guard let targets = members[id] else { return }     // gone already, or protected
        Processes.send(targets, SIGTERM)
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 2) {
            Processes.send(targets, SIGKILL)
        }
    }

    /// Drops the cached lookups when the detail menu closes. The CPU baseline is kept, so
    /// the next open shows CPU values at once, averaged since the menu was last open,
    /// instead of "—" until a second scan.
    func reset() {
        paths = [:]
        responsible = [:]
        commands = [:]
        apps = [:]
        members = [:]
    }

    // MARK: system calls

    /// Signals each target only if it is still the same process, never a reused pid.
    private static func send(_ targets: [ProcID], _ sig: Int32) {
        for t in targets where usage(t.pid)?.ri_proc_start_abstime == t.start {
            Darwin.kill(t.pid, sig)
        }
    }

    private static func list() -> [Proc] {
        let n = proc_listallpids(nil, 0)
        guard n > 0 else { return [] }
        var pids = [pid_t](repeating: 0, count: Int(n) + 64)     // room for new processes
        let got = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        guard got > 0 else { return [] }

        var out: [Proc] = []
        out.reserveCapacity(Int(got))
        let infoSize = Int32(MemoryLayout<proc_bsdshortinfo>.size)
        for pid in pids.prefix(Int(got)) where pid > 0 {
            var info = proc_bsdshortinfo()
            guard proc_pidinfo(pid, PROC_PIDT_SHORTBSDINFO, 0, &info, infoSize) == infoSize,
                  let ru = usage(pid) else { continue }
            let name = withUnsafeBytes(of: &info.pbsi_comm) { raw in
                String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
            }
            out.append(Proc(id: ProcID(pid: pid, start: ru.ri_proc_start_abstime),
                            ppid: pid_t(info.pbsi_ppid), name: name,
                            memory: ru.ri_phys_footprint,
                            cpu: ru.ri_user_time + ru.ri_system_time))
        }
        return out
    }

    /// Fails with EPERM for processes owned by root or another user.
    private static func usage(_ pid: pid_t) -> rusage_info_v4? {
        var ru = rusage_info_v4()
        let rc = withUnsafeMutablePointer(to: &ru) {
            $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
                proc_pid_rusage(pid, RUSAGE_INFO_V4, $0)
            }
        }
        return rc == 0 ? ru : nil
    }

    private static func path(_ pid: pid_t) -> String {
        var buf = [UInt8](repeating: 0, count: 4096)     // PROC_PIDPATHINFO_MAXSIZE
        let n = proc_pidpath(pid, &buf, UInt32(buf.count))
        return n > 0 ? String(decoding: buf.prefix(Int(n)), as: UTF8.self) : ""
    }

    /// The process's argv joined with spaces, with argv[0] reduced to its last path component.
    private static func commandLine(_ pid: pid_t) -> String? {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return nil }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0, size > 4 else { return nil }

        // Layout: argc (int32), exec path, NUL padding, then argc NUL-terminated strings.
        let argc = Int(buf[0]) | Int(buf[1]) << 8 | Int(buf[2]) << 16 | Int(buf[3]) << 24
        var i = 4
        while i < size, buf[i] != 0 { i += 1 }
        while i < size, buf[i] == 0 { i += 1 }
        var args: [String] = []
        while args.count < argc, i < size {
            let s = i
            while i < size, buf[i] != 0 { i += 1 }
            args.append(String(decoding: buf[s..<i], as: UTF8.self))
            i += 1
        }
        guard let first = args.first else { return nil }
        args[0] = String(first.split(separator: "/").last ?? Substring(first))
        let line = args.joined(separator: " ")
        return line.count > 300 ? String(line.prefix(300)) + "…" : line
    }

    /// The outermost .app bundle a path lies in, e.g. "/Applications/Google Chrome.app".
    private static func bundle(_ path: String) -> String? {
        guard let r = path.range(of: ".app/") else { return nil }
        return String(path[..<r.lowerBound]) + ".app"
    }

    /// The app's own name and bundle. A regular app asks LaunchServices, which knows the real
    /// name even when the app runs from elsewhere (Chrome runs from a code-signing clone).
    /// Background helpers fall back to the bundle their executable lies in.
    private static func appInfo(_ pid: pid_t, _ path: String) -> AppInfo? {
        if let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy == .regular,
           let name = app.localizedName, let url = app.bundleURL {
            return AppInfo(name: name, path: url.path)
        }
        guard let name = appName(path), let b = bundle(path) else { return nil }
        return AppInfo(name: name, path: b)
    }

    /// "Google Chrome" for the app's main executable. Nil for helpers and non-app processes,
    /// so two rows never share an app's name.
    private static func appName(_ path: String) -> String? {
        guard let b = bundle(path), path.hasPrefix(b + "/Contents/MacOS/") else { return nil }
        return URL(fileURLWithPath: b).deletingPathExtension().lastPathComponent
    }
}
