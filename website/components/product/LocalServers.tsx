"use client";

import { useEffect, useRef, useState } from "react";
import type { WeightScene } from "@/components/hero/scene";
import type { Step } from "./Guide";
import { serverGroups, servers, type Mac, type Server } from "./mac";
import { Room } from "./Room";
import { hang, hook, HOT, settle, step, type Stack } from "./stack";
import { useMac } from "./useMac";
import { useSeen } from "./useSeen";
import { useTicker } from "./useTicker";
import css from "./LocalServers.module.css";

const BAR = 36;
const items = servers.map((s) => ({ id: s.id, name: s.name, port: s.ports[0], group: s.group }));
const groups = serverGroups.map((g) => g.key);

/** Milliseconds: how long the heap stays a heap, and the time between two projects. */
const LOOK = 1900, NEXT = 420;

type Engine = { heap: () => void; sort: (key: string) => void; redraw: () => void; drop: (id: string) => void; shake: (id: string, on: boolean) => void; nudge: (id: string) => void };

/** For a screen reader. The weights show the rest. */
function newsFor(mac: Mac, freed: number[]): string {
  if (!mac.running) return "Vitals has quit.";
  if (mac.stopping.length) return "Stopping.";
  return freed.length ? `Free: port ${freed.join(", ")}.` : "";
}

function stepFor(mac: Mac): Step | null {
  if (!mac.running || mac.stopping.length || !mac.servers.some((s) => s.id === HOT)) return null;
  if (!mac.open) return { target: "[data-item]" };
  if (mac.tab === "system") return { target: "[data-tab=servers]" };
  if (!mac.expanded.includes("worktree")) return { target: "[data-group=worktree]" };
  return { target: `[data-kill=${HOT}]` };
}

