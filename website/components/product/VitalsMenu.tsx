import { useEffect, useId, useRef, type Dispatch, type KeyboardEvent, type PointerEvent, type ReactNode } from "react";
import { AppTile } from "./AppTile";
import { Icon, type IconName } from "./icons";
import { heatOf, type Severity, cpuOf, CORES, memPct, serverGroups, TOTAL_GB, usedGB, type Action, type App, type Mac, type Server, type ServerGroup } from "./mac";
import { allMetrics, canToggle, maxShown, memoryText, metricTitle, rateText } from "./metrics";
import css from "./VitalsMenu.module.css";

type Props = {
  mac: Mac;
  dispatch: Dispatch<Action>;
  onForceQuit: (app: App) => void;
  onKill: (servers: Server[]) => void;
  onActivityMonitor: () => void;
  /** Close the menu and give the focus back to the menu bar item. */
  onClose: () => void;
  /** True when it was opened from the keyboard, so the focus moves into it. */
  takeFocus: boolean;
  /** Drawn as in macOS's light appearance. */
  light?: boolean;
};

const cls = (...names: (string | false | undefined)[]) => names.filter(Boolean).join(" ");

/** The menu of the app. Sizes, wording and order come from Detail.swift and main.swift. */
export function VitalsMenu({ mac, dispatch, onForceQuit, onKill, onActivityMonitor, onClose, takeFocus, light = false }: Props) {
  const root = useRef<HTMLDivElement>(null);
  const hoverTimer = useRef<ReturnType<typeof setTimeout>>(undefined);
  const focusSub = useRef(false);
  const pointer = useRef({ x: -1, y: -1 });

  useEffect(() => {
    if (takeFocus) root.current?.querySelector<HTMLElement>("button")?.focus({ preventScroll: true });
    return () => clearTimeout(hoverTimer.current);
  }, [takeFocus]);

  useEffect(() => {
    if (!mac.sub || !focusSub.current) return;
    focusSub.current = false;
    root.current?.querySelector<HTMLElement>("[data-sub] button:not(:disabled)")?.focus({ preventScroll: true });
  }, [mac.sub]);

  /** Submenus open on hover, as in macOS. A short wait lets the pointer cross other rows. */
  const hover = (id: string | null) => (e: PointerEvent) => {
    if (e.pointerType !== "mouse") return;
    // A row that slides under a still pointer, after a Force Quit, was not pointed at.
    if (e.clientX === pointer.current.x && e.clientY === pointer.current.y) return;
    clearTimeout(hoverTimer.current);
    if (id === mac.sub) return;
    hoverTimer.current = setTimeout(() => dispatch({ type: "sub", id }), mac.sub ? 260 : 90);
  };
  const stay = () => clearTimeout(hoverTimer.current);

  const openSub = (id: string, byKeyboard: boolean) => {
    clearTimeout(hoverTimer.current);
    focusSub.current = byKeyboard;
    if (byKeyboard && mac.sub === id) {
      focusSub.current = false;
      root.current?.querySelector<HTMLElement>("[data-sub] button:not(:disabled)")?.focus({ preventScroll: true });
    }
    dispatch({ type: "sub", id });
  };

  const onKeyDown = (e: KeyboardEvent) => {
    const from = e.target as HTMLElement;
    const inSub = from.closest<HTMLElement>("[data-sub]");
    if (e.key === "Escape" || (e.key === "ArrowLeft" && inSub)) {
      e.preventDefault();
      e.stopPropagation();
      if (!mac.sub) return onClose();
      const row = root.current?.querySelector<HTMLElement>(`[data-opens="${mac.sub}"]`);
      dispatch({ type: "sub", id: null });
      row?.focus({ preventScroll: true });
      return;
    }
    if (e.key === "ArrowRight" && from.dataset.opens) {
      e.preventDefault();
      return openSub(from.dataset.opens, true);
    }
    if (e.key !== "ArrowDown" && e.key !== "ArrowUp") return;
    e.preventDefault();
    const scope = inSub ?? root.current;
    const all = [...(scope?.querySelectorAll<HTMLElement>("button:not(:disabled)") ?? [])].filter((b) => inSub || !b.closest("[data-sub]"));
    const i = all.indexOf(from);
    all[(i + (e.key === "ArrowDown" ? 1 : -1) + all.length) % all.length]?.focus({ preventScroll: true });
  };

  const sub = (id: string, content: ReactNode, className?: string) =>
    mac.sub === id && (
      <div className={cls(css.sub, className)} data-sub onPointerEnter={stay}>{content}</div>
    );

  /** A native menu item with a submenu. */
  const parent = (id: string, label: string, content: ReactNode, className?: string) => (
    <div className={css.slot}>
      <button type="button" className={cls(css.row, mac.sub === id && css.lit)} data-opens={id} aria-expanded={mac.sub === id}
        onPointerEnter={hover(id)} onClick={(e) => openSub(id, e.detail === 0)}>
        <span>{label}</span>
        <span className={css.arrow}><Icon name="right" size="8px" /></span>
      </button>
      {sub(id, content, className)}
    </div>
  );

  const onSystem = mac.tab === "system";
  return (
    <div ref={root} className={cls(css.menu, light && css.light)} role="group" aria-label="Vitals menu" onKeyDown={onKeyDown}
      onPointerMoveCapture={(e) => { pointer.current = { x: e.clientX, y: e.clientY }; }}>
      <Tabs mac={mac} dispatch={dispatch} />
      {onSystem ? (
        <>
          <Summary mac={mac} />
          {parent("details", "More Details", <Details mac={mac} />, css.details)}
          <hr className={css.line} />
          <div className={css.appsHeader}>
            <span>Top Apps</span>
            <Capsule small label="Sort by" value={mac.sortByCPU} onChange={(byCPU) => dispatch({ type: "sort", byCPU })}
              items={[{ title: "CPU", value: true }, { title: "Memory", value: false }]} />
          </div>
          <div onPointerEnter={() => dispatch({ type: "freeze", on: true })} onPointerLeave={() => dispatch({ type: "freeze", on: false })}>
            {mac.order.map((id) => {
              const app = mac.apps.find((x) => x.id === id);
              if (!app) return null;
              return (
                <div key={id} className={css.slot}>
                  <button type="button" className={cls(css.row, css.app, mac.sub === id && css.lit)} data-opens={id} aria-expanded={mac.sub === id}
                    onPointerEnter={hover(id)} onClick={(e) => openSub(id, e.detail === 0)}>
                    <AppRow app={app} byCPU={mac.sortByCPU} />
                  </button>
                  {sub(id, <ForceQuitCard app={app} onForceQuit={() => onForceQuit(app)} />, css.card)}
                </div>
              );
            })}
          </div>
        </>
      ) : (
        <Servers mac={mac} dispatch={dispatch} onKill={(list) => {
          onKill(list);
          // The button is about to go away; keep the focus inside the menu.
          root.current?.querySelector<HTMLElement>("[data-rescan]")?.focus({ preventScroll: true });
        }} />
      )}
      <hr className={css.line} />
      <button type="button" className={css.row} onPointerEnter={hover(null)} onClick={onActivityMonitor}>Open Activity Monitor</button>
      {parent("settings", "Settings", <Settings mac={mac} dispatch={dispatch} onClose={onClose} />, css.settings)}
      <hr className={css.line} />
      <button type="button" className={css.row} onPointerEnter={hover(null)} onClick={() => dispatch({ type: "quitVitals" })}>Quit Vitals</button>
    </div>
  );
}

