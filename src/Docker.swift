import Foundation

/// Containers with published ports. Docker.app holds those ports itself, so the process
/// scan cannot tell which container, or which project, a port belongs to.
enum Docker {
    private static let cli = ["/usr/local/bin/docker", "/opt/homebrew/bin/docker",
                              NSHomeDirectory() + "/.docker/bin/docker"]
        .first(where: FileManager.default.isExecutableFile)

    /// Empty when Docker is not installed, not running, or does not answer.
    static func scan() -> [Server] {
        let fields = ["{{.ID}}", "{{.Names}}", "{{.Image}}", "{{.Ports}}",
                      "{{.Label \"com.docker.compose.project.working_dir\"}}"]
        let out = run(["ps", "--format", fields.joined(separator: "\t")], timeout: 5)
        return out.split(separator: "\n").compactMap { line in
            let f = line.components(separatedBy: "\t")
            guard f.count == 5 else { return nil }
            let ports = publishedPorts(f[3])
            guard !ports.isEmpty else { return nil }
            let image = Naming.image(f[2])
            // "zopnight-clickhouse" already says clickhouse-server; "sad_einstein" says nothing.
            let named = f[1].contains(image.prefix { $0 != "-" })
            // Only compose records a directory. With one, list the container in its project.
            let inProject = !f[4].isEmpty
            return Server(id: .container(f[0]), name: f[1],
                          detail: inProject ? "Docker" : named ? "" : image,
                          ports: ports, group: inProject ? Naming.project(f[4]) : .docker,
                          tooltip: "Docker container\n\(f[2])" + (inProject ? "\n" + Naming.abbreviate(f[4]) : ""))
        }
    }

    static var installed: Bool { cli != nil }

    /// What `docker image prune -a` would free; nil when Docker does not answer. Volumes are
    /// left out: they hold data, not caches.
    static func unusedImageBytes() -> UInt64? {
        let out = run(["system", "df", "--format", "{{.Type}}\t{{.Reclaimable}}"], timeout: 10)
        for line in out.split(separator: "\n") {
            let f = line.components(separatedBy: "\t")
            if f.count == 2, f[0] == "Images" { return bytes(f[1]) }
        }
        return nil
    }

    static func removeUnusedImages() { _ = run(["image", "prune", "--all", "--force"], timeout: 300) }

    /// "12.66GB (66%)" gives 12660000000: Docker writes decimal units.
    static func bytes(_ text: String) -> UInt64? {
        let size = text.prefix { $0 != " " }
        let number = size.prefix { $0.isNumber || $0 == "." }
        let units: [String: Double] = ["B": 1, "kB": 1e3, "MB": 1e6, "GB": 1e9, "TB": 1e12]
        guard let n = Double(number), let unit = units[String(size.dropFirst(number.count))] else { return nil }
        return UInt64(n * unit)
    }

    static func stop(_ id: String) { _ = run(["stop", id], timeout: 30) }

    /// "0.0.0.0:8000-8001->80-81/tcp, [::]:3306->3306/tcp, 33060/tcp" gives [3306, 8000, 8001].
    static func publishedPorts(_ text: String) -> [UInt16] {
        var ports: Set<UInt16> = []
        for part in text.components(separatedBy: ", ") where part.hasSuffix("/tcp") {
            guard let arrow = part.range(of: "->"),
                  let host = part[..<arrow.lowerBound].split(separator: ":").last else { continue }
            let ends = host.split(separator: "-").compactMap { UInt16($0) }
            if let lo = ends.first, let hi = ends.last, lo <= hi { ports.formUnion(lo...hi) }
        }
        return ports.sorted()
    }

    private static func run(_ args: [String], timeout: Double) -> String {
        guard let cli else { return "" }
        let p = Process()
        let pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: cli)
        p.arguments = args
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return "" }
        // The CLI waits forever when Docker Desktop is paused or stuck.
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { if p.isRunning { p.terminate() } }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return p.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : ""
    }
}
