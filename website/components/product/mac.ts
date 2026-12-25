import type { Metric } from "./metrics";
import { defaultMetrics, toggled } from "./metrics";

// A small simulated Mac: 10 cores, 16 GB. The arithmetic follows the app: a process is a
// percentage of one core, the CPU row is a percentage of the whole machine.

export const CORES = 10;
export const TOTAL_GB = 16;
const HISTORY = 60;

export type AppIcon = "exec" | "docker" | "browser" | "editor" | "chat" | "terminal" | "design" | "notes" | "music" | "video" | "mail";

export type App = {
  id: string;
  name: string;
  detail: string;
  icon: AppIcon;
  processes: number;
  memory: number; // MB
  load: number;   // % of one core it settles at
  cpu: number;    // % of one core now
  /** Where memory and processes are heading while it runs away. */
  goal?: { memory: number; processes: number };
};

export type Server = { id: string; name: string; detail: string; ports: number[]; group: string };
export type ServerGroup = { key: string; title: string; subtitle: string; kind: "worktree" | "folder" | "docker" };
export type Tab = "system" | "servers";

export type Mac = {
  tick: number;
  apps: App[];
  history: number[];
  temp: number;
  net: { down: number; up: number };
  watts: number;
  gpu: number;
  fan: number;
  metrics: Metric[];
  tab: Tab;
  sortByCPU: boolean;
  /** App ids in row order. Kept still while the pointer is on the list. */
  order: string[];
  frozen: boolean;
  /** What is really running, and what the last scan found. */
  servers: Server[];
  scanned: Server[];
  stopping: string[];
  /** The menu: open or not, its open submenu, and the server groups left open. */
  open: boolean;
  sub: string | null;
  expanded: string[];
  openAtLogin: boolean;
  /** False after Quit Vitals. */
  running: boolean;
};

export const serverGroups: ServerGroup[] = [
  // Projects by name, then Docker, as the app sorts them.
  { key: "docs", title: "docs", subtitle: "~/code/docs", kind: "folder" },
  { key: "storefront", title: "storefront", subtitle: "~/code/storefront", kind: "folder" },
  { key: "worktree", title: "storefront", subtitle: "checkout-redesign", kind: "worktree" },
  { key: "docker", title: "Docker", subtitle: "containers", kind: "docker" },
];

export const servers: Server[] = [
  { id: "docs", name: "astro dev", detail: "", ports: [4321], group: "docs" },
  { id: "web", name: "next dev", detail: "", ports: [3001], group: "storefront" },
  { id: "api", name: "api", detail: "", ports: [8080], group: "storefront" },
  { id: "next", name: "next dev", detail: "", ports: [3000], group: "worktree" },
  { id: "old-api", name: "api", detail: "", ports: [8081], group: "worktree" },
  { id: "postgres", name: "postgres", detail: "", ports: [5432], group: "docker" },
  { id: "redis", name: "redis", detail: "", ports: [6379], group: "docker" },
];

const app = (id: string, name: string, icon: AppIcon, processes: number, memory: number, load: number, detail = ""): App =>
  ({ id, name, detail, icon, processes, memory, load, cpu: load });

/** A Mac set up for writing software. */
const devApps: App[] = [
  app("docker", "Docker", "docker", 12, 3277, 48),
  app("chrome", "Google Chrome", "browser", 41, 2970, 31),
  app("code", "Code", "editor", 18, 1434, 12),
  app("slack", "Slack", "chat", 7, 612, 4),
  app("terminal", "Terminal", "terminal", 3, 148, 3),
  app("figma", "Figma", "design", 9, 893, 2),
  app("notes", "Notes", "notes", 2, 121, 0),
];

