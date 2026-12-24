import SwiftUI

func sysctlString(_ name: String) -> String {
    var size = 0
    guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return "" }
    var buf = [CChar](repeating: 0, count: size)
    guard sysctlbyname(name, &buf, &size, nil, 0) == 0 else { return "" }
    return String(cString: buf)
}

/// Memory as Activity Monitor writes it: "584 MB", "9.9 GB".
func memoryText(_ bytes: UInt64) -> String {
    let mb = Double(bytes) / 1_048_576
    return mb < 1024 ? String(format: "%.0f MB", mb) : String(format: "%.1f GB", mb / 1024)
}

/// "—" until the second scan gives a CPU baseline.
func cpuText(_ g: ProcGroup) -> String {
    g.cpu.map { "\(Int($0.rounded()))%" } ?? "—"
}

// State lives in ObservableObjects rather than @State: @State is a macro in this SDK, and the
// Command Line Tools ship without the SwiftUI macro plugin, so it does not compile.

final class VitalsModel: ObservableObject {
    @Published var snap = Snapshot()
    @Published var history: [Double] = []
    @Published var sortByCPU = UserDefaults.standard.bool(forKey: "sortByCPU") {
        didSet {
            UserDefaults.standard.set(sortByCPU, forKey: "sortByCPU")
            onSortChange?()
        }
    }
    /// The app rows are native menu items, so the delegate re-sorts them when this changes.
    var onSortChange: (() -> Void)?

    /// The open tab. Remembered, so the menu opens where you left it: the menu bar already
    /// gives the system glance.
    @Published var tab = MenuTab(rawValue: UserDefaults.standard.string(forKey: "tab") ?? "") ?? .system {
        didSet {
            guard tab != oldValue else { return }
            UserDefaults.standard.set(tab.rawValue, forKey: "tab")
            onTabChange?()
        }
    }
    var onTabChange: (() -> Void)?
}

enum MenuTab: String { case system, servers, disk }

/// The status of the Mac in a few words; the worst problem wins.
func statusLine(_ s: Snapshot) -> (text: String, severity: Severity) {
    let mem = s.memorySeverity, heat = s.heatSeverity
    return mem == .critical ? ("Memory pressure is critical", .critical)
        : heat == .critical ? ("Mac is very hot, slowing down", .critical)
        : mem == .warning ? ("Memory pressure is high", .warning)
        : heat == .warning ? ("Mac is hot, slowing down", .warning)
        : ("Normal", .normal)
}

/// What one app row's Force Quit submenu shows. Changes when the row is given another app.
final class RowModel: ObservableObject {
    @Published var group: ProcGroup?
}

// Plain label colours, not the hierarchical .secondary style: inside a menu, .secondary turns
// vibrant and takes on the colour of whatever is behind the glass.
private let secondaryText = Color(nsColor: .secondaryLabelColor)
private let labelText = Color(nsColor: .labelColor)

private func alertColor(_ s: Severity) -> Color? { s.color.map { Color(nsColor: $0) } }

/// Width of the detail menu's custom rows; the native rows size to match it.
let menuContentWidth: CGFloat = 340
/// Left and right inset of custom rows, measured against the native items on screen: their
/// text starts 16 pt in, and their submenu arrows and shortcuts end about 18 pt from the edge.
let menuInset: CGFloat = 16
let menuTrailingInset: CGFloat = 18

// MARK: - Summary at the top: the bar's three values, explained