/** What a Top Apps row shows. */
function AppRow({ app, byCPU }: { app: App; byCPU: boolean }) {
  return (
    <>
      <AppTile icon={app.icon} />
      <span className={css.name}>{app.name}{app.detail && <span className={css.dim}> {app.detail}</span>}</span>
      <span className={css.value} data-alert={byCPU && app.cpu >= HOG ? "critical" : undefined}>{byCPU ? `${Math.round(app.cpu)}%` : memoryText(app.memory)}</span>
      <span className={css.arrow}><Icon name="right" size="8px" /></span>
    </>
  );
}

/** A close-up of the System tab as a picture: the CPU graph and Top Apps, heaviest first. */
export function MenuCloseUp({ history, apps }: { history: number[]; apps: App[] }) {
  return (
    <div className={css.menu}>
      <div className={css.summary}><CpuGraph cpu={history[history.length - 1]} history={history} /></div>
      <hr className={css.line} />
      <div className={css.appsHeader}>
        <span>Top Apps</span>
        <span className={cls(css.capsule, css.small)}><button type="button" tabIndex={-1} aria-pressed>CPU</button><button type="button" tabIndex={-1}>Memory</button></span>
      </div>
      {apps.map((app) => <div key={app.id} data-row={app.id} className={cls(css.row, css.app)}><AppRow app={app} byCPU /></div>)}
    </div>
  );
}

// MARK: the capsule switch

function Capsule<V extends string | boolean>({ items, value, onChange, small = false, label }: {
  items: { title: string; value: V; dot?: Severity }[]; value: V; onChange: (v: V) => void; small?: boolean; label: string;
}) {
  return (
    <span className={cls(css.capsule, small && css.small)} role="group" aria-label={label}>
      {items.map((item) => (
        <button key={item.title} type="button" data-tab={item.value} aria-pressed={item.value === value} onClick={() => onChange(item.value)}>{item.title}{item.dot && <i className={css.dot} data-alert={item.dot} />}</button>
      ))}
    </span>
  );
}

