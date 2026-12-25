import { useEffect, useRef, useState, type Dispatch, type ReactNode, type RefObject } from "react";
import { Guide, type Step } from "./Guide";
import { memPct, type Action, type App, type Mac, type Server } from "./mac";
import { MenuBarItem } from "./MenuBarItem";
import { Replay } from "./Replay";
import { VitalsMenu } from "./VitalsMenu";
import { useDismiss } from "./useDismiss";
import css from "./Room.module.css";

type Props = {
  id: string;
  room: RefObject<HTMLElement | null>;
  mac: Mac;
  dispatch: Dispatch<Action>;
  /** The app in front, for the left of the menu bar. */
  front: { name: string; menus: string[] };
  title: string;
  /** What Vitals does here. It never changes, whatever the visitor does. */
  text: string;
  /** What just happened, for a screen reader. */
  news: string;
  note: string;
  step: Step | null;
  /** Set once there is something to play again. */
  replay?: () => void;
  onForceQuit: (app: App) => void;
  onKill: (servers: Server[]) => void;
  onActivityMonitor: () => void;
  children: ReactNode;
};

/** A section that is one whole Mac screen: its menu bar, what is on the desktop, and the Vitals menu. */
export function Room({ id, room, mac, dispatch, front, title, text, news, note, step, replay, onForceQuit, onKill, onActivityMonitor, children }: Props) {
  const item = useRef<HTMLButtonElement>(null);
  const holder = useRef<HTMLDivElement>(null);
  const again = useRef<HTMLButtonElement>(null);
  const [byKeyboard, setByKeyboard] = useState(false);

  useDismiss(mac.open, holder, item, () => dispatch({ type: "close" }));

  // Opened by hand while the room is only partly on screen: bring all of it into view.
  const show = () => requestAnimationFrame(() => {
    const el = room.current, menu = holder.current?.getBoundingClientRect();
    if (el && menu && (el.getBoundingClientRect().top < -4 || menu.bottom > innerHeight)) el.scrollIntoView({ block: "start" });
  });

  // Quitting Vitals takes away the control that had the focus, so hand it to the one that is left.
  useEffect(() => { if (!mac.running) again.current?.focus({ preventScroll: true }); }, [mac.running]);

  const close = () => {
    dispatch({ type: "close" });
    item.current?.focus({ preventScroll: true });
  };
  const restart = () => {
    replay?.();
    requestAnimationFrame(() => room.current?.querySelector<HTMLElement>("[data-item]")?.focus({ preventScroll: true }));
  };

  return (
    <section id={id} ref={room} className={css.room} aria-labelledby={`${id}-title`}>
      {children}
      <div className={css.copy}>
        <h2 id={`${id}-title`}>{title}</h2>
        <div className={css.say}>
          <p>{text}</p>
          {replay && <Replay ref={again} onClick={restart} />}
        </div>
      </div>
      <p className={css.note}>{note}</p>
      <p className={css.hidden} role="status">{news}</p>

      <div className={css.bar}>
        <span className={css.appName} aria-hidden="true">{front.name}</span>
        <span className={css.appMenus} aria-hidden="true">{front.menus.map((m) => <span key={m}>{m}</span>)}</span>
        {mac.running && (
          <span className={css.itemHolder}>
            <button ref={item} type="button" className={css.item} data-item aria-expanded={mac.open}
              onClick={(e) => { setByKeyboard(e.detail === 0); dispatch({ type: mac.open ? "close" : "open" }); show(); }}>
              <span className={css.hidden}>Vitals: </span>
              <MenuBarItem cpuHistory={mac.history} temp={mac.temp} mem={memPct(mac)} net={mac.net.down} watts={mac.watts} gpu={mac.gpu} metrics={mac.metrics} />
            </button>
          </span>
        )}
        <span className={css.extras} aria-hidden="true">
          <svg width="25" height="12" viewBox="0 0 25 12"><rect x="0.5" y="0.5" width="21" height="11" rx="3.4" fill="none" stroke="currentColor" strokeOpacity="0.45" /><rect x="2" y="2" width="14" height="8" rx="2" fill="currentColor" /><path d="M23 4v4c.8-.3 1.4-1 1.4-2s-.6-1.7-1.4-2Z" fill="currentColor" fillOpacity="0.5" /></svg>
          <svg width="17" height="12" viewBox="0 0 17 12" fill="none" stroke="currentColor" strokeWidth="1.7" strokeLinecap="round"><path d="M1.2 4.2a10.3 10.3 0 0 1 14.6 0M3.9 6.9a6.5 6.5 0 0 1 9.2 0" /><path d="M8.5 10.4 6.9 8.9a2.3 2.3 0 0 1 3.2 0Z" fill="currentColor" strokeWidth="1" strokeLinejoin="round" /></svg>
        </span>
        <span className={css.clock} aria-hidden="true"><span className={css.day}>Fri </span>9:41</span>
      </div>
      {mac.open && (
        <div ref={holder} className={css.menuHolder} data-menu>
          <VitalsMenu mac={mac} dispatch={dispatch} onForceQuit={(a) => { onForceQuit(a); close(); }} onKill={onKill}
            onActivityMonitor={() => { onActivityMonitor(); close(); }} onClose={close} takeFocus={byKeyboard} />
        </div>
      )}
      <Guide room={room} step={step} />
    </section>
  );
}