/** Anyone's Mac. */
const everydayApps: App[] = [
  app("figma", "Figma", "design", 9, 2150, 48),
  app("chrome", "Google Chrome", "browser", 22, 2280, 31),
  app("spotify", "Spotify", "music", 6, 498, 9),
  app("zoom", "Zoom", "video", 4, 702, 6),
  app("slack", "Slack", "chat", 7, 812, 4),
  app("mail", "Mail", "mail", 3, 388, 2),
  app("notes", "Notes", "notes", 2, 121, 0),
];

/** Commands left running. They have no window and no Dock icon, so only a monitor shows them. */
export const culprits: App[] = [
  { ...app("node", "node", "exec", 1, 300, 612, "build.mjs"), cpu: 0, goal: { memory: 3174, processes: 14 } },
  { ...app("ffmpeg", "ffmpeg", "exec", 1, 300, 780, "-i talk.mov talk.mp4"), cpu: 0, goal: { memory: 1434, processes: 1 } },
  { ...app("python", "python3", "exec", 1, 300, 540, "train.py"), cpu: 0, goal: { memory: 4300, processes: 9 } },
];

/** macOS itself and everything too small to list. */
const SYSTEM_MB = 2100;
const SYSTEM_CPU = 38;

/** Repeatable wobble, so the page renders the same on the server and in the browser. */
const wobble = (n: number, seed: number) =>
  (Math.sin(n * 1.31 + seed) + Math.sin(n * 0.47 + seed * 2.3) + Math.sin(n * 2.83 + seed * 0.7)) / 3;

export const cpuOf = (m: Mac) => m.history[m.history.length - 1] ?? 0;
export const usedGB = (m: Mac) => (m.apps.reduce((sum, a) => sum + a.memory, 0) + SYSTEM_MB) / 1024;
export const memPct = (m: Mac) => (usedGB(m) / TOTAL_GB) * 100;

export type Severity = "warning" | "critical" | undefined;
/** The app takes this from macOS. Here it follows the temperature. */
export const heatOf = (m: Mac): Severity => (m.temp >= 87 ? "critical" : m.temp >= 77 ? "warning" : undefined);

function sorted(list: App[], byCPU: boolean): string[] {
  return [...list]
    .sort((a, b) => (byCPU ? b.cpu - a.cpu || b.memory - a.memory : b.memory - a.memory))
    .slice(0, 7)
    .map((a) => a.id);
}

function machineCPU(list: App[], tick: number): number {
  const busy = list.reduce((sum, a) => sum + a.cpu, 0) + SYSTEM_CPU + 14 * wobble(tick, 5);
  return Math.min(100, Math.max(1, busy / CORES));
}

const restTemp = (cpu: number) => 47 + cpu * 0.58;

export function startMac(tab: Tab, sortByCPU = true): Mac {
  const apps = tab === "system" ? everydayApps : devApps;
  const history = Array.from({ length: HISTORY }, (_, i) => machineCPU(apps, i - HISTORY) + 2.5 * wobble(i, 9));
  return {
    tick: 0, apps, history, temp: 55, net: { down: 212_000, up: 38_000 }, watts: 9.4, gpu: 6, fan: 0,
    metrics: defaultMetrics, tab, sortByCPU, order: sorted(apps, sortByCPU), frozen: false,
    servers, scanned: servers, stopping: [], open: false, sub: null, expanded: [], openAtLogin: false, running: true,
  };
}

export type Action =
  | { type: "tick" }
  | { type: "launch"; app: App }
  | { type: "quit"; id: string }
  | { type: "tab"; tab: Tab }
  | { type: "sort"; byCPU: boolean }
  | { type: "freeze"; on: boolean }
  | { type: "metric"; metric: Metric }
  | { type: "scan" }
  | { type: "stop"; ids: string[] }
  | { type: "stopped"; ids: string[] }
  | { type: "open" }
  | { type: "close" }
  | { type: "sub"; id: string | null }
  | { type: "expand"; key: string }
  | { type: "login" }
  | { type: "quitVitals" }
  | { type: "reset"; mac: Mac };