struct SummaryView: View {
    @ObservedObject var model: VitalsModel
    private var s: Snapshot { model.snap }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            row("cpu", "CPU", value: s.cpuText)
            TrendGraph(history: model.history)
                .frame(height: 38)
                .padding(.top, 4)
            HStack {
                Text("Last 2 min")
                Spacer()
                Text(trendSummary)
            }
            .font(.system(size: 11))
            .monospacedDigit()
            .foregroundColor(secondaryText)
            .padding(.top, 3)
            .padding(.bottom, 6)
            row("thermometer.medium", s.heatSeverity == .normal ? "Temperature" : "Temperature · Hot",
                value: s.tempText, severity: s.heatSeverity)
            row("memorychip", "Memory", note: String(format: "%.1f of %.0f GB", s.ramUsedGB, s.ramTotalGB),
                value: s.ramText, severity: s.memorySeverity)
        }
        .padding(.leading, menuInset)
        .padding(.trailing, menuTrailingInset)
        .padding(.top, 4)
        .frame(width: menuContentWidth, alignment: .leading)
    }

    private var trendSummary: String {
        let h = model.history
        guard !h.isEmpty else { return "" }
        let avg = h.reduce(0, +) / Double(h.count)
        return "Average \(Int(avg.rounded()))% · Peak \(Int((h.max() ?? 0).rounded()))%"
    }

    private func row(_ symbol: String, _ label: String, note: String = "", value: String,
                     severity: Severity = .normal) -> some View {
        let c = alertColor(severity)
        return HStack(spacing: 8) {
            Image(systemName: symbol)
                .font(.system(size: 12))
                .frame(width: 18)
            Text(label).fontWeight(c == nil ? .regular : .medium)
            if !note.isEmpty { Text(note).foregroundColor(secondaryText) }
            Spacer(minLength: 8)
            Text(value).monospacedDigit().fontWeight(c == nil ? .regular : .medium)
        }
        .font(.system(size: 13))
        .foregroundColor(c ?? labelText)
        .frame(height: 24)
    }
}

/// A larger copy of the bar's CPU graph: the same 2-minute window, on a 0-100 scale.
private struct TrendGraph: View {
    let history: [Double]

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let step = history.count > 1 ? w / CGFloat(history.count - 1) : 0
            let points = history.enumerated().map { i, v in
                CGPoint(x: CGFloat(i) * step, y: h - h * CGFloat(min(max(v, 0), 100) / 100))
            }
            ZStack {
                Path { p in p.move(to: CGPoint(x: 0, y: h / 2)); p.addLine(to: CGPoint(x: w, y: h / 2)) }
                    .stroke(labelText.opacity(0.12), style: StrokeStyle(lineWidth: 1, dash: [2, 3]))
                Path { p in p.move(to: CGPoint(x: 0, y: h - 0.5)); p.addLine(to: CGPoint(x: w, y: h - 0.5)) }
                    .stroke(labelText.opacity(0.2), lineWidth: 1)
                if points.count > 1 {
                    Path { p in
                        p.move(to: CGPoint(x: 0, y: h))
                        points.forEach { p.addLine(to: $0) }
                        p.addLine(to: CGPoint(x: points.last?.x ?? w, y: h))
                        p.closeSubpath()
                    }
                    .fill(labelText.opacity(0.22))
                    Path { p in p.addLines(points) }
                        .stroke(labelText.opacity(0.9), lineWidth: 1.3)
                }
            }
        }
    }
}

// MARK: - "Top Apps" header with the sort order

struct AppsHeaderView: View {
    @ObservedObject var model: VitalsModel

    var body: some View {
        HStack {
            Text("Top Apps")
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(secondaryText)
            Spacer()
            Picker("Sort by", selection: $model.sortByCPU) {
                Text("CPU").tag(true)
                Text("Memory").tag(false)
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .controlSize(.small)
            .fixedSize()
        }
        .padding(.leading, menuInset)
        .padding(.trailing, menuTrailingInset)
        .frame(width: menuContentWidth, height: 30)
    }
}

// MARK: - One app's submenu: what it is, and Force Quit

struct ForceQuitCard: View {
    @ObservedObject var row: RowModel
    let forceQuit: (ProcID) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let g = row.group {
                (Text(g.name).fontWeight(.semibold)
                    + Text(g.detail.isEmpty ? "" : " " + g.detail).foregroundColor(secondaryText))
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(facts(g))
                    .font(.system(size: 12))
                    .foregroundColor(secondaryText)
                HStack {
                    Spacer()
                    Button("Force Quit") { forceQuit(g.id) }
                        .buttonStyle(ForceQuitButtonStyle())
                }
                .padding(.top, 10)
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, menuInset)
        .padding(.vertical, 8)
        .frame(width: 250, alignment: .leading)
    }

    private func facts(_ g: ProcGroup) -> String {
        let count = g.count == 1 ? "1 process" : "\(g.count) processes"
        let cpu = g.cpu.map { " · \(Int($0.rounded()))% CPU" } ?? ""
        return "\(count) · \(memoryText(g.memory))\(cpu)"
    }
}

