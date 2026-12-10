import { Action, ActionPanel, Color, Icon, List } from "@raycast/api";
import {
  formatAppStatsSummary,
  formatBytes,
  formatDuration,
  formatPercent,
  formatTemp,
  formatWatts,
  getTemperatureUnit,
  sortApps,
  useAplusSnapshot,
  type BatterySnapshot,
  type TemperatureUnit,
} from "./aplus";
import {
  AplusErrorEmptyView,
  batteryColor,
  CommandNavigationSection,
  OpenActivityPlusAction,
  PreferencesAction,
  RefreshAction,
} from "./components";

function buildBatteryCopyText(battery: BatterySnapshot, tempUnit: TemperatureUnit): string {
  const state = battery.charging
    ? "Charging"
    : battery.fully_charged
      ? "Fully Charged"
      : battery.plugged_in
        ? "Plugged In"
        : "On Battery";
  const lines = [
    `Battery: ${formatPercent(battery.percent, 0)} (${state})`,
    `Health: ${formatPercent(battery.health_percent, 1)} · Cycles: ${battery.cycles}${battery.rated_cycles ? ` / ${battery.rated_cycles}` : ""}`,
    `System Power: ${formatWatts(battery.system_watts)} · Battery Flow: ${formatWatts(battery.battery_watts, { signed: true })}`,
  ];
  if (battery.charging && battery.time_to_full_seconds != null) {
    lines.push(`Time to Full: ${formatDuration(battery.time_to_full_seconds)}`);
  } else if (!battery.plugged_in && battery.time_remaining_seconds != null) {
    lines.push(`Time Remaining: ${formatDuration(battery.time_remaining_seconds)}`);
  }
  if (battery.adapter) {
    const adapterLabel = [
      battery.adapter.name ?? "Power Adapter",
      battery.adapter.rated_watts != null ? `${battery.adapter.rated_watts} W` : null,
    ]
      .filter(Boolean)
      .join(" · ");
    lines.push(`Adapter: ${adapterLabel}`);
  }
  if (battery.temperature != null) {
    lines.push(`Battery Temperature: ${formatTemp(battery.temperature, tempUnit, 1)}`);
  }
  return lines.join("\n");
}

function BatteryActions({
  copyText,
  copyTitle,
  onRefresh,
}: {
  copyText: string;
  copyTitle: string;
  onRefresh: () => void | Promise<unknown>;
}) {
  return (
    <ActionPanel>
      <Action.CopyToClipboard title={copyTitle} content={copyText} />
      <OpenActivityPlusAction />
      <RefreshAction onRefresh={onRefresh} />
      <CommandNavigationSection current="battery-power" />
      <ActionPanel.Section>
        <PreferencesAction />
      </ActionPanel.Section>
    </ActionPanel>
  );
}

