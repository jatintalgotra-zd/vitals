import type { IconName } from "./icons";

export type Metric = "cpu" | "temp" | "ram" | "net" | "watts" | "gpu";

/** The app's order. The bar always keeps it, whatever order they are switched on in. */
export const allMetrics: Metric[] = ["cpu", "temp", "ram", "net", "watts", "gpu"];
export const maxShown = 3;
export const defaultMetrics: Metric[] = ["cpu", "temp", "ram"];

export const metricTitle: Record<Metric, string> = {
  cpu: "CPU",
  temp: "Temperature",
  ram: "Memory",
  net: "Network",
  watts: "Power",
  gpu: "GPU",
};

export const metricIcon: Record<Metric, IconName> = {
  cpu: "cpu", temp: "temp", ram: "ram", net: "net", watts: "watts", gpu: "gpu",
};

export function canToggle(enabled: Metric[], m: Metric): boolean {
  return enabled.includes(m) ? enabled.length > 1 : enabled.length < maxShown;
}

export function toggled(enabled: Metric[], m: Metric): Metric[] {
  if (!canToggle(enabled, m)) return enabled;
  return allMetrics.filter((x) => (x === m ? !enabled.includes(m) : enabled.includes(x)));
}

/** "845 KB/s", "12.3 MB/s": decimal units. */
export function rateText(bytesPerSecond: number): string {
  const kb = bytesPerSecond / 1000;
  if (kb < 1000) return `${Math.round(kb)} KB/s`;
  const mb = kb / 1000;
  return mb < 100 ? `${mb.toFixed(1)} MB/s` : `${Math.round(mb)} MB/s`;
}

/** Megabytes in, "584 MB" or "9.9 GB" out. */
export function memoryText(mb: number): string {
  return mb < 1024 ? `${Math.round(mb)} MB` : `${(mb / 1024).toFixed(1)} GB`;
}