/// The push button of the macOS Force Quit window: an accent-blue capsule with white text.
/// Drawn here rather than with .borderedProminent, because AppKit greys out prominent buttons
/// in an inactive window, and a menu's window is never the active one.
private struct ForceQuitButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 13, weight: .medium))
            .foregroundColor(.white)
            .padding(.horizontal, 16)
            .frame(height: 28)
            .background(Capsule().fill(Color(nsColor: .controlAccentColor)))
            .brightness(configuration.isPressed ? -0.12 : 0)
            .contentShape(Capsule())
    }
}

// MARK: - Settings: menu bar metrics

/// Which metrics the bar shows, and how. Shared by the settings rows and the app delegate.
final class SettingsModel: ObservableObject {
    @Published var enabled: [Metric] = Metric.enabled
    @Published var hovered: Metric?
    /// Called with the metric the user clicked; the delegate applies the change.
    var toggle: ((Metric) -> Void)?

    @Published var cpuStyle = CPUStyle.current
    @Published var hoveredStyle: CPUStyle?
    var setCPUStyle: ((CPUStyle) -> Void)?
}

/// The metric choices, drawn like native menu items. A native item closes the whole menu
/// when clicked; clicks inside a custom view do not, so several metrics can be changed in
/// one visit. Checkmark column, accent highlight and greyed-out state match NSMenu.
struct MetricTogglesView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(spacing: 0) {
            ForEach(Metric.allCases, id: \.self) { row($0) }
        }
        .padding(.horizontal, 5)
        .frame(width: 210)
    }

    private func row(_ m: Metric) -> some View {
        let on = model.enabled.contains(m)
        // The last metric cannot be turned off, and no fourth can be turned on.
        let enabled = on ? model.enabled.count > 1 : model.enabled.count < Metric.maxShown
        return SettingsRow(title: m.title, on: on, enabled: enabled, hovered: model.hovered == m,
                           spoken: on ? "shown in menu bar" : "hidden") { inside in
            if inside { model.hovered = m } else if model.hovered == m { model.hovered = nil }
        } action: { model.toggle?(m) }
    }
}

/// Graph, percentage or both: one is always chosen. Greyed out while CPU is not in the bar.
struct CPUStyleView: View {
    @ObservedObject var model: SettingsModel

    var body: some View {
        VStack(spacing: 0) {
            ForEach(CPUStyle.allCases, id: \.self) { row($0) }
        }
        .padding(.horizontal, 5)
        .frame(width: 210)
    }

    private func row(_ style: CPUStyle) -> some View {
        let on = model.cpuStyle == style
        return SettingsRow(title: style.title, on: on, enabled: model.enabled.contains(.cpu),
                           hovered: model.hoveredStyle == style, spoken: on ? "selected" : "not selected") { inside in
            if inside { model.hoveredStyle = style } else if model.hoveredStyle == style { model.hoveredStyle = nil }
        } action: { model.setCPUStyle?(style) }
    }
}

/// One choice with a checkmark, looking and highlighting like a native menu item.
private struct SettingsRow: View {
    let title: String
    let on: Bool, enabled: Bool, hovered: Bool
    /// The state VoiceOver reads after the title.
    let spoken: String
    let onHover: (Bool) -> Void
    let action: () -> Void

    var body: some View {
        let lit = enabled && hovered
        HStack(spacing: 0) {
            Image(systemName: "checkmark")
                .font(.system(size: 12, weight: .semibold))
                .opacity(on ? 1 : 0)
                .frame(width: 17, alignment: .leading)
            Text(title)
            Spacer()
        }
        .font(.system(size: 13))
        .foregroundColor(lit ? .white : enabled ? labelText : Color(nsColor: .tertiaryLabelColor))
        .padding(.leading, 7)
        .frame(height: 24)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous)
            .fill(lit ? Color(nsColor: .controlAccentColor) : .clear))
        .contentShape(Rectangle())
        .onHover(perform: onHover)
        .onTapGesture { if enabled { action() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(spoken)
        .accessibilityAddTraits(.isButton)
    }
}

// MARK: - Tabs

/// The top of the menu: a centered capsule control, System | Local Servers | Disk, and under
/// it a title line for the open tab with what that tab needs at the right: the status on
/// System, a count or total and a rescan button on the others.
struct TabBarView: View {
    @ObservedObject var model: VitalsModel
    @ObservedObject var servers: ServersModel
    @ObservedObject var disk: DiskModel

