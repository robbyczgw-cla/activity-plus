import { execFile } from "node:child_process";
import { promisify } from "node:util";
import { getPreferenceValues, open, showToast, Toast } from "@raycast/api";
import { useCachedPromise } from "@raycast/utils";
import { APLUS_DOWNLOAD_URL, AplusError, fetchAplusSnapshot } from "./aplus-core";
import type { AplusSnapshot, ExtensionPreferences, TemperatureUnit } from "./types";

export * from "./types";
export * from "./format";
export * from "./aplus-core";

const execFileAsync = promisify(execFile);

export function getAplusPreferences(): ExtensionPreferences {
  return getPreferenceValues<ExtensionPreferences>();
}

export function getTemperatureUnit(): TemperatureUnit {
  const unit = getAplusPreferences().temperatureUnit;
  return unit === "fahrenheit" ? "fahrenheit" : "celsius";
}

export async function openActivityPlus(): Promise<void> {
  try {
    await execFileAsync("/usr/bin/open", ["-a", "Activity+"]);
  } catch {
    await showToast({
      style: Toast.Style.Failure,
      title: "Activity+ is not installed",
      message: "Download Activity+ from activityplus.xyz",
      primaryAction: {
        title: "Download Activity+",
        onAction: async (toast) => {
          await toast.hide();
          await open(APLUS_DOWNLOAD_URL);
        },
      },
    });
  }
}

export function getErrorPresentation(error: unknown): { title: string; description: string; isNotFound: boolean } {
  if (error instanceof AplusError) {
    if (error.code === "NOT_FOUND") {
      return {
        title: "Activity+ CLI (aplus) Not Found",
        description:
          "Install Activity+ from activityplus.xyz, or set a custom aplus binary path in Extension Preferences.",
        isNotFound: true,
      };
    }
    if (error.code === "TIMEOUT") {
      return {
        title: "Activity+ Sampling Timed Out",
        description: `${error.message} Try refreshing again.`,
        isNotFound: false,
      };
    }
    return {
      title: "Failed to Read Activity+ Metrics",
      description: error.detail ? `${error.message} (${error.detail})` : error.message,
      isNotFound: false,
    };
  }

  const message = error instanceof Error ? error.message : String(error);
  return {
    title: "Unexpected Error",
    description: message,
    isNotFound: false,
  };
}

export interface UseAplusSnapshotResult {
  snapshot: AplusSnapshot | undefined;
  binaryPath: string | undefined;
  isLoading: boolean;
  error: Error | undefined;
  revalidate: () => void;
}

export function useAplusSnapshot(): UseAplusSnapshotResult {
  const prefs = getAplusPreferences();
  const customPath = prefs.aplusPath?.trim() || undefined;

  const { data, isLoading, error, revalidate } = useCachedPromise(
    async (binaryOverride?: string) => fetchAplusSnapshot({ customPath: binaryOverride }),
    [customPath],
    {
      keepPreviousData: true,
    },
  );

  return {
    snapshot: data?.snapshot,
    binaryPath: data?.binaryPath,
    isLoading,
    error,
    revalidate,
  };
}
