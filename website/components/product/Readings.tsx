"use client";

import { useReducer, useRef, useState, type CSSProperties } from "react";
import { Guide } from "./Guide";
import { Icon } from "./icons";
import { memPct, reduce, startMac } from "./mac";
import { MenuBarItem } from "./MenuBarItem";
import { allMetrics, maxShown, metricIcon, metricTitle, type Metric } from "./metrics";
import { useSeen } from "./useSeen";
import { useTicker } from "./useTicker";
import css from "./Readings.module.css";

/** Work that comes and goes, so the graph has the shapes it shows on a real Mac. */
const work = (n: number) => 46 * Math.max(0, Math.sin(n / 7)) ** 0.6 * (Math.sin(n / 23) > -0.3 ? 1 : 0.2) + 9 * Math.max(0, Math.sin(n / 2.1)) + 3 * Math.sin(n * 1.9);

/** What each reading answers at a glance. */
const answers: Record<Metric, string> = {
  cpu: "Is it busy, and for how long?",
  temp: "Is it getting hot?",
  ram: "Is memory filling up?",
  net: "Is that download moving?",
  watts: "How much power is it using?",
  gpu: "Are the graphics working hard?",
};

/** The menu bar item, enormous and empty. Six tags hang from it: pull one, and its reading lights up. */
export function Readings() {
  const el = useRef<HTMLElement>(null);
  const [mac, dispatch] = useReducer(reduce, undefined, () => startMac("system"));
  /** Oldest first. A fourth takes the place of the oldest, so no tag is ever a dead end. */
  const [picks, setPicks] = useState<Metric[]>([]);
  const seen = useSeen(el, 0.6);
  useTicker(el, () => dispatch({ type: "tick" }), 700);

  const pull = (m: Metric, tag: HTMLElement) => {
    setPicks((now) => (now.includes(m) ? now.filter((x) => x !== m) : [...now, m].slice(-maxShown)));
    if (matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    tag.animate([{ translate: "0 0" }, { translate: "0 22px", offset: 0.28 }, { translate: "0 -9px", offset: 0.6 }, { translate: "0 3px", offset: 0.82 }, { translate: "0 0" }], { duration: 520, easing: "ease-out" });
  };

  const history = mac.history.map((v, i) => Math.max(3, v * 0.7 + work(mac.tick + i)));
  const recent = history.slice(-12).reduce((a, b) => a + b, 0) / 12;
  const values = { cpuHistory: history, temp: 47 + recent * 0.58, mem: memPct(mac), net: 6_400_000 + mac.net.down * 9, watts: 4.6 + recent * 0.38, gpu: 14 + mac.gpu };
  const shown = allMetrics.filter((m) => picks.includes(m));     // the app's own order
  return (
    <section id="menu-bar" ref={el} className={css.readings} aria-labelledby="readings-title">
      <div className={css.head}>
        <h2 id="readings-title">See how your Mac is doing at a glance.</h2>
        <div className={css.side}>
          <p>Vitals keeps up to three live readings in your menu bar. You choose which ones.</p>
          <div className={css.real} data-on={picks.length > 0 || undefined} aria-hidden="true">
            <span>Real size</span><span className={css.pill}><MenuBarItem {...values} metrics={shown} scale={1} /></span>
          </div>
        </div>
      </div>

      <div className={css.band}>
        <div className={css.slots}>
          {Array.from({ length: maxShown }, (_, i) => <span key={i} className={css.slot} style={{ "--i": i } as CSSProperties} data-full={i < shown.length || undefined} />)}
          {shown.map((m, i) => (
            <span key={m} className={css.reading} style={{ "--i": i } as CSSProperties}>
              <span>
                <MenuBarItem {...values} metrics={[m]} />
                {m === "cpu" && <span className={css.ends}><span>2 min ago</span><span>now</span></span>}
              </span>
            </span>
          ))}
        </div>
      </div>

      <div className={css.cords} role="group" aria-label="Readings in the menu bar, up to three">
        {allMetrics.map((m, i) => (
          <button key={m} type="button" role="checkbox" aria-checked={picks.includes(m)} data-pick={m} className={css.cord} style={{ "--i": i } as CSSProperties}
            onClick={(e) => pull(m, e.currentTarget)}>
            <i />
            <span className={css.tag}>
              <Icon name={metricIcon[m]} size="21px" medium />
              <b>{metricTitle[m]}</b>
              <span>{answers[m]}</span>
            </span>
          </button>
        ))}
      </div>
      <p className={css.note}>Simulated values.</p>
      <p className={css.hidden} role="status">{shown.length > 0 && `In the menu bar: ${shown.map((m) => metricTitle[m]).join(", ")}`}</p>
      <Guide room={el} step={seen && picks.length === 0 ? { target: "[data-pick=cpu]", pull: true } : null} />
    </section>
  );
}
