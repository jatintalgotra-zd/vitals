<p align="center">
  <img src="docs/images/icon.png" width="96" alt="Vitals icon">
</p>

<h1 align="center">Vitals</h1>

<p align="center">
  A lightweight macOS menu bar app that shows how your Mac is doing, and stops what is
  slowing it down: heavy apps, runaway command-line jobs and local dev servers.
</p>

<p align="center">
  <img src="docs/images/system.png" width="420" alt="The Vitals menu, System tab: status, a 2-minute CPU graph, temperature, memory, and the top apps by CPU">
  <img src="docs/images/servers.png" width="420" alt="The Vitals menu, Local Servers tab: dev servers grouped by project and worktree, with ports and a Kill button">
</p>

<p align="center"><sub>Pictures from the design mockup, with sample data.</sub></p>

## Features

**Menu bar**

- A 2-minute CPU graph, the CPU temperature and memory use. Sustained load shows as a
  shape; one spike does not hide it.
- Choose up to three of CPU, Temperature, Memory, Disk (free space), Network, Power and GPU.
- Show CPU as the graph, as a percentage, or as both.
- Optionally stays on screen in full screen, where macOS hides the menu bar.
- Always monochrome, like the system items next to it, and a fixed width, so it never
  pushes the other menu bar items around.

<p><img src="docs/images/bar.png" width="460" alt="The Vitals menu bar item on a dark and on a light menu bar"></p>

**System tab**

- A status line: "Normal", or the problem macOS itself reports (memory pressure, heat).
- CPU as a larger 2-minute graph with its average and peak, then temperature and memory.
- **More Details**: GPU, fan, swap, network, power, free disk space, chip.
- **Top Apps** by CPU or memory, with app icons. A process tree is one row, so
  `go test ./...` is the go command, its compile steps and its test binaries together.
  Each row opens a card with the process count, memory, CPU and a **Force Quit** button.

**Local Servers tab**

- Every dev server listening on a TCP port, and every Docker container with a published
  port, grouped by the git repository, worktree or folder it runs from.
- Groups start closed; open the ones you want. Each server shows where in the project it
  runs and its ports.
- **Kill** stops a server in one click, **Kill all** stops a whole group, ↻ scans again.

**Disk tab**

- Free space, and the largest things that can be cleared: tool caches (Go, npm, Homebrew,
  Xcode and others), app caches, and Docker images nothing uses.
- **Clear** empties one, after asking again on the row. It deletes for good, not to the
  Trash. Folders in `~/.cache` that Vitals does not know have no Clear button, since some
  tools keep logins there. Click any row to see it in Finder.

<p align="center">
  <img src="docs/images/forcequit.png" width="560" alt="A Top Apps row with its Force Quit card open">
</p>

| When memory pressure is high | Light mode |
|---|---|
| <img src="docs/images/warning.png" width="380" alt="The System tab with the status Memory pressure is high, in orange"> | <img src="docs/images/light.png" width="380" alt="The System tab in light mode"> |

## Install

**Requirements:** macOS 13 or later on Apple Silicon, and the Command Line Tools
(`xcode-select --install`). Xcode is not needed.

There is no prebuilt download yet. Build and install from source:

```sh
git clone https://github.com/jatintalgotra-zd/vitals.git
cd vitals
./build.sh --install     # builds, copies to /Applications, and starts Vitals
```

To start Vitals when you log in: Settings › Open at Login, in its menu.

**Uninstall:** Quit Vitals from its menu, delete `/Applications/Vitals.app`, and remove its
settings with `defaults delete dev.zop.vitals`.

## Usage

- **Click the menu bar item** (left, right or Control-click) to open the menu. It opens on
  the tab you used last.
- **System | Local Servers | Disk** at the top switches tabs. Settings and Quit are on all.
- **Settings ›** chooses the menu bar metrics (up to three), how CPU is shown (graph,
  percentage or both), Always Show in Full Screen and Open at Login. The menu stays open
  while you change the metrics and the CPU display.
- **Always Show in Full Screen** (off by default) keeps the readings on screen while a
  full-screen app hides the menu bar, in the same place as the menu bar item: beside the
  notch, or over the top of the app on a screen without one. Click them to open the menu.

## How it works

**Top Apps.** One scan reads every process of your user through `libproc` (about 2 ms).
Processes are grouped into trees:

- A process started from a shell heads its own group, so a run from a terminal is not
  folded into the terminal app.
- An app's own helpers stay with it: Chrome is one row.
- A service that launchd starts on an app's behalf counts under that app, using the
  process macOS holds responsible for it. Docker's virtual machine is part of Docker.
- Memory is the physical footprint, the figure Activity Monitor shows. CPU is % of one
  core, as in Activity Monitor: 200% means two full cores.
- The list keeps its order while the pointer is on it, so a row never changes under the
  pointer.

**Force Quit and Kill.** Both send SIGTERM to the process and everything it started, then
SIGKILL to whatever is still alive (after 2 s for apps, 5 s for servers). A container gets
`docker stop`. Each signal first checks the process start time, so a reused pid is never
hit. Vitals itself and `loginwindow` cannot be stopped.

**Local Servers.** A server is any process of yours with a listening TCP socket, read from
the kernel; nothing runs `lsof`. Then:

- It is grouped by the git repository of its working folder. In a worktree, the group
  shows the worktree's name. Without git, the folder name is used.
- Containers come from `docker ps`. One started by compose joins its project; the rest are
  under Docker.
- Names are shortened: `node …/.bin/astro dev --port 4321` is `astro dev`.
- A forked worker that shares its parent's socket is shown once, under the parent.
- Applications, macOS system processes, VS Code extensions and Claude Code sessions are
  left out.

