"use client";

import { useEffect, useRef, useState } from "react";
import { REPO } from "./links";
import css from "./Sections.module.css";

const lines = [`git clone ${REPO}.git`, "cd vitals", "./build.sh --install"];

export function InstallCommand() {
  const [label, setLabel] = useState("Copy");
  const code = useRef<HTMLElement>(null);
  const timer = useRef(0);
  useEffect(() => () => clearTimeout(timer.current), []);

  const copy = async () => {
    try {
      await navigator.clipboard.writeText(lines.join("\n"));
      setLabel("Copied");
    } catch {
      // The browser refused: select the text, so ⌘C works.
      getSelection()?.selectAllChildren(code.current!);
      setLabel("Press ⌘C");
    }
    clearTimeout(timer.current);
    timer.current = window.setTimeout(() => setLabel("Copy"), 2000);
  };

  return (
    <div className={css.command}>
      <pre tabIndex={0} aria-label="Install commands"><code ref={code}>{lines.join("\n")}</code></pre>
      <button type="button" onClick={copy}><span aria-live="polite">{label}</span></button>
    </div>
  );
}
