import type { AppIcon } from "./mac";

// Neutral stand-ins: the real app shows each app's own icon.
const tiles: Record<AppIcon, { bg: string; draw: React.ReactNode }> = {
  exec: { bg: "#1b1c1e", draw: <path d="M4 5.5 6.5 8 4 10.5M8 10.8h3.5" stroke="#7fd992" /> },
  terminal: { bg: "#3a3d42", draw: <path d="M4 5 7 8l-3 3M8.5 11.2H12" stroke="#fff" /> },
  docker: { bg: "#2f7fd1", draw: <path d="M4 6.2h8v5.3H4ZM6.7 6.2v5.3M9.3 6.2v5.3M5.5 4.2h5" stroke="#fff" /> },
  browser: { bg: "#e9eaec", draw: <path d="M8 3.6a4.4 4.4 0 1 0 0 8.8 4.4 4.4 0 0 0 0-8.8ZM3.6 8h8.8M8 3.6c-2.4 2.6-2.4 6.2 0 8.8 2.4-2.6 2.4-6.2 0-8.8Z" stroke="#4a5a6a" /> },
  editor: { bg: "#2b6f9e", draw: <path d="M6 5 3.5 8 6 11M10 5l2.5 3L10 11" stroke="#fff" /> },
  chat: { bg: "#6b4a76", draw: <path d="M4 4.7h8v5.2H7.6L5.4 12V9.9H4Z" stroke="#fff" /> },
  design: { bg: "#d9694f", draw: <path d="M4.5 11.5 8 4.5l3.5 7ZM6 8.6h4" stroke="#fff" /> },
  music: { bg: "#3f8f5f", draw: <path d="M6 11V5l5-1v6M6 11a1.2 1.2 0 1 1-1.2-1.2H6M11 10a1.2 1.2 0 1 1-1.2-1.2H11" stroke="#fff" /> },
  video: { bg: "#3d74c7", draw: <path d="M3.8 5.6h5.4v4.8H3.8ZM9.2 7.5l3-1.7v4.4l-3-1.7" stroke="#fff" /> },
  mail: { bg: "#4a93c9", draw: <path d="M3.6 5h8.8v6H3.6ZM3.8 5.3 8 8.5l4.2-3.2" stroke="#fff" /> },
  notes: { bg: "#f1cf5b", draw: <path d="M4.5 5.5h7M4.5 8h7M4.5 10.5h4" stroke="#5c4a12" /> },
};

export function AppTile({ icon }: { icon: AppIcon }) {
  const { bg, draw } = tiles[icon];
  return (
    <svg width="16" height="16" viewBox="0 0 16 16" aria-hidden="true" fill="none" strokeWidth="1.2" strokeLinecap="round" strokeLinejoin="round" style={{ flex: "none", display: "block" }}>
      <rect x="0.75" y="0.75" width="14.5" height="14.5" rx="3.6" fill={bg} stroke="#fff" strokeOpacity="0.16" strokeWidth="0.5" />
      {draw}
    </svg>
  );
}
