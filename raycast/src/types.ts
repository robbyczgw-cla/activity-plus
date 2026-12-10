export type AppKind = "app" | "tool" | "system";

export type TemperatureUnit = "celsius" | "fahrenheit";

export type AppSortKey = "cpu" | "memory" | "power" | "disk" | "network" | "gpu";

export interface AppEntry {
  name: string;
  kind: AppKind;
  processes: number;
  cpu: number;
  memory: number;
  gpu: number;
  power: number;
  netIn: number;
  netOut: number;
  diskRead: number;
  diskWrite: number;
  neuralMemory: number;
  pCoreShare: number | null;
  ipc: number | null;
}

export interface CpuSnapshot {
  user: number;
  system: number;
  cores: number[];
  loadAverage?: [number, number, number];
}

export interface MemorySnapshot {
  total: number;
  used: number;
  app: number;
  wired: number;
  compressed: number;
  swapUsed: number;
  pressure: string;
}

export interface GpuSnapshot {
  name: string;
  utilization: number;
  memoryInUse: number;
}

export interface DiskSnapshot {
  volumeName: string;
  total: number;
  free: number;
  readRate: number;
  writeRate: number;
}

export interface NetworkSnapshot {
  inRate: number;
  outRate: number;
}

export interface FanSnapshot {
  name: string;
  rpm: number;
  minRpm: number | null;
  maxRpm: number | null;
}

export interface SensorsSnapshot {
  cpuTemperature: number | null;
  gpuTemperature: number | null;
  batteryTemperature: number | null;
  fans: FanSnapshot[];
}

export interface PowerProfileSnapshot {
  volts: number;
  amps: number;
  watts: number;
}

export interface BatteryAdapterSnapshot {
  rated_watts: number | null;
  name: string | null;
  volts: number | null;
  amps: number | null;
  port: number | null;
  wireless: boolean;
  profiles: PowerProfileSnapshot[];
}

export interface BatteryCapacitySnapshot {
  design: number | null;
  full: number | null;
  now: number | null;
}

export interface BatterySnapshot {
  percent: number;
  charging: boolean;
  plugged_in: boolean;
  fully_charged: boolean;
  battery_watts: number | null;
  system_watts: number | null;
  adapter_input_watts: number | null;
  adapter_loss_watts: number | null;
  percent_per_hour: number | null;
  time_to_full_seconds: number | null;
  time_remaining_seconds: number | null;
  adapter: BatteryAdapterSnapshot | null;
  hold: string | null;
  health_percent: number | null;
  cycles: number;
  rated_cycles: number | null;
  capacity_mah: BatteryCapacitySnapshot;
  temperature: number | null;
  volts: number | null;
  milliamps: number;
  thermally_limited_seconds: number;
  formatted: string;
}

export interface AplusSnapshot {
  cpu: CpuSnapshot;
  memory: MemorySnapshot;
  gpu?: GpuSnapshot | null;
  disk?: DiskSnapshot;
  network?: NetworkSnapshot;
  sensors?: SensorsSnapshot;
  thermal?: string;
  uptime?: number;
  processes: number;
  restricted: number;
  apps: AppEntry[];
  battery: BatterySnapshot | null;
}

export interface ExtensionPreferences {
  aplusPath?: string;
  temperatureUnit?: TemperatureUnit;
}

export interface MenuBarPreferences extends ExtensionPreferences {
  showBattery?: boolean;
  showTemperature?: boolean;
}
