import type { NextConfig } from "next";

const config: NextConfig = {
  // Plain files, so the site can be hosted anywhere (GitHub Pages, Vercel, a bucket).
  output: "export",
  images: { unoptimized: true },
  devIndicators: false,
};

export default config;
