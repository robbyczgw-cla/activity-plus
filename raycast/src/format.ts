import type { AplusSnapshot, AppEntry, AppSortKey, TemperatureUnit } from "./types";

const BYTE_UNITS = ["B", "kB", "MB", "GB", "TB"] as const;

function scaleValue(raw: number, base: number): string {
  const safe = Number.isFinite(raw) ? Math.max(0, raw) : 0;
  let value = safe;
  let index = 0;
  while (value >= base && index < BYTE_UNITS.length - 1) {
    value /= base;
    index += 1;
  }
  if (index === 0) {
    return `${Math.round(value)} ${BYTE_UNITS[index]}`;
  }
  const decimals = value >= 100 ? 0 : value >= 10 ? 1 : 2;
  return `${value.toFixed(decimals)} ${BYTE_UNITS[index]}`;
}

/**
 * Formats a byte count. Matches Activity+ conventions: binary (1024) for RAM,
 * decimal (1000) for storage volumes.
 */
export function formatBytes(bytes: number, mode: "binary" | "decimal" = "binary"): string {
  return scaleValue(bytes, mode === "binary" ? 1024 : 1000);
}

/**
 * Formats a throughput rate in bytes per second using decimal units (kB/s, MB/s, GB/s).
 */
export function formatRate(bytesPerSecond: number): string {
  return `${scaleValue(bytesPerSecond, 1000)}/s`;
}

/**
 * Formats electrical power in watts.
 */
export function formatWatts(watts: number | null | undefined, options?: { signed?: boolean }): string {
  if (watts == null || !Number.isFinite(watts)) {
    return "—";
  }
  const abs = Math.abs(watts);
  const formatted = abs < 10 ? abs.toFixed(1) : abs.toFixed(0);
  if (options?.signed) {
    if (watts > 0.05) return `+${formatted} W`;
    if (watts < -0.05) return `-${formatted} W`;
    return "0.0 W";
  }
  const sign = watts < -0.05 ? "-" : "";
  return `${sign}${formatted} W`;
}

/**
 * Formats a percentage value (0..100+ for multi-core CPU).
 */
export function formatPercent(value: number | null | undefined, decimals = 0): string {
  if (value == null || !Number.isFinite(value)) {
    return "—";
  }
  return `${value.toFixed(decimals)}%`;
}

/**
 * Formats a Celsius temperature into °C or °F.
 */
export function formatTemp(
  celsius: number | null | undefined,
  unit: TemperatureUnit = "celsius",
  decimals = 0,
): string {
  if (celsius == null || !Number.isFinite(celsius)) {
    return "—";
  }
  const converted = unit === "fahrenheit" ? (celsius * 9) / 5 + 32 : celsius;
  const symbol = unit === "fahrenheit" ? "°F" : "°C";
  return `${converted.toFixed(decimals)} ${symbol}`;
}

/**
 * Formats a duration in seconds as "3d 2h", "2h 15m", or "45m".
 */
export function formatDuration(seconds: number | null | undefined): string {
  if (seconds == null || !Number.isFinite(seconds) || seconds < 0) {
    return "—";
  }
  const totalMinutes = Math.floor(seconds / 60);
  const days = Math.floor(totalMinutes / 1440);
  const hours = Math.floor((totalMinutes % 1440) / 60);
  const mins = totalMinutes % 60;
  if (days > 0) return `${days}d ${hours}h`;
  if (hours > 0) return `${hours}h ${mins}m`;
  return `${mins}m`;
}

/**
 * Formats fan speed in RPM.
 */
export function formatRpm(rpm: number | null | undefined): string {
  if (rpm == null || !Number.isFinite(rpm)) {
    return "—";
  }
  if (rpm <= 0) {
    return "0 RPM (Off)";
  }
  return `${Math.round(rpm).toLocaleString("en-US")} RPM`;
}

export function deriveCpuTotal(snapshot: AplusSnapshot): number {
  return Math.max(0, snapshot.cpu.user + snapshot.cpu.system);
}

export function deriveMemoryPercent(snapshot: AplusSnapshot): number {
  if (snapshot.memory.total <= 0) return 0;
  return (snapshot.memory.used / snapshot.memory.total) * 100;
}

