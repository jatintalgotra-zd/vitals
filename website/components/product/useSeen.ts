import { useEffect, useState, type RefObject } from "react";

/** True from the first time this much of the element is on screen. */
export function useSeen(el: RefObject<HTMLElement | null>, amount: number): boolean {
  const [seen, setSeen] = useState(false);
  useEffect(() => {
    if (!el.current) return;
    const watch = new IntersectionObserver(([e]) => { if (e.isIntersecting) { setSeen(true); watch.disconnect(); } }, { threshold: amount });
    watch.observe(el.current);
    return () => watch.disconnect();
  }, [el, amount]);
  return seen;
}
