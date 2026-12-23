import Foundation

// Local dev servers: every process of this user that listens on a TCP port, grouped by the
// project, worktree or folder it runs from. Ported from the standalone Localhost app.
// ProcID comes from Processes.swift; here its start is the BSD start time in microseconds.

/// One row: a dev process, or a container, that listens on localhost.
struct Server: Identifiable {
    enum ID: Hashable {
        case process(ProcID)
        case container(String)
    }
    let id: ID
    let name: String
    let detail: String      // what the name and the group do not say; may be empty
    let ports: [UInt16]
    let group: ServerGroup
    let tooltip: String
}

/// Finds the dev servers of this user, and stops them. Reads the kernel through libproc,
/// so nothing shells out to lsof or ps.
enum Servers {
    private struct Proc {
        let id: ProcID
        let ppid: pid_t
    }

    // MARK: what counts as a dev server

    private static let home = NSHomeDirectory()

    /// Executables here belong to macOS or to an installed application.
    private static let ignoredPrefixes = [
        "/System/", "/usr/libexec/", "/usr/sbin/", "/sbin/",
        "/Library/Apple/", "/Library/Application Support/", "/Library/PrivilegedHelperTools/",
        home + "/Library/Application Support/",
        home + "/.vscode/extensions/",
        home + "/.local/share/claude/",     // each Claude Code session holds a port
    ]

    static func isApplication(_ path: String) -> Bool {
        if ignoredPrefixes.contains(where: path.hasPrefix) { return true }
        guard let app = path.range(of: ".app/") else { return false }
        // Python ships its interpreter as Python.app inside a framework, and Xcode ships
        // command line tools inside its bundle. Both run dev servers.
        return !path[..<app.lowerBound].contains(".framework/")
            && !path[app.upperBound...].hasPrefix("Contents/Developer/")
    }

    // MARK: scan

    static func scan() -> [Server] {
        let procs = list()
        var ports: [pid_t: Set<UInt16>] = [:]
        for p in procs.values where !isApplication(path(p.id.pid)) {
            let open = listeningPorts(p.id.pid)
            if !open.isEmpty { ports[p.id.pid] = open }
        }

        return ports.compactMap { pid, open -> Server? in
            guard let p = procs[pid] else { return nil }
            // Forked workers inherit the listening socket. Show only the parent.
            let inherited = ancestors(of: p, in: procs).reduce(into: Set<UInt16>()) {
                $0.formUnion(ports[$1] ?? [])
            }
            let own = open.subtracting(inherited)
            guard !own.isEmpty else { return nil }

            let args = arguments(pid)
            let dir = directory(pid) ?? "/"
            let name = Naming.service(args) ?? (path(pid) as NSString).lastPathComponent
            // A script can live in a temp folder but run from a project, so check both.
            let temporary = Naming.isTemporary(dir) || (args.count > 1 && Naming.isTemporary(args[1]))
            let group = temporary ? .temporary : Naming.project(dir)
            return Server(id: .process(p.id), name: name,
                          detail: Naming.detail(service: name, directory: dir, in: group),
                          ports: own.sorted(), group: group,
                          tooltip: "\(Naming.abbreviate(dir))\npid \(pid)\n"
                              + String(args.joined(separator: " ").prefix(500)))
        }
    }

    // MARK: kill

    /// SIGTERM to the server and everything it started, then SIGKILL to whatever is still
    /// alive after `grace` seconds. Blocks until done, so call it off the main thread.
    static func terminate(_ id: ProcID, grace: Double = 5) {
        let procs = list()
        guard procs[id.pid]?.id == id else { return }      // gone already
        let targets = procs.values.filter { p in
            p.id == id || ancestors(of: p, in: procs).contains(id.pid)
        }.map(\.id)

        targets.filter(isAlive).forEach { kill($0.pid, SIGTERM) }
        let deadline = Date().addingTimeInterval(grace)
        while Date() < deadline, targets.contains(where: isAlive) { usleep(100_000) }
        targets.filter(isAlive).forEach { kill($0.pid, SIGKILL) }
    }

