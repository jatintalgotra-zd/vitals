import type { Metadata, Viewport } from "next";
import { SITE } from "@/components/page/links";
import "./globals.css";

const title = "Vitals: your Mac’s vitals, always in view";
const description = "A macOS menu bar app with live CPU, temperature and memory. See what is using them and stop it, even when it has no window.";

export const metadata: Metadata = {
  metadataBase: new URL(SITE),
  title,
  description,
  alternates: { canonical: "/" },
  openGraph: { title, description, url: "/", siteName: "Vitals", images: [{ url: "/share.png", width: 1200, height: 630 }] },
  twitter: { card: "summary_large_image" },
};
export const viewport: Viewport = { themeColor: "#a9bccb" };

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return <html lang="en"><body>{children}</body></html>;
}
