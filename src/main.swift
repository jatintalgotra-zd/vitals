import AppKit
import SwiftUI
import ServiceManagement
import UniformTypeIdentifiers

/// A row drawn by its view. macOS also measures the title of such a row, and a long one makes
/// the menu wider than the view, so this row never has a title.
final class ViewMenuItem: NSMenuItem {
    override var title: String { get { "" } set {} }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let sensors = Sensors()
    private let processes = Processes()
    private let model = VitalsModel()

    private let queue = DispatchQueue(label: "vitals.sampler", qos: .utility)
    private var timer: DispatchSourceTimer?

    private let bar = BarView()
    private var lastSignature = ""

    // Owned by the sampler queue: read and written only there.
    private var snap = Snapshot()
    private var history: [Double] = []
    private var metrics = Metric.enabled
    private var groups: [ProcGroup] = []
    private var detailOpen = false
    /// False while the Servers tab is open: the app list is then not shown, so not scanned.
    private var scanApps = true

    /// Seconds between refreshes. The status item redraw costs far more than reading the
    /// sensors, so this is the main lever on the app's footprint; 2 s is the measured sweet spot.
    private let interval = 2.0
    /// 60 samples at 2 s: the 2-minute window the bar graph and the menu describe.
    private let historyLength = 60
    // Tier intervals in seconds, chosen from measured cost per source rather than by feel.
    private let mediumTier = 5.0    // temperature, power — ~680us a sample
    private let slowTier = 30.0     // GPU — ~2.5ms a sample
    private var lastMedium = 0.0, lastSlow = 0.0
    private lazy var fanCount = sensors.fanCount()

    // The detail menu, built once. Main thread only.
    private var menu: NSMenu?
    private var detailsMenu: NSMenu?
    private var settingsMenu: NSMenu?
    private let settingsModel = SettingsModel()
    private lazy var togglesItem: NSMenuItem = {
        let view = NSHostingView(rootView: MetricTogglesView(model: settingsModel))
        view.frame.size = view.fittingSize
        return viewItem(view)
    }()
    private var summaryView: NSHostingView<SummaryView>?
    private var detailItems: [(item: NSMenuItem, label: String)] = []
    private var appItems: [NSMenuItem] = []
    private var appRows: [RowModel] = []
    private var shownApps: [ProcID?] = []
    private var lastGroups: [ProcGroup] = []
    private var menuShown = false
    /// True while the pointer is on an app row. The list then keeps its order, so a row
    /// never changes under the pointer between opening its submenu and pressing Force Quit.
    private var appsFrozen = false
    private var icons: [String: NSImage] = [:]
    private var fitCache: [String: String] = [:]
    /// Where an app row's value ends and how wide its name may get, from measureAppRows.
    private var valueEdge: CGFloat = 0
    private var nameWidth: CGFloat = 0
    /// How far a value draws past valueEdge, into the space macOS keeps before the arrow.
    private let valueOverhang: CGFloat = 10

    // The two tabs. System items hide on the Servers tab and server items on the System tab;
    // NSMenu handles items appearing and disappearing while it is open.
    private var systemItems: [NSMenuItem] = []
    /// Every Servers-tab item, with the group it belongs to and whether it is a server row
    /// (shown only while its group is open) or a group header.
    private var serverItems: [(item: NSMenuItem, group: String, isRow: Bool)] = []
    /// The first footer item. Server items are inserted just before it.
    private var footerStart: NSMenuItem?
    private let servers = ServersModel()
    private var processServers: [Server] = []
    private var containers: [Server] = []
    private var dockerBusy = false
    /// True from the moment the menu is on screen until it closes.
    private var menuOnScreen = false
    /// What the server items were last built from, so an unchanged scan touches nothing.
    private var builtServers = ""
    /// A scan arrived while the System tab was shown; the items are rebuilt on switching.
    private var serversStale = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let button = statusItem.button {
            bar.frame = NSRect(x: 0, y: 0, width: 1, height: Bar.height)
            bar.autoresizingMask = [.width, .height]
            button.addSubview(bar)
            button.setAccessibilityLabel("Vitals")
            // Left, right and Control-click all open the one menu: nothing is hidden behind
            // a secondary click.
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.target = self
            button.action = #selector(clicked)
        }
        settingsModel.toggle = { [weak self] m in self?.toggleMetric(m) }
        model.onTabChange = { [weak self] in self?.tabChanged() }
        servers.refresh = { [weak self] in self?.rescanServers() }
        servers.toggle = { [weak self] group in self?.toggle(group) }
        servers.kill = { [weak self] list in self?.kill(list) }
        model.onSortChange = { [weak self] in
            guard let self else { return }
            self.appsFrozen = false
            self.updateApps(self.lastGroups)
        }