    var body: some View {
        let status = statusLine(model.snap)
        VStack(spacing: 6) {
            HStack(spacing: 0) {
                // A problem stays visible from the other tabs as a dot on System.
                segment("System", .system, dot: model.tab != .system ? alertColor(status.severity) : nil)
                segment("Local Servers", .servers, dot: nil)
                segment("Disk", .disk, dot: nil)
            }
            .padding(2)
            .background(Capsule().fill(labelText.opacity(0.09)))
            .padding(.top, 8)

            HStack(spacing: 6) {
                Text(model.tab == .system ? "Vitals" : model.tab == .servers ? "Local Servers" : "Disk")
                    .font(.system(size: 13, weight: .bold))
                    .foregroundColor(labelText)
                Spacer(minLength: 8)
                if model.tab == .system {
                    if let c = alertColor(status.severity) {
                        Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 11)).foregroundColor(c)
                        Text(status.text).fontWeight(.medium).foregroundColor(c)
                    } else {
                        Text(status.text).foregroundColor(secondaryText)
                    }
                } else {
                    if model.tab == .disk {
                        Text(disk.summary).monospacedDigit().foregroundColor(secondaryText)
                    } else if servers.count > 0 {
                        Text("\(servers.count) running").foregroundColor(secondaryText)
                    }
                    Button { model.tab == .disk ? disk.refresh?() : servers.refresh?() } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundColor(secondaryText)
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Scan again")
                }
            }
            .font(.system(size: 13))
            .lineLimit(1)
            .frame(height: 24)
            .padding(.leading, menuInset)
            .padding(.trailing, menuTrailingInset - 3)
        }
        .frame(width: menuContentWidth)
        .padding(.bottom, 2)
    }

    private func segment(_ title: String, _ t: MenuTab, dot: Color?) -> some View {
        let on = model.tab == t
        return HStack(spacing: 5) {
            Text(title)
            if let dot { Circle().fill(dot).frame(width: 6, height: 6) }
        }
        .font(.system(size: 12.5, weight: .medium))
        .foregroundColor(on ? labelText : secondaryText)
        .padding(.horizontal, 16)
        .padding(.vertical, 4)
        .background(Capsule().fill(on ? labelText.opacity(0.2) : Color.clear))
        .contentShape(Capsule())
        .onTapGesture { model.tab = t }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(on ? [.isButton, .isSelected] : .isButton)
    }
}

// MARK: - Servers tab

/// What the Servers tab shows. The rows are separate menu items; this holds the state they share.
final class ServersModel: ObservableObject {
    @Published var count = 0
    @Published var expanded: Set<String> = []
    @Published var hovered: String?          // a group key, or a server's row key
    @Published var stopping: Set<Server.ID> = []
    var refresh: (() -> Void)?
    var toggle: ((ServerGroup) -> Void)?
    var kill: (([Server]) -> Void)?
}

extension Server {
    /// A string key for hover state, shared by processes and containers.
    var rowKey: String {
        switch id {
        case .process(let p):   return "p\(p.pid).\(p.start)"
        case .container(let c): return "c" + c
        }
    }
}

/// One group: chevron, kind icon, name, where it is, and the count. Click to open or close.
/// When open and under the pointer, the count becomes "Kill all".
struct ServerGroupView: View {
    let group: ServerGroup
    let servers: [Server]
    @ObservedObject var model: ServersModel

    var body: some View {
        let open = model.expanded.contains(group.key)
        let hovered = model.hovered == group.key
        HStack(spacing: 7) {
            Image(systemName: open ? "chevron.down" : "chevron.right")
                .font(.system(size: 9, weight: .bold))
                .foregroundColor(secondaryText)
                .frame(width: 10)
            Image(systemName: icon)
                .font(.system(size: 12))
                .foregroundColor(secondaryText)
                .frame(width: 18)
            Text(group.title).fontWeight(.semibold).layoutPriority(1)
            Text(subtitle).font(.system(size: 12)).foregroundColor(secondaryText).truncationMode(.middle)
            Spacer(minLength: 6)
            if open && hovered {
                Button { model.kill?(servers) } label: {
                    Text("Kill all").font(.system(size: 11.5, weight: .semibold)).foregroundColor(Color(nsColor: .systemRed))
                }
                .buttonStyle(.plain)
            } else {
                Text("\(servers.count)").font(.system(size: 12.5)).monospacedDigit().foregroundColor(secondaryText)
            }
        }
        .font(.system(size: 13))
        .lineLimit(1)
        .padding(.leading, 8)
        .padding(.trailing, 10)
        .frame(height: 30)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(labelText.opacity(hovered ? 0.08 : 0)))
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { model.hovered = group.key } else if model.hovered == group.key { model.hovered = nil }
        }
        .onTapGesture { model.toggle?(group) }
        .padding(.horizontal, 5)
        .frame(width: menuContentWidth)
        .accessibilityElement(children: .combine)
        .accessibilityValue(open ? "open" : "closed")
        .accessibilityAddTraits(.isButton)
    }

    private var icon: String {
        switch group.kind {
        case .docker:    return "shippingbox"
        case .temporary: return "hourglass"
        case .project:   return group.isWorktree ? "arrow.triangle.branch" : "folder"
        }
    }

    /// A worktree shows its own name next to the branch icon; a project shows its path.
    private var subtitle: String {
        if group.kind == .docker { return "containers" }
        return group.isWorktree ? String(group.subtitle.dropFirst("worktree ".count)) : group.subtitle
    }
}

