import { Hero } from "@/components/hero/Hero";
import { Cost, Install } from "@/components/page/Sections";
import { Settle } from "@/components/page/Settle";
import { TopApps, Looks, LocalServers, Readings } from "@/components/product";

export default function Page() {
  return (
    <main id="top">
      <Hero />
      <TopApps />
      <Readings />
      <LocalServers />
      <Looks />
      <Cost />
      <Install />
      <Settle />
    </main>
  );
}