        let nc = NSWorkspace.shared.notificationCenter
        nc.addObserver(self, selector: #selector(pause), name: NSWorkspace.willSleepNotification, object: nil)
        nc.addObserver(self, selector: #selector(resume), name: NSWorkspace.didWakeNotification, object: nil)

        queue.async { [weak self] in self?.sampleAll() }
        start()
    }

    // MARK: sampling

    private func start() {
        let t = DispatchSource.makeTimerSource(queue: queue)
        // Generous leeway lets the OS coalesce our wakeups with others — meaningful on battery.
        t.schedule(deadline: .now() + interval, repeating: interval, leeway: .milliseconds(250))
        t.setEventHandler { [weak self] in self?.sample() }
        t.resume()
        timer = t
    }

    @objc private func pause() { timer?.suspend() }

    @objc private func resume() {
        timer?.resume()
        queue.async { [weak self] in self?.sampleAll() }
    }

    /// Cheap sources every refresh; the costlier ones ride their own elapsed-time tiers.
    private func sample() {
        readFast()
        let now = CFAbsoluteTimeGetCurrent()
        if now - lastMedium >= mediumTier { lastMedium = now; readMedium() }
        if now - lastSlow >= slowTier { lastSlow = now; readSlow() }
        if detailOpen && scanApps { readDetail() }
        publish()
    }

    private func sampleAll() {
        let now = CFAbsoluteTimeGetCurrent()
        lastMedium = now; lastSlow = now
        readFast(); readMedium(); readSlow()
        if detailOpen && scanApps { readDetail() }
        publish()
    }

    private func readFast() {
        let cores = sensors.cpuLoad()
        if !cores.isEmpty {
            snap.cpu = cores.reduce(0, +) / Double(cores.count)
            history.append(snap.cpu)
            if history.count > historyLength { history.removeFirst(history.count - historyLength) }
        }
        if metrics.contains(.net) || detailOpen {
            let net = sensors.network()
            snap.netDown = net.down; snap.netUp = net.up
        }

        let m = sensors.memory()
        snap.ramPct = m.pct; snap.ramUsedGB = m.usedGB; snap.ramTotalGB = m.totalGB
        snap.swapGB = m.swapGB; snap.memLevel = m.level
        snap.thermal = ProcessInfo.processInfo.thermalState
    }

    // The tiers below serve the menu bar, so each source is read only while its metric is
    // shown there. readDetail covers what the detail menu needs, and only while it is open.

    private func readMedium() {
        if metrics.contains(.temp) { snap.temp = sensors.cpuTemp() }
        if metrics.contains(.watts) { snap.watts = sensors.power() }
    }

    private func readSlow() {
        if metrics.contains(.gpu) { snap.gpu = sensors.gpuUsage() }
    }

    /// Everything the detail menu shows beyond the fast tier, read every refresh while it is
    /// open so it stays live. About 3ms in all; never runs while the menu is closed.
    private func readDetail() {
        snap.temp = sensors.cpuTemp()
        snap.watts = sensors.power()
        if fanCount > 0 { snap.fan = sensors.fanRPM() }
        snap.gpu = sensors.gpuUsage()
        groups = processes.scan()
    }

    private func publish() {
        let s = snap, h = history, ms = metrics, g = groups
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.menuShown { self.updateMenu(s, h, g) }
            self.redrawIfChanged(s, h, ms)
        }
    }

