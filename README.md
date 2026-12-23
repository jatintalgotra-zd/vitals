# Vitals

A lightweight macOS menu bar widget for live hardware vitals, and for finding
and stopping the process that is eating the machine.

The bar shows a 2-minute CPU graph, the CPU temperature and memory use, each labelled
with an SF Symbol. Up to three of CPU, Temperature, Memory, Network, Power and GPU
can be shown (Settings in the menu). Each value sits in a fixed-width slot, so the
item never changes width.

Any click (left, right or Control) opens one native menu with two tabs, **System** and
**Local Servers**, switched by a capsule control at the top. It opens on the tab you used
last. Under the control, a title line shows the status (System) or the server count and a
rescan button (Local Servers).

The **System** tab:

- **The bar's three values, explained.** CPU as a larger 2-minute graph
  with its average and peak, then temperature and memory.
- **More Details ›**: GPU, fan, swap, network, power, free disk space, chip.
- **Top Apps**, sorted by CPU or memory, each with its app icon. Each row's submenu
  shows the process count, memory and CPU, and a Force Quit button.
- Open Activity Monitor, Settings ›, Quit Vitals (on both tabs).

The **Local Servers** tab lists the dev servers and containers listening on localhost:

- Grouped by the git repository each server runs from; a worktree shows its own name.
  Without git, the folder name. Containers started by compose join their project; the
  rest are under Docker. Groups start closed; click one to open it.
- Each server shows where in the project it runs, and its ports. Kill (on the row under
  the pointer) stops it in one click: SIGTERM to it and everything it started, SIGKILL
  after 5 s, or `docker stop` for a container. Kill all on an open group stops all of it.
- It hides applications, macOS system processes, VS Code extensions and Claude Code
  sessions. Servers started with `sudo` cannot be read.
