"use client";

import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { Guide, type Step } from "@/components/product/Guide";
import { culprits, memPct, type App } from "@/components/product/mac";
import { MenuBarItem } from "@/components/product/MenuBarItem";
import { Replay } from "@/components/product/Replay";
import { useMac } from "@/components/product/useMac";
import { VitalsMenu } from "@/components/product/VitalsMenu";
import { useDismiss } from "@/components/product/useDismiss";
import { useTicker } from "@/components/product/useTicker";
import { REPO } from "@/components/page/links";
import { BAR, body, sagAt, step, type Beam, type Body, type Load } from "./rig";
import { REACH, TALL } from "./size";
import type { WeightScene } from "./scene";
import css from "./Hero.module.css";

const HOT = "culprit";

/** What hangs from the bar. The area of each weight's face is its CPU share. `edge` is the left side
 *  of the open menu, which the culprit hangs beside. */
function layout(w: number, h: number, edge: number | null, culprit: App): Load[] {
  const r = edge ? Math.min(w * 0.097, h * 0.162, 172) : Math.min(w * 0.21, 140);
  const size = (cpu: number) => r * Math.sqrt(Math.min(1, cpu / 612));
  const load = (id: string, name: string, cpu: number, x: number, drop: number): Load => ({ id, name, cpu, x, drop, r: size(cpu) });
  if (edge) {
    const hot = load(HOT, culprit.name, culprit.load, edge - size(culprit.load) * 1.1 - w * 0.022, h * 0.07);
    const small = [
      load("chrome", "Chrome", 31, w * 0.3, h * 0.08),
      load("figma", "Figma", 48, w * 0.385, h * 0.17),
      load("slack", "Slack", 4, w * 0.46, h * 0.1),
    ];
    return [...small.filter((l) => l.x + Math.max(l.r, 36) < hot.x - hot.r - 12), hot];
  }
  return [
    load("chrome", "Chrome", 31, w * 0.13, 74),
    load(HOT, culprit.name, culprit.load, w * 0.5, 30),
    load("figma", "Figma", 48, w * 0.885, 96),
  ];
}

/** "Fri 25 Dec 09:41", put together by hand because browsers join the parts differently. */
const clock = () => {
  const parts = new Intl.DateTimeFormat("en-GB", { weekday: "short", day: "numeric", month: "short", hour: "2-digit", minute: "2-digit", hour12: false }).formatToParts();
  const get = (type: string) => parts.find((p) => p.type === type)?.value ?? "";
  return `${get("weekday")} ${get("day")} ${get("month")} ${get("hour")}:${get("minute")}`;
};