    /// Checks the start time too, so a signal never reaches a reused pid.
    static func isAlive(_ id: ProcID) -> Bool { info(id.pid)?.id == id }

    // MARK: system calls

    private static func ancestors(of p: Proc, in procs: [pid_t: Proc]) -> Set<pid_t> {
        var seen: Set<pid_t> = []
        var cur = p.ppid
        while cur > 1, cur != p.id.pid, seen.insert(cur).inserted, let parent = procs[cur] {
            cur = parent.ppid
        }
        return seen
    }

    /// Every process of this user. Root processes cannot be read, or stopped, without sudo.
    private static func list() -> [pid_t: Proc] {
        var pids = [pid_t](repeating: 0, count: Int(max(proc_listallpids(nil, 0), 0)) + 64)
        let n = proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size))
        var out: [pid_t: Proc] = [:]
        for pid in pids.prefix(Int(max(n, 0))) where pid > 0 {
            if let p = info(pid) { out[pid] = p }
        }
        return out
    }

    private static func info(_ pid: pid_t) -> Proc? {
        var i = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &i, size) == size,
              i.pbi_uid == getuid(), i.pbi_status != UInt32(SZOMB) else { return nil }
        return Proc(id: ProcID(pid: pid, start: i.pbi_start_tvsec * 1_000_000 + i.pbi_start_tvusec),
                    ppid: pid_t(i.pbi_ppid))
    }

    private static func path(_ pid: pid_t) -> String {
        var buf = [UInt8](repeating: 0, count: 4096)     // PROC_PIDPATHINFO_MAXSIZE
        let n = proc_pidpath(pid, &buf, UInt32(buf.count))
        return n > 0 ? String(decoding: buf.prefix(Int(n)), as: UTF8.self) : ""
    }

    private static func directory(_ pid: pid_t) -> String? {
        var v = proc_vnodepathinfo()
        let size = Int32(MemoryLayout<proc_vnodepathinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &v, size) == size else { return nil }
        let dir = withUnsafeBytes(of: &v.pvi_cdir.vip_path) { raw in
            String(decoding: raw.prefix { $0 != 0 }, as: UTF8.self)
        }
        return dir.isEmpty ? nil : dir
    }

    private static func listeningPorts(_ pid: pid_t) -> Set<UInt16> {
        let stride = MemoryLayout<proc_fdinfo>.stride
        let need = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
        guard need > 0 else { return [] }
        var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(need) / stride + 16)
        let got = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * stride))

        var ports: Set<UInt16> = []
        for fd in fds.prefix(Int(max(got, 0)) / stride) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
            var s = socket_fdinfo()
            let size = Int32(MemoryLayout<socket_fdinfo>.size)
            guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &s, size) == size,
                  s.psi.soi_kind == Int32(SOCKINFO_TCP),
                  s.psi.soi_proto.pri_tcp.tcpsi_state == Int32(TSI_S_LISTEN) else { continue }
            // The kernel stores the port in network byte order.
            ports.insert(UInt16(truncatingIfNeeded: s.psi.soi_proto.pri_tcp.tcpsi_ini.insi_lport).byteSwapped)
        }
        return ports
    }

    private static func arguments(_ pid: pid_t) -> [String] {
        var mib: [Int32] = [CTL_KERN, KERN_PROCARGS2, pid]
        var size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0, size > 4 else { return [] }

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
        return args
    }
}

/// The section a server is listed under.
struct ServerGroup: Hashable {
    enum Kind: Int { case project, docker, temporary }
    let kind: Kind
    let title: String
    let subtitle: String
    let path: String        // the project root; empty when the group has none
    var isWorktree = false

    /// Stable across scans, so a group stays open while its servers come and go.
    var key: String { "\(kind.rawValue)|\(title)|\(path)" }

    static let docker = ServerGroup(kind: .docker, title: "Docker", subtitle: "", path: "")
    static let temporary = ServerGroup(kind: .temporary, title: "Temporary", subtitle: "run from temp folders", path: "")
}

