"use client";

import { useEffect } from "react";

/** How close to the start of a section a scroll has to end, as a part of the window's height. */
const NEAR = 0.16;

/**
 * Every section is one screen. A scroll that ends almost on one goes the last little way.
 * CSS scroll snapping also pulls back a visitor who is slowly leaving a section, and this does not.
 */
export function Settle() {
  useEffect(() => {
    const fits = matchMedia("(min-width: 900px) and (min-height: 640px) and (prefers-reduced-motion: no-preference)");
    let from: number | null = null, timer: ReturnType<typeof setTimeout>, touching = false;
    const end = () => {
      clearTimeout(timer);
      if (touching) return;
      const began = from, near = innerHeight * NEAR;
      from = null;
      if (began === null || !fits.matches) return;
      for (const el of document.querySelectorAll("main header, main section")) {
        const away = el.getBoundingClientRect().top, top = away + scrollY;
        // Only on arrival, never for someone who was here already.
        if (Math.abs(away) > 1 && Math.abs(away) < near && Math.abs(began - top) > near) return scrollTo({ top, behavior: "smooth" });
      }
    };
    let last = scrollY;
    const move = () => { from ??= last; last = scrollY; clearTimeout(timer); timer = setTimeout(end, 160); };
    const down = () => { touching = true; };
    const up = () => { touching = false; clearTimeout(timer); timer = setTimeout(end, 160); };
    addEventListener("scroll", move, { passive: true });
    addEventListener("pointerdown", down);
    addEventListener("pointerup", up);
    addEventListener("pointercancel", up);
    return () => { clearTimeout(timer); removeEventListener("scroll", move); removeEventListener("pointerdown", down); removeEventListener("pointerup", up); removeEventListener("pointercancel", up); };
  }, []);
  return null;
}
