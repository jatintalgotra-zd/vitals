import AppKit
import SwiftUI
import ServiceManagement
import UniformTypeIdentifiers

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let sensors = Sensors()
    private let processes = Processes()
    private let model = VitalsModel()

    private let queue = DispatchQueue(label: "vitals.sampler", qos: .utility)
    private var timer: DispatchSourceTimer?

    private let bar = BarView()
    private let fullScreenBar = FullScreenBar()
    private var lastSignature = ""

    // Owned by the sampler queue: read and written only there.
    private var snap = Snapshot()
    private var history: [Double] = []
    private var metrics = Metric.enabled
    private var cpuStyle = CPUStyle.current
    private var groups: [ProcGroup] = []
    private var detailOpen = false
    /// False while another tab is open: the app list is then not shown, so not scanned.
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
    private lazy var cpuStyleItem: NSMenuItem = {
        let view = NSHostingView(rootView: CPUStyleView(model: settingsModel))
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

    // The tabs. Each tab's items hide while another one is open; NSMenu handles items appearing and disappearing while it is open.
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
    /// A scan arrived while another tab was shown; the items are rebuilt on switching.
    private var serversStale = false

    private let disk = DiskModel()
    private var diskItem: NSMenuItem?
    private var diskScan: DiskScan?
    /// When each item was measured. Scanning reads every file's size, so results are kept.
    private var diskMeasured: [String: Date] = [:]
    private let diskMaxAge = 3600.0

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
        settingsModel.setCPUStyle = { [weak self] style in self?.setCPUStyle(style) }
        model.onTabChange = { [weak self] in self?.tabChanged() }
        servers.refresh = { [weak self] in self?.rescanServers() }
        disk.refresh = { [weak self] in self?.scanDisk(force: true) }
        disk.clear = { [weak self] item in self?.clear(item) }
        disk.reveal = { [weak self] item in self?.reveal(item) }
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
        // The item's occlusion changes as the menu bar hides and slides back in, and its
        // window moves when other items come and go.
        nc.addObserver(self, selector: #selector(refreshFullScreenBar),
                       name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
            NotificationCenter.default.addObserver(self, selector: #selector(itemWindowChanged), name: name, object: nil)
        }
        fullScreenBar.onClick = { [weak self] point in self?.showMenu(at: point) }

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
        if metrics.contains(.disk) { readDisk() }
    }

    private func readDisk() {
        let d = sensors.disk()
        snap.diskFreeGB = d.freeGB; snap.diskTotalGB = d.totalGB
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
        let s = snap, h = history, ms = metrics, style = cpuStyle, g = groups
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.menuShown { self.updateMenu(s, h, g) }
            self.redrawIfChanged(s, h, ms, style)
        }
    }

    /// Re-renders only when something actually visible changed.
    private func redrawIfChanged(_ s: Snapshot, _ h: [Double], _ ms: [Metric], _ style: CPUStyle) {
        var sig = ms.map(\.rawValue).joined(separator: ",")
        sig += "|\(Int(s.ramPct.rounded()))|\(s.tempText)|\(Int(s.watts * 10))|\(Int(s.gpu))"
        if ms.contains(.disk) { sig += "|" + s.diskFreeText }
        if ms.contains(.net) { sig += "|\(rateText(s.netDown))" }
        if ms.contains(.cpu) {
            sig += "|" + style.rawValue
            if style.showsPercent { sig += "|" + s.cpuText }
            // Left out without the graph, so a percentage alone redraws only when it changes.
            if style.showsGraph { sig += "|" + h.map { String(Int($0)) }.joined(separator: ".") }
        }
        guard sig != lastSignature else { return }
        lastSignature = sig

        for view in [bar, fullScreenBar.view] {
            view.snap = s; view.history = h; view.metrics = ms; view.cpuStyle = style
            view.needsDisplay = true
        }
        let w = Bar.totalWidth(s, metrics: ms, cpuStyle: style)
        if abs(statusItem.length - w) > 0.5 { statusItem.length = w }
        refreshFullScreenBar()
        statusItem.button?.setAccessibilityValue(Bar.spoken(s, metrics: ms))
    }

    @objc private func itemWindowChanged(_ note: Notification) {
        if note.object as? NSWindow === statusItem.button?.window { refreshFullScreenBar() }
    }

    @objc private func refreshFullScreenBar() {
        fullScreenBar.refresh(item: bar)
    }

    // MARK: the menu

    @objc private func clicked() { showMenu() }

    /// A real NSMenu, so the system draws the glass, border, position and highlight exactly
    /// as it does for every other menu bar menu. `point` is where to open it from the copy
    /// shown in full screen, when the item itself is hidden.
    private func showMenu(at point: NSPoint? = nil) {
        guard let button = statusItem.button else { return }
        let menu = self.menu ?? buildMenu()

        // Read synchronously, so the menu opens with live values and its lists already in
        // place. A few ms, once per open.
        let onSystem = model.tab == .system
        let (s, h, g) = queue.sync { () -> (Snapshot, [Double], [ProcGroup]) in
            detailOpen = true
            scanApps = onSystem
            readDisk()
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
        if model.tab == .disk { scanDisk() }

        if let point {
            menu.popUp(positioning: nil, at: point, in: nil)
            return
        }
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

        let tabs = NSHostingView(rootView: TabBarView(model: model, servers: servers, disk: disk))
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

        let diskItem = viewItem(NSHostingView(rootView: DiskView(model: model, disk: disk)))
        diskItem.isHidden = true
        menu.addItem(diskItem)
        self.diskItem = diskItem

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
        let quit = NSMenuItem(title: "Quit Vitals", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)

        self.menu = menu
        return menu
    }

    private func viewItem(_ view: NSView) -> NSMenuItem {
        let item = NSMenuItem()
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
            default:          value = s.diskFreeText
            }
            item.attributedTitle = tabbed(label, value: value, at: 210)
        }
    }

    // MARK: app rows

    private func updateApps(_ g: [ProcGroup]) {
        if !g.isEmpty || model.tab == .system { lastGroups = g }
        // Not built yet, or another tab is open and the app rows stay hidden.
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

    /// "claude --resume ac6d…" with the arguments in grey and the value at the right edge.
    private func appTitle(_ g: ProcGroup) -> NSAttributedString {
        let font = NSFont.menuFont(ofSize: 0)
        let value = model.sortByCPU ? cpuText(g) : memoryText(g.memory)
        let name = fit(g.name, g.detail, font: font, width: 180)
        let out = NSMutableAttributedString(string: name.0, attributes: [.font: font])
        if !name.1.isEmpty {
            out.append(NSAttributedString(string: " " + name.1, attributes: [
                .font: font, .foregroundColor: NSColor.secondaryLabelColor,
            ]))
        }
        // Title text starts ~38 pt in, after the icon; a tab stop at 238 ends the value
        // ~64 pt before the edge, room for the submenu arrow, in the 340 pt menu.
        out.append(tabbed("", value: value, at: 238))
        out.addAttribute(.paragraphStyle, value: tabStyle(238), range: NSRange(location: 0, length: out.length))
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

    private func tabStyle(_ at: CGFloat) -> NSParagraphStyle {
        let p = NSMutableParagraphStyle()
        p.tabStops = [NSTextTab(textAlignment: .right, location: at)]
        return p
    }

    /// A label with its value right-aligned at `at`, so values line up in a column.
    private func tabbed(_ label: String, value: String, at: CGFloat) -> NSAttributedString {
        let font = NSFont.menuFont(ofSize: 0)
        let digits = NSFont.monospacedDigitSystemFont(ofSize: font.pointSize, weight: .regular)
        let out = NSMutableAttributedString(string: label, attributes: [.font: font])
        out.append(NSAttributedString(string: "\t" + value, attributes: [.font: digits]))
        out.addAttribute(.paragraphStyle, value: tabStyle(at), range: NSRange(location: 0, length: out.length))
        return out
    }

    private func icon(for g: ProcGroup) -> NSImage {
        let key = g.appPath ?? ""
        if let hit = icons[key] { return hit }
        let img = g.appPath.map { NSWorkspace.shared.icon(forFile: $0) }
            ?? NSWorkspace.shared.icon(for: .unixExecutable)
        img.size = NSSize(width: 16, height: 16)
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
        disk.hovered = nil
        disk.confirming = nil
        if model.tab == .servers && serversStale { rebuildServerItems() }
        if model.tab == .disk { scanDisk() } else { stopDiskScan() }
        applyTab()
        queue.async { [weak self] in
            guard let self else { return }
            self.scanApps = onSystem
            // Back on System: refresh the app list now rather than at the next tick.
            if onSystem && self.detailOpen { self.readDetail(); self.publish() }
        }
        if model.tab == .servers { rescanServers() }
    }

    /// Shows the open tab's items and hides the others'.
    private func applyTab() {
        let onSystem = model.tab == .system
        for item in systemItems { item.isHidden = !onSystem }
        if onSystem { updateApps(lastGroups) } else { appItems.forEach { $0.isHidden = true } }
        diskItem?.isHidden = model.tab != .disk
        for entry in serverItems {
            entry.item.isHidden = model.tab != .servers || (entry.isRow && !servers.expanded.contains(entry.group))
        }
    }

    /// Replaces the Servers tab's items with the latest scan: one item per group header and
    /// per server, so opening a group only shows items, and the menu resizes itself.
    private func rebuildServerItems() {
        guard let menu, let footerStart else { return }
        let all = processServers + containers
        servers.count = all.count

        // Changing an open menu's items makes NSMenu lay it out again, and the rows below
        // the change sometimes do not redraw, leaving a blank gap above the footer. So an open
        // menu is only changed when the change shows: not while another tab hides these
        // items, and not when the scan found the same servers as last time.
        if menuOnScreen && model.tab != .servers { serversStale = true; return }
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

    // MARK: disk

    /// Runs only while the Disk tab is on screen, and measures only what was not measured in
    /// the last hour. Leaving the tab stops it; what it had finished is kept.
    private func scanDisk(force: Bool = false) {
        stopDiskScan()
        if force { diskMeasured = [:] }
        let known = Dictionary(disk.items.map { ($0.path, $0.bytes) }, uniquingKeysWith: { a, _ in a })
        disk.items = Disk.candidates().map { item in
            var item = item
            item.bytes = known[item.path] ?? nil     // the last value, until measured again
            return item
        }
        // The row count is settled here, before the tab shows, and does not change after.
        if let v = diskItem?.view { v.frame.size = v.fittingSize }

        let started = Date()
        let stale = disk.items.filter { item in
            !disk.clearing.contains(item.path) && diskMeasured[item.path].map { Date().timeIntervalSince($0) > diskMaxAge } ?? true
        }
        guard !stale.isEmpty else { return }
        let scan = DiskScan()
        diskScan = scan
        disk.scanning = true
        // Hundreds of small folders finish within a second, so results are shown in batches.
        var batch: [DiskItem] = [], shown = Date.distantPast
        let show = { [weak self] in
            guard let self else { return }
            // Cleared while this scan ran: the size after clearing is the right one.
            batch.removeAll { item in
                self.disk.clearing.contains(item.path) || self.diskMeasured[item.path].map { $0 > started } ?? false
            }
            guard !batch.isEmpty else { return }
            let sizes = Dictionary(batch.map { ($0.path, $0.bytes) }, uniquingKeysWith: { a, _ in a })
            self.disk.items = self.disk.items.map { item in
                var item = item
                if let bytes = sizes[item.path] { item.bytes = bytes }
                return item
            }
            // Marked only once shown: a batch dropped by leaving the tab is measured again.
            for path in sizes.keys { self.diskMeasured[path] = Date() }
            batch = []
            shown = Date()
        }
        scan.run(stale) { item in
            batch.append(item)
            if Date().timeIntervalSince(shown) > 0.5 { show() }
        } done: { [weak self] in
            show()
            self?.diskScan = nil
            self?.disk.scanning = false
        }
    }

    private func stopDiskScan() {
        diskScan?.cancel()
        diskScan = nil
        if disk.scanning { disk.scanning = false }
    }

    /// Goes on if the menu closes: stopping halfway would leave the cache half deleted.
    private func clear(_ item: DiskItem) {
        guard item.clearable, disk.clearing.insert(item.path).inserted else { return }
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let left = Disk.clear(item)
            DispatchQueue.main.async {
                guard let self else { return }
                self.disk.clearing.remove(item.path)
                self.diskMeasured[item.path] = Date()
                self.disk.items = self.disk.items.map { old in
                    var new = old
                    if new.path == item.path { new.bytes = left }
                    return new
                }
                self.queue.async { self.readDisk(); self.publish() }
            }
        }
    }

    private func reveal(_ item: DiskItem) {
        guard !item.path.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: item.path)])
        menu?.cancelTracking()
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
        disk.hovered = nil
        disk.confirming = nil
        stopDiskScan()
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
        settingsModel.cpuStyle = CPUStyle.current
        settingsModel.hoveredStyle = nil
        menu.addItem(sectionHeader("Show in Menu Bar (up to \(Metric.maxShown))"))
        // One custom view for all of them, so toggling one keeps the menu open.
        menu.addItem(togglesItem)
        menu.addItem(.separator())
        menu.addItem(sectionHeader("Show CPU as"))
        menu.addItem(cpuStyleItem)
        menu.addItem(.separator())
        let fullScreen = NSMenuItem(title: "Always Show in Full Screen", action: #selector(toggleFullScreen), keyEquivalent: "")
        fullScreen.target = self
        fullScreen.state = FullScreenBar.enabled ? .on : .off
        menu.addItem(fullScreen)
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

    private func setCPUStyle(_ style: CPUStyle) {
        CPUStyle.current = style
        settingsModel.cpuStyle = style
        queue.async { [weak self] in
            guard let self else { return }
            self.cpuStyle = style
            self.publish()      // only the drawing changes, so there is nothing to read again
        }
    }

    @objc private func toggleFullScreen() {
        FullScreenBar.enabled.toggle()
        refreshFullScreenBar()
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
