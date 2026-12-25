"use client";

import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { culprits, startMac, type App } from "./mac";
import { MenuCloseUp } from "./VitalsMenu";
import { Replay } from "./Replay";
import { useSeen } from "./useSeen";
import css from "./TopApps.module.css";

const start = startMac("system");
const node = { ...culprits[0], memory: 3174, processes: 14 };

/** The stuck build's CPU, one refresh at a time: slow enough to see it pass each app. */
const climb = [0, 1, 3, 5, 7, 14, 25, 40, 90, 210, 380, 540, 612];
const LAST = climb.length - 1 + 14;

/** The Mac at one refresh. Everything else stays nearly still. */
function at(step: number): { apps: App[]; history: number[] } {
  const cpu = (n: number) => (n < 0 ? 0 : climb[Math.min(n, climb.length - 1)]);
  const wave = (n: number, seed: number) => Math.sin(n * 1.31 + seed) + Math.sin(n * 0.47 + seed * 2.3);
  const apps = [...start.apps, { ...node, cpu: cpu(step) }].map((a, i) => (a.id === "node" ? a : { ...a, cpu: Math.max(0, a.load * (1 + 0.03 * wave(step, i))) }));
  const past = Array.from({ length: step + 1 }, (_, n) => 14 + wave(n, 5) + cpu(n) / 10);
  return { apps: apps.sort((a, b) => b.cpu - a.cpu || b.memory - a.memory).slice(0, 7), history: [...start.history, ...past].slice(-60) };
}

/** A close-up of Top Apps while a stuck build, with no window to give it away, climbs to the top. */
export function TopApps() {
  const el = useRef<HTMLElement>(null);
  const menu = useRef<HTMLDivElement>(null);
  const tops = useRef(new Map<string, number>());
  const seen = useSeen(el, 0.55);
  const [step, setStep] = useState(LAST);      // the end of the story, until it can be played
  const [run, setRun] = useState(0);

  useEffect(() => {
    if (!seen || matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    let n = 0;
    setStep(0);
    const timer = setInterval(() => { setStep(++n); if (n >= LAST) clearInterval(timer); }, 420);
    return () => clearInterval(timer);
  }, [seen, run]);

  // A row that changed place slides there from where it was.
  const { apps, history } = at(step);
  useLayoutEffect(() => {
    const still = matchMedia("(prefers-reduced-motion: reduce)").matches;
    const next = new Map<string, number>();
    menu.current?.querySelectorAll<HTMLElement>("[data-row]").forEach((row) => {
      const id = row.dataset.row!, before = tops.current.get(id) ?? row.offsetTop + 24;
      next.set(id, row.offsetTop);
      if (!still && before !== row.offsetTop) {
        row.animate([{ transform: `translateY(${before - row.offsetTop}px)` }, { transform: "none" }], { duration: 360, easing: "cubic-bezier(0.3, 0, 0.1, 1)" });
      }
    });
    tops.current = next;
  }, [step]);

  const top = apps[0].id === "node";
  return (
    <section id="top-apps" ref={el} className={css.section} aria-labelledby="top-apps-title">
      <div className={css.inner}>
        <div className={css.words}>
          <h2 id="top-apps-title">Find what’s slowing your Mac down.</h2>
          <p>
            Top Apps puts whatever is using your Mac the most first. Not only apps: scripts, builds
            and servers too, even when they have no window.
          </p>
          <Replay onClick={() => { tops.current.clear(); setRun(run + 1); }} />
        </div>
        <div className={css.close} data-top={top || undefined} role="img" aria-label="Top Apps in Vitals. First is node build.mjs, a stuck build with no window, using 612% CPU.">
          <div ref={menu} className={css.scaled} inert><MenuCloseUp history={history} apps={apps} /></div>
          <span className={css.ring} />
          <span className={css.hang}><i /><span className={css.tag}>A stuck build, with no window</span></span>
        </div>
      </div>
    </section>
  );
}
