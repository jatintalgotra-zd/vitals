/** The physics of the local stack: servers as weights, first in a heap on the menu bar, then on a hanger for each project. */

export const HOT = "next";

export type Piece = {
  id: string; name: string; port: number; group: string; r: number;
  slot: number;                                     // where on its hanger, -1 to 1
  heap: { x: number; line: number };                // its place in the heap
  x: number; vx: number; y: number;                 // the point its rope hangs from
  line: number; lineV: number; home: number;        // rope length, now and on the hanger
  swing: number; swingV: number; twist: number; twistV: number; rest: number;
  depth: number;                                    // nearer or further while they pass each other
  heat: number;                                     // 0 iron, 1 the colour of the problem
  hooked: boolean; loose: boolean; gone: boolean; shaking: boolean; fall: number; fallV: number;
};
export type Hanger = { key: string; x: number; drop: number; half: number; y: number; vy: number; tilt: number; tiltV: number; sorted: boolean };
export type Stack = { pieces: Piece[]; hangers: Hanger[]; bar: number };

type Item = { id: string; name: string; port: number; group: string };

const G = 2600, OUT = -70;     // hangers wait behind the menu bar

const PLATE = 76, TALL = 2.15;     // room for a project's name above its hanger, and a weight's height below it in radii

/** Hangers side by side from `left` to `right`, above `foot`. In two rows where that makes the weights clearly larger. */
export function hang(items: Item[], groups: string[], box: { left: number; right: number; bar: number; foot: number }): Stack {
  const width = box.right - box.left;
  const lists = groups.map((key) => ({ key, list: items.filter((i) => i.group === key) })).filter((g) => g.list.length);
  const plan = (rows: number) => {
    const share = Array.from({ length: rows }, (_, row) => lists.filter((_, i) => i % rows === row));
    // A weight and the air around it, and a little more between projects.
    const pitch = Math.min(...share.map((row) => width / (row.reduce((n, g) => n + g.list.length, 0) + 0.28 * (row.length - 1))));
    const high = (box.foot - box.bar - rows * PLATE - 44) / (rows * TALL + (rows === 1 ? 0.95 : 0));
    return { rows, share, pitch, r: Math.min(pitch * 0.46, high, 84) };
  };
  const one = plan(1), two = plan(2), { rows, share, pitch, r } = two.r > one.r * 1.25 ? two : one;
  const step = Math.min(pitch, r * 2.4), deep = r * TALL;
  const hangers: Hanger[] = [], pieces: Piece[] = [];
  share.forEach((row, at) => {
    const total = row.reduce((n, g) => n + g.list.length, 0) * step + (row.length - 1) * step * 0.28;
    let x = box.left + (rows === 2 ? (width - total) / 2 : 0);
    row.forEach(({ key, list }, i) => {
      const w = list.length * step, stagger = rows === 2 ? 0 : [0, r * 0.75, r * 0.2, r * 0.95][i % 4];
      const drop = box.bar + PLATE + stagger + at * (deep + PLATE);
      hangers.push({ key, x: x + w / 2, drop, half: Math.max((w - step) / 2, step * 0.3), y: OUT, vy: 0, tilt: 0, tiltV: 0, sorted: false });
      list.forEach((item, n) => pieces.push({
        ...item, r, slot: list.length > 1 ? (n / (list.length - 1)) * 2 - 1 : 0, heap: { x: 0, line: 0 },
        x: 0, vx: 0, y: box.bar - 2, line: 0, lineV: 0, home: r * 0.42, swing: 0, swingV: 0, twist: 0, twistV: 0, rest: n % 2 ? -0.2 : 0.2,
        depth: 0, heat: 0, hooked: false, loose: false, gone: false, shaking: false, fall: 0, fallV: 0,
      }));
      x += w + step * 0.28;
    });
  });
  // The heap: everything pushed together, in no order, with its back to you.
  const order = [3, 6, 1, 4, 0, 5, 2], middle = (box.left + box.right) / 2, tight = Math.min(r * 1.32, (width - 2 * r) / pieces.length);
  pieces.forEach((p, i) => {
    const place = order[i % order.length];
    p.heap = { x: middle + (place - (pieces.length - 1) / 2) * tight, line: r * [0.5, 1.9, 0.9, 2.5, 0.35, 1.6, 1.1][place % 7] };
    p.x = p.heap.x; p.line = p.heap.line; p.depth = (place % 3) - 1;
    p.twist = Math.PI + [0.5, -0.4, 0.2, -0.6, 0.35, -0.15, 0.55][place % 7];
    p.swing = (place % 2 ? 1 : -1) * 0.07;
  });
  return { pieces, hangers, bar: box.bar - 2 };
}