**Alerts.** Colour appears only inside the menu, and only when macOS itself reports a
problem: orange at memory pressure "warning" or thermal state "serious", red at
"critical". There is no fixed °C limit, because Apple Silicon runs hot under normal load.

## Performance

Vitals is built around measured cost. The status item redraw costs more than reading the
sensors, so the bar redraws every 2 s, and only when a value it shows has changed.

Each source is read only while something shows it, on a tier set by its cost (measured
one by one on an M4):

| What | When | Cost |
|---|---|---|
| CPU load, memory, pressure, thermal state | every 2 s | ~30 µs |
| Temperature, power | every 5 s, if in the bar | ~680 µs |
| GPU | every 30 s, if in the bar | ~2.5 ms |
| Temperature, power, fan, GPU, processes | every 2 s while the System tab is open | ~3 ms |
| Listening ports | each time the menu opens, and on ↻ | ~2 ms |
| Docker containers | the same, in the background | ~0.1 s |
| Free disk space | each time the menu opens, and every 30 s if in the bar | ~6 ms |
| Sizes of caches | while the Disk tab is open, at most once an hour, and on ↻ | seconds |

The Disk tab's scan is the one costly read: about 7 s of CPU time for 60 GB of caches, on
one thread. It never runs in the background: leaving the tab or closing the menu stops it.
Clearing, once confirmed, does finish after the menu closes.

Nothing polls for servers, and while the Local Servers tab is open, the app list is not
scanned. Sampling runs at utility priority, so it lands on efficiency cores. Timers allow
the OS to combine wakeups, and sampling stops while the Mac sleeps.

The cost of the whole app depends on how busy the Mac is: when CPU use moves, the graph
changes and the bar redraws. To measure it, close other heavy apps, keep the menu closed,
and read Vitals' CPU time over a few minutes:

```sh
pid=$(pgrep -f Vitals.app/Contents/MacOS/Vitals)
ps -o time= -p $pid; sleep 300; ps -o time= -p $pid    # CPU seconds used in 5 minutes
```

## Privacy and permissions

- Everything is read on your Mac, through Mach, IOKit, SMC and `libproc`. Vitals sends
  nothing anywhere and has no telemetry.
- The only program it starts is the `docker` command-line tool, to list and stop
  containers and to measure and remove unused images, and only if it is installed.
- It needs no special permissions and never asks for your password. It can see and stop
  only your own processes; root processes are out of reach, by design.
- Temperature, power and fan come from undocumented SMC keys, and app attribution and the
  full-screen check from private but stable system calls. Other tools in this category do the same. It rules out
  the Mac App Store, and a major macOS release can move a key.

## FAQ

**My server is not in Local Servers.** Servers started with `sudo` cannot be read by a
normal user. Anything that runs from an `.app` bundle or a macOS system folder is left
out, as are VS Code extensions and Claude Code sessions.

**A container is under Docker, not under its project.** Only compose records the folder
a container was started from. A container started with `docker run` has no project to
join.

**A server came back after Kill.** A supervisor started it again: nodemon, pm2,
`brew services`, a launchd job with KeepAlive, or a compose restart policy.

**Memory pressure is high, but memory use looks fine.** Pressure measures how hard macOS
works to find free memory (compressing, swapping), not how full RAM is. A Docker VM or
many open tabs can push it up at 70% use. The Top Apps list, sorted by Memory, shows
what holds it.

**Why does the menu bar item never change colour?** On purpose: it stays as calm as the
system items around it. Alerts show inside the menu.

**Does it work on Intel Macs?** No. The build targets Apple Silicon, and the temperature
keys are Apple Silicon keys.

## Development

The build drives `clang` and `swiftc` directly: no Xcode project, and no SwiftPM, because
the `libPackageDescription.dylib` in the Command Line Tools does not match their compiler.

```sh
./build.sh             # build into .build/
./build.sh --install   # build, install to /Applications, restart Vitals
```

There is no unit test suite. What breaks is a sensor path, when Apple moves a key or
changes a unit, and that only shows on real hardware. So there is a range check over
every sampler instead, which exits non-zero if a reading is out of range:

```sh
clang -O2 -c src/smc.c -o /tmp/smc.o -Isrc
swiftc -O -swift-version 5 -import-objc-header src/Bridging.h \
    src/Sensors.swift src/Processes.swift tools/sanity/main.swift /tmp/smc.o \
    -framework IOKit -framework AppKit -o /tmp/sanity && /tmp/sanity
```

**Layout**

```
src/smc.c, CSensors.h   SMC access over the AppleSMC ioctl ABI (in C: Swift does not
                        reproduce the struct layout, and the mismatch fails silently)
src/Sensors.swift       all samplers
src/Processes.swift     process tree grouping, app attribution, Force Quit
src/Servers.swift       local dev servers: listening ports, project grouping, kill
src/Docker.swift        containers with published ports, through the docker CLI
src/UI.swift            menu bar drawing, metrics, alert rule
src/FullScreen.swift    the copy of the bar shown in full screen
src/disk.c              fast folder sizes, many files per system call
src/Disk.swift          what can be cleared, and the scan that measures it
src/Detail.swift        SwiftUI parts of the menu: tabs, summary, server and disk rows, cards
src/main.swift          app delegate, sampling tiers, the menu
build.sh                clang + swiftc -> .build/Vitals.app
tools/make-icon.swift   draws Vitals.icns
tools/sanity/           range check over every sampler
```

`tools/make-icon.swift` draws the icon at the ten sizes macOS wants. `Vitals.icns` is
committed, so a normal build does not regenerate it.
