import { useEffect, useLayoutEffect, useRef, useState, type RefObject } from "react";
import css from "./Guide.module.css";

export type Step = {
  /** The control to use next, as a selector inside the room. */
  target: string;
  /** Pull it down instead of pressing it. */
  pull?: boolean;
};
type Place = { x: number; y: number; w: number; h: number; lean: number };

/** Shows what can be used, without a word: a ring round it and a pointer that presses or pulls it. */
export function Guide({ room, step }: { room: RefObject<HTMLElement | null>; step: Step | null }) {
  const [at, setAt] = useState<Place | null>(null);
  const [near, setNear] = useState(false);
  const place = useRef(at);

  const measure = () => {
    const el = step && room.current?.querySelector<HTMLElement>(step.target);
    let next: Place | null = null;
    if (el && room.current) {
      const base = room.current.getBoundingClientRect(), r = el.getBoundingClientRect();
      // What hangs from a bent bar leans, and the ring leans with it.
      const leaning = el.closest("[data-lean]"), lean = leaning ? new DOMMatrix(getComputedStyle(leaning).transform).b : 0;
      const h = r.height - r.width * Math.abs(lean);
      next = { x: r.left - base.left, y: r.top - base.top + (r.height - h) / 2, w: r.width, h, lean };
    }
    if (JSON.stringify(next) !== JSON.stringify(place.current)) { place.current = next; setAt(next); }
  };
  useLayoutEffect(measure);
  useEffect(() => {
    const again = () => measure();
    const settled = setTimeout(again, 350);     // the bar may still be moving
    addEventListener("resize", again);
    return () => { clearTimeout(settled); removeEventListener("resize", again); };
  });

  // The control looks as it does under a real pointer.
  const target = step?.target;
  const shown = at !== null;
  useEffect(() => {
    const el = target && shown ? room.current?.querySelector(target) : null;
    el?.setAttribute("data-pointed", "");
    return () => el?.removeAttribute("data-pointed");
  }, [room, target, shown]);

  // The visitor's own pointer takes over as it gets close.
  useEffect(() => {
    const el = room.current;
    if (!el) return;
    const move = (e: PointerEvent) => {
      const p = place.current;
      if (!p || e.pointerType !== "mouse") return;
      const base = el.getBoundingClientRect(), x = e.clientX - base.left, y = e.clientY - base.top;
      setNear(x > p.x - 40 && x < p.x + p.w + 40 && y > p.y - 40 && y < p.y + p.h + 40);
    };
    el.addEventListener("pointermove", move);
    return () => el.removeEventListener("pointermove", move);
  }, [room]);

  if (!at || !step) return null;
  const wide = at.w > 200;
  return (
    <div className={css.guide} aria-hidden="true">
      {!step.pull && <span className={css.ring} style={{ left: at.x, top: at.y, width: at.w, height: at.h, transform: at.lean ? `skewY(${Math.atan(at.lean)}rad)` : undefined }} />}
      <span className={css.pointer} data-near={near || undefined} style={{ transform: `translate(${at.x + at.w * (wide ? 0.6 : 0.62)}px, ${at.y + at.h * (at.h > 100 ? 0.88 : 0.5) + at.w * 0.11 * at.lean}px)` }}>
        <span key={step.target} className={step.pull ? css.pull : css.press}>
          <svg width="30" height="38" viewBox="0 0 15 19"><path d="M1 1v14.2l3.5-3.3 2.2 5.2 2.4-1-2.2-5.1h4.9Z" fill="#0c0f12" stroke="#fff" strokeWidth="1.2" strokeLinejoin="round" /></svg>
        </span>
      </span>
    </div>
  );
}