    /// Re-renders only when something actually visible changed.
    private func redrawIfChanged(_ s: Snapshot, _ h: [Double], _ ms: [Metric]) {
        var sig = ms.map(\.rawValue).joined(separator: ",")
        sig += "|\(Int(s.ramPct.rounded()))|\(s.tempText)|\(Int(s.watts * 10))|\(Int(s.gpu))"
        if ms.contains(.net) { sig += "|\(rateText(s.netDown))" }
        if ms.contains(.cpu) { sig += "|" + h.map { String(Int($0)) }.joined(separator: ".") }
        guard sig != lastSignature else { return }
        lastSignature = sig

        bar.snap = s; bar.history = h; bar.metrics = ms
        let w = Bar.totalWidth(s, metrics: ms)
        if abs(statusItem.length - w) > 0.5 { statusItem.length = w }
        bar.needsDisplay = true
        statusItem.button?.setAccessibilityValue(Bar.spoken(s, metrics: ms))
    }

    // MARK: the menu

    @objc private func clicked() { showMenu() }

    /// A real NSMenu, so the system draws the glass, border, position and highlight exactly
    /// as it does for every other menu bar menu.
    private func showMenu() {
        guard let button = statusItem.button else { return }
        let menu = self.menu ?? buildMenu()

        // Read synchronously, so the menu opens with live values and its lists already in
        // place. A few ms, once per open; disk space is read here and nowhere else.
        let onSystem = model.tab == .system
        let (s, h, g) = queue.sync { () -> (Snapshot, [Double], [ProcGroup]) in
            detailOpen = true
            scanApps = onSystem
            snap.diskFreeGB = sensors.diskFreeGB()
            if metrics.contains(.net) == false { _ = sensors.network() }   // baseline for the rate
            readDetail()
            return (snap, history, groups)
        }
        menuShown = true
        appsFrozen = false
        updateMenu(s, h, g)
        // The scan above only sets a CPU baseline. Measure against it after 1 s rather than
        // the usual 2 s, so the CPU values are there almost at once.
        queue.asyncAfter(deadline: .now() + 1) { [weak self] in
            guard let self, self.detailOpen, self.scanApps else { return }
            self.readDetail()
            self.publish()
        }
        if let v = summaryView { v.frame.size = v.fittingSize }
        // The port scan is 1.8 ms, so it runs on every open: the Servers tab shows its count.
        // Docker is a separate program (~0.1 s), so it answers in the background.
        processServers = Servers.scan()
        rebuildServerItems()
        refreshContainers()

        // Clicking a status item that has a menu opens it in the system's own place and
        // highlights the item. Attach it only for this click, so the action keeps firing.
        statusItem.menu = menu
        button.performClick(nil)
        statusItem.menu = nil
    }

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self
        menu.autoenablesItems = false

        let tabs = NSHostingView(rootView: TabBarView(model: model, servers: servers))
        tabs.frame.size = tabs.fittingSize
        menu.addItem(viewItem(tabs))

        let summary = NSHostingView(rootView: SummaryView(model: model))
        summary.frame.size = summary.fittingSize
        summaryView = summary
        menu.addItem(viewItem(summary))
        systemItems.append(menu.items.last!)

        // Numbers most people rarely need, one hover away.
        let details = NSMenu()
        details.autoenablesItems = false
        var labels = ["GPU"]
        if fanCount > 0 { labels.append("Fan") }
        labels += ["Swap Used", "Network", "Power", "Disk Free"]
        for label in labels {
            let item = NSMenuItem(title: label, action: nil, keyEquivalent: "")
            details.addItem(item)
            detailItems.append((item, label))
        }
        details.addItem(.separator())
        let cores = sysctlInt("hw.logicalcpu")
        let chip = NSMenuItem(title: "\(sysctlString("machdep.cpu.brand_string")) · \(cores) cores · "
                              + String(format: "%.0f GB", Double(ProcessInfo.processInfo.physicalMemory) / 1_073_741_824),
                              action: nil, keyEquivalent: "")
        chip.isEnabled = false
        details.addItem(chip)
        detailsMenu = details
        let more = NSMenuItem(title: "More Details", action: nil, keyEquivalent: "")
        more.submenu = details
        menu.addItem(more)
        systemItems.append(more)