/** Everything running on the visitor's Mac: a heap of weights, until Vitals sorts it by project. */
export function LocalServers() {
  const room = useRef<HTMLElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const signs = useRef<HTMLDivElement>(null);
  const engine = useRef<Engine | null>(null);
  const { mac, dispatch, kill, reset } = useMac("servers");
  const [sorted, setSorted] = useState(false);
  const [opening, setOpening] = useState(false);     // the guide presses the item, and the menu opens
  const [ready, setReady] = useState(false);         // the visitor's turn
  const [monitor, setMonitor] = useState(false);
  const [round, setRound] = useState(0);
  const [flat, setFlat] = useState(false);           // no WebGL: plain shapes take over
  const near = useSeen(room, 0.01);
  const seen = useSeen(room, 0.6);

  useTicker(room, () => dispatch({ type: "tick" }), 900, 0.5);

  // The picture and the physics. Runs only while something moves.
  useEffect(() => {
    if (!near) return;
    const el = room.current!, still = matchMedia("(prefers-reduced-motion: reduce)");
    const style = getComputedStyle(document.documentElement), iron = style.getPropertyValue("--iron").trim(), hot = style.getPropertyValue("--hot").trim();
    let scene: WeightScene | null = null, mix: typeof import("@/components/hero/scene").mix | null = null;
    let s: Stack = { pieces: [], hangers: [], bar: BAR }, raf = 0, last = 0, w = 0, h = 0, dead = false, visible = true;

    const place = (e: Element | null | undefined, x: number, y: number, turn = 0) => { if (e) (e as HTMLElement).style.transform = `translate(${x.toFixed(1)}px, ${y.toFixed(1)}px) rotate(${turn.toFixed(4)}rad)`; };
    const draw = () => {
      scene?.draw(
        s.pieces.map((p) => ({ id: p.id, x: p.x, y: p.y + p.fall, z: p.depth * p.r * 1.1, line: p.line, r: p.r, swing: p.swing, twist: p.twist, gone: p.gone, color: p.id === HOT ? mix!(iron, hot, p.heat) : undefined })),
        s.hangers.map((o) => ({ x: o.x, y: o.y, top: BAR - 2, half: o.half, tilt: o.tilt })),
      );
      for (const o of s.hangers) place(signs.current?.querySelector(`[data-sign="${o.key}"]`), o.x, o.y);
      for (const p of s.pieces) {
        const o = s.hangers.find((x) => x.key === p.group)!, at = hook(o, p.slot);
        const free = signs.current?.querySelector<HTMLElement>(`[data-free="${p.id}"]`);
        if (free) { free.style.setProperty("--r", `${p.r}px`); place(free, at.x, at.y); }
        const shape = signs.current?.querySelector<HTMLElement>(`[data-shape="${p.id}"]`);
        if (shape) { shape.style.setProperty("--r", `${p.r}px`); shape.style.setProperty("--line", `${p.line}px`); shape.hidden = p.gone; place(shape, p.x, p.y + p.fall, -p.swing); }
      }
    };
    const frame = (now: number) => {
      raf = 0;
      let left = Math.min((now - (last || now - 16)) / 1000, 0.05), moving = true;
      last = now;
      while (left > 0) { moving = step(s, Math.min(left, 1 / 240), h + 300); left -= 1 / 240; }
      draw();
      if (moving && visible) wake(); else last = 0;
    };
    const wake = () => {
      if (dead || raf) return;
      if (still.matches) { settle(s); return draw(); }
      raf = requestAnimationFrame(frame);
    };

    const build = (again = false) => {
      if (!again && el.clientWidth === w && el.clientHeight === h) return;
      const before = s;
      w = el.clientWidth; h = el.clientHeight;
      const gutter = parseFloat(getComputedStyle(signs.current!).paddingLeft), beside = parseFloat(getComputedStyle(signs.current!).paddingRight);
      s = hang(items, groups, { left: gutter, right: w - beside, bar: BAR, foot: el.querySelector("h2")!.getBoundingClientRect().top - el.getBoundingClientRect().top });
      scene?.resize(w, h, w > 900);
      scene?.setWeights(s.pieces.map((p) => ({ id: p.id, r: p.r, color: iron, text: { name: p.name, value: String(p.port) } })));
      // A change of size keeps the story where it was.
      if (!again && before.hangers.some((o) => o.sorted)) {
        for (const p of s.pieces) p.gone = before.pieces.some((o) => o.id === p.id && (o.gone || o.loose));
        settle(s);
      }
      draw();
      wake();
    };
    const find = (id: string) => s.pieces.find((p) => p.id === id);
    engine.current = {
      heap: () => { cancelAnimationFrame(raf); raf = 0; build(true); },
      sort: (key) => { const o = s.hangers.find((x) => x.key === key); if (o) o.sorted = true; wake(); },
      redraw: draw,
      drop: (id) => { const p = find(id); if (!p || p.gone || p.loose) return; p.loose = true; p.shaking = false; p.swingV *= 0.3; p.twistV += 1.1; wake(); },
      shake: (id, on) => { const p = find(id); if (p && p.shaking !== on) { p.shaking = on; wake(); } },
      nudge: (id) => { const p = find(id); if (p && p.hooked && !p.loose) { p.twistV += 2.4; p.swingV += 0.5; wake(); } },
    };

    // A pointer passing over a weight pushes it.
    let px = 0, pt = 0;
    const push = (e: PointerEvent) => {
      const box = el.getBoundingClientRect(), x = e.clientX - box.left, y = e.clientY - box.top, v = pt ? (x - px) / Math.max(e.timeStamp - pt, 4) : 0;
      px = x; pt = e.timeStamp;
      if (still.matches || e.pointerType === "touch" || Math.abs(v) < 0.05 || (e.target as Element).closest("[data-menu]")) return;
      for (const p of s.pieces) {
        if (p.gone || p.loose || Math.abs(x - p.x) > p.r || Math.abs(y - (p.y + p.line + p.r * 1.2)) > p.r) continue;
        p.swingV += Math.max(-1.2, Math.min(1.2, v * 0.16)); p.twistV += Math.max(-2, Math.min(2, v * 0.3));
        wake();
      }
    };
    el.addEventListener("pointermove", push);
    const size = new ResizeObserver(() => build());
    const inView = new IntersectionObserver(([e]) => { visible = e.isIntersecting; if (visible) wake(); });
    (async () => {
      try {
        const [m] = await Promise.all([import("@/components/hero/scene"), document.fonts.load('40px "Special Gothic Expanded One"')]);
        if (dead) return;
        scene = new m.WeightScene(canvas.current!); mix = m.mix;
      } catch {
        if (dead) return;
        setFlat(true);
      }
      const story = s.hangers.map((o) => o.sorted);
      build(true);
      s.hangers.forEach((o, i) => { o.sorted = !!story[i]; });
      size.observe(el);
      inView.observe(el);
    })();
    build(true);
    return () => { dead = true; cancelAnimationFrame(raf); size.disconnect(); inView.disconnect(); el.removeEventListener("pointermove", push); scene?.dispose(); engine.current = null; };
  }, [near]);

  // First the heap. Then Vitals opens, and each project comes down as it appears in the list.
  useEffect(() => {
    if (!seen) return;
    const quick = matchMedia("(prefers-reduced-motion: reduce)").matches, timers: ReturnType<typeof setTimeout>[] = [];
    const after = (ms: number, f: () => void) => timers.push(setTimeout(f, quick ? 0 : ms));
    // On a narrow screen the menu would cover the weights, so it waits for the visitor.
    const roomy = (room.current?.clientWidth ?? 0) > 900;
    if (roomy) after(LOOK - 1500, () => setOpening(true));
    after(LOOK, () => { setOpening(false); setSorted(true); if (roomy) dispatch({ type: "open" }); });
    groups.forEach((key, i) => after(LOOK + 150 + i * NEXT, () => { engine.current?.sort(key); dispatch({ type: "expand", key }); }));
    after(LOOK + groups.length * NEXT + 1900, () => setReady(true));
    return () => timers.forEach(clearTimeout);
  }, [seen, round, dispatch]);

  // Whatever stops in the menu falls from the wall.
  const running = mac.servers.map((s) => s.id).join(), stopping = mac.stopping.join();
  useEffect(() => {
    for (const { id } of items) {
      engine.current?.shake(id, stopping.split(",").includes(id));
      if (!running.split(",").includes(id)) engine.current?.drop(id);
    }
    engine.current?.redraw();     // a new tag has to find its place
  }, [running, stopping, sorted]);

  const freed = sorted ? items.filter((i) => !mac.servers.some((s) => s.id === i.id)).map((i) => i.port) : [];
  const stop = (list: Server[]) => kill(list, () => {
    // On a narrow screen the menu covers the weights, where the result shows.
    if ((room.current?.clientWidth ?? 0) <= 900) dispatch({ type: "close" });
  });
  const again = () => { reset(); setSorted(false); setReady(false); setMonitor(false); engine.current?.heap(); setRound((n) => n + 1); };

  return (
    <div className={css.demo} onPointerOver={(e) => {
      // Pointing at a server in the menu turns its weight.
      const id = (e.target as Element).closest<HTMLElement>("[data-server]")?.dataset.server;
      if (id && !(e.relatedTarget as Element | null)?.closest?.(`[data-server="${id}"]`)) engine.current?.nudge(id);
    }}>
      <Room id="servers" room={room} mac={mac} front={{ name: "Finder", menus: ["File", "Edit", "View", "Go", "Window", "Help"] }}
        title="See your whole local stack in one place."
        text="Vitals sorts your dev servers, databases and containers by project. If an old one still holds the port you need, you can stop it right there."
        news={newsFor(mac, freed)} note={monitor ? "On your Mac, that opens Activity Monitor." : "Simulated servers."}
        step={opening ? { target: "[data-item]" } : ready ? stepFor(mac) : null}
        replay={(freed.length && !mac.stopping.length) || !mac.running ? again : undefined}
        dispatch={(a) => { if (a.type === "open") setMonitor(false); dispatch(a); }}
        onKill={stop} onForceQuit={(app) => dispatch({ type: "quit", id: app.id })} onActivityMonitor={() => setMonitor(true)}>
        <canvas ref={canvas} className={css.canvas} aria-hidden="true" />
        <div ref={signs} className={css.signs} aria-hidden="true">
          {serverGroups.map((g) => (
            <span key={g.key} data-sign={g.key} className={css.sign}><b>{g.title}</b>{g.kind === "worktree" && <small>{g.subtitle}</small>}</span>
          ))}
          {sorted && items.filter((i) => freed.includes(i.port)).map((i) => <span key={i.id} data-free={i.id} className={css.free}><span><i /><b>{i.port}</b>free</span></span>)}
          {flat && items.map((i) => <span key={i.id} data-shape={i.id} className={css.shape} data-hot={(sorted && i.id === HOT) || undefined}><i /><span>{sorted && <>{i.name}<b>{i.port}</b></>}</span></span>)}
        </div>
      </Room>
    </div>
  );
}
