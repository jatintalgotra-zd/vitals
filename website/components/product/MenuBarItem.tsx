import type { CSSProperties } from "react";
import { Icon } from "./icons";
import { defaultMetrics, metricIcon, metricTitle, rateText, type Metric } from "./metrics";
import css from "./MenuBarItem.module.css";

export type MenuBarItemProps = {
  /** Whole-machine CPU, 0-100, oldest first. The app keeps 60 samples. */
  cpuHistory: number[];
  /** °C */
  temp: number;
  /** % */
  mem: number;
  /** Download, bytes per second */
  net?: number;
  watts?: number;
  /** % */
  gpu?: number;
  metrics?: Metric[];
  /** Pixels per point. Leave it out to take the CSS variable --vitals-unit, or 1px. */
  scale?: number;
};

// The width the app keeps for each value, so the item does not move as values change.
const slot: Record<Metric, number> = { cpu: 0, temp: 22, ram: 29, net: 62, watts: 52, gpu: 29 };

function Sparkline({ history }: { history: number[] }) {
  const x0 = 1.5, x1 = 32.5, y0 = 11.5, h = 10;
  const step = (x1 - x0) / Math.max(history.length - 1, 1);
  const line = history
    .map((v, i) => `L${(x0 + step * i).toFixed(2)} ${(y0 - (h * Math.min(Math.max(v, 0), 100)) / 100).toFixed(2)}`)
    .join("");
  return (
    <svg className={css.graph} viewBox="0 0 34 13" aria-hidden="true">
      <rect x="0" y="0" width="34" height="13" rx="2" fill="none" stroke="currentColor" strokeOpacity="0.35" />
      {history.length > 1 && <path d={`M${x0} ${y0}${line}L${x1} ${y0}Z`} fill="currentColor" fillOpacity="0.8" />}
    </svg>
  );
}

/** The Vitals menu bar item, drawn as the app draws it. Takes the colour of its parent. */
export function MenuBarItem({ cpuHistory, temp, mem, net = 0, watts = 0, gpu = 0, metrics = defaultMetrics, scale }: MenuBarItemProps) {
  const text: Record<Metric, string> = {
    cpu: "",
    temp: temp > 0 ? `${Math.round(temp)}°` : "—",
    ram: `${Math.round(mem)}%`,
    net: rateText(net),
    watts: `${watts.toFixed(1)} W`,
    gpu: `${Math.round(gpu)}%`,
  };
  const cpu = Math.round(cpuHistory[cpuHistory.length - 1] ?? 0);
  const spoken = metrics.map((m) => `${metricTitle[m]} ${m === "cpu" ? `${cpu}%` : text[m]}`).join(", ");
  return (
    <span
      className={css.item}
      role="img"
      aria-label={spoken}
      style={{ "--u": scale ? `${scale}px` : "var(--vitals-unit, 1px)" } as CSSProperties}
    >
      {metrics.map((m) => (
        <span key={m} className={css.metric}>
          <Icon name={metricIcon[m]} size="calc(var(--u) * 11)" medium />
          {m === "cpu" ? (
            <Sparkline history={cpuHistory} />
          ) : (
            <span className={css.value} style={{ minWidth: `calc(var(--u) * ${slot[m]})` }}>{text[m]}</span>
          )}
        </span>
      ))}
    </span>
  );
}