export default function BatteryPowerCommand() {
  const { snapshot, isLoading, error, revalidate } = useAplusSnapshot();
  const tempUnit = getTemperatureUnit();

  if (!snapshot && error) {
    return (
      <List isLoading={isLoading} navigationTitle="Battery & Power">
        <AplusErrorEmptyView error={error} onRetry={revalidate} />
      </List>
    );
  }

  if (!snapshot) {
    return (
      <List isLoading={isLoading} navigationTitle="Battery & Power">
        <List.EmptyView
          icon={Icon.BatteryCharging}
          title="Reading Battery & Power..."
          description="Activity+ collects a 2-second sample to measure live power flow."
        />
      </List>
    );
  }

  const battery = snapshot.battery;
  const topPowerApps = sortApps(snapshot.apps, "power").slice(0, 12);

  const batteryCopyText = battery
    ? buildBatteryCopyText(battery, tempUnit)
    : "Desktop Mac (no internal battery detected).";

  const stateLabel = battery
    ? battery.charging
      ? "Charging"
      : battery.fully_charged
        ? "Fully Charged"
        : battery.plugged_in
          ? "Plugged In"
          : "On Battery"
    : "AC Power";

  const rateText =
    battery?.percent_per_hour != null
      ? `${battery.percent_per_hour > 0 ? "+" : ""}${battery.percent_per_hour.toFixed(0)} %/h`
      : "—";

  return (
    <List
      isLoading={isLoading}
      isShowingDetail
      navigationTitle="Battery & Power"
      searchBarPlaceholder="Filter power metrics or apps..."
    >
      <List.Section title="Battery">
        {battery ? (
          <>
            <List.Item
              id="charge"
              title="Charge & Status"
              icon={{
                source: battery.charging ? Icon.BatteryCharging : Icon.Battery,
                tintColor: batteryColor(battery.percent, battery.charging),
              }}
              accessories={[
                {
                  tag: {
                    value: `${formatPercent(battery.percent, 0)} · ${stateLabel}`,
                    color: batteryColor(battery.percent, battery.charging),
                  },
                },
              ]}
              actions={
                <BatteryActions copyText={batteryCopyText} copyTitle="Copy Battery Summary" onRefresh={revalidate} />
              }
              detail={
                <List.Item.Detail
                  metadata={
                    <List.Item.Detail.Metadata>
                      <List.Item.Detail.Metadata.Label title="Charge Level" text={formatPercent(battery.percent, 0)} />
                      <List.Item.Detail.Metadata.TagList title="Status">
                        <List.Item.Detail.Metadata.TagList.Item
                          text={stateLabel}
                          color={batteryColor(battery.percent, battery.charging)}
                        />
                      </List.Item.Detail.Metadata.TagList>
                      {battery.hold && <List.Item.Detail.Metadata.Label title="Charge Hold" text={battery.hold} />}
                      <List.Item.Detail.Metadata.Separator />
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
                      <List.Item.Detail.Metadata.Label title="Charge Rate" text={rateText} />
                      {battery.thermally_limited_seconds > 0 && (
                        <List.Item.Detail.Metadata.Label
                          title="Thermally Throttled"
                          text={formatDuration(battery.thermally_limited_seconds)}
                        />
                      )}
                    </List.Item.Detail.Metadata>
                  }
                />
              }
            />

            <List.Item
              id="power-flow"
              title="Power Flow"
              icon={{ source: Icon.Bolt, tintColor: Color.Yellow }}
              accessories={[
                {
                  text: `System ${formatWatts(battery.system_watts)} · Batt ${formatWatts(battery.battery_watts, { signed: true })}`,
                },
              ]}
              actions={
                <BatteryActions copyText={batteryCopyText} copyTitle="Copy Battery Summary" onRefresh={revalidate} />
              }
              detail={
                <List.Item.Detail
                  metadata={
                    <List.Item.Detail.Metadata>
                      <List.Item.Detail.Metadata.Label title="System Draw" text={formatWatts(battery.system_watts)} />
                      <List.Item.Detail.Metadata.Label
                        title="Battery Power"
                        text={formatWatts(battery.battery_watts, { signed: true })}
                      />
                      {battery.adapter_input_watts != null && (
                        <List.Item.Detail.Metadata.Label
                          title="Adapter Input"
                          text={formatWatts(battery.adapter_input_watts)}
                        />
                      )}
                      {battery.adapter_loss_watts != null && (
                        <List.Item.Detail.Metadata.Label
                          title="Conversion Loss"
                          text={formatWatts(battery.adapter_loss_watts)}
                        />
                      )}
                      <List.Item.Detail.Metadata.Separator />
                      <List.Item.Detail.Metadata.Label
                        title="Pack Voltage"
                        text={battery.volts != null ? `${battery.volts.toFixed(2)} V` : "—"}
                      />
                      <List.Item.Detail.Metadata.Label
                        title="Pack Current"
                        text={`${Math.round(battery.milliamps)} mA`}
                      />
                    </List.Item.Detail.Metadata>
                  }
                />
              }
            />

            <List.Item
              id="health"
              title="Battery Health & Cycles"
              icon={{
                source: Icon.Heart,
                tintColor: battery.health_percent != null && battery.health_percent < 80 ? Color.Orange : Color.Green,
              }}
              accessories={[
                {
                  text: `${formatPercent(battery.health_percent, 1)} · ${battery.cycles} cycles`,
                },
              ]}
              actions={
                <BatteryActions copyText={batteryCopyText} copyTitle="Copy Battery Summary" onRefresh={revalidate} />
              }
              detail={
                <List.Item.Detail
                  metadata={
                    <List.Item.Detail.Metadata>
                      <List.Item.Detail.Metadata.Label
                        title="Maximum Capacity"
                        text={formatPercent(battery.health_percent, 1)}
                      />
                      <List.Item.Detail.Metadata.Label
                        title="Cycle Count"
                        text={
                          battery.rated_cycles != null
                            ? `${battery.cycles} / ${battery.rated_cycles}`
                            : String(battery.cycles)
                        }
                      />
                      <List.Item.Detail.Metadata.Label
                        title="Battery Temperature"
                        text={formatTemp(battery.temperature, tempUnit, 1)}
                      />
                      <List.Item.Detail.Metadata.Separator />
                      <List.Item.Detail.Metadata.Label
                        title="Current Charge"
                        text={battery.capacity_mah.now != null ? `${battery.capacity_mah.now} mAh` : "—"}
                      />
                      <List.Item.Detail.Metadata.Label
                        title="Full Charge Capacity"
                        text={battery.capacity_mah.full != null ? `${battery.capacity_mah.full} mAh` : "—"}
                      />
                      <List.Item.Detail.Metadata.Label
                        title="Design Capacity"
                        text={battery.capacity_mah.design != null ? `${battery.capacity_mah.design} mAh` : "—"}
                      />
                    </List.Item.Detail.Metadata>
                  }
                />
              }
            />

            <List.Item
              id="adapter"
              title="Power Adapter"
              icon={{ source: Icon.Plug, tintColor: battery.plugged_in ? Color.Green : Color.SecondaryText }}
              accessories={[
                {
                  text: battery.adapter
                    ? battery.adapter.rated_watts != null
                      ? `${battery.adapter.rated_watts} W`
                      : "Connected"
                    : "Unplugged",
                },
              ]}
              actions={
                <BatteryActions copyText={batteryCopyText} copyTitle="Copy Battery Summary" onRefresh={revalidate} />
              }
              detail={
                <List.Item.Detail
                  metadata={
                    <List.Item.Detail.Metadata>
                      {battery.adapter ? (
                        <>
                          <List.Item.Detail.Metadata.Label
                            title="Adapter"
                            text={battery.adapter.name ?? "USB-C / MagSafe Power Adapter"}
                          />
                          <List.Item.Detail.Metadata.Label
                            title="Rated Power"
                            text={battery.adapter.rated_watts != null ? `${battery.adapter.rated_watts} W` : "—"}
                          />
                          {battery.adapter.volts != null && (
                            <List.Item.Detail.Metadata.Label
                              title="Negotiated Contract"
                              text={
                                battery.adapter.amps != null
                                  ? `${battery.adapter.volts.toFixed(1)} V × ${battery.adapter.amps.toFixed(2)} A`
                                  : `${battery.adapter.volts.toFixed(1)} V`
                              }
                            />
                          )}
                          {battery.adapter.port != null && (
                            <List.Item.Detail.Metadata.Label title="Port" text={`Port ${battery.adapter.port}`} />
                          )}
                          {battery.adapter.profiles.length > 0 && (
                            <>
                              <List.Item.Detail.Metadata.Separator />
                              <List.Item.Detail.Metadata.Label
                                title="USB-PD Profiles"
                                text={battery.adapter.profiles
                                  .map((p) => `${p.watts} W (${p.volts} V / ${p.amps} A)`)
                                  .join(", ")}
                              />
                            </>
                          )}
                        </>
                      ) : (
                        <List.Item.Detail.Metadata.Label title="Status" text="Running on battery power" />
                      )}
                    </List.Item.Detail.Metadata>
                  }
                />
              }
            />
          </>
        ) : (
          <List.Item
            id="desktop-power"
            title="AC Power (No Internal Battery)"
            icon={{ source: Icon.Plug, tintColor: Color.Green }}
            accessories={[{ text: "Desktop Mac" }]}
            actions={
              <BatteryActions copyText={batteryCopyText} copyTitle="Copy Power Summary" onRefresh={revalidate} />
            }
            detail={
              <List.Item.Detail
                metadata={
                  <List.Item.Detail.Metadata>
                    <List.Item.Detail.Metadata.Label title="Power Source" text="AC Wall Power" />
                    <List.Item.Detail.Metadata.Label title="Note" text="Per-app energy estimates are shown below." />
                  </List.Item.Detail.Metadata>
                }
              />
            }
          />
        )}
      </List.Section>

      <List.Section title="Top Energy-Using Apps">
        {topPowerApps.map((app) => (
          <List.Item
            key={`${app.kind}:${app.name}`}
            title={app.name}
            icon={{
              source: Icon.Bolt,
              tintColor: app.power >= 5 ? Color.Red : app.power >= 1 ? Color.Orange : Color.Yellow,
            }}
            accessories={[{ text: formatWatts(app.power) }]}
            actions={
              <BatteryActions
                copyText={formatAppStatsSummary(app)}
                copyTitle="Copy App Power Stats"
                onRefresh={revalidate}
              />
            }
            detail={
              <List.Item.Detail
                metadata={
                  <List.Item.Detail.Metadata>
                    <List.Item.Detail.Metadata.Label title="App" text={app.name} />
                    <List.Item.Detail.Metadata.Label title="Power" text={formatWatts(app.power)} />
                    <List.Item.Detail.Metadata.Label title="CPU" text={formatPercent(app.cpu, 1)} />
                    <List.Item.Detail.Metadata.Label title="GPU" text={formatPercent(app.gpu, 1)} />
                    <List.Item.Detail.Metadata.Label title="Memory" text={formatBytes(app.memory, "binary")} />
                    <List.Item.Detail.Metadata.Label title="Processes" text={String(app.processes)} />
                  </List.Item.Detail.Metadata>
                }
              />
            }
          />
        ))}
      </List.Section>
    </List>
  );
}