/// One server: name, where in the project it runs, its ports, and Kill. At rest the Kill
/// slot shows a faint ×; the red Kill appears on the row under the pointer. One click stops it.
struct ServerRowView: View {
    let server: Server
    @ObservedObject var model: ServersModel

    var body: some View {
        let key = server.rowKey
        let hovered = model.hovered == key
        let stopping = model.stopping.contains(server.id)
        HStack(spacing: 8) {
            (Text(server.name)
                + Text(server.detail.isEmpty ? "" : "  " + server.detail).font(.system(size: 12)).foregroundColor(secondaryText))
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 6)
            HStack(spacing: 4) {
                ForEach(chips, id: \.self) { chip in
                    Text(chip)
                        .font(.system(size: 11, weight: .medium, design: .monospaced))
                        .foregroundColor(secondaryText)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(labelText.opacity(0.07)))
                }
            }
            .fixedSize()
            Group {
                if stopping {
                    ProgressView().controlSize(.mini)
                } else if hovered {
                    Button { model.kill?([server]) } label: {
                        Text("Kill")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundColor(.white)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Color(nsColor: .systemRed)))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Kill \(server.name)")
                } else {
                    Image(systemName: "xmark").font(.system(size: 8, weight: .bold))
                        .foregroundColor(Color(nsColor: .tertiaryLabelColor))
                }
            }
            .frame(width: 40, alignment: .trailing)
        }
        .font(.system(size: 13))
        .padding(.leading, 38)
        .padding(.trailing, 8)
        .frame(height: 28)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous)
            .fill(labelText.opacity(hovered ? 0.08 : 0)))
        .opacity(stopping ? 0.45 : 1)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { model.hovered = key } else if model.hovered == key { model.hovered = nil }
        }
        .help(server.tooltip)
        .padding(.horizontal, 5)
        .frame(width: menuContentWidth)
    }

    /// At most three ports, then "+N".
    private var chips: [String] {
        let shown = server.ports.prefix(3).map(String.init)
        return server.ports.count > 3 ? shown + ["+\(server.ports.count - 3)"] : shown
    }
}

struct ServersEmptyView: View {
    var body: some View {
        VStack(spacing: 4) {
            Image(systemName: "folder").font(.system(size: 20)).foregroundColor(Color(nsColor: .tertiaryLabelColor))
                .padding(.bottom, 4)
            Text("No local servers running")
            Text("Servers your projects start on a port show up here.")
                .font(.system(size: 12)).foregroundColor(secondaryText)
        }
        .font(.system(size: 13))
        .frame(width: menuContentWidth)
        .padding(.vertical, 18)
    }
}

// MARK: - Disk tab

/// What the Disk tab shows: free space, and the largest things that can be cleared.
final class DiskModel: ObservableObject {
    static let maxRows = 8

    @Published var items: [DiskItem] = []
    @Published var scanning = false
    @Published var hovered: String?
    var refresh: (() -> Void)?
    var reveal: ((DiskItem) -> Void)?
    /// The one row asking "Clear 31.8 GB?", and the rows being cleared now, by path.
    @Published var confirming: String?
    @Published var clearing: Set<String> = []
    var clear: ((DiskItem) -> Void)?

    /// Largest first; what is not measured yet comes last, in the order it is measured.
    var top: [DiskItem] {
        items.enumerated()
            .sorted { ($0.element.bytes ?? 0, -$0.offset) > ($1.element.bytes ?? 0, -$1.offset) }
            .prefix(Self.maxRows).map(\.element)
    }

