import { useEffect, useRef, type RefObject } from "react";

/** Calls `onTick` every `ms` while the element is on screen and the page is visible. */
export function useTicker(el: RefObject<HTMLElement | null>, onTick: () => void, ms: number, visible = 0.25) {
  const latest = useRef(onTick);
  useEffect(() => { latest.current = onTick; });

  useEffect(() => {
    const node = el.current;
    if (!node) return;
    let timer: ReturnType<typeof setInterval> | undefined;
    let onScreen = false;
    const update = () => {
      const run = onScreen && !document.hidden;
      if (run && !timer) timer = setInterval(() => latest.current(), ms);
      if (!run && timer) { clearInterval(timer); timer = undefined; }
    };
    const seen = new IntersectionObserver(([entry]) => { onScreen = entry.isIntersecting; update(); }, { threshold: visible });
    seen.observe(node);
    document.addEventListener("visibilitychange", update);
    return () => { seen.disconnect(); document.removeEventListener("visibilitychange", update); clearInterval(timer); };
  }, [el, ms, visible]);
}
