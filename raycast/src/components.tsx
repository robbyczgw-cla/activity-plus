import {
  Action,
  ActionPanel,
  Color,
  Icon,
  launchCommand,
  LaunchType,
  List,
  openExtensionPreferences,
  Keyboard,
} from "@raycast/api";
import { APLUS_DOWNLOAD_URL, getErrorPresentation, openActivityPlus } from "./aplus";

export function OpenActivityPlusAction() {
  return (
    <Action
      title="Open Activity+"
      icon={Icon.AppWindow}
      shortcut={Keyboard.Shortcut.Common.OpenWith}
      onAction={() => void openActivityPlus()}
    />
  );
}

export function RefreshAction({ onRefresh }: { onRefresh: () => void | Promise<unknown> }) {
  return (
    <Action
      title="Refresh Snapshot"
      icon={Icon.ArrowClockwise}
      shortcut={Keyboard.Shortcut.Common.Refresh}
      onAction={() => void onRefresh()}
    />
  );
}

export function PreferencesAction() {
  return (
    <Action
      title="Open Extension Preferences"
      icon={Icon.Gear}
      shortcut={{ modifiers: ["cmd", "shift"], key: "," }}
      onAction={() => void openExtensionPreferences()}
    />
  );
}

export function CommandNavigationSection({ current }: { current: "system-overview" | "top-apps" | "battery-power" }) {
  return (
    <ActionPanel.Section title="Switch View">
      {current !== "system-overview" && (
        <Action
          title="Open System Overview"
          icon={Icon.Gauge}
          onAction={() => void launchCommand({ name: "system-overview", type: LaunchType.UserInitiated })}
        />
      )}
      {current !== "top-apps" && (
        <Action
          title="Open Top Apps"
          icon={Icon.AppWindowList}
          onAction={() => void launchCommand({ name: "top-apps", type: LaunchType.UserInitiated })}
        />
      )}
      {current !== "battery-power" && (
        <Action
          title="Open Battery & Power"
          icon={Icon.BatteryCharging}
          onAction={() => void launchCommand({ name: "battery-power", type: LaunchType.UserInitiated })}
        />
      )}
    </ActionPanel.Section>
  );
}

export function AplusErrorEmptyView({ error, onRetry }: { error: unknown; onRetry: () => void | Promise<unknown> }) {
  const { title, description, isNotFound } = getErrorPresentation(error);
  return (
    <List.EmptyView
      icon={{ source: isNotFound ? Icon.Download : Icon.ExclamationMark, tintColor: Color.Orange }}
      title={title}
      description={description}
      actions={
        <ActionPanel>
          {isNotFound ? (
            <Action.OpenInBrowser title="Download Activity+" url={APLUS_DOWNLOAD_URL} icon={Icon.Download} />
          ) : (
            <RefreshAction onRefresh={onRetry} />
          )}
          <PreferencesAction />
          {isNotFound ? (
            <RefreshAction onRefresh={onRetry} />
          ) : (
            <Action.OpenInBrowser title="Download Activity+" url={APLUS_DOWNLOAD_URL} icon={Icon.Download} />
          )}
        </ActionPanel>
      }
    />
  );
}

export function pressureColor(pressure: string): Color {
  const normalized = pressure.toLowerCase();
  if (normalized.includes("critical")) return Color.Red;
  if (normalized.includes("elevated") || normalized.includes("warn")) return Color.Orange;
  return Color.Green;
}

export function thermalColor(thermal: string): Color {
  const normalized = thermal.toLowerCase();
  if (normalized === "critical") return Color.Red;
  if (normalized === "hot" || normalized === "serious") return Color.Orange;
  if (normalized === "warm" || normalized === "fair") return Color.Yellow;
  return Color.Green;
}

export function batteryColor(percent: number, charging: boolean): Color {
  if (charging) return Color.Green;
  if (percent <= 15) return Color.Red;
  if (percent <= 30) return Color.Orange;
  return Color.Green;
}
