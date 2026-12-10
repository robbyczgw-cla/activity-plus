import { useMemo, useState } from "react";
import { Action, ActionPanel, Color, Icon, List, Keyboard } from "@raycast/api";
import {
  formatAppPrimaryMetric,
  formatAppStatsSummary,
  formatBytes,
  formatPercent,
  formatRate,
  formatWatts,
  sortApps,
  useAplusSnapshot,
  type AppEntry,
  type AppKind,
  type AppSortKey,
} from "./aplus";
import {
  AplusErrorEmptyView,
  CommandNavigationSection,
  OpenActivityPlusAction,
  PreferencesAction,
  RefreshAction,
} from "./components";

const SORT_OPTIONS: Array<{ value: AppSortKey; title: string; icon: Icon }> = [
  { value: "cpu", title: "CPU Usage", icon: Icon.ComputerChip },
  { value: "memory", title: "Memory", icon: Icon.MemoryChip },
  { value: "power", title: "Energy / Power", icon: Icon.Bolt },
  { value: "disk", title: "Disk I/O", icon: Icon.HardDrive },
  { value: "network", title: "Network I/O", icon: Icon.Globe },
  { value: "gpu", title: "GPU Usage", icon: Icon.Monitor },
];

function kindIcon(kind: AppKind): { source: Icon; tintColor: Color } {
  switch (kind) {
    case "app":
      return { source: Icon.AppWindow, tintColor: Color.Blue };
    case "tool":
      return { source: Icon.Terminal, tintColor: Color.Purple };
    case "system":
      return { source: Icon.Gear, tintColor: Color.SecondaryText };
  }
}

function kindLabel(kind: AppKind): string {
  switch (kind) {
    case "app":
      return "Application";
    case "tool":
      return "Command-Line Tool";
    case "system":
      return "macOS System";
  }
}

function AppRow({
  app,
  sortBy,
  onRefresh,
}: {
  app: AppEntry;
  sortBy: AppSortKey;
  onRefresh: () => void | Promise<unknown>;
}) {
  const primaryMetric = formatAppPrimaryMetric(app, sortBy);

  return (
    <List.Item
      id={`${app.kind}:${app.name}`}
      title={app.name}
      icon={kindIcon(app.kind)}
      keywords={[app.kind, kindLabel(app.kind)]}
      accessories={[{ text: primaryMetric }]}
      actions={
        <ActionPanel>
          <Action.CopyToClipboard title="Copy App Stats" content={formatAppStatsSummary(app)} />
          <OpenActivityPlusAction />
          <Action.CopyToClipboard title="Copy App Name" content={app.name} shortcut={Keyboard.Shortcut.Common.Copy} />
          <RefreshAction onRefresh={onRefresh} />
          <CommandNavigationSection current="top-apps" />
          <ActionPanel.Section>
            <PreferencesAction />
          </ActionPanel.Section>
        </ActionPanel>
      }
      detail={
        <List.Item.Detail
          metadata={
            <List.Item.Detail.Metadata>
              <List.Item.Detail.Metadata.Label title="App" text={app.name} />
              <List.Item.Detail.Metadata.TagList title="Type">
                <List.Item.Detail.Metadata.TagList.Item
                  text={kindLabel(app.kind)}
                  color={kindIcon(app.kind).tintColor}
                />
              </List.Item.Detail.Metadata.TagList>
              <List.Item.Detail.Metadata.Label title="Processes" text={String(app.processes)} />
              <List.Item.Detail.Metadata.Separator />
              <List.Item.Detail.Metadata.Label title="CPU" text={formatPercent(app.cpu, 1)} />
              {app.pCoreShare != null && (
                <List.Item.Detail.Metadata.Label title="P-Core Share" text={formatPercent(app.pCoreShare * 100, 0)} />
              )}
              {app.ipc != null && (
                <List.Item.Detail.Metadata.Label title="Instructions / Cycle" text={app.ipc.toFixed(2)} />
              )}
              <List.Item.Detail.Metadata.Label title="Memory" text={formatBytes(app.memory, "binary")} />
              {app.neuralMemory > 0 && (
                <List.Item.Detail.Metadata.Label
                  title="Neural Engine Memory"
                  text={formatBytes(app.neuralMemory, "binary")}
                />
              )}
              <List.Item.Detail.Metadata.Label title="GPU" text={formatPercent(app.gpu, 1)} />
              <List.Item.Detail.Metadata.Label title="Power" text={formatWatts(app.power)} />
              <List.Item.Detail.Metadata.Separator />
              <List.Item.Detail.Metadata.Label title="Disk Read" text={formatRate(app.diskRead)} />
              <List.Item.Detail.Metadata.Label title="Disk Write" text={formatRate(app.diskWrite)} />
              <List.Item.Detail.Metadata.Label title="Network In" text={formatRate(app.netIn)} />
              <List.Item.Detail.Metadata.Label title="Network Out" text={formatRate(app.netOut)} />
            </List.Item.Detail.Metadata>
          }
        />
      }
    />
  );
}

export default function TopAppsCommand() {
  const [sortBy, setSortBy] = useState<AppSortKey>("cpu");
  const { snapshot, isLoading, error, revalidate } = useAplusSnapshot();

  const sortedApps = useMemo(() => {
    if (!snapshot) return [];
    return sortApps(snapshot.apps, sortBy);
  }, [snapshot, sortBy]);

  const sortDropdown = (
    <List.Dropdown tooltip="Sort Running Apps" value={sortBy} onChange={(next) => setSortBy(next as AppSortKey)}>
      <List.Dropdown.Section title="Sort By">
        {SORT_OPTIONS.map((option) => (
          <List.Dropdown.Item key={option.value} value={option.value} title={option.title} icon={option.icon} />
        ))}
      </List.Dropdown.Section>
    </List.Dropdown>
  );

  if (!snapshot && error) {
    return (
      <List isLoading={isLoading} navigationTitle="Top Apps" searchBarAccessory={sortDropdown}>
        <AplusErrorEmptyView error={error} onRetry={revalidate} />
      </List>
    );
  }

  return (
    <List
      isLoading={isLoading}
      isShowingDetail={Boolean(snapshot && sortedApps.length > 0)}
      navigationTitle="Top Apps"
      searchBarPlaceholder="Search running apps..."
      searchBarAccessory={sortDropdown}
    >
      {snapshot ? (
        <List.Section title={`Running Apps (${sortedApps.length})`} subtitle={`${snapshot.processes} processes`}>
          {sortedApps.map((app) => (
            <AppRow key={`${app.kind}:${app.name}`} app={app} sortBy={sortBy} onRefresh={revalidate} />
          ))}
        </List.Section>
      ) : (
        <List.EmptyView
          icon={Icon.AppWindowList}
          title="Sampling Running Apps..."
          description="Activity+ collects a 2-second sample to measure live per-app rates."
        />
      )}
    </List>
  );
}
