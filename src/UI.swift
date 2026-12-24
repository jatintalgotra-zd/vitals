import AppKit

// MARK: - Which metrics appear in the menu bar

/// Battery is left to the system's own item, and the fan, which barely changes, lives in the
/// detail menu's More Details.
enum Metric: String, CaseIterable {
    case cpu, temp, ram, disk, net, watts, gpu

    /// One name per metric, used in the bar's spoken label, the menu and the settings.
    var title: String {
        switch self {
        case .cpu:   return "CPU"
        case .temp:  return "Temperature"
        case .ram:   return "Memory"
        case .disk:  return "Disk"
        case .net:   return "Network"
        case .watts: return "Power"
        case .gpu:   return "GPU"
        }
    }

    /// The SF Symbol that labels the metric in the bar, in place of a text caption.
    var symbol: String {
        switch self {
        case .cpu:   return "cpu"
        case .temp:  return "thermometer.medium"
        case .ram:   return "memorychip"
        case .disk:  return "internaldrive"
        case .net:   return "arrow.down"
        case .watts: return "bolt.fill"
        case .gpu:   return "display"
        }
    }

    /// More than three crowds the menu bar, and macOS hides status items that do not fit.
    static let maxShown = 3

    static var enabled: [Metric] {
        get {
            // compactMap drops metrics that no longer exist (an older build offered more).
            let raw = UserDefaults.standard.array(forKey: "metrics") as? [String] ?? []
            let list = Array(raw.compactMap(Metric.init(rawValue:)).prefix(maxShown))
            return list.isEmpty ? [.cpu, .temp, .ram] : list
        }
        set {
            UserDefaults.standard.set(newValue.map(\.rawValue), forKey: "metrics")
        }
    }
}

/// How the bar shows CPU: the 2-minute graph, the current percentage, or both side by side.
enum CPUStyle: String, CaseIterable {
    case graph, percent, both

    var title: String {
        switch self {
        case .graph:   return "Graph"
        case .percent: return "Percentage"
        case .both:    return "Graph and Percentage"
        }
    }

    var showsGraph: Bool { self != .percent }
    var showsPercent: Bool { self != .graph }

    static var current: CPUStyle {
        get { CPUStyle(rawValue: UserDefaults.standard.string(forKey: "cpuStyle") ?? "") ?? .graph }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "cpuStyle") }
    }
}

// MARK: - Alerts

/// Used inside the menu only: no colour when normal, orange or red when macOS itself reports
/// a problem. A fixed °C limit would fire under normal load on Apple Silicon. The menu bar
/// item is always monochrome, like the system items next to it.
enum Severity: Int {
    case normal, warning, critical

    var color: NSColor? {
        switch self {
        case .normal:   return nil
        case .warning:  return .systemOrange
        case .critical: return .systemRed
        }
    }
}

extension Snapshot {
    var memorySeverity: Severity { memLevel == 4 ? .critical : memLevel == 2 ? .warning : .normal }
    var heatSeverity: Severity {
        switch thermal {
        case .critical: return .critical
        case .serious:  return .warning
        default:        return .normal
        }
    }

    /// The same compact forms the bar and the detail menu both use.
    var tempText: String { temp > 0 ? "\(Int(temp.rounded()))°" : "—" }
    var cpuText: String { "\(Int(cpu.rounded()))%" }
    /// Free space, not used: how much is left is what decides whether to clear something.
    var diskFreeText: String { diskFreeGB > 0 ? diskText(diskFreeGB) : "—" }
    var ramText: String { "\(Int(ramPct.rounded()))%" }
}

/// "27 GB", "1.2 TB": decimal units, as Finder shows disk space.
func diskText(_ gb: Double) -> String {
    gb < 1000 ? "\(Int(gb.rounded())) GB" : String(format: "%.1f TB", gb / 1000)
}