        let appsSeparator = NSMenuItem.separator()
        menu.addItem(appsSeparator)
        systemItems.append(appsSeparator)
        let header = NSHostingView(rootView: AppsHeaderView(model: model))
        header.frame.size = header.fittingSize
        let headerItem = viewItem(header)
        menu.addItem(headerItem)
        systemItems.append(headerItem)
        for _ in 0..<Processes.rows {
            let row = RowModel()
            let card = NSHostingView(rootView: ForceQuitCard(row: row) { [weak self] id in self?.forceQuit(id) })
            card.frame.size = NSSize(width: 250, height: 110)
            let sub = NSMenu()
            sub.addItem(viewItem(card))
            let item = NSMenuItem(title: "", action: nil, keyEquivalent: "")
            item.submenu = sub
            // macOS 27 hides menu item images unless asked. App icons here are content, as
            // in the Force Quit window, not decoration.
            if #available(macOS 27, *) { item.preferredImageVisibility = .visible }
            appItems.append(item)
            appRows.append(row)
            shownApps.append(nil)
            menu.addItem(item)
        }

        let footerSeparator = NSMenuItem.separator()
        menu.addItem(footerSeparator)
        footerStart = footerSeparator
        let monitor = NSMenuItem(title: "Open Activity Monitor", action: #selector(openActivityMonitor), keyEquivalent: "")
        monitor.target = self
        menu.addItem(monitor)
        let settings = NSMenu()
        settings.delegate = self
        settings.autoenablesItems = false
        settingsMenu = settings
        let settingsItem = NSMenuItem(title: "Settings", action: nil, keyEquivalent: "")
        settingsItem.submenu = settings
        menu.addItem(settingsItem)
        menu.addItem(.separator())
        // A visible shortcut makes macOS widen the right-hand column of every row, which pushes
        // the app values away from their arrows. A hidden twin keeps Command-Q working.
        let quitAction = #selector(NSApplication.terminate(_:))
        menu.addItem(NSMenuItem(title: "Quit Vitals", action: quitAction, keyEquivalent: ""))
        let quitKey = NSMenuItem(title: "Quit Vitals", action: quitAction, keyEquivalent: "q")
        quitKey.isHidden = true
        quitKey.allowsKeyEquivalentWhenHidden = true
        menu.addItem(quitKey)

        measureAppRows(in: menu)
        self.menu = menu
        return menu
    }

    private func viewItem(_ view: NSView) -> NSMenuItem {
        let item = ViewMenuItem()
        item.view = view
        return item
    }

    private func updateMenu(_ s: Snapshot, _ h: [Double], _ g: [ProcGroup]) {
        model.snap = s
        model.history = h
        updateDetails(s)
        updateApps(g)
    }

    private func updateDetails(_ s: Snapshot) {
        for (item, label) in detailItems {
            let value: String
            switch label {
            case "GPU":       value = "\(Int(s.gpu.rounded()))%"
            case "Fan":       value = s.fan > 0 ? "\(Int(s.fan).formatted()) rpm" : "Off"
            case "Swap Used": value = String(format: "%.1f GB", s.swapGB)
            case "Network":   value = "↓ \(rateText(s.netDown))   ↑ \(rateText(s.netUp))"
            case "Power":     value = String(format: "%.1f W", s.watts)
            default:          value = s.diskFreeGB > 0 ? String(format: "%.0f GB", s.diskFreeGB) : "—"
            }
            item.attributedTitle = tabbed(label, value: value, at: 210)
        }
    }

    // MARK: app rows