- Nothing polls. The list is scanned when the menu opens (1.8 ms, for the tab's count),
  on ↻ and after a kill. Docker is asked in the background (about 0.1 s). While the
  Local Servers tab is open, the app list is not scanned.

The menu bar item is always monochrome, like the system items next to it. Inside the
menu, colour appears only when macOS itself reports a problem: orange or red when
memory pressure is at warning or critical, or when the thermal state is serious or
critical. A fixed °C limit would fire under normal load on Apple Silicon.

## Design

The pictures come from the design mockup and show sample data.

<img src="docs/images/menu.png" width="720" alt="The Vitals menu open from the menu bar: status, a 2-minute CPU graph, temperature, memory, More Details, Top Apps with Docker's Force Quit submenu open, and the footer">

The menu bar item, always monochrome. Normal, with memory pressure at warning (the bar stays the same; the menu shows the warning), and on a light menu bar:

<img src="docs/images/bar.png" width="540" alt="The menu bar item in three states: normal, memory pressure warning, and light menu bar">

| Memory pressure warning | Light mode |
|---|---|
| <img src="docs/images/warning.png" width="380" alt="The menu with the header saying Memory pressure is high, and the memory row in orange"> | <img src="docs/images/light.png" width="380" alt="The menu in light mode"> |

| More Details | Settings |
|---|---|
| <img src="docs/images/details.png" width="380" alt="The More Details submenu: GPU, fan, swap used, network, power, disk free, chip"> | <img src="docs/images/settings.png" width="380" alt="The Settings submenu: up to three menu bar metrics, and Open at Login"> |

## Processes

macOS Force Quit lists only apps. A `go test` or a build that takes the machine
down is not an app, so the only way out was to quit apps that were fine. The
menu lists processes instead, grouped by tree, so a `go test ./...` is one row:
the go command, its compile steps and each test binary, with their memory and CPU
summed. Killing only `go` would leave the test binary running, so Force Quit stops
the whole group: SIGTERM, then SIGKILL 2 s later to anything still alive.

- A process started from a shell heads its own group, so a run from a terminal is
  not folded into the terminal app.
- An app's own helpers stay with it (Chrome is one row), but anything else it
  launched, such as a test run from an IDE, is a separate row.
- A service launchd starts on an app's behalf counts under that app, using the
  process macOS holds responsible for it. Docker's virtual machine is part of Docker.
- CPU is a share of the whole Mac, the same scale as the CPU row above the list.
- The list keeps its order while the pointer is on it, so a row never changes under
  the pointer between opening its submenu and pressing Force Quit.
- Memory is the physical footprint, the same figure Activity Monitor shows.
- Force Quit is in each row's submenu, which names the app first. Each signal checks
  the process start time, so a reused pid is never hit. Vitals itself and
  `loginwindow` have no Force Quit.
- Only your own processes are listed. Root and system processes cannot be read
  without privileges, and could not be signalled anyway.

One scan reads every process (~2 ms), so it runs only while the menu is open.

Menu bar only: no Dock icon, no windows, no background daemon.

## Why

Existing vitals apps are heavy enough to distort the numbers they report. This
one is built around measured cost rather than feel.

| | CPU (one core) | Memory |
|---|---|---|
| Empty menu bar app (control) | 0.01% | 25 MB |
| Vitals @ 5s refresh | 0.25% | 24 MB |
| **Vitals @ 2s refresh (default)** | **0.51%** | **24 MB** |
| Vitals @ 1s refresh | 0.80% | 24 MB |

Memory rises to ~38 MB once the menu has been opened, and stays there.

## Design

Cost is dominated by the AppKit status item redraw, **not** by reading sensors —
sampling with the UI update disabled measures 0.20%. Refresh rate is therefore
the main lever. It is fixed at 2 s, the measured sweet spot; the bar's graph is
60 samples, so it covers 2 minutes.

Sensor reads are tiered by measured cost, and each source is read only while
something shows it:

| Tier | Interval | Sources | Cost per sample |
|---|---|---|---|
| fast | 2 s | CPU load, memory, pressure, thermal state; network if in the bar | ~30 µs |
| medium | 5 s | temperature, power — if in the bar | ~680 µs |
| slow | 30 s | GPU — if in the bar | ~2.5 ms |
| menu | 2 s, while open | temperature, power, fan, GPU, network, processes | ~3 ms |
| menu open | once per open | free disk space | ~5.8 ms |

Everything is read in-process through Mach, IOKit and SMC. Nothing shells out to
`powermetrics`, `top` or `ps`, and nothing needs `sudo`.

Sampling runs on a `.utility` background queue, so it lands on efficiency cores.
The menu bar is redrawn only when a value that is actually visible has changed.
Timers carry generous leeway so the OS can coalesce wakeups, and sampling
suspends on sleep and resumes on wake.

## Build

Requires the Command Line Tools. No Xcode project, and no SwiftPM — the
`libPackageDescription.dylib` shipped with CLT does not match its own compiler,
so the build drives `clang` and `swiftc` directly.

```sh
./build.sh             # build into .build/
./build.sh --install   # build, install to /Applications, restart the app
```

`--install` quits the running copy first. Replacing the bundle under a live
process leaves it running the old code until it restarts anyway.

## Checking it works

There is no unit test suite. The thing that actually breaks is a sensor path, when
Apple moves a key or changes a unit, and that only shows up against real hardware.
So there is a range check over every sampler instead:

```sh
clang -O2 -c src/smc.c -o /tmp/smc.o -Isrc
swiftc -O -swift-version 5 -import-objc-header src/Bridging.h \
    src/Sensors.swift src/Processes.swift tools/sanity/main.swift /tmp/smc.o \
    -framework IOKit -framework AppKit -o /tmp/sanity && /tmp/sanity
```

It exits non-zero if any reading falls outside a plausible range.

## Icon

`tools/make-icon.swift` draws the icon at all ten sizes macOS wants. `Vitals.icns`
is committed, so a normal build does not regenerate it:

```sh
swiftc -O tools/make-icon.swift -o /tmp/gen
/tmp/gen /tmp/Vitals.iconset
iconutil -c icns /tmp/Vitals.iconset -o Vitals.icns
```

## Layout

```
src/smc.c, CSensors.h   SMC access over the AppleSMC ioctl ABI
src/Sensors.swift       all samplers
src/Processes.swift     process list grouped by tree, and Force Quit
src/Servers.swift       local dev servers: ports, project grouping, kill
src/Docker.swift        containers with published ports, through the docker CLI
src/UI.swift            menu bar drawing, metrics, alert rule
src/Detail.swift        SwiftUI parts of the menu: summary, sort control, Force Quit card
src/main.swift          app delegate, tiers, menu
build.sh                clang + swiftc -> .build/Vitals.app
tools/make-icon.swift   draws Vitals.icns
tools/sanity/           range check over every sampler
```

The SMC ioctl struct is written in C deliberately. Swift does not reproduce its
layout — a hand-rolled Swift version comes out 76 bytes against C's 80, and the
mismatch fails silently, with every read returning nil.

## Usage

- **Any click** — the menu. System tab: status, the bar's values explained, More Details,
  Top Apps with Force Quit. Local Servers tab: dev servers and containers with Kill.
  Both: Settings (menu bar metrics, Open at Login), Quit

## Notes

Temperature and power come from undocumented SMC keys and the private
`IOHIDEventSystemClient` API. Both are what every tool in this category uses and
neither needs entitlements, but they rule out the Mac App Store and may shift
between major macOS releases. Missing sensors degrade to hidden rather than
crashing.