/// Turns command lines and directories into names a person can recognise.
enum Naming {
    private static let home = NSHomeDirectory()

    static func abbreviate(_ path: String) -> String {
        path == home || path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
    }

    static func isTemporary(_ path: String) -> Bool {
        ["/private/tmp/", "/tmp/", "/private/var/folders/", "/var/folders/"].contains { (path + "/").hasPrefix($0) }
    }

    // MARK: service name

    private static let interpreters: Set<String> = ["node", "bun", "deno", "ruby", "java", "php", "perl"]
    /// Interpreter flags whose value is a separate argument, and is not the script.
    private static let flagsWithValue: Set<String> = ["-cp", "-classpath", "-r", "--require", "--import", "--loader"]

    /// "node /repo/node_modules/.bin/astro dev --port 4610" is "astro dev",
    /// "Python -m http.server 8977" is "http.server".
    static func service(_ args: [String]) -> String? {
        // Some servers rewrite their title, such as "next-server (v15.1.0)".
        guard let first = args.first.map({ ($0 as NSString).lastPathComponent }),
              let program = first.split(separator: " ").first.map(String.init) else { return nil }

        var name = program
        var rest = Array(args.dropFirst())
        let lower = program.lowercased()
        if interpreters.contains(lower) || lower.hasPrefix("python") {
            while let flag = rest.first, flag.hasPrefix("-") {
                rest.removeFirst(flagsWithValue.contains(flag) ? min(2, rest.count) : 1)
            }
            // Whitespace means inline code, as in `python -c "..."`.
            guard let script = rest.first, !script.contains(where: \.isWhitespace) else { return program }
            rest.removeFirst()
            name = (script as NSString).lastPathComponent
            if ["js", "mjs", "cjs"].contains((name as NSString).pathExtension) {
                name = (name as NSString).deletingPathExtension
            }
        }
        // A subcommand: "dev", "port-forward". Not a path, a port or a file.
        if let sub = rest.first, sub.first?.isLetter == true,
           sub.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" }) {
            name += " " + sub
        }
        return name
    }

    /// "ghcr.io/stackshy/cloudemu:2.15.0" is "cloudemu".
    static func image(_ ref: String) -> String {
        let last = ref.split(separator: "/").last.map(String.init) ?? ref
        return String(last.prefix { $0 != ":" && $0 != "@" })
    }

    // MARK: project

    /// The git repository a directory is in, or the directory itself when there is none.
    static func project(_ dir: String) -> ServerGroup {
        var root = dir
        while root.count > 1, root != home {
            let git = root + "/.git"
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: git, isDirectory: &isDir) {
                let folder = (root as NSString).lastPathComponent
                // In a worktree .git is a file: "gitdir: /repo/.git/worktrees/name".
                if !isDir.boolValue, let link = try? String(contentsOfFile: git, encoding: .utf8),
                   let r = link.range(of: "/.git/worktrees/") {
                    let repo = (String(link[..<r.lowerBound]) as NSString).lastPathComponent
                    return ServerGroup(kind: .project, title: repo, subtitle: "worktree " + folder, path: root, isWorktree: true)
                }
                return ServerGroup(kind: .project, title: folder, subtitle: abbreviate(root), path: root)
            }
            root = (root as NSString).deletingLastPathComponent
        }
        let name = dir == home || dir == "/" ? "Other" : (dir as NSString).lastPathComponent
        return ServerGroup(kind: .project, title: name, subtitle: abbreviate(dir), path: dir)
    }

    /// Where in the project a server runs. Empty when its name, or the root, already says it.
    static func detail(service: String, directory: String, in group: ServerGroup) -> String {
        guard group.kind == .project, directory.hasPrefix(group.path + "/") else { return "" }
        let sub = String(directory.dropFirst(group.path.count + 1))
        return (sub as NSString).lastPathComponent == service ? "" : sub
    }
}