    private func updateApps(_ g: [ProcGroup]) {
        if !g.isEmpty || model.tab == .system { lastGroups = g }
        // Not built yet, or the Servers tab is open and the app rows stay hidden.
        guard !appItems.isEmpty, model.tab == .system else { return }
        let byID = Dictionary(g.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let next: [ProcGroup?]
        if appsFrozen {
            // Same apps in the same rows; only their values change.
            next = shownApps.map { $0.flatMap { byID[$0] } }
        } else {
            let sorted = model.sortByCPU
                ? g.sorted { ($0.cpu ?? -1, $0.memory) > ($1.cpu ?? -1, $1.memory) }
                : g.sorted { $0.memory > $1.memory }
            let top = Array(sorted.prefix(Processes.rows))
            next = (0..<Processes.rows).map { $0 < top.count ? top[$0] : nil }
        }
        for (i, item) in appItems.enumerated() {
            guard let group = next[i] else {
                // A frozen row whose app has exited keeps its place, greyed out.
                if appsFrozen, shownApps[i] != nil { item.isEnabled = false } else { item.isHidden = true }
                continue
            }
            shownApps[i] = group.id
            item.isHidden = false
            item.isEnabled = true
            item.image = icon(for: group)
            item.attributedTitle = appTitle(group)
            item.toolTip = group.command
            // Vitals itself and loginwindow have no Force Quit.
            if group.killable {
                if item.submenu == nil { item.submenu = cardMenus[i] }
            } else if item.submenu != nil {
                cardMenus[i] = item.submenu
                item.submenu = nil
            }
            appRows[i].group = group
        }
    }
    private lazy var cardMenus: [NSMenu?] = appItems.map(\.submenu)

    /// Finds the furthest right a value can end without widening the menu. macOS decides how
    /// much space the icon, arrow and shortcut columns take, so ask it: give one row a title
    /// as wide as the whole menu, and what the menu grows by is what those columns need.
    private func measureAppRows(in menu: NSMenu) {
        guard let row = appItems.first else { return }
        row.image = NSImage(size: iconSize)
        row.attributedTitle = tabbed("", value: "0%", at: menuContentWidth)
        valueEdge = (2 * menuContentWidth - menu.size.width).rounded(.down)
        row.attributedTitle = nil
        // Leave room for the widest value, so names keep their length as values change.
        let widest = ("1023 MB" as NSString).size(withAttributes: [.font: valueFont]).width
        nameWidth = valueEdge + valueOverhang - widest - 8
    }

    /// "claude --resume ac6d…" with the arguments in grey and the value at the right edge.
    private func appTitle(_ g: ProcGroup) -> NSAttributedString {
        let font = NSFont.menuFont(ofSize: 0)
        let value = model.sortByCPU ? cpuText(g) : memoryText(g.memory)
        let name = fit(g.name, g.detail, font: font, width: nameWidth)
        let out = NSMutableAttributedString(string: name.0, attributes: [.font: font])
        if !name.1.isEmpty {
            out.append(NSAttributedString(string: " " + name.1, attributes: [
                .font: font, .foregroundColor: NSColor.secondaryLabelColor,
            ]))
        }
        out.append(tabbed("", value: value, at: valueEdge))
        out.addAttribute(.paragraphStyle, value: tabStyle(valueEdge), range: NSRange(location: 0, length: out.length))
        // Negative kern on the last character: the value measures narrower than it draws.
        out.addAttribute(.kern, value: -valueOverhang, range: NSRange(location: out.length - 1, length: 1))
        return out
    }

    /// Native menu items never truncate their titles, they widen the menu, so long names
    /// are cut here. Cached: the same names come back every refresh.
    private func fit(_ name: String, _ detail: String, font: NSFont, width: CGFloat) -> (String, String) {
        let key = name + "\u{0}" + detail
        if let hit = fitCache[key] {
            let parts = hit.split(separator: "\u{0}", maxSplits: 1, omittingEmptySubsequences: false)
            return (String(parts[0]), parts.count > 1 ? String(parts[1]) : "")
        }
        let measure = { (s: String) in (s as NSString).size(withAttributes: [.font: font]).width }
        var n = name, d = detail
        while measure(d.isEmpty ? n : n + " " + d) > width, !d.isEmpty { d = String(d.dropLast(2)) + "…"; if d.count <= 1 { d = "" } }
        while measure(n) > width, n.count > 2 { n = String(n.dropLast(2)) + "…" }
        if fitCache.count > 256 { fitCache.removeAll() }
        fitCache[key] = n + "\u{0}" + d
        return (n, d)
    }

    private let valueFont = NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuFont(ofSize: 0).pointSize, weight: .regular)
    private let iconSize = NSSize(width: 16, height: 16)