    var summary: String {
        let total = items.reduce(0) { $0 + ($1.bytes ?? 0) }
        if scanning { return total == 0 ? "Scanning…" : "Scanning… \(fileText(total))" }
        return items.isEmpty ? "" : "\(fileText(total)) can be cleared"
    }
}

/// "31.8 GB", "640 MB": decimal units, as Finder shows files.
func fileText(_ bytes: UInt64) -> String {
    let mb = Double(bytes) / 1e6
    return mb < 1000 ? "\(Int(mb.rounded())) MB" : String(format: "%.1f GB", mb / 1000)
}

/// One view of a fixed height: rows fill in and re-sort during a scan without NSMenu having
/// to lay the open menu out again.
struct DiskView: View {
    @ObservedObject var model: VitalsModel
    @ObservedObject var disk: DiskModel

    var body: some View {
        let s = model.snap
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("\(s.diskFreeText) free")
                Spacer()
                Text("of \(diskText(s.diskTotalGB))").foregroundColor(secondaryText)
            }
            .monospacedDigit()
            .padding(.horizontal, menuInset)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(labelText.opacity(0.12))
                    Capsule().fill(labelText.opacity(0.7)).frame(width: geo.size.width * used(s))
                }
            }
            .frame(height: 6)
            .padding(.horizontal, menuInset)
            .padding(.top, 5)
            .padding(.bottom, 12)

            Text("Can be cleared").font(.system(size: 12, weight: .semibold)).foregroundColor(secondaryText)
                .padding(.horizontal, menuInset)
                .padding(.bottom, 3)
            if disk.items.isEmpty {
                Text("No caches found").foregroundColor(secondaryText).padding(.horizontal, menuInset).frame(height: 26)
            }
            ForEach(disk.top, id: \.path) { row($0) }
        }
        .font(.system(size: 13))
        .foregroundColor(labelText)
        .padding(.top, 2)
        .frame(width: menuContentWidth, alignment: .leading)
    }

    private func used(_ s: Snapshot) -> CGFloat {
        s.diskTotalGB > 0 ? CGFloat(min(max(1 - s.diskFreeGB / s.diskTotalGB, 0), 1)) : 0
    }

    private func row(_ item: DiskItem) -> some View {
        let hovered = disk.hovered == item.path
        let clearing = disk.clearing.contains(item.path)
        let confirming = disk.confirming == item.path && !clearing
        let size = item.bytes.map(fileText) ?? (disk.scanning ? "…" : "—")
        // Images built here cannot be downloaded again, so that row says so before clearing.
        let question = item.path.isEmpty ? "Clear your builds too?" : "Clear \(size)?"
        return HStack(spacing: 8) {
            Image(systemName: item.path.isEmpty ? "shippingbox" : "folder")
                .font(.system(size: 12))
                .foregroundColor(secondaryText)
                .frame(width: 18)
            Text(confirming ? question : Disk.displayName(item)).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 8)
            if clearing {
                Text("Clearing…").foregroundColor(secondaryText)
                ProgressView().controlSize(.mini)
            } else if confirming {
                // Cancel takes the place of the first Clear, so a double click clears nothing.
                button("Clear", .systemRed) { disk.confirming = nil; disk.clear?(item) }
                button("Cancel", .systemGray) { disk.confirming = nil }
            } else {
                Text(size).monospacedDigit().foregroundColor(item.bytes == nil ? secondaryText : labelText)
                if hovered && item.clearable && (item.bytes ?? 0) > 0 {
                    button("Clear", .systemRed) { disk.confirming = item.path }
                        .accessibilityLabel("Clear \(Disk.displayName(item))")
                }
            }
        }
        .padding(.leading, menuInset - 5)
        .padding(.trailing, menuInset - 5)
        .frame(height: 26)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(labelText.opacity(hovered ? 0.08 : 0)))
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { disk.hovered = item.path } else if disk.hovered == item.path { disk.hovered = nil }
        }
        .onTapGesture { if !confirming && !clearing { disk.reveal?(item) } }
        .help(item.path.isEmpty ? item.hint : (item.path as NSString).abbreviatingWithTildeInPath + "\n" + item.hint)
        .padding(.horizontal, 5)
    }

    private func button(_ title: String, _ color: NSColor, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 11, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 52, height: 18)
                .background(Capsule().fill(Color(nsColor: color)))
        }
        .buttonStyle(.plain)
    }
}