/// "845 KB/s", "12.3 MB/s": decimal units, as Activity Monitor shows network rates.
func rateText(_ bytesPerSecond: Double) -> String {
    let kb = bytesPerSecond / 1000
    if kb < 1000 { return "\(Int(kb.rounded())) KB/s" }
    let mb = kb / 1000
    return mb < 100 ? String(format: "%.1f MB/s", mb) : "\(Int(mb.rounded())) MB/s"
}

// MARK: - Menu bar rendering

enum Bar {
    static let height: CGFloat = 22
    static let graphW: CGFloat = 34, graphH: CGFloat = 13
    // Monospaced digits stop the text from jittering as values change.
    static let valFont = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .medium)
    private static let symbolGap: CGFloat = 3
    /// Between the CPU graph and its percentage, when both are shown.
    private static let graphGap: CGFloat = 4
    static let gap: CGFloat = 10

    private static let symbols: [Metric: NSImage] = {
        let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .medium)
        var out: [Metric: NSImage] = [:]
        for m in Metric.allCases {
            out[m] = NSImage(systemSymbolName: m.symbol, accessibilityDescription: m.title)?
                .withSymbolConfiguration(config)
        }
        return out
    }()

    /// The width each value slot keeps, so the item does not change width as values move and
    /// does not push the menu bar items to its left. Sized for the usual two digits, not for
    /// "100": reserving that third digit left a visible gap after every value. A slot grows
    /// only while its value is wider, which for all but network and power is rare. Network
    /// and power change width all the time, so they keep room for their widest text.
    private static let valueWidths: [Metric: CGFloat] = {
        let widest: [Metric: [String]] = [
            .cpu: ["99%"], .temp: ["99°"], .ram: ["99%"], .gpu: ["99%"],
            .watts: ["199.9 W"], .net: ["999 KB/s", "99.9 MB/s"],
        ]
        var out: [Metric: CGFloat] = [:]
        for (m, samples) in widest {
            out[m] = samples.map { ceil(($0 as NSString).size(withAttributes: [.font: valFont]).width) }.max() ?? 0
        }
        return out
    }()

    /// Rebuilt at most once per distinct string. Re-creating attributed strings every tick
    /// was once the single largest cost in the app.
    private static var valueCache: [String: (text: NSAttributedString, width: CGFloat, height: CGFloat)] = [:]

    private static func valueText(_ s: String) -> (text: NSAttributedString, width: CGFloat, height: CGFloat) {
        if let hit = valueCache[s] { return hit }
        // labelColor stays dynamic, so it re-resolves for a light or dark menu bar each draw.
        let a = NSAttributedString(string: s, attributes: [.font: valFont, .foregroundColor: NSColor.labelColor])
        let size = a.size()
        let entry = (a, ceil(size.width), size.height)
        if valueCache.count > 128 { valueCache.removeAll(keepingCapacity: true) }
        valueCache[s] = entry
        return entry
    }

    private static func value(_ m: Metric, _ s: Snapshot) -> String {
        switch m {
        case .cpu:   return s.cpuText
        case .temp:  return s.tempText
        case .ram:   return s.ramText
        case .disk:  return s.diskFreeText
        case .net:   return rateText(s.netDown)
        case .watts: return String(format: "%.1f W", s.watts)
        case .gpu:   return "\(Int(s.gpu.rounded()))%"
        }
    }

    private static func width(_ m: Metric, _ s: Snapshot, cpuStyle: CPUStyle) -> CGFloat {
        let symbol = (symbols[m]?.size.width ?? 0) + symbolGap
        if m == .cpu && !cpuStyle.showsPercent { return symbol + graphW }
        let graph = m == .cpu && cpuStyle.showsGraph ? graphW + graphGap : 0
        let text = valueText(value(m, s)).width
        return symbol + graph + max(valueWidths[m] ?? 0, text)
    }

    static func totalWidth(_ s: Snapshot, metrics: [Metric], cpuStyle: CPUStyle) -> CGFloat {
        let w = metrics.reduce(0) { $0 + width($1, s, cpuStyle: cpuStyle) }
        return w + gap * CGFloat(max(metrics.count - 1, 0)) + 4
    }

    /// What VoiceOver reads for the item, e.g. "CPU 34 percent, Temperature 80 degrees".
    static func spoken(_ s: Snapshot, metrics: [Metric]) -> String {
        metrics.map { m -> String in
            switch m {
            case .cpu:   return "CPU \(Int(s.cpu.rounded())) percent"
            case .temp:  return s.temp > 0 ? "Temperature \(Int(s.temp.rounded())) degrees" : "Temperature unavailable"
            case .ram:   return "Memory \(Int(s.ramPct.rounded())) percent"
            case .disk:  return "Disk \(s.diskFreeText) free"
            case .net:   return "Network \(rateText(s.netDown)) down"
            case .watts: return String(format: "Power %.1f watts", s.watts)
            case .gpu:   return "GPU \(Int(s.gpu.rounded())) percent"
            }
        }.joined(separator: ", ")
    }

    static func drawAll(_ s: Snapshot, history: [Double], metrics: [Metric], cpuStyle: CPUStyle) {
        var x: CGFloat = 2
        for m in metrics {
            draw(m, s, history: history, cpuStyle: cpuStyle, at: x)
            x += width(m, s, cpuStyle: cpuStyle) + gap
        }
    }

    private static func draw(_ m: Metric, _ s: Snapshot, history: [Double], cpuStyle: CPUStyle, at x: CGFloat) {
        let midY = height / 2
        var cx = x
        if let img = symbols[m] {
            let r = NSRect(x: cx, y: (midY - img.size.height / 2).rounded(), width: img.size.width, height: img.size.height)
            drawTinted(img, in: r, color: .labelColor)
            cx += img.size.width + symbolGap
        }
        if m == .cpu && cpuStyle.showsGraph {
            drawSparkline(history, rect: NSRect(x: cx, y: midY - graphH / 2, width: graphW, height: graphH))
            guard cpuStyle.showsPercent else { return }
            cx += graphW + graphGap
        }
        let e = valueText(value(m, s))
        e.text.draw(at: NSPoint(x: cx, y: midY - e.height / 2))
    }

    /// A template symbol drawn by hand comes out black, so fill it with the colour here.
    /// labelColor resolves against the menu bar's appearance at draw time.
    private static func drawTinted(_ img: NSImage, in rect: NSRect, color: NSColor) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        ctx.beginTransparencyLayer(auxiliaryInfo: nil)
        img.draw(in: rect)
        color.setFill()
        rect.fill(using: .sourceAtop)
        ctx.endTransparencyLayer()
        ctx.restoreGState()
    }

    private static func drawSparkline(_ history: [Double], rect: NSRect) {
        NSColor.labelColor.withAlphaComponent(0.35).setStroke()
        let border = NSBezierPath(roundedRect: rect, xRadius: 2, yRadius: 2)
        border.lineWidth = 1
        border.stroke()

        guard history.count > 1 else { return }
        let inset = rect.insetBy(dx: 1.5, dy: 1.5)
        let step = inset.width / CGFloat(history.count - 1)

        let path = NSBezierPath()
        path.move(to: NSPoint(x: inset.minX, y: inset.minY))
        for (i, v) in history.enumerated() {
            let y = inset.minY + inset.height * CGFloat(min(max(v, 0), 100) / 100)
            path.line(to: NSPoint(x: inset.minX + step * CGFloat(i), y: y))
        }
        path.line(to: NSPoint(x: inset.maxX, y: inset.minY))
        path.close()
        NSColor.labelColor.withAlphaComponent(0.80).setFill()
        path.fill()
    }
}

/// Draws the bar directly. Marking this view dirty is far cheaper than assigning a new
/// image to the status item, which forces AppKit to re-run status bar layout each tick.
final class BarView: NSView {
    var snap = Snapshot()
    var history: [Double] = []
    var metrics: [Metric] = []
    var cpuStyle = CPUStyle.graph

    override func draw(_ dirtyRect: NSRect) {
        Bar.drawAll(snap, history: history, metrics: metrics, cpuStyle: cpuStyle)
    }

    /// Let clicks fall through to the status item button, which already handles them.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