    private func tabStyle(_ at: CGFloat) -> NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.tabStops = [NSTextTab(textAlignment: .right, location: at)]
        return p
    }

    /// A label with its value right-aligned at `at`, so values line up in a column.
    private func tabbed(_ label: String, value: String, at: CGFloat) -> NSAttributedString {
        let font = NSFont.menuFont(ofSize: 0)
        let out = NSMutableAttributedString(string: label, attributes: [.font: font])
        out.append(NSAttributedString(string: "\t" + value, attributes: [.font: valueFont]))
        out.addAttribute(.paragraphStyle, value: tabStyle(at), range: NSRange(location: 0, length: out.length))
        return out
    }

    private func icon(for g: ProcGroup) -> NSImage {
        let key = g.appPath ?? ""
        if let hit = icons[key] { return hit }
        let img = g.appPath.map { NSWorkspace.shared.icon(forFile: $0) }
            ?? NSWorkspace.shared.icon(for: .unixExecutable)
        img.size = iconSize
        icons[key] = img
        return img
    }

    private func forceQuit(_ id: ProcID) {
        queue.async { [weak self] in self?.processes.terminate(id) }
        // Closing the menu is the feedback: the next open no longer lists the app.
        menu?.cancelTracking()
    }

    // MARK: tabs and servers

    private func tabChanged() {
        let onSystem = model.tab == .system
        appsFrozen = false
        servers.hovered = nil
        if !onSystem && serversStale { rebuildServerItems() }
        applyTab()
        queue.async { [weak self] in
            guard let self else { return }
            self.scanApps = onSystem
            // Back on System: refresh the app list now rather than at the next tick.
            if onSystem && self.detailOpen { self.readDetail(); self.publish() }
        }
        if !onSystem { rescanServers() }
    }

    /// Shows the open tab's items and hides the other's.
    private func applyTab() {
        let onSystem = model.tab == .system
        for item in systemItems { item.isHidden = !onSystem }
        if onSystem { updateApps(lastGroups) } else { appItems.forEach { $0.isHidden = true } }
        for entry in serverItems {
            entry.item.isHidden = isServerItemHidden(group: entry.group, isRow: entry.isRow)
        }
    }

    /// Server items show only on their tab, and a server row only while its group is open.
    private func isServerItemHidden(group: String, isRow: Bool) -> Bool {
        model.tab == .system || (isRow && !servers.expanded.contains(group))
    }

    /// Replaces the Servers tab's items with the latest scan: one item per group header and
    /// per server, so opening a group only shows items, and the menu resizes itself.
    private func rebuildServerItems() {
        guard let menu, let footerStart else { return }
        let all = processServers + containers
        servers.count = all.count

        // Changing an open menu's items makes NSMenu lay it out again. So an open menu is only
        // changed when the change shows: not while the System tab hides these items, and not
        // when the scan found the same servers as last time.
        if menuOnScreen && model.tab == .system { serversStale = true; return }
        let signature = all.map { "\($0.group.key)|\($0.id)|\($0.name)|\($0.detail)|\($0.ports)" }
            .sorted().joined(separator: "\n")
        if signature == builtServers && !serverItems.isEmpty { return }
        builtServers = signature
        serversStale = false

        for entry in serverItems { menu.removeItem(entry.item) }
        serverItems = []
        var index = menu.index(of: footerStart)
        func insert(_ view: NSView, group: String, isRow: Bool) {
            view.frame.size = view.fittingSize
            let item = viewItem(view)
            // Must come before insertItem. An open menu adds items later but hides them at once,
            // by position, so hiding a new item after adding it can hide a footer item instead.
            item.isHidden = isServerItemHidden(group: group, isRow: isRow)
            menu.insertItem(item, at: index)
            index += 1
            serverItems.append((item, group, isRow))
        }
        if all.isEmpty {
            insert(NSHostingView(rootView: ServersEmptyView()), group: "", isRow: false)
        }
        // Projects by name, then Docker, then temporary scripts. Servers by port.
        let sections = Dictionary(grouping: all, by: \.group)
            .map { ($0.key, $0.value.sorted { ($0.ports.first ?? 0, $0.name) < ($1.ports.first ?? 0, $1.name) }) }
            .sorted { a, b in
                (a.0.kind.rawValue, a.0.title.lowercased(), a.0.path) < (b.0.kind.rawValue, b.0.title.lowercased(), b.0.path)
            }
        for (group, list) in sections {
            insert(NSHostingView(rootView: ServerGroupView(group: group, servers: list, model: servers)),
                   group: group.key, isRow: false)
            for server in list {
                insert(NSHostingView(rootView: ServerRowView(server: server, model: servers)),
                       group: group.key, isRow: true)
            }
        }
        applyTab()
    }

    private func toggle(_ group: ServerGroup) {
        if servers.expanded.contains(group.key) { servers.expanded.remove(group.key) }
        else { servers.expanded.insert(group.key) }
        applyTab()
    }

    /// Runs only on demand: when the Servers tab opens, on ↻, and after a kill. Nothing polls.
    private func rescanServers() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = Servers.scan()
            DispatchQueue.main.async {
                guard let self else { return }
                self.processServers = found
                self.rebuildServerItems()
            }
        }
        refreshContainers()
    }

    /// Kept apart from the port scan, so a slow or paused Docker never holds up the list.
    private func refreshContainers() {
        guard !dockerBusy else { return }
        dockerBusy = true
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = Docker.scan()
            DispatchQueue.main.async {
                guard let self else { return }
                self.dockerBusy = false
                self.containers = found
                self.rebuildServerItems()
            }
        }
    }

    /// One server, or a whole group with Kill all. Processes get SIGTERM, then SIGKILL after
    /// 5 s; containers get docker stop. The rows dim until then, and the list scans again.
    private func kill(_ list: [Server]) {
        for s in list { servers.stopping.insert(s.id) }
        let done = DispatchGroup()
        for s in list {
            done.enter()
            DispatchQueue.global(qos: .userInitiated).async {
                switch s.id {
                case .process(let p):   Servers.terminate(p)
                case .container(let c): Docker.stop(c)
                }
                done.leave()
            }
        }
        done.notify(queue: .main) { [weak self] in
            guard let self else { return }
            for s in list { self.servers.stopping.remove(s.id) }
            self.rescanServers()
        }
    }

    @objc private func openActivityMonitor() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.ActivityMonitor") else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }

    // MARK: NSMenuDelegate

    func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {
        guard menu === self.menu else { return }
        appsFrozen = item.map { appItems.contains($0) } ?? false
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === settingsMenu { fillSettings(menu) }
    }

    func menuWillOpen(_ menu: NSMenu) {
        if menu === self.menu { menuOnScreen = true }
    }

    func menuDidClose(_ menu: NSMenu) {
        guard menu === self.menu else { return }
        menuShown = false
        menuOnScreen = false
        appsFrozen = false
        servers.hovered = nil
        // Stops the scanning that only the menu needs, and drops its cached state.
        queue.async { [weak self] in
            guard let self else { return }
            self.detailOpen = false
            self.groups = []
            self.processes.reset()
        }
    }

    // MARK: settings

    private func fillSettings(_ menu: NSMenu) {
        menu.removeAllItems()
        settingsModel.enabled = Metric.enabled
        settingsModel.hovered = nil
        menu.addItem(sectionHeader("Show in Menu Bar (up to \(Metric.maxShown))"))
        // One custom view for all six, so toggling one keeps the menu open.
        menu.addItem(togglesItem)
        menu.addItem(.separator())
        let login = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
        login.target = self
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
        menu.addItem(login)
    }

    private func sectionHeader(_ title: String) -> NSMenuItem {
        if #available(macOS 14, *) { return NSMenuItem.sectionHeader(title: title) }
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func toggleMetric(_ m: Metric) {
        var next = Metric.enabled
        if let i = next.firstIndex(of: m) {
            guard next.count > 1 else { return }
            next.remove(at: i)
        } else {
            guard next.count < Metric.maxShown else { return }
            next.append(m)
        }
        // Keep a stable left-to-right order regardless of toggle sequence.
        next.sort { a, b in
            (Metric.allCases.firstIndex(of: a) ?? 0) < (Metric.allCases.firstIndex(of: b) ?? 0)
        }
        Metric.enabled = next
        settingsModel.enabled = next
        queue.async { [weak self] in
            guard let self else { return }
            self.metrics = next
            self.sampleAll()
        }
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "Vitals could not change Open at Login"
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)     // menu bar only: no Dock icon, no window
app.run()
