import {
  getPreferenceValues,
  Icon,
  launchCommand,
  LaunchType,
  MenuBarExtra,
  open,
  openExtensionPreferences,
  Keyboard,
} from "@raycast/api";
import {
  APLUS_DOWNLOAD_URL,
  buildMenuBarTitle,
  deriveCpuTotal,
  deriveDiskRates,
  deriveNetworkRates,
  formatBytes,
  formatPercent,
  formatRate,
  formatTemp,
  formatWatts,
  getErrorPresentation,
  openActivityPlus,
  sortApps,
  useAplusSnapshot,
  type MenuBarPreferences,
} from "./aplus";

export default function MenuBarSummaryCommand() {
  const prefs = getPreferenceValues<MenuBarPreferences>();
  const tempUnit = prefs.temperatureUnit === "fahrenheit" ? "fahrenheit" : "celsius";
  const showBattery = prefs.showBattery ?? true;
  const showTemperature = prefs.showTemperature ?? false;

  const { snapshot, isLoading, error, revalidate } = useAplusSnapshot();

  if (!snapshot && error) {
    const { title, description, isNotFound } = getErrorPresentation(error);
    return (
      <MenuBarExtra
        icon={Icon.ExclamationMark}
        title="Activity+"
        tooltip={`${title}: ${description}`}
        isLoading={isLoading}
      >
        <MenuBarExtra.Section title={title}>
          {isNotFound && (
            <MenuBarExtra.Item
              title="Download Activity+"
              icon={Icon.Download}
              onAction={() => void open(APLUS_DOWNLOAD_URL)}
            />
          )}
          <MenuBarExtra.Item
            title="Open Extension Preferences"
            icon={Icon.Gear}
            onAction={() => void openExtensionPreferences()}
          />
          <MenuBarExtra.Item title="Retry" icon={Icon.ArrowClockwise} onAction={() => void revalidate()} />
        </MenuBarExtra.Section>
      </MenuBarExtra>
    );
  }

  const title = snapshot
    ? buildMenuBarTitle(snapshot, { showBattery, showTemperature, temperatureUnit: tempUnit })
    : "Activity+";

  const cpuTotal = snapshot ? deriveCpuTotal(snapshot) : 0;
  const diskRates = snapshot ? deriveDiskRates(snapshot) : { readRate: 0, writeRate: 0 };
  const netRates = snapshot ? deriveNetworkRates(snapshot) : { inRate: 0, outRate: 0 };
  const topApps = snapshot ? sortApps(snapshot.apps, "cpu").slice(0, 5) : [];

  return (
    <MenuBarExtra
      icon="command-icon.png"
      title={title}
      tooltip={snapshot ? `Activity+ · ${title}` : "Activity+ System Monitor"}
      isLoading={isLoading}
    >
      {snapshot ? (
        <>
          <MenuBarExtra.Section title="System">
            <MenuBarExtra.Item
              title={`CPU ${formatPercent(cpuTotal, 1)}`}
              subtitle={`User ${formatPercent(snapshot.cpu.user, 0)} · Sys ${formatPercent(snapshot.cpu.system, 0)}`}
              icon={Icon.ComputerChip}
              onAction={() => void launchCommand({ name: "system-overview", type: LaunchType.UserInitiated })}
            />
            <MenuBarExtra.Item
              title={`Memory ${formatBytes(snapshot.memory.used, "binary")} / ${formatBytes(snapshot.memory.total, "binary")}`}
              subtitle={snapshot.memory.pressure}
              icon={Icon.MemoryChip}
              onAction={() => void launchCommand({ name: "system-overview", type: LaunchType.UserInitiated })}
            />
            {snapshot.gpu && (
              <MenuBarExtra.Item
                title={`GPU ${formatPercent(snapshot.gpu.utilization, 0)}`}
                subtitle={formatBytes(snapshot.gpu.memoryInUse, "binary")}
                icon={Icon.Monitor}
                onAction={() => void launchCommand({ name: "system-overview", type: LaunchType.UserInitiated })}
              />
            )}
            <MenuBarExtra.Item
              title={`Disk R ${formatRate(diskRates.readRate)} · W ${formatRate(diskRates.writeRate)}`}
              icon={Icon.HardDrive}
              onAction={() => void launchCommand({ name: "system-overview", type: LaunchType.UserInitiated })}
            />
            <MenuBarExtra.Item
              title={`Net ↓ ${formatRate(netRates.inRate)} · ↑ ${formatRate(netRates.outRate)}`}
              icon={Icon.Globe}
              onAction={() => void launchCommand({ name: "system-overview", type: LaunchType.UserInitiated })}
            />
            {snapshot.battery && (
              <MenuBarExtra.Item
                title={`Battery ${formatPercent(snapshot.battery.percent, 0)}${snapshot.battery.charging ? " (Charging)" : ""}`}
                subtitle={formatWatts(snapshot.battery.system_watts)}
                icon={snapshot.battery.charging ? Icon.BatteryCharging : Icon.Battery}
                onAction={() => void launchCommand({ name: "battery-power", type: LaunchType.UserInitiated })}
              />
            )}
            {snapshot.sensors?.cpuTemperature != null && (
              <MenuBarExtra.Item
                title={`CPU Temp ${formatTemp(snapshot.sensors.cpuTemperature, tempUnit, 0)}`}
                subtitle={snapshot.thermal}
                icon={Icon.Temperature}
                onAction={() => void launchCommand({ name: "system-overview", type: LaunchType.UserInitiated })}
              />
            )}
          </MenuBarExtra.Section>

          <MenuBarExtra.Section title="Top 5 Apps (CPU)">
            {topApps.map((app) => (
              <MenuBarExtra.Item
                key={`${app.kind}:${app.name}`}
                title={app.name}
                subtitle={`${formatPercent(app.cpu, 1)} · ${formatBytes(app.memory, "binary")}`}
                icon={Icon.AppWindow}
                onAction={() => void launchCommand({ name: "top-apps", type: LaunchType.UserInitiated })}
              />
            ))}
          </MenuBarExtra.Section>
        </>
      ) : (
        <MenuBarExtra.Item title="Sampling metrics..." icon={Icon.Clock} />
      )}

      <MenuBarExtra.Section title="Quick Actions">
        <MenuBarExtra.Item
          title="Open Activity+"
          icon={Icon.AppWindow}
          shortcut={Keyboard.Shortcut.Common.OpenWith}
          onAction={() => void openActivityPlus()}
        />
        <MenuBarExtra.Item
          title="System Overview"
          icon={Icon.Gauge}
          onAction={() => void launchCommand({ name: "system-overview", type: LaunchType.UserInitiated })}
        />
        <MenuBarExtra.Item
          title="Top Apps"
          icon={Icon.AppWindowList}
          onAction={() => void launchCommand({ name: "top-apps", type: LaunchType.UserInitiated })}
        />
        <MenuBarExtra.Item
          title="Battery & Power"
          icon={Icon.BatteryCharging}
          onAction={() => void launchCommand({ name: "battery-power", type: LaunchType.UserInitiated })}
        />
        <MenuBarExtra.Item
          title="Refresh Now"
          icon={Icon.ArrowClockwise}
          shortcut={Keyboard.Shortcut.Common.Refresh}
          onAction={() => void revalidate()}
        />
        <MenuBarExtra.Item
          title="Extension Preferences"
          icon={Icon.Gear}
          onAction={() => void openExtensionPreferences()}
        />
      </MenuBarExtra.Section>
    </MenuBarExtra>
  );
}
