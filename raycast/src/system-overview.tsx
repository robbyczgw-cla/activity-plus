import { Action, ActionPanel, Color, Icon, launchCommand, LaunchType, List } from "@raycast/api";
import {
  deriveCpuTotal,
  deriveDiskRates,
  deriveMemoryPercent,
  deriveNetworkRates,
  formatBytes,
  formatDuration,
  formatPercent,
  formatRate,
  formatRpm,
  formatTemp,
  formatWatts,
  getTemperatureUnit,
  sortApps,
  useAplusSnapshot,
  type AplusSnapshot,
  type TemperatureUnit,
} from "./aplus";
import {
  AplusErrorEmptyView,
  batteryColor,
  CommandNavigationSection,
  OpenActivityPlusAction,
  PreferencesAction,
  pressureColor,
  RefreshAction,
  thermalColor,
} from "./components";

function buildOverviewCopyText(snapshot: AplusSnapshot, tempUnit: TemperatureUnit): string {
  const cpuTotal = deriveCpuTotal(snapshot);
  const diskRates = deriveDiskRates(snapshot);
  const netRates = deriveNetworkRates(snapshot);
  const lines = [
    `CPU: ${formatPercent(cpuTotal, 1)} (user ${formatPercent(snapshot.cpu.user, 1)}, system ${formatPercent(snapshot.cpu.system, 1)})`,
    `Memory: ${formatBytes(snapshot.memory.used, "binary")} / ${formatBytes(snapshot.memory.total, "binary")} (${snapshot.memory.pressure})`,
  ];
  if (snapshot.gpu) {
    lines.push(
      `GPU: ${snapshot.gpu.name} ${formatPercent(snapshot.gpu.utilization, 1)} (${formatBytes(snapshot.gpu.memoryInUse, "binary")})`,
    );
  }
  lines.push(`Disk I/O: Read ${formatRate(diskRates.readRate)} · Write ${formatRate(diskRates.writeRate)}`);
  lines.push(`Network I/O: ↓ ${formatRate(netRates.inRate)} · ↑ ${formatRate(netRates.outRate)}`);
  if (snapshot.battery) {
    const state = snapshot.battery.charging ? "Charging" : snapshot.battery.plugged_in ? "Plugged In" : "On Battery";
    lines.push(
      `Battery: ${formatPercent(snapshot.battery.percent, 0)} (${state}) · System ${formatWatts(snapshot.battery.system_watts)}`,
    );
  }
  if (snapshot.sensors?.cpuTemperature != null) {
    lines.push(`CPU Temp: ${formatTemp(snapshot.sensors.cpuTemperature, tempUnit, 1)}`);
  }
  lines.push(`Processes: ${snapshot.processes} across ${snapshot.apps.length} apps`);
  return lines.join("\n");
}

function OverviewActions({
  snapshot,
  tempUnit,
  onRefresh,
  primaryTarget,
}: {
  snapshot: AplusSnapshot;
  tempUnit: TemperatureUnit;
  onRefresh: () => void | Promise<unknown>;
  primaryTarget?: "top-apps" | "battery-power";
}) {
  const copySummary = buildOverviewCopyText(snapshot, tempUnit);
  return (
    <ActionPanel>
      {primaryTarget === "top-apps" && (
        <Action
          title="Open Top Apps"
          icon={Icon.AppWindowList}
          onAction={() => void launchCommand({ name: "top-apps", type: LaunchType.UserInitiated })}
        />
      )}
      {primaryTarget === "battery-power" && (
        <Action
          title="Open Battery & Power"
          icon={Icon.BatteryCharging}
          onAction={() => void launchCommand({ name: "battery-power", type: LaunchType.UserInitiated })}
        />
      )}
      <OpenActivityPlusAction />
      <Action.CopyToClipboard title="Copy System Summary" content={copySummary} />
      <RefreshAction onRefresh={onRefresh} />
      <CommandNavigationSection current="system-overview" />
      <ActionPanel.Section>
        <PreferencesAction />
      </ActionPanel.Section>
    </ActionPanel>
  );
}

