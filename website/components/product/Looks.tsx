"use client";

import { useEffect, useReducer, useRef, useState, type CSSProperties } from "react";
import { reduce, startMac } from "./mac";
import { useSeen } from "./useSeen";
import { useTicker } from "./useTicker";
import { VitalsMenu } from "./VitalsMenu";
import css from "./Looks.module.css";

const nothing = () => {};

/** A Mac that did some work over the last two minutes, so the graph has something to show. */
function worked() {
  const mac = startMac("system");
  const bump = (i: number, at: number, wide: number, high: number) => high * Math.exp(-(((i - at) / wide) ** 4));
  return { ...mac, sub: "details", history: mac.history.map((v, i) => v + bump(i, 15, 7, 38) + bump(i, 36, 9, 62) + (i > 28 && i < 44 ? 4 * Math.sin(i * 1.7) : 0)) };
}

/** The whole panel, light on one side of a divider and dark on the other. */
export function Looks() {
  const el = useRef<HTMLElement>(null);
  const [mac, dispatch] = useReducer(reduce, undefined, worked);
  const [cut, setCut] = useState(72);       // % of the way across
  const seen = useSeen(el, 0.5);
  const held = useRef(false);
  useTicker(el, () => dispatch({ type: "tick" }), 1000);

  // Rests on the middle of the panel, wherever the layout puts it; sweeps once on the way there.
  useEffect(() => {
    if (!seen || !el.current) return;
    const box = el.current.getBoundingClientRect(), panel = el.current.querySelector("[data-panel]")!.getBoundingClientRect();
    const rest = (100 * (panel.left + panel.width / 2 - box.left - 28)) / (box.width - 56);
    if (matchMedia("(prefers-reduced-motion: reduce)").matches) { setCut(rest); return; }
    const began = performance.now(), from = 100, low = Math.max(0, (100 * (panel.left - 330 - box.left)) / box.width);
    const ease = (t: number) => t * t * (3 - 2 * t);
    let raf = requestAnimationFrame(function move(now) {
      if (held.current) return;
      const t = (now - began) / 2600;
      setCut(t < 0.55 ? from + (low - from) * ease(t / 0.55) : low + (rest - low) * ease(Math.min(1, (t - 0.55) / 0.45)));
      if (t < 1) raf = requestAnimationFrame(move);
    });
    return () => cancelAnimationFrame(raf);
  }, [seen]);

  const side = (light: boolean) => (
    <div className={light ? css.day : css.night} aria-hidden={!light || undefined}>
      <div className={css.inner}>
        <div className={css.words}>
          <h2>Looks like part of macOS, light or dark.</h2>
          <p>More Details has the rest: GPU, fan, swap, network, power and free disk space.</p>
        </div>
        <div className={css.stage} inert>
          <div className={css.panel} data-panel>
            <VitalsMenu mac={mac} dispatch={nothing} onForceQuit={nothing} onKill={nothing} onActivityMonitor={nothing} onClose={nothing} takeFocus={false} light={light} />
          </div>
        </div>
      </div>
    </div>
  );
  return (
    <section id="looks" ref={el} className={css.looks} style={{ "--cut": cut / 100 } as CSSProperties}>
      {side(true)}
      {side(false)}
      <span className={css.edge} aria-hidden="true">
        <span><svg width="22" height="14" viewBox="0 0 22 14" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round"><path d="M7 1.5 1.5 7 7 12.5M15 1.5 20.5 7 15 12.5" /></svg></span>
      </span>
      <input type="range" min={0} max={100} step="any" value={cut} aria-label="Divider between the light and the dark appearance"
        aria-valuetext={`${Math.round(cut)}% light`}
        onKeyDown={(e) => {
          // step="any" leaves the arrow keys to the browser, and they disagree about how far to go.
          const by = { ArrowLeft: -5, ArrowDown: -5, ArrowRight: 5, ArrowUp: 5 }[e.key];
          if (!by) return;
          e.preventDefault();
          held.current = true;
          setCut(Math.min(100, Math.max(0, cut + by)));
        }}
        onChange={(e) => { held.current = true; setCut(Number(e.target.value)); }} />
    </section>
  );
}
