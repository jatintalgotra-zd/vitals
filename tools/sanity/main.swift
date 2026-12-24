// Range check over every sampler. Not a unit test suite: it confirms each sensor path
// still returns a plausible reading on real hardware, which is what actually breaks when
// Apple moves a key or changes a unit.
//
//   clang -O2 -c src/smc.c -o /tmp/smc.o -Isrc
//   swiftc -O -swift-version 5 -import-objc-header src/Bridging.h \
//       src/Sensors.swift src/Processes.swift tools/sanity/main.swift /tmp/smc.o \
//       -framework IOKit -framework AppKit -o /tmp/sanity && /tmp/sanity
//
// It lives in its own directory because Swift only allows top-level code in main.swift.
import Foundation

var failures = 0

func check(_ name: String, _ value: Double, _ lo: Double, _ hi: Double, _ unit: String = "") {
    let ok = value >= lo && value <= hi
    if !ok { failures += 1 }
    let label = name.padding(toLength: 16, withPad: " ", startingAt: 0)
    print("  \(ok ? "PASS" : "FAIL")  \(label) \(String(format: "%9.2f", value))\(unit)")
}

let s = Sensors()
let p = Processes()
let cpus = sysctlInt("hw.logicalcpu")
print("cores: \(cpus)")

// These report deltas, so prime a baseline.
_ = s.cpuLoad(); _ = s.network(); _ = p.scan()
Thread.sleep(forTimeInterval: 1.5)

print("\n-- cpu")
let cores = s.cpuLoad()
check("core count", Double(cores.count), Double(cpus), Double(cpus))
check("mean load", cores.isEmpty ? -1 : cores.reduce(0, +) / Double(cores.count), 0, 100, "%")
check("max core", cores.max() ?? -1, 0, 100, "%")

print("\n-- memory")
let m = s.memory()
check("used", m.pct, 1, 100, "%")
check("usedGB", m.usedGB, 0.1, m.totalGB)
check("totalGB", m.totalGB, 1, 1024, " GB")
check("swapGB", m.swapGB, 0, 256, " GB")
check("pressure level", Double(m.level), 1, 4)
print("  INFO  thermal state    \(ProcessInfo.processInfo.thermalState.rawValue)")

print("\n-- thermal / power")
check("cpu temp", s.cpuTemp(), 10, 110, " C")
check("power", s.power(), 0.5, 200, " W")
check("fan", s.fanRPM(), 0, 10000, " rpm")
check("fan count", Double(s.fanCount()), 0, 8)

print("\n-- disk / gpu")
let d = s.disk()
check("disk total", d.totalGB, 100, 100_000, " GB")
check("disk free", d.freeGB, 1, d.totalGB, " GB")
check("gpu", s.gpuUsage(), 0, 100, "%")

print("\n-- network")
let n = s.network()
check("down", n.down, 0, 2e9, " B/s")
check("up", n.up, 0, 2e9, " B/s")

print("\n-- processes")
let groups = p.scan()
check("groups", Double(groups.count), 1, Double(Processes.rows * 2))
check("top memory", Double(groups.first?.memory ?? 0) / 1_048_576, 1, 1_048_576, " MB")
check("top cpu", groups.first?.cpu ?? -1, 0, 100 * Double(cpus), "%")     // % of one core
for g in groups {
    let cpu = g.cpu.map { String(format: "%5.0f%%", $0) } ?? "    —"
    let mem = String(format: "%7.0f MB", Double(g.memory) / 1_048_576)
    print("  INFO  \(mem) \(cpu)  ×\(g.count)\(g.killable ? "" : " (protected)")  \(g.name) \(g.detail)")
}

print("\n\(failures == 0 ? "ALL CHECKS PASSED" : "\(failures) CHECK(S) FAILED")")
exit(failures == 0 ? 0 : 1)