export function Hero() {
  const hero = useRef<HTMLElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const strip = useRef<SVGPathElement>(null);
  const items = useRef<HTMLDivElement>(null);
  const tags = useRef<HTMLDivElement>(null);
  const panel = useRef<HTMLDivElement>(null);
  const sheet = useRef<SVGPathElement>(null);
  const page = useRef<HTMLDivElement>(null);
  const item = useRef<HTMLButtonElement>(null);
  const engine = useRef<{ drop: (id: string) => void; hang: (culprit: App) => void; hold: (on: boolean) => void } | null>(null);
  const undo = useRef<HTMLButtonElement>(null);

  const [state, setState] = useState<"empty" | "loaded" | "dropped">("empty");
  const { mac, dispatch, kill, reset } = useMac("system");
  const [which, setWhich] = useState(0);
  const culprit = culprits[which];
  const [guiding, setGuiding] = useState(false);
  const [byKeyboard, setByKeyboard] = useState(false);
  const [note, setNote] = useState("");
  const [time, setTime] = useState("");
  const [flat, setFlat] = useState(false);     // no WebGL: a still picture takes over

  // The app's side of it: something starts, and uses most of the machine.
  const start = useRef((app: App) => { dispatch({ type: "launch", app }); setState("loaded"); });

  // The physics and the picture. Runs only while something moves.
  useEffect(() => {
    const el = hero.current!, still = matchMedia("(prefers-reduced-motion: reduce)");
    // The same question the stylesheet asks. The element's own width leaves out a visible scrollbar.
    const narrow = matchMedia("(max-width: 899px)");
    let built: WeightScene | null | undefined, scene: WeightScene | null = null, bodies: Body[] = [], raf = 0, last = 0, w = 0, h = 0, culprit = culprits[0], dead = false, visible = true;
    const beam: Beam = { w: 0, grip: 0, gripV: 0, gripTo: 0 };
    let marks: { el: HTMLElement; mid: number }[] = [];
    const colors = getComputedStyle(document.documentElement);
    const paint = { iron: colors.getPropertyValue("--iron").trim(), hot: colors.getPropertyValue("--hot").trim() };

    const bar = () => {
      const n = 72;
      let top = "", bottom = "";
      for (let i = 0; i <= n; i++) {
        const x = (w * i) / n, y = sagAt(x, bodies, beam);
        top += `${i ? "L" : "M"}${x.toFixed(1)} ${y.toFixed(2)}`;
        bottom = `L${x.toFixed(1)} ${(y + BAR).toFixed(2)}${bottom}`;
      }
      strip.current?.setAttribute("d", `${top}${bottom}Z`);
      for (const m of marks) {
        const slope = (sagAt(m.mid + 6, bodies, beam) - sagAt(m.mid - 6, bodies, beam)) / 12;
        m.el.style.transform = `translateY(${sagAt(m.mid, bodies, beam).toFixed(2)}px) skewY(${Math.atan(slope).toFixed(4)}rad)`;
      }
    };
    /** The open menu bends with the bar it hangs from: its edges follow the curve, its rows the slope. */
    const menu = () => {
      if (!page.current || !sheet.current || !panel.current) return;
      const W = page.current.offsetWidth, H = (page.current.firstElementChild as HTMLElement).offsetHeight, R = 13;
      const k = panel.current.getBoundingClientRect().width / W, left = panel.current.getBoundingClientRect().left - el.getBoundingClientRect().left;
      const y = (x: number) => sagAt(left + x * k, bodies, beam) / k;
      const slope = (y(W) - y(0)) / W, bow = y(W / 2) - (y(0) + y(W)) / 2;
      const n = 24, along = Array.from({ length: n + 1 }, (_, i) => R + ((W - 2 * R) * i) / n), at = (x: number, d: number) => `${x.toFixed(1)} ${(y(x) + d).toFixed(2)}`;
      sheet.current.setAttribute("d", `M${at(0, R)}Q${at(0, 0)} ${along.map((x) => at(x, 0)).join("L")}Q${at(W, 0)} ${at(W, R)}L${at(W, H - R)}Q${at(W, H)} ${along.toReversed().map((x) => at(x, H)).join("L")}Q${at(0, H)} ${at(0, H - R)}Z`);
      page.current.style.transform = `translateY(${(y(0) + bow / 2).toFixed(2)}px) skewY(${Math.atan(slope).toFixed(4)}rad)`;
    };
    // The names under the small weights follow them as they swing.
    const label = () => {
      for (const tag of tags.current?.children ?? []) {
        const el = tag as HTMLElement, b = bodies.find((o) => o.id === el.dataset.for);
        el.hidden = !b || b.loose || b.gone || !scene;
        if (!b) continue;
        const reach = b.drop + b.r * (REACH + TALL / 2) + 5;
        el.style.transform = `translate(${(b.x + Math.sin(b.swing) * reach).toFixed(1)}px, ${(sagAt(b.x, bodies, beam) + BAR + Math.cos(b.swing) * reach).toFixed(1)}px) translateX(-50%)`;
      }
    };
    const draw = () => {
      bar(); label(); menu();
      // A loose weight keeps the point it was cut from.
      if (scene) scene.draw(bodies.map((b) => ({ ...b, y: b.loose ? b.y : sagAt(b.x, bodies, beam) + BAR - 2, line: b.drop - b.lift })));
      else el.style.setProperty("--top", `${sagAt(bodies.find((b) => b.id === HOT)!.x, bodies, beam) + BAR}px`);
    };

    const frame = (now: number) => {
      raf = 0;
      // Fixed small steps keep the springs stable, whatever the display's refresh rate.
      let left = Math.min((now - (last || now - 16)) / 1000, 0.05), moving = true;
      last = now;
      while (left > 0) { moving = step(bodies, beam, Math.min(left, 1 / 240), h + 700); left -= 1 / 240; }
      draw();
      if (moving && visible) wake(); else last = 0;
    };
    const wake = () => { if (!raf && !dead) raf = requestAnimationFrame(frame); };

    const sag = () => (narrow.matches ? 44 : Math.min(76, h * 0.085));
    const settle = () => { for (const b of bodies) { b.bend = b.bendTo; b.bendV = 0; } };
    /** Where each menu bar item sits, before the bar moves it. */
    const measure = () => {
      marks = [...items.current!.querySelectorAll<HTMLElement>("[data-mark]")].map((m) => ({ el: m, mid: m.offsetLeft + m.offsetWidth / 2 }));
    };
    const build = () => {
      if (el.clientWidth === w && el.clientHeight === h && scene === built) return;
      w = el.clientWidth; h = el.clientHeight; built = scene;
      const side = panel.current!.getBoundingClientRect().left - el.getBoundingClientRect().left;
      beam.w = w;
      const most = sag(), fallen = bodies.filter((b) => b.loose || b.gone).map((b) => b.id);
      const rest: Record<string, number> = { chrome: 0.24, [HOT]: -0.3, figma: 0.3, slack: -0.5 };
      bodies = layout(w, h, narrow.matches ? null : side, culprit).map((l) => body(l, most * Math.min(1.1, l.cpu / 612), rest[l.id]));
      const hot = bodies.find((b) => b.id === HOT)!;
      settle();
      measure();
      const spot = { x: hot.x, r: hot.r, drop: hot.drop };
      for (const [k, v] of Object.entries(spot)) el.style.setProperty(`--${k}`, `${v}px`);
      // Measured with every weight on. What has fallen stays down when the window changes size.
      for (const b of bodies) if (fallen.includes(b.id)) { b.gone = true; b.bendTo = 0; }
      settle();
      scene?.resize(w, h, !narrow.matches);
      scene?.setWeights(bodies.map((b) => ({ id: b.id, r: b.r, color: b.id === HOT ? paint.hot : paint.iron, text: b.id === HOT ? { name: b.name, value: `${b.cpu}%` } : undefined })));
      draw();
    };

    /** The weight arrives: it falls the length of its rope, and the bar takes the load. */
    const arrive = () => {
      const hot = bodies.find((b) => b.id === HOT)!, most = sag();
      Object.assign(hot, { loose: false, gone: false, y: 0, vy: 0, lift: hot.drop + hot.r * 2.4 + 60, liftV: 0, bend: 0, bendV: 0, bendTo: most, swing: 0, swingV: 0.35, twist: -1.0, twistV: 1.2 });
      if (still.matches) { settle(); Object.assign(hot, { lift: 0, swingV: 0, twist: hot.rest, twistV: 0 }); draw(); } else wake();
    };
    const drop = (id: string) => {
      const hot = bodies.find((b) => b.id === id);
      if (!hot || hot.gone || hot.loose) return;
      if (still.matches) { hot.gone = true; hot.bendTo = 0; settle(); draw(); return; }
      hot.y = sagAt(hot.x, bodies, beam) + BAR - 2;
      hot.vy = 0; hot.loose = true; hot.bendTo = 0; hot.swingV += 0.22; hot.twistV += 0.9;
      const kick = Math.min(1, hot.cpu / 300);
      for (const b of bodies) if (b !== hot) { b.swingV += (b.x < hot.x ? -1 : 1) * 0.7 * kick; b.twistV += 1.6 * kick; }
      wake();
    };
    const hang = (next: App) => {
      culprit = next;
      bodies = [];
      built = undefined;     // cast again: every culprit has its own lettering
      build();
      arrive();
    };
    const hold = (on: boolean) => {
      // The wider the menu is next to the bar, the more it would bow, so the more the bar gives.
      const span = panel.current!.getBoundingClientRect().width / w;
      beam.gripTo = on ? 1 - Math.min(1, 0.09 / span ** 2) : 0;
      if (still.matches) beam.grip = beam.gripTo; else wake();
      draw();
    };
    engine.current = { drop, hang, hold };

    // A pointer passing over a weight pushes it.
    let px = 0, pt = 0;
    const push = (e: PointerEvent) => {
      const box = el.getBoundingClientRect(), x = e.clientX - box.left, y = e.clientY - box.top;
      const v = pt ? (x - px) / Math.max(e.timeStamp - pt, 4) : 0;
      px = x; pt = e.timeStamp;
      if (still.matches || e.pointerType === "touch" || Math.abs(v) < 0.05) return;
      for (const b of bodies) {
        const cy = sagAt(b.x, bodies, beam) + BAR + b.drop + b.r * 1.21;
        if (b.gone || b.loose || Math.abs(x - b.x) > b.r || Math.abs(y - cy) > b.r) continue;
        const give = Math.min(1, 46 / b.r);
        b.swingV += Math.max(-1.2, Math.min(1.2, v * 0.16)) * give;
        b.twistV += Math.max(-2, Math.min(2, v * 0.3)) * give;
        wake();
      }
    };
    el.addEventListener("pointermove", push);

    const size = new ResizeObserver(build);
    const seen = new IntersectionObserver(([e]) => { visible = e.isIntersecting; if (visible) wake(); });
    const hideHot = () => Object.assign(bodies.find((b) => b.id === HOT)!, { gone: true, bend: 0, bendTo: 0 });
    let timer = 0;
    build();
    hideHot();
    draw();

    (async () => {
      try {
        const [{ WeightScene }] = await Promise.all([
          import("./scene"),
          document.fonts.load('40px "Special Gothic Expanded One"'),
        ]);
        if (dead) return;
        scene = new WeightScene(canvas.current!);
      } catch {
        if (dead) return;
        setFlat(true);     // no WebGL, or the 3D code did not arrive
      }
      size.observe(el);
      seen.observe(el);
      build();
      measure();     // again: the clock and the fonts have arrived since
      hideHot();
      draw();
      // A moment of level bar first, so the change is seen.
      timer = window.setTimeout(() => { arrive(); start.current(culprits[0]); }, still.matches ? 0 : 450);
    })();

    return () => {
      dead = true;
      clearTimeout(timer);
      cancelAnimationFrame(raf);
      size.disconnect(); seen.disconnect();
      el.removeEventListener("pointermove", push);
      scene?.dispose();
    };
  }, []);

  // Quick while the load changes, so the graph shows it, then calm.
  const [fast, setFast] = useState(0);
  useEffect(() => { if (state !== "empty") setFast(18); }, [state, which]);
  useTicker(hero, () => {
    dispatch({ type: "tick" });
    setFast((n) => Math.max(0, n - 1));
    setTime(clock());
  }, fast > 0 ? 140 : 1000);
  useEffect(() => setTime(clock()), []);

  // The pointer waits until the weight has landed.
  useEffect(() => {
    if (state !== "loaded") return setGuiding(false);
    const t = setTimeout(() => setGuiding(true), 2600);
    return () => clearTimeout(t);
  }, [state, which]);

  // The menu is drawn by the same springs as the bar, and again when its height changes.
  useLayoutEffect(() => {
    engine.current?.hold(mac.open);
    if (!mac.open || !page.current) return;
    const size = new ResizeObserver(() => engine.current?.hold(true));
    size.observe(page.current);
    return () => size.disconnect();
  }, [mac.open]);
  useDismiss(mac.open, panel, item, () => dispatch({ type: "close" }));

  const quit = (app: App) => {
    dispatch({ type: "quit", id: app.id });
    engine.current?.drop(app.id === culprit.id ? HOT : app.id);
    // On a narrow screen the menu covers the weights, where the result shows.
    if (innerWidth < 900) dispatch({ type: "close" });
    if (app.id !== culprit.id) return;
    setState("dropped");
    requestAnimationFrame(() => undo.current?.focus({ preventScroll: true }));
  };
  const hang = () => {
    // The still picture has one name on it.
    const next = flat || !mac.running ? which : (which + 1) % culprits.length;
    reset();
    setNote("");
    setWhich(next);
    engine.current?.hang(culprits[next]);
    start.current(culprits[next]);
    requestAnimationFrame(() => item.current?.focus({ preventScroll: true }));
  };
  const close = () => { dispatch({ type: "close" }); item.current?.focus({ preventScroll: true }); };

  let next: Step | null = null;
  if (guiding && mac.running) {
    if (!mac.open) next = { target: "[data-item]" };
    else if (mac.sub === culprit.id) next = { target: "[data-sub] [data-force]" };
    else if (mac.tab === "system" && !mac.sub) next = { target: `[data-opens=${culprit.id}]` };
  }
  const over = state === "dropped" || !mac.running;

  return (
    <header className={css.hero} ref={hero} data-state={state}>
      <svg className={css.bar} aria-hidden="true"><path ref={strip} d="M0 0H9999V32H0Z" /></svg>
      <canvas ref={canvas} className={css.canvas} aria-hidden="true" />
      {flat && state === "loaded" && <div className={css.flat}><img src="/weight.webp" alt="" /></div>}

      <div className={css.items} ref={items}>
        <nav aria-label="Main">
          <a href="#top" data-mark className={css.brand}>Vitals</a>
          <a href="#menu-bar" data-mark className={css.wideOnly}>Menu bar</a>
          <a href="#servers" data-mark className={css.wideOnly}>Local servers</a>
          <a href="#install" data-mark>Install</a>
          <a href={REPO} data-mark>GitHub</a>
        </nav>
        <button ref={item} type="button" data-mark data-item data-lean className={css.vitals} aria-expanded={mac.open} hidden={!mac.running}
          onClick={(e) => { setByKeyboard(e.detail === 0); setNote(""); dispatch({ type: mac.open ? "close" : "open" }); }}>
          <span className={css.hidden}>Vitals: </span>
          <MenuBarItem cpuHistory={mac.history} temp={mac.temp} mem={memPct(mac)} net={mac.net.down} watts={mac.watts} gpu={mac.gpu} metrics={mac.metrics} />
        </button>
        <time data-mark className={css.clock} suppressHydrationWarning>{time}</time>
      </div>

      <div ref={tags} className={css.tags} aria-hidden="true">
        <span data-for="chrome" hidden>Chrome 31%</span>
        <span data-for="figma" hidden>Figma 48%</span>
        <span data-for="slack" hidden>Slack 4%</span>
      </div>

      <div className={css.copy}>
        <h1><span>Your Mac’s </span><span>vitals, always </span><span>in view.</span></h1>
        <p>
          Live CPU, temperature and memory in your menu bar. See what is using them
          and stop it, even when it has no window.
        </p>
        <div className={css.actions}>
          <a href="#install" className={css.install}>Install Vitals</a>
          <span>Free. macOS 13 or later, Apple&nbsp;Silicon.</span>
        </div>
      </div>

      <div className={css.panel} ref={panel} data-menu={mac.open || undefined}>
        {mac.open && (
          <>
            <svg className={css.sheet} aria-hidden="true"><path ref={sheet} /></svg>
            <div ref={page} className={css.page} data-lean>
              <VitalsMenu mac={mac} dispatch={dispatch} onForceQuit={quit} onKill={(list) => kill(list)} onClose={close} takeFocus={byKeyboard}
                onActivityMonitor={() => setNote("On your Mac, that opens Activity Monitor.")} />
              <p role="status">{note || "Simulated readings."}</p>
            </div>
          </>
        )}
      </div>

      <div className={css.after} data-shown={over} inert={!over} role="status">
        {over && <span className={css.hidden}>{mac.running ? `${culprit.name} has stopped.` : "Vitals has quit."}</span>}
        <Replay ref={undo} onClick={hang} />
      </div>
      <Guide room={hero} step={next} />
    </header>
  );
}