function Tabs({ mac, dispatch }: { mac: Mac; dispatch: Dispatch<Action> }) {
  const onSystem = mac.tab === "system", heat = heatOf(mac);
  return (
    <div className={css.tabs}>
      <Capsule label="Tabs" value={mac.tab} onChange={(tab) => dispatch({ type: "tab", tab })}
        items={[{ title: "System", value: "system", dot: onSystem ? undefined : heat }, { title: "Local Servers", value: "servers" }]} />
      <div className={css.title}>
        <strong>{onSystem ? "Vitals" : "Local Servers"}</strong>
        {onSystem ? (heat ? (
          <span className={css.status} data-alert={heat}>
            <svg viewBox="0 0 12 11" aria-hidden="true"><path d="M5.1.9a1 1 0 0 1 1.8 0l4.6 8.3a1 1 0 0 1-.9 1.5H1.4a1 1 0 0 1-.9-1.5Z" fill="currentColor" /><path d="M6 3.6v3.2M6 8.4v.3" stroke="var(--panel)" strokeWidth="1.2" strokeLinecap="round" /></svg>
            {heat === "critical" ? "Mac is very hot, slowing down" : "Mac is hot, slowing down"}
          </span>
        ) : <span>Normal</span>) : (
          <>
            {mac.scanned.length > 0 && <span>{mac.scanned.length} running</span>}
            <button type="button" className={css.rescan} data-rescan aria-label="Scan again" onClick={() => dispatch({ type: "scan" })}>
              <Icon name="refresh" size="12px" medium />
            </button>
          </>
        )}
      </div>
    </div>
  );
}

// MARK: the System tab

/** From this share of the machine on, the CPU is shown in red. */
const BUSY = 60;
/** And a single row from this many percent of one core. */
const HOG = 300;

function CpuGraph({ cpu, history: h }: { cpu: number; history: number[] }) {
  const avg = Math.round(h.reduce((a, b) => a + b, 0) / h.length);
  const hot = useId();
  const points = h.map((v, i) => `${((i * 306) / (h.length - 1)).toFixed(1)} ${(38 - (38 * v) / 100).toFixed(1)}`).join("L");
  return (
    <>
      <Reading icon="cpu" label="CPU" value={`${Math.round(cpu)}%`} alert={cpu >= BUSY ? "critical" : undefined} />
      <svg className={css.trend} viewBox="0 0 306 38" preserveAspectRatio="none" aria-hidden="true">
        {/* White while there is room to spare, red where most of the machine was in use. */}
        <linearGradient id={hot} gradientUnits="userSpaceOnUse" x1="0" x2="0" y1="38" y2="0">
          <stop offset="0.42" stopColor="currentColor" /><stop offset={BUSY / 100} stopColor="var(--red)" />
        </linearGradient>
        <path d="M0 19H306" stroke="currentColor" strokeOpacity="0.12" strokeDasharray="2 3" vectorEffect="non-scaling-stroke" />
        <path d="M0 37.5H306" stroke="currentColor" strokeOpacity="0.2" vectorEffect="non-scaling-stroke" />
        <path d={`M0 38L${points}L306 38Z`} fill={`url(#${hot})`} fillOpacity="0.3" />
        <path d={`M${points}`} fill="none" stroke={`url(#${hot})`} strokeOpacity="0.9" strokeWidth="1.3" vectorEffect="non-scaling-stroke" />
      </svg>
      <div className={css.trendText}>
        <span>Last 2 min</span>
        <span>Average {avg}% · Peak {Math.round(Math.max(...h))}%</span>
      </div>
    </>
  );
}

function Summary({ mac }: { mac: Mac }) {
  const heat = heatOf(mac);
  return (
    <div className={css.summary}>
      <CpuGraph cpu={cpuOf(mac)} history={mac.history} />
      <Reading icon="temp" label={heat ? "Temperature · Hot" : "Temperature"} value={`${Math.round(mac.temp)}°`} alert={heat} />
      <Reading icon="ram" label="Memory" note={`${usedGB(mac).toFixed(1)} of ${TOTAL_GB} GB`} value={`${Math.round(memPct(mac))}%`} />
    </div>
  );
}

function Reading({ icon, label, note, value, alert }: { icon: IconName; label: string; note?: string; value: string; alert?: Severity }) {
  return (
    <div className={css.reading} data-alert={alert}>
      <span className={css.symbol}><Icon name={icon} size="12px" /></span>
      <span>{label}</span>
      {note && <span className={css.dim}>{note}</span>}
      <span className={css.value}>{value}</span>
    </div>
  );
}

function ForceQuitCard({ app, onForceQuit }: { app: App; onForceQuit: () => void }) {
  return (
    <>
      <p className={css.cardName}><strong>{app.name}</strong>{app.detail && <span className={css.dim}> {app.detail}</span>}</p>
      <p className={css.facts}>{app.processes} processes · {memoryText(app.memory)} · {Math.round(app.cpu)}% CPU</p>
      <button type="button" data-force className={css.forceQuit} onClick={onForceQuit}>Force Quit</button>
    </>
  );
}