export function deriveDiskRates(snapshot: AplusSnapshot): { readRate: number; writeRate: number } {
  if (snapshot.disk) {
    return { readRate: snapshot.disk.readRate, writeRate: snapshot.disk.writeRate };
  }
  let readRate = 0;
  let writeRate = 0;
  for (const app of snapshot.apps) {
    readRate += app.diskRead;
    writeRate += app.diskWrite;
  }
  return { readRate, writeRate };
}

export function deriveNetworkRates(snapshot: AplusSnapshot): { inRate: number; outRate: number } {
  if (snapshot.network) {
    return { inRate: snapshot.network.inRate, outRate: snapshot.network.outRate };
  }
  let inRate = 0;
  let outRate = 0;
  for (const app of snapshot.apps) {
    inRate += app.netIn;
    outRate += app.netOut;
  }
  return { inRate, outRate };
}

export function appDiskTotal(app: AppEntry): number {
  return app.diskRead + app.diskWrite;
}

export function appNetworkTotal(app: AppEntry): number {
  return app.netIn + app.netOut;
}

export function sortApps(apps: readonly AppEntry[], sortBy: AppSortKey): AppEntry[] {
  const copy = [...apps];
  copy.sort((a, b) => {
    const diff = getAppSortMetric(b, sortBy) - getAppSortMetric(a, sortBy);
    if (diff !== 0) return diff;
    if (b.cpu !== a.cpu) return b.cpu - a.cpu;
    if (b.memory !== a.memory) return b.memory - a.memory;
    return a.name.localeCompare(b.name);
  });
  return copy;
}

export function getAppSortMetric(app: AppEntry, sortBy: AppSortKey): number {
  switch (sortBy) {
    case "cpu":
      return app.cpu;
    case "memory":
      return app.memory;
    case "power":
      return app.power;
    case "disk":
      return appDiskTotal(app);
    case "network":
      return appNetworkTotal(app);
    case "gpu":
      return app.gpu;
  }
}

export function formatAppPrimaryMetric(app: AppEntry, sortBy: AppSortKey): string {
  switch (sortBy) {
    case "cpu":
      return formatPercent(app.cpu, 1);
    case "memory":
      return formatBytes(app.memory, "binary");
    case "power":
      return formatWatts(app.power);
    case "disk":
      return formatRate(appDiskTotal(app));
    case "network":
      return formatRate(appNetworkTotal(app));
    case "gpu":
      return formatPercent(app.gpu, 1);
  }
}

export function buildMenuBarTitle(
  snapshot: AplusSnapshot,
  options?: {
    showBattery?: boolean;
    showTemperature?: boolean;
    temperatureUnit?: TemperatureUnit;
  },
): string {
  const parts: string[] = [
    `CPU ${formatPercent(deriveCpuTotal(snapshot), 0)}`,
    formatBytes(snapshot.memory.used, "binary"),
  ];
  if (options?.showBattery && snapshot.battery) {
    const bolt = snapshot.battery.charging ? "⚡" : "";
    parts.push(`${bolt}${formatPercent(snapshot.battery.percent, 0)}`);
  }
  const cpuTemp = snapshot.sensors?.cpuTemperature;
  if (options?.showTemperature && cpuTemp != null) {
    parts.push(formatTemp(cpuTemp, options.temperatureUnit ?? "celsius", 0));
  }
  return parts.join(" · ");
}

export function formatAppStatsSummary(app: AppEntry): string {
  const lines = [
    `${app.name} (${app.kind}, ${app.processes} ${app.processes === 1 ? "process" : "processes"})`,
    `CPU: ${formatPercent(app.cpu, 1)}`,
    `Memory: ${formatBytes(app.memory, "binary")}`,
    `GPU: ${formatPercent(app.gpu, 1)}`,
    `Power: ${formatWatts(app.power)}`,
    `Disk: R ${formatRate(app.diskRead)} / W ${formatRate(app.diskWrite)}`,
    `Network: ↓ ${formatRate(app.netIn)} / ↑ ${formatRate(app.netOut)}`,
  ];
  if (app.neuralMemory > 0) {
    lines.push(`Neural Memory: ${formatBytes(app.neuralMemory, "binary")}`);
  }
  if (app.pCoreShare != null) {
    lines.push(`P-Core Share: ${formatPercent(app.pCoreShare * 100, 0)}`);
  }
  if (app.ipc != null) {
    lines.push(`IPC: ${app.ipc.toFixed(2)}`);
  }
  return lines.join("\n");
}
