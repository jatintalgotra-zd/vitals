/** The physics of the hero: a beam (the menu bar) that bends under hanging weights. */

export interface Load {
  id: string;
  name: string;
  cpu: number;      // % of one core, as in Top Apps
  x: number;        // where it hangs, in px
  drop: number;     // rope length from the bar to the ring, in px
  r: number;        // half the width of its base, in px
}

export interface Body extends Load {
  bend: number; bendV: number; bendTo: number;   // how far the bar gives at x, a damped spring
  swing: number; swingV: number;                 // pendulum angle
  twist: number; twistV: number; rest: number;   // turn about the rope
  loose: boolean; y: number; vy: number;         // once cut, it falls freely
  lift: number; liftV: number;                   // on arrival: how far above its place it still is
  gone: boolean;
}

/** The bar itself. `grip` takes some of the bend out of it while the menu hangs there. */
export interface Beam {
  w: number;
  grip: number; gripV: number; gripTo: number;   // 0 is free, 1 is level
}

export const BAR = 32;
const G = 2600;
// The bar is stiff and well damped: it gives once, passes its mark a little, and stays.
const STIFF = 190, DAMP = 17.5;
const GRIP = 34;     // straightens without passing its mark, in about a sixth of a second

export function body(l: Load, bendTo: number, rest: number): Body {
  return { ...l, bend: 0, bendV: 0, bendTo, swing: 0, swingV: 0, twist: rest, twistV: 0, rest, loose: false, y: 0, vy: 0, lift: 0, liftV: 0, gone: false };
}

/** Deflection of a simply supported beam at x for a point load at a, scaled to 1 at the load. */
function beam(x: number, a: number, L: number): number {
  const f = (p: number, load: number) => {
    const b = L - load;
    return p <= load ? b * p * (L * L - b * b - p * p) : load * (L - p) * (2 * L * p - p * p - load * load);
  };
  return f(x, a) / f(a, a);
}

export function sagAt(x: number, bodies: Body[], { w, grip }: Beam): number {
  const at = Math.min(Math.max(x, 0), w);
  let y = 0;
  for (const b of bodies) y += b.bend * beam(at, b.x, w);
  return y * (1 - grip);
}

/** Advances by dt seconds. Returns false once everything has come to rest. */
export function step(bodies: Body[], bar: Beam, dt: number, floor: number): boolean {
  bar.gripV += ((bar.gripTo - bar.grip) * GRIP * GRIP - bar.gripV * 2 * GRIP) * dt;
  bar.grip += bar.gripV * dt;
  let moving = Math.abs(bar.gripTo - bar.grip) > 0.001 || Math.abs(bar.gripV) > 0.01;
  if (!moving) { bar.grip = bar.gripTo; bar.gripV = 0; }
  for (const b of bodies) {
    if (b.lift > 0) {
      b.liftV += G * dt;
      b.lift = Math.max(0, b.lift - b.liftV * dt);
      moving = true;
      if (b.lift > 0) continue;
      b.bendV += 420;                    // the rope goes tight and the bar takes the blow
      for (const o of bodies) if (o !== b) { o.swingV += (o.x < b.x ? 1 : -1) * 0.5; o.twistV += 0.8; }
    }
    b.bendV += ((b.bendTo - b.bend) * STIFF - b.bendV * DAMP) * dt;
    b.bend += b.bendV * dt;
    if (Math.abs(b.bendV) > 0.6 || Math.abs(b.bendTo - b.bend) > 0.12) moving = true;
    if (b.gone) continue;
    if (b.loose) {
      b.vy += G * dt;
      b.y += b.vy * dt;
      b.swing += b.swingV * dt;
      b.twist += b.twistV * dt;
      if (b.y > floor) b.gone = true;
      moving = true;
      continue;
    }
    const length = b.drop + b.r;
    b.swingV += (-(G / length) * Math.sin(b.swing) - b.swingV * 1.15) * dt;
    b.swing += b.swingV * dt;
    b.twistV += ((b.rest - b.twist) * 14 - b.twistV * 1.6) * dt;
    b.twist += b.twistV * dt;
    if (Math.abs(b.swingV) > 0.012 || Math.abs(b.swing) > 0.004 || Math.abs(b.twistV) > 0.012) moving = true;
  }
  return moving;
}