function Details({ mac }: { mac: Mac }) {
  const rows: [string, string][] = [
    ["GPU", `${Math.round(mac.gpu)}%`],
    ["Fan", mac.fan > 0 ? `${Math.round(mac.fan).toLocaleString("en-US")} rpm` : "Off"],
    ["Swap Used", "0.4 GB"],
    ["Network", `↓ ${rateText(mac.net.down)}   ↑ ${rateText(mac.net.up)}`],
    ["Power", `${mac.watts.toFixed(1)} W`],
    ["Disk Free", "212 GB"],
  ];
  return (
    <>
      {rows.map(([k, v]) => <div key={k} className={css.fact}><span>{k}</span><span>{v}</span></div>)}
      <hr className={css.line} />
      <div className={cls(css.fact, css.dim)}>Apple M4 · {CORES} cores · {TOTAL_GB} GB</div>
    </>
  );
}

function Settings({ mac, dispatch, onClose }: { mac: Mac; dispatch: Dispatch<Action>; onClose: () => void }) {
  return (
    <>
      <div className={css.sectionHeader}>Show in Menu Bar (up to {maxShown})</div>
      {allMetrics.map((m) => {
        const on = mac.metrics.includes(m);
        return (
          <button key={m} type="button" role="checkbox" aria-checked={on} className={cls(css.row, css.choice)}
            disabled={!canToggle(mac.metrics, m)} onClick={() => dispatch({ type: "metric", metric: m })}>
            <span className={css.tick}>{on && <Icon name="check" size="10px" medium />}</span>{metricTitle[m]}
          </button>
        );
      })}
      <hr className={css.line} />
      <button type="button" role="checkbox" aria-checked={mac.openAtLogin} className={cls(css.row, css.choice)}
        onClick={() => { dispatch({ type: "login" }); onClose(); }}>
        <span className={css.tick}>{mac.openAtLogin && <Icon name="check" size="10px" medium />}</span>Open at Login
      </button>
    </>
  );
}

// MARK: the Local Servers tab

const groupIcon: Record<ServerGroup["kind"], IconName> = { worktree: "branch", folder: "folder", docker: "box" };

function Servers({ mac, dispatch, onKill }: { mac: Mac; dispatch: Dispatch<Action>; onKill: (list: Server[]) => void }) {
  if (mac.scanned.length === 0) {
    return (
      <div className={css.empty}>
        <Icon name="folder" size="20px" />
        <p>No local servers running</p>
        <p className={css.facts}>Servers your projects start on a port show up here.</p>
      </div>
    );
  }
  return (
    <div className={css.servers}>
      {serverGroups.map((group) => {
        const list = mac.scanned.filter((s) => s.group === group.key).sort((a, b) => a.ports[0] - b.ports[0]);
        if (list.length === 0) return null;
        const open = mac.expanded.includes(group.key);
        const label = `${group.title} ${group.subtitle}`;
        return (
          <div key={group.key}>
            <div className={cls(css.group, open && css.groupOpen)}>
              <button type="button" className={css.groupToggle} data-group={group.key} aria-expanded={open} onClick={() => dispatch({ type: "expand", key: group.key })}>
                <span className={css.chevron}><Icon name={open ? "down" : "right"} size="9px" /></span>
                <span className={css.symbol}><Icon name={groupIcon[group.kind]} size="12px" /></span>
                <strong>{group.title}</strong>
                <span className={css.path}>{group.subtitle}</span>
                <span className={css.count}>{list.length}</span>
              </button>
              {open && <button type="button" className={css.killAll} aria-label={`Kill all in ${label}`} onClick={() => onKill(list)}>Kill all</button>}
            </div>
            {open && list.map((s) => {
              const stopping = mac.stopping.includes(s.id);
              return (
                <div key={s.id} data-server={s.id} className={cls(css.server, stopping && css.stopping)}>
                  <span className={css.name}>{s.name}{s.detail && <span className={css.path}>{"  "}{s.detail}</span>}</span>
                  <span className={css.ports}>{s.ports.map((p) => <span key={p}>{p}</span>)}</span>
                  {stopping ? <span className={css.killSlot}><span className={css.spinner} role="img" aria-label="Stopping" /></span> : (
                    <button type="button" className={css.killSlot} data-kill={s.id} aria-label={`Kill ${s.name} on port ${s.ports.join(" and ")}`} onClick={() => onKill([s])}>
                      <span className={css.cross}><Icon name="xmark" size="8px" /></span>
                      <span className={css.kill}>Kill</span>
                    </button>
                  )}
                </div>
              );
            })}
          </div>
        );
      })}
    </div>
  );
}
