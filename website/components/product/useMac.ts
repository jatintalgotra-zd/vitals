import { useCallback, useEffect, useReducer, useRef } from "react";
import { reduce, startMac, type Server, type Tab } from "./mac";

/** How long a server takes to stop here. The app waits for the real process to exit. */
const STOPPING_MS = 900;

/** One simulated Mac, with the two things that take time: stopping servers, and starting over. */
export function useMac(tab: Tab) {
  const [mac, dispatch] = useReducer(reduce, tab, startMac);
  const timers = useRef(new Set<ReturnType<typeof setTimeout>>());

  const cancel = useCallback(() => {
    timers.current.forEach(clearTimeout);
    timers.current.clear();
  }, []);
  useEffect(() => cancel, [cancel]);

  const kill = (list: Server[], done?: () => void) => {
    const ids = list.map((s) => s.id);
    dispatch({ type: "stop", ids });
    const timer = setTimeout(() => {
      timers.current.delete(timer);
      dispatch({ type: "stopped", ids });
      done?.();
    }, STOPPING_MS);
    timers.current.add(timer);
  };
  const reset = () => { cancel(); dispatch({ type: "reset", mac: startMac(tab) }); };
  return { mac, dispatch, kill, reset };
}