export default function SystemOverviewCommand() {
  const { snapshot, isLoading, error, revalidate } = useAplusSnapshot();
  const tempUnit = getTemperatureUnit();

  if (!snapshot && error) {
    return (
      <List isLoading={isLoading} navigationTitle="System Overview">
        <AplusErrorEmptyView error={error} onRetry={revalidate} />
      </List>
    );
  }

  if (!snapshot) {
    return (
      <List isLoading={isLoading} navigationTitle="System Overview" searchBarPlaceholder="Filter metrics...">
        <List.EmptyView
          icon={Icon.Gauge}
          title="Sampling System Metrics..."
          description="Activity+ collects a 2-second sample to measure live rates."
        />
      </List>
    );
  }

  const cpuTotal = deriveCpuTotal(snapshot);
  const peakCore = snapshot.cpu.cores.length > 0 ? Math.max(...snapshot.cpu.cores) : 0;
  const memPercent = deriveMemoryPercent(snapshot);
  const diskRates = deriveDiskRates(snapshot);
  const netRates = deriveNetworkRates(snapshot);
  const topCpuApps = sortApps(snapshot.apps, "cpu").slice(0, 5);
  const activeFans = snapshot.sensors?.fans ?? [];
  const maxFanRpm = activeFans.reduce((max, fan) => Math.max(max, fan.rpm), 0);

  const battery = snapshot.battery;
  const batteryStateLabel = battery
    ? battery.charging
      ? "Charging"
      : battery.fully_charged
        ? "Fully Charged"
        : battery.plugged_in
          ? "Plugged In"
          : "On Battery"
    : "No Battery";

  const hasTempData =
    snapshot.sensors?.cpuTemperature != null ||
    snapshot.sensors?.gpuTemperature != null ||
    snapshot.sensors?.batteryTemperature != null ||
    battery?.temperature != null ||
    activeFans.length > 0;

  return (
    <List
      isLoading={isLoading}
      isShowingDetail
      navigationTitle="System Overview"
      searchBarPlaceholder="Filter metrics..."
    >
      <List.Section title="Compute">
        <List.Item
          id="cpu"
          title="CPU"
          icon={{
            source: Icon.ComputerChip,
            tintColor: cpuTotal >= 80 ? Color.Red : cpuTotal >= 50 ? Color.Orange : Color.Blue,
          }}
          accessories={[{ text: formatPercent(cpuTotal, 1) }]}
          actions={
            <OverviewActions snapshot={snapshot} tempUnit={tempUnit} onRefresh={revalidate} primaryTarget="top-apps" />
          }
          detail={
            <List.Item.Detail
              metadata={
                <List.Item.Detail.Metadata>
                  <List.Item.Detail.Metadata.Label title="Total Utilization" text={formatPercent(cpuTotal, 1)} />
                  <List.Item.Detail.Metadata.Label title="User" text={formatPercent(snapshot.cpu.user, 1)} />
                  <List.Item.Detail.Metadata.Label title="System" text={formatPercent(snapshot.cpu.system, 1)} />
                  <List.Item.Detail.Metadata.Label title="Idle" text={formatPercent(Math.max(0, 100 - cpuTotal), 1)} />
                  <List.Item.Detail.Metadata.Separator />
                  <List.Item.Detail.Metadata.Label title="Logical Cores" text={String(snapshot.cpu.cores.length)} />
                  <List.Item.Detail.Metadata.Label title="Busiest Core" text={formatPercent(peakCore, 0)} />
                  {snapshot.cpu.loadAverage && (
                    <List.Item.Detail.Metadata.Label
                      title="Load Average (1m / 5m / 15m)"
                      text={snapshot.cpu.loadAverage.map((v) => v.toFixed(2)).join("  ·  ")}
                    />
                  )}
                  {snapshot.uptime != null && (
                    <List.Item.Detail.Metadata.Label title="Uptime" text={formatDuration(snapshot.uptime)} />
                  )}
                </List.Item.Detail.Metadata>
              }
            />
          }
        />

        <List.Item
          id="memory"
          title="Memory"
          icon={{ source: Icon.MemoryChip, tintColor: pressureColor(snapshot.memory.pressure) }}
          accessories={[
            {
              tag: {
                value: `${formatBytes(snapshot.memory.used, "binary")} / ${formatBytes(snapshot.memory.total, "binary")}`,
                color: pressureColor(snapshot.memory.pressure),
              },
            },
          ]}
          actions={
            <OverviewActions snapshot={snapshot} tempUnit={tempUnit} onRefresh={revalidate} primaryTarget="top-apps" />
          }
          detail={
            <List.Item.Detail
              metadata={
                <List.Item.Detail.Metadata>
                  <List.Item.Detail.Metadata.Label
                    title="Used"
                    text={`${formatBytes(snapshot.memory.used, "binary")} (${formatPercent(memPercent, 0)})`}
                  />
                  <List.Item.Detail.Metadata.Label
                    title="Total Installed"
                    text={formatBytes(snapshot.memory.total, "binary")}
                  />
                  <List.Item.Detail.Metadata.TagList title="Memory Pressure">
                    <List.Item.Detail.Metadata.TagList.Item
                      text={snapshot.memory.pressure}
                      color={pressureColor(snapshot.memory.pressure)}
                    />
                  </List.Item.Detail.Metadata.TagList>
                  <List.Item.Detail.Metadata.Separator />
                  <List.Item.Detail.Metadata.Label
                    title="App Memory"
                    text={formatBytes(snapshot.memory.app, "binary")}
                  />
                  <List.Item.Detail.Metadata.Label title="Wired" text={formatBytes(snapshot.memory.wired, "binary")} />
                  <List.Item.Detail.Metadata.Label
                    title="Compressed"
                    text={formatBytes(snapshot.memory.compressed, "binary")}
                  />
                  <List.Item.Detail.Metadata.Label
                    title="Swap Used"
                    text={formatBytes(snapshot.memory.swapUsed, "binary")}
                  />
                </List.Item.Detail.Metadata>
              }
            />
          }
        />

        <List.Item
          id="gpu"
          title="GPU"
          icon={{ source: Icon.Monitor, tintColor: Color.Purple }}
          accessories={[
            {
              text: snapshot.gpu ? formatPercent(snapshot.gpu.utilization, 1) : "Unavailable",
            },
          ]}
          actions={
            <OverviewActions snapshot={snapshot} tempUnit={tempUnit} onRefresh={revalidate} primaryTarget="top-apps" />
          }
          detail={
            <List.Item.Detail
              metadata={
                <List.Item.Detail.Metadata>
                  {snapshot.gpu ? (
                    <>
                      <List.Item.Detail.Metadata.Label title="Adapter" text={snapshot.gpu.name} />
                      <List.Item.Detail.Metadata.Label
                        title="Utilization"
                        text={formatPercent(snapshot.gpu.utilization, 1)}
                      />
                      <List.Item.Detail.Metadata.Label
                        title="GPU Memory In Use"
                        text={formatBytes(snapshot.gpu.memoryInUse, "binary")}
                      />
                    </>
                  ) : (
                    <List.Item.Detail.Metadata.Label
                      title="GPU Telemetry"
                      text="Update Activity+ for system-wide GPU stats"
                    />
                  )}
                  {snapshot.sensors?.gpuTemperature != null && (
                    <List.Item.Detail.Metadata.Label
                      title="GPU Temperature"
                      text={formatTemp(snapshot.sensors.gpuTemperature, tempUnit, 1)}
                    />
                  )}
                </List.Item.Detail.Metadata>
              }
            />
          }
        />
      </List.Section>

      <List.Section title="Storage & Network">
        <List.Item
          id="disk"
          title="Disk I/O"
          icon={{ source: Icon.HardDrive, tintColor: Color.SecondaryText }}
          accessories={[{ text: `R ${formatRate(diskRates.readRate)} · W ${formatRate(diskRates.writeRate)}` }]}
          actions={
            <OverviewActions snapshot={snapshot} tempUnit={tempUnit} onRefresh={revalidate} primaryTarget="top-apps" />
          }
          detail={
            <List.Item.Detail
              metadata={
                <List.Item.Detail.Metadata>
                  <List.Item.Detail.Metadata.Label title="Read Throughput" text={formatRate(diskRates.readRate)} />
                  <List.Item.Detail.Metadata.Label title="Write Throughput" text={formatRate(diskRates.writeRate)} />
                  {snapshot.disk && (
                    <>
                      <List.Item.Detail.Metadata.Separator />
                      <List.Item.Detail.Metadata.Label title="Volume" text={snapshot.disk.volumeName} />
                      <List.Item.Detail.Metadata.Label
                        title="Free Space"
                        text={`${formatBytes(snapshot.disk.free, "decimal")} of ${formatBytes(snapshot.disk.total, "decimal")}`}
                      />
                      <List.Item.Detail.Metadata.Label
                        title="Used Space"
                        text={
                          snapshot.disk.total > 0
                            ? formatPercent(((snapshot.disk.total - snapshot.disk.free) / snapshot.disk.total) * 100, 1)
                            : "—"
                        }
                      />
                    </>
                  )}
                </List.Item.Detail.Metadata>
              }
            />
          }
        />

        <List.Item
          id="network"
          title="Network I/O"
          icon={{ source: Icon.Globe, tintColor: Color.Blue }}
          accessories={[{ text: `↓ ${formatRate(netRates.inRate)} · ↑ ${formatRate(netRates.outRate)}` }]}
          actions={
            <OverviewActions snapshot={snapshot} tempUnit={tempUnit} onRefresh={revalidate} primaryTarget="top-apps" />
          }
          detail={
            <List.Item.Detail
              metadata={
                <List.Item.Detail.Metadata>
                  <List.Item.Detail.Metadata.Label title="Download" text={formatRate(netRates.inRate)} />
                  <List.Item.Detail.Metadata.Label title="Upload" text={formatRate(netRates.outRate)} />
                  <List.Item.Detail.Metadata.Label
                    title="Combined"
                    text={formatRate(netRates.inRate + netRates.outRate)}
                  />
                </List.Item.Detail.Metadata>
              }
            />
          }
        />
      </List.Section>

      <List.Section title="Power & Thermals">
        <List.Item
          id="battery"
          title="Battery & Power"
          icon={{
            source: battery?.charging ? Icon.BatteryCharging : Icon.Battery,
            tintColor: battery ? batteryColor(battery.percent, battery.charging) : Color.SecondaryText,
          }}
          accessories={[
            {
              text: battery
                ? `${formatPercent(battery.percent, 0)} · ${formatWatts(battery.system_watts)}`
                : "AC Power",
            },
          ]}
          actions={
            <OverviewActions
              snapshot={snapshot}
              tempUnit={tempUnit}
              onRefresh={revalidate}
              primaryTarget="battery-power"
            />
          }
          detail={
            <List.Item.Detail
              metadata={
                <List.Item.Detail.Metadata>
                  {battery ? (
                    <>
                      <List.Item.Detail.Metadata.Label title="Charge" text={formatPercent(battery.percent, 0)} />
                      <List.Item.Detail.Metadata.TagList title="State">
                        <List.Item.Detail.Metadata.TagList.Item
                          text={batteryStateLabel}
                          color={batteryColor(battery.percent, battery.charging)}
                        />
                      </List.Item.Detail.Metadata.TagList>
                      {battery.hold && <List.Item.Detail.Metadata.Label title="Charge Hold" text={battery.hold} />}
                      <List.Item.Detail.Metadata.Separator />
                      <List.Item.Detail.Metadata.Label title="System Power" text={formatWatts(battery.system_watts)} />
                      <List.Item.Detail.Metadata.Label
                        title="Battery Flow"
                        text={formatWatts(battery.battery_watts, { signed: true })}
                      />
                      {battery.charging && battery.time_to_full_seconds != null && (
                        <List.Item.Detail.Metadata.Label
                          title="Time to Full"
                          text={formatDuration(battery.time_to_full_seconds)}
                        />
                      )}
                      {!battery.plugged_in && battery.time_remaining_seconds != null && (
                        <List.Item.Detail.Metadata.Label
                          title="Time Remaining"
                          text={formatDuration(battery.time_remaining_seconds)}
                        />
                      )}
                      <List.Item.Detail.Metadata.Label
                        title="Health / Cycles"
                        text={`${formatPercent(battery.health_percent, 0)} · ${battery.cycles}${battery.rated_cycles ? ` / ${battery.rated_cycles}` : ""}`}
                      />
                    </>
                  ) : (
                    <List.Item.Detail.Metadata.Label title="Power Source" text="Desktop Mac (No Internal Battery)" />
                  )}
                </List.Item.Detail.Metadata>
              }
            />
          }
        />

        <List.Item
          id="thermals"
          title="Temperatures & Fans"
          icon={{
            source: Icon.Temperature,
            tintColor: snapshot.thermal ? thermalColor(snapshot.thermal) : Color.Orange,
          }}
          accessories={[
            {
              text:
                snapshot.sensors?.cpuTemperature != null
                  ? formatTemp(snapshot.sensors.cpuTemperature, tempUnit, 0)
                  : battery?.temperature != null
                    ? formatTemp(battery.temperature, tempUnit, 0)
                    : maxFanRpm > 0
                      ? formatRpm(maxFanRpm)
                      : (snapshot.thermal ?? "—"),
            },
          ]}
          actions={<OverviewActions snapshot={snapshot} tempUnit={tempUnit} onRefresh={revalidate} />}
          detail={
            <List.Item.Detail
              metadata={
                <List.Item.Detail.Metadata>
                  {snapshot.thermal && (
                    <List.Item.Detail.Metadata.TagList title="Thermal State">
                      <List.Item.Detail.Metadata.TagList.Item
                        text={snapshot.thermal}
                        color={thermalColor(snapshot.thermal)}
                      />
                    </List.Item.Detail.Metadata.TagList>
                  )}
                  {snapshot.sensors?.cpuTemperature != null && (
                    <List.Item.Detail.Metadata.Label
                      title="CPU Die"
                      text={formatTemp(snapshot.sensors.cpuTemperature, tempUnit, 1)}
                    />
                  )}
                  {snapshot.sensors?.gpuTemperature != null && (
                    <List.Item.Detail.Metadata.Label
                      title="GPU Die"
                      text={formatTemp(snapshot.sensors.gpuTemperature, tempUnit, 1)}
                    />
                  )}
                  {(snapshot.sensors?.batteryTemperature ?? battery?.temperature) != null && (
                    <List.Item.Detail.Metadata.Label
                      title="Battery"
                      text={formatTemp(snapshot.sensors?.batteryTemperature ?? battery?.temperature, tempUnit, 1)}
                    />
                  )}
                  {activeFans.length > 0 && <List.Item.Detail.Metadata.Separator />}
                  {activeFans.map((fan) => (
                    <List.Item.Detail.Metadata.Label
                      key={fan.name}
                      title={fan.name}
                      text={
                        fan.maxRpm
                          ? `${formatRpm(fan.rpm)} (max ${Math.round(fan.maxRpm).toLocaleString("en-US")})`
                          : formatRpm(fan.rpm)
                      }
                    />
                  ))}
                  {!hasTempData && (
                    <List.Item.Detail.Metadata.Label title="Sensors" text="No temperature or fan sensors reported" />
                  )}
                </List.Item.Detail.Metadata>
              }
            />
          }
        />
      </List.Section>

      <List.Section title="Activity">
        <List.Item
          id="top-apps"
          title="Running Apps & Processes"
          icon={{ source: Icon.AppWindowList, tintColor: Color.Blue }}
          accessories={[{ text: `${snapshot.apps.length} apps · ${snapshot.processes} procs` }]}
          actions={
            <OverviewActions snapshot={snapshot} tempUnit={tempUnit} onRefresh={revalidate} primaryTarget="top-apps" />
          }
          detail={
            <List.Item.Detail
              metadata={
                <List.Item.Detail.Metadata>
                  <List.Item.Detail.Metadata.Label title="App Groups" text={String(snapshot.apps.length)} />
                  <List.Item.Detail.Metadata.Label title="Processes" text={String(snapshot.processes)} />
                  <List.Item.Detail.Metadata.Label title="Restricted Processes" text={String(snapshot.restricted)} />
                  <List.Item.Detail.Metadata.Separator />
                  {topCpuApps.map((app) => (
                    <List.Item.Detail.Metadata.Label
                      key={`${app.kind}:${app.name}`}
                      title={app.name}
                      text={`${formatPercent(app.cpu, 1)} CPU · ${formatBytes(app.memory, "binary")}`}
                    />
                  ))}
                </List.Item.Detail.Metadata>
              }
            />
          }
        />
      </List.Section>
    </List>
  );
}