/** Everything in its place on the hangers, without the journey. */
export function settle(s: Stack) {
  for (const h of s.hangers) Object.assign(h, { sorted: true, y: h.drop, vy: 0, tilt: lean(s, h), tiltV: 0 });
  for (const p of s.pieces) {
    const h = s.hangers.find((o) => o.key === p.group)!;
    Object.assign(p, { hooked: true, line: p.home, lineV: 0, swing: 0, swingV: 0, twist: p.rest, twistV: 0, depth: 0, heat: Number(p.id === HOT), vx: 0, gone: p.gone || p.loose, loose: false, shaking: false });
    Object.assign(p, hook(h, p.slot));
  }
}

export const hook = (h: Hanger, slot: number) => ({ x: h.x + slot * h.half * Math.cos(h.tilt), y: h.y + slot * h.half * Math.sin(h.tilt) });

/** A hanger tips towards the side that still carries something. */
function lean(s: Stack, h: Hanger): number {
  const left = s.pieces.filter((p) => p.group === h.key && !p.loose && !p.gone);
  return 0.15 * Math.max(-1, Math.min(1, left.reduce((n, p) => n + p.slot, 0)));
}

/** Advances by dt seconds. False once everything has come to rest. */
export function step(s: Stack, dt: number, floor: number): boolean {
  let moving = false;
  const spring = (now: number, v: number, to: number, stiff: number, damp: number) => v + ((to - now) * stiff - v * damp) * dt;
  for (const h of s.hangers) {
    const mine = s.pieces.filter((p) => p.group === h.key);
    const ready = h.sorted && mine.every((p) => p.hooked || p.loose || p.gone);
    const to = ready ? h.drop : OUT, tip = lean(s, h);
    h.vy = spring(h.y, h.vy, to, 90, 13);
    h.y += h.vy * dt;
    h.tiltV = spring(h.tilt, h.tiltV, tip, 70, 4.6);
    h.tilt += h.tiltV * dt;
    if (Math.abs(to - h.y) > 0.2 || Math.abs(h.vy) > 1 || Math.abs(tip - h.tilt) > 0.002 || Math.abs(h.tiltV) > 0.01) moving = true;
  }
  for (const p of s.pieces) {
    if (p.gone) continue;
    if (p.loose) {
      p.fallV += G * dt; p.fall += p.fallV * dt;
      p.swing += p.swingV * dt; p.twist += p.twistV * dt;
      if (p.y + p.fall > floor) p.gone = true;
      moving = true;
      continue;
    }
    const h = s.hangers.find((o) => o.key === p.group)!, before = p.vx;
    if (p.hooked) {
      // Carried by the hanger, once that comes down past the menu bar.
      const at = hook(h, p.slot);
      p.vx = (at.x - p.x) / dt; p.x = at.x; p.y = Math.max(s.bar, at.y);
    } else {
      const to = h.sorted ? h.x + p.slot * h.half : p.heap.x;
      p.vx = spring(p.x, p.vx, to, 62, 14.5);
      p.x += p.vx * dt;
      if (h.sorted && Math.abs(to - p.x) < 1.5 && Math.abs(p.vx) < 30) p.hooked = true;
      if (Math.abs(to - p.x) > 0.3 || Math.abs(p.vx) > 1) moving = true;
    }
    const ax = Math.max(-5200, Math.min(5200, (p.vx - before) / dt)), length = p.line + p.r;
    p.swingV += (-(G / length) * Math.sin(p.swing) - (ax / length) * Math.cos(p.swing) * 0.26 - p.swingV * (p.hooked ? 2.6 : 1.5)) * dt;
    if (p.shaking) { p.swingV += Math.sin(performance.now() / 18) * 60 * dt; moving = true; }
    p.swing += p.swingV * dt;
    const line = h.sorted ? p.home : p.heap.line, face = h.sorted ? p.rest : p.twist;
    p.lineV = spring(p.line, p.lineV, line, 80, 15); p.line += p.lineV * dt;
    p.twistV = h.sorted ? spring(p.twist, p.twistV, face, 26, 6.5) : p.twistV * (1 - 2 * dt);
    p.twist += p.twistV * dt;
    if (h.sorted) {
      p.depth += (0 - p.depth) * Math.min(1, 3 * dt);
      const heat = Number(p.id === HOT && Math.abs(p.twist) < 1.6);
      p.heat += (heat - p.heat) * Math.min(1, 6 * dt);
      if (Math.abs(heat - p.heat) > 0.01) moving = true;
    }
    if (Math.abs(p.swingV) > 0.012 || Math.abs(p.swing) > 0.004 || Math.abs(p.twistV) > 0.012 || Math.abs(line - p.line) > 0.2) moving = true;
  }
  return moving;
}
