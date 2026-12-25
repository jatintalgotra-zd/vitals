import type { ReactNode } from "react";

// Drawn by hand to match how the app's symbols look. Coordinates are in hundredths of the
// symbol's point size, around its centre. `box` is the space the symbol takes at 11 pt.

type Glyph = { box: [number, number]; draw: (line: number, thin: number) => ReactNode };

const pins = (xs: number[], y1: number, y2: number) => xs.map((x) => `M${x} ${y1}V${y2}`).join("");

const glyphs = {
  cpu: {
    box: [14, 13],
    draw: (_, thin) => (
      <>
        <rect x="-36" y="-36" width="72" height="72" rx="3" />
        <rect x="-17" y="-17" width="34" height="34" rx="1" strokeWidth={thin} />
        <path d={pins([-16, 0, 16], -46, -38) + pins([-16, 0, 16], 38, 46) + "M-46-16H-38M-46 0H-38M-46 16H-38M38-16H46M38 0H46M38 16H46"} />
      </>
    ),
  },
  temp: {
    box: [9, 15],
    draw: (_, thin) => (
      <>
        <path d="M-19-37a12 12 0 0 1 24 0V8a22 22 0 1 1-24 0Z" />
        <path d="M-7-12V24" strokeWidth={thin} />
        <circle cx="-7" cy="27" r="12" fill="currentColor" stroke="none" />
        <path d="M19-39H30M19-25H30M19-12H30M19 1H30" strokeWidth={thin} />
      </>
    ),
  },
  ram: {
    box: [15, 12],
    draw: () => (
      <>
        <rect x="-48" y="-28" width="96" height="57" rx="10" />
        <path d={pins([-32, -16, 0, 16, 32], -38, -30) + pins([-32, -16, 0, 16, 32], 30, 38)} />
      </>
    ),
  },
  net: { box: [12, 13], draw: (line) => <path d="M0-41V40M-34 8 0 41 34 8" strokeWidth={line * 1.1} /> },
  watts: { box: [11, 15], draw: () => <path d="M14-52-34 7H-4L-17 52 33-9H4Z" fill="currentColor" strokeWidth="5" /> },
  gpu: {
    box: [17, 14],
    draw: () => (
      <>
        <rect x="-55" y="-45" width="110" height="73" rx="7" fill="currentColor" fillOpacity="0.3" />
        <path d="M-14 38H14" strokeWidth="13" />
      </>
    ),
  },
  branch: {
    box: [14, 13],
    draw: () => (
      <>
        <path d="M0 43V8C0-10-10-24-28-34M0 8C0-10 10-24 28-34" />
        <path d="M-44-43H-22L-36-21ZM44-43H22L36-21Z" fill="currentColor" strokeWidth="5" />
      </>
    ),
  },
  folder: {
    box: [16, 13],
    draw: (_, thin) => (
      <>
        <path d="M-51 29V-30Q-51-41-40-41H-26Q-21-41-17-37L-12-33Q-10-32-6-32H40Q51-32 51-21V29Q51 40 40 40H-40Q-51 40-51 29Z" />
        <path d="M-37-16H37" strokeWidth={thin} />
      </>
    ),
  },
  box: {
    box: [14, 14],
    draw: () => <path d="M0-49 46-24V24L0 49-46 24V-24ZM-46-24 0 1 46-24M0 1V49M-23-37 23-11" />,
  },
  refresh: { box: [12, 14], draw: () => <path d="M39 10A39 39 0 1 1 0-29H18M-2-47 20-29-2-8" /> },
  warning: {
    box: [14, 13],
    draw: () => (
      <>
        <path d="M0-40 44 40H-44Z" fill="currentColor" strokeWidth="16" />
        <path d="M0-16V9M0 27V27.5" style={{ stroke: "var(--knock, #262628)" }} strokeWidth="11" />
      </>
    ),
  },
  down: { box: [12, 13], draw: (line) => <path d="M-36-17 0 18 36-17" strokeWidth={line * 1.7} /> },
  right: { box: [12, 13], draw: (line) => <path d="M-17-36 18 0-17 36" strokeWidth={line * 1.7} /> },
  xmark: { box: [12, 13], draw: (line) => <path d="M-36-36 36 36M36-36-36 36" strokeWidth={line * 1.5} /> },
  check: { box: [13, 13], draw: (line) => <path d="M-35 3-10 34 34-37" strokeWidth={line * 1.25} /> },
} satisfies Record<string, Glyph>;

export type IconName = keyof typeof glyphs;

/** `size` is the symbol's point size, as in the app. A CSS length works too. */
export function Icon({ name, size = "11px", medium = false }: { name: IconName; size?: string; medium?: boolean }) {
  const { box, draw } = glyphs[name];
  const w = (box[0] * 100) / 11;
  const h = (box[1] * 100) / 11;
  return (
    <svg
      viewBox={`${-w / 2} ${-h / 2} ${w} ${h}`}
      fill="none"
      stroke="currentColor"
      strokeWidth={medium ? 9.5 : 7.5}
      strokeLinecap="round"
      strokeLinejoin="round"
      aria-hidden="true"
      style={{
        width: `calc(${size} * ${box[0] / 11})`,
        height: `calc(${size} * ${box[1] / 11})`,
        flex: "none",
        display: "block",
      }}
    >
      {draw(medium ? 9.5 : 7.5, medium ? 7 : 5.5)}
    </svg>
  );
}
