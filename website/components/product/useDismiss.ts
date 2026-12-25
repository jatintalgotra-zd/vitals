import { useEffect, type RefObject } from "react";

/** A click anywhere else, or Escape, closes the menu, as on a Mac. */
export function useDismiss(open: boolean, menu: RefObject<HTMLElement | null>, item: RefObject<HTMLElement | null>, close: () => void) {
  useEffect(() => {
    if (!open) return;
    const outside = (e: PointerEvent) => {
      const at = e.target as Node;
      if (!menu.current?.contains(at) && !item.current?.contains(at)) close();
    };
    // On the document, because Safari does not focus a button when it is clicked.
    const escape = (e: KeyboardEvent) => {
      if (e.key !== "Escape") return;
      close();
      item.current?.focus({ preventScroll: true });
    };
    document.addEventListener("pointerdown", outside);
    document.addEventListener("keydown", escape);
    return () => { document.removeEventListener("pointerdown", outside); document.removeEventListener("keydown", escape); };
  });
}
