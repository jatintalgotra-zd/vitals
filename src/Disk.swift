import AppKit

/// Something on disk that can be cleared: a cache folder, or Docker images nothing uses.
struct DiskItem: Equatable {
    let path: String            // empty for Docker
    let name: String
    /// For the tooltip: the tool's own command to clear it, or what to know first.
    let hint: String
    /// False for folders that may hold more than a cache: those only open in Finder.
    let clearable: Bool
    var bytes: UInt64?          // nil until measured

    static let docker = DiskItem(path: "", name: "Docker images not in use",
                                 hint: "Same as: docker image prune -a\nImages you built yourself must be built again.",
                                 clearable: true)
}

/// Finds what can be cleared, and clears it when asked.
enum Disk {
    private static let home = NSHomeDirectory()

    /// Tool caches with a proper command to clear them.
    private static let tools: [(path: String, name: String, clear: String)] = [
        ("Library/Caches/go-build", "Go build cache", "go clean -cache"),
        ("go/pkg/mod", "Go modules", "go clean -modcache"),
        (".npm/_cacache", "npm cache", "npm cache clean --force"),
        ("Library/Caches/Yarn", "Yarn cache", "yarn cache clean"),
        (".bun/install/cache", "Bun cache", "bun pm cache rm"),
        ("Library/Caches/Homebrew", "Homebrew downloads", "brew cleanup --prune=all"),
        ("Library/Caches/pip", "pip cache", "pip cache purge"),
        (".cache/uv", "uv cache", "uv cache clean"),
        ("Library/Caches/golangci-lint", "golangci-lint cache", "golangci-lint cache clean"),
        (".gradle/caches", "Gradle caches", ""),
        (".cargo/registry", "Cargo registry", ""),
        ("Library/Developer/Xcode/DerivedData", "Xcode DerivedData", ""),
    ]

    /// Every cache there is to measure. Lists two folders, so it is quick; no sizes yet.
    static func candidates() -> [DiskItem] {
        let fm = FileManager.default
        var out: [DiskItem] = []
        for t in tools where fm.fileExists(atPath: home + "/" + t.path) {
            out.append(DiskItem(path: home + "/" + t.path, name: t.name,
                                hint: t.clear.isEmpty ? "Quit the apps that use it before clearing it." : "Same as: " + t.clear,
                                clearable: true))
        }
        let known = Set(out.map(\.path))
        // Apps must be able to lose ~/Library/Caches at any time. ~/.cache has no such rule:
        // some tools keep logins there, so its folders are listed but not cleared from here.
        for (parent, clearable) in [(home + "/Library/Caches", true), (home + "/.cache", false)] {
            // macOS looks after its own caches, and protects some of them.
            for child in (try? fm.contentsOfDirectory(atPath: parent)) ?? [] where !child.hasPrefix("com.apple.") {
                let path = parent + "/" + child
                var isDir: ObjCBool = false
                guard !known.contains(path), fm.fileExists(atPath: path, isDirectory: &isDir), isDir.boolValue else { continue }
                out.append(DiskItem(path: path, name: child,
                                    hint: clearable ? "Quit the app that uses it before clearing it."
                                        : "May hold more than a cache: check it in Finder first.",
                                    clearable: clearable))
            }
        }
        if Docker.installed { out.append(.docker) }
        return out
    }

    /// Deletes for good, not to the Trash, which would free nothing. Returns what is left.
    /// Can take a minute, so call it off the main thread.
    static func clear(_ item: DiskItem) -> UInt64? {
        guard item.clearable else { return item.bytes }
        if item.path.isEmpty {
            Docker.removeUnusedImages()
            return Docker.unusedImageBytes()
        }
        disk_empty_folder(item.path)
        var cancel: Int32 = 0
        return disk_folder_size(item.path, &cancel)
    }

    /// "com.spotify.client" is Spotify. A folder that is not a bundle id keeps its name.
    static func displayName(_ item: DiskItem) -> String {
        guard item.name.split(separator: ".").count > 2 else { return item.name }
        if let hit = names[item.name] { return hit }
        let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.name)
        let name = app?.deletingPathExtension().lastPathComponent ?? item.name
        names[item.name] = name
        return name
    }
    private static var names: [String: String] = [:]
}

/// One pass over the caches, on one thread at utility priority, so it lands on efficiency
/// cores. `cancel()` stops it within about 20 ms.
final class DiskScan {
    private let flag = UnsafeMutablePointer<Int32>.allocate(capacity: 1)
    private static let queue = DispatchQueue(label: "vitals.disk", qos: .utility)

    init() { flag.initialize(to: 0) }
    deinit { flag.deallocate() }

    func cancel() { flag.pointee = 1 }

    /// Calls `found` on the main thread for each item measured, then `done`. Neither is
    /// called once cancelled, so a half-measured folder is never shown.
    func run(_ items: [DiskItem], found: @escaping (DiskItem) -> Void, done: @escaping () -> Void) {
        Self.queue.async { [self] in
            for var item in items {
                guard flag.pointee == 0 else { return }
                item.bytes = item.path.isEmpty ? Docker.unusedImageBytes() : disk_folder_size(item.path, flag)
                DispatchQueue.main.async { [self, item] in if flag.pointee == 0 { found(item) } }
            }
            DispatchQueue.main.async { [self] in if flag.pointee == 0 { done() } }
        }
    }
}