export function reduce(m: Mac, a: Action): Mac {
  switch (a.type) {
    case "tick": {
      const tick = m.tick + 1;
      const list = m.apps.map((x, i) => {
        const goal = x.load * (1 + 0.07 * wobble(tick, i + 1)) + (x.load < 60 ? 1.6 * wobble(tick, i + 11) : 0);
        const cpu = Math.max(0, x.cpu + (goal - x.cpu) * 0.55);
        if (!x.goal) return { ...x, cpu };
        const toward = (now: number, end: number) => Math.round(now + (end - now) * 0.4);
        const near = Math.abs(x.goal.memory - x.memory) < 80;
        return near ? { ...x, cpu, ...x.goal } : { ...x, cpu, memory: toward(x.memory, x.goal.memory), processes: toward(x.processes, x.goal.processes) };
      });
      const cpu = machineCPU(list, tick);
      // Heat follows load: quick to rise, slower to leave.
      const temp = m.temp + (restTemp(cpu) - m.temp) * (restTemp(cpu) > m.temp ? 0.2 : 0.11);
      const fanGoal = temp > 72 ? 1400 + (temp - 72) * 95 : 0;
      const fan = m.fan + (fanGoal - m.fan) * 0.25;
      return {
        ...m, tick, apps: list, temp,
        history: [...m.history.slice(1 - HISTORY), cpu],
        order: m.frozen ? m.order : sorted(list, m.sortByCPU),
        fan: fan < 700 && fanGoal === 0 ? 0 : fan,
        watts: 4.6 + cpu * 0.38 + 0.6 * wobble(tick, 3),
        gpu: Math.max(1, 6 + 4 * wobble(tick, 7)),
        net: { down: 240_000 + 190_000 * wobble(tick, 2), up: 41_000 + 26_000 * wobble(tick, 4) },
      };
    }
    case "launch":
      return { ...m, apps: [...m.apps.filter((x) => x.id !== a.app.id), a.app] };
    case "quit": {
      const list = m.apps.filter((x) => x.id !== a.id);
      const left = a.id === "docker" ? m.servers.filter((s) => s.group !== "docker") : m.servers;
      return { ...m, apps: list, servers: left, frozen: false, order: sorted(list, m.sortByCPU) };
    }
    case "tab":
      return { ...m, tab: a.tab, sub: null, frozen: false, scanned: a.tab === "servers" ? m.servers : m.scanned };
    case "sort":
      return { ...m, sortByCPU: a.byCPU, sub: null, frozen: false, order: sorted(m.apps, a.byCPU) };
    case "freeze":
      return m.frozen === a.on ? m : { ...m, frozen: a.on };
    case "metric":
      return { ...m, metrics: toggled(m.metrics, a.metric) };
    case "scan":
      return { ...m, scanned: m.servers, frozen: false, order: sorted(m.apps, m.sortByCPU) };
    case "stop":
      return { ...m, stopping: [...m.stopping, ...a.ids] };
    case "stopped": {
      const left = m.servers.filter((s) => !a.ids.includes(s.id));
      return { ...m, servers: left, scanned: left, stopping: m.stopping.filter((id) => !a.ids.includes(id)) };
    }
    case "open":
      return { ...m, open: true, sub: null, frozen: false, scanned: m.servers, order: sorted(m.apps, m.sortByCPU) };
    case "close":
      return m.open ? { ...m, open: false, sub: null, frozen: false } : m;
    case "sub":
      return m.sub === a.id ? m : { ...m, sub: a.id };
    case "expand":
      return { ...m, expanded: m.expanded.includes(a.key) ? m.expanded.filter((k) => k !== a.key) : [...m.expanded, a.key] };
    case "login":
      return { ...m, openAtLogin: !m.openAtLogin };
    case "quitVitals":
      return { ...m, running: false, open: false, sub: null, frozen: false };
    case "reset":
      return a.mac;
  }
}
