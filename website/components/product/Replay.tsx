import type { Ref } from "react";
import css from "./Replay.module.css";

/** Plays a demo from its start again. The same quiet control everywhere, so it never competes with Install. */
export function Replay({ onClick, ref }: { onClick: () => void; ref?: Ref<HTMLButtonElement> }) {
  return (
    <button ref={ref} type="button" className={css.replay} onClick={onClick}>
      <svg width="17" height="17" viewBox="0 0 17 17" fill="none" stroke="currentColor" strokeWidth="1.9" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d="M3 4.6a6.6 6.6 0 1 1-1.1 4.6" /><path d="M2.7 1.2v3.7h3.7" /></svg>
      Replay
    </button>
  );
}
