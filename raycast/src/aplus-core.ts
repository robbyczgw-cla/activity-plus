import { execFile } from "node:child_process";
import { accessSync, constants as fsConstants } from "node:fs";
import { homedir } from "node:os";
import path from "node:path";
import { promisify } from "node:util";
import type { AplusSnapshot } from "./types";

const execFileAsync = promisify(execFile);

export const APLUS_DOWNLOAD_URL = "https://activityplus.xyz/#download";
export const DEFAULT_TIMEOUT_MS = 15_000;
const MAX_BUFFER_BYTES = 8 * 1024 * 1024;

export type AplusErrorCode = "NOT_FOUND" | "TIMEOUT" | "EXEC_FAILED" | "INVALID_JSON";

export class AplusError extends Error {
  readonly code: AplusErrorCode;
  readonly searchedPaths?: string[];
  readonly detail?: string;

  constructor(code: AplusErrorCode, message: string, options?: { searchedPaths?: string[]; detail?: string }) {
    super(message);
    this.name = "AplusError";
    this.code = code;
    this.searchedPaths = options?.searchedPaths;
    this.detail = options?.detail;
  }
}

export function defaultIsExecutable(candidate: string): boolean {
  try {
    accessSync(candidate, fsConstants.X_OK);
    return true;
  } catch {
    return false;
  }
}

export function expandTilde(filePath: string, homeDir: string): string {
  if (filePath === "~") return homeDir;
  if (filePath.startsWith("~/")) return path.join(homeDir, filePath.slice(2));
  return filePath;
}

export function getCandidateBinaryPaths(options?: {
  customPath?: string;
  envPath?: string;
  homeDir?: string;
}): string[] {
  const home = options?.homeDir ?? homedir();
  const candidates: string[] = [];

  const trimmedCustom = options?.customPath?.trim();
  if (trimmedCustom) {
    candidates.push(expandTilde(trimmedCustom, home));
  }

  candidates.push(
    "/Applications/Activity+.app/Contents/Resources/aplus",
    "/Applications/Activity+.app/Contents/MacOS/aplus",
    path.join(home, "Applications/Activity+.app/Contents/Resources/aplus"),
    path.join(home, "Applications/Activity+.app/Contents/MacOS/aplus"),
    "/opt/homebrew/bin/aplus",
    "/usr/local/bin/aplus",
  );

  const envPath = options?.envPath ?? process.env.PATH ?? "";
  for (const dir of envPath.split(path.delimiter)) {
    const trimmed = dir.trim();
    if (!trimmed) continue;
    candidates.push(path.join(trimmed, "aplus"));
  }

  // Deduplicate while preserving search priority.
  return [...new Set(candidates)];
}

export function resolveAplusBinary(options?: {
  customPath?: string;
  envPath?: string;
  homeDir?: string;
  isExecutable?: (candidate: string) => boolean;
}): { path: string | null; searched: string[] } {
  const check = options?.isExecutable ?? defaultIsExecutable;
  const searched = getCandidateBinaryPaths(options);

  for (const candidate of searched) {
    if (check(candidate)) {
      return { path: candidate, searched };
    }
  }

  return { path: null, searched };
}

function isObjectRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

export function parseAplusSnapshot(raw: string): AplusSnapshot {
  let parsed: unknown;
  try {
    parsed = JSON.parse(raw);
  } catch (error) {
    const detail = error instanceof Error ? error.message : String(error);
    throw new AplusError("INVALID_JSON", "aplus returned invalid JSON.", { detail });
  }

  if (!isObjectRecord(parsed)) {
    throw new AplusError("INVALID_JSON", "aplus JSON root must be an object.");
  }

  const { cpu, memory, apps, processes, restricted } = parsed;
  if (
    !isObjectRecord(cpu) ||
    typeof cpu.user !== "number" ||
    typeof cpu.system !== "number" ||
    !Array.isArray(cpu.cores)
  ) {
    throw new AplusError("INVALID_JSON", "aplus JSON is missing valid cpu fields.");
  }

  if (
    !isObjectRecord(memory) ||
    typeof memory.total !== "number" ||
    typeof memory.used !== "number" ||
    typeof memory.pressure !== "string"
  ) {
    throw new AplusError("INVALID_JSON", "aplus JSON is missing valid memory fields.");
  }

  if (!Array.isArray(apps)) {
    throw new AplusError("INVALID_JSON", "aplus JSON is missing the apps array.");
  }

  if (typeof processes !== "number" || typeof restricted !== "number") {
    throw new AplusError("INVALID_JSON", "aplus JSON is missing process counts.");
  }

  return parsed as unknown as AplusSnapshot;
}

export async function fetchAplusSnapshot(options?: {
  customPath?: string;
  timeoutMs?: number;
  envPath?: string;
  homeDir?: string;
  isExecutable?: (candidate: string) => boolean;
}): Promise<{ snapshot: AplusSnapshot; binaryPath: string }> {
  const { path: binaryPath, searched } = resolveAplusBinary({
    customPath: options?.customPath,
    envPath: options?.envPath,
    homeDir: options?.homeDir,
    isExecutable: options?.isExecutable,
  });

  if (!binaryPath) {
    throw new AplusError(
      "NOT_FOUND",
      "Activity+ CLI (aplus) was not found. Install Activity+ or configure a custom aplus binary path in Extension Preferences.",
      { searchedPaths: searched },
    );
  }

  const timeoutMs = options?.timeoutMs ?? DEFAULT_TIMEOUT_MS;

  try {
    const { stdout } = await execFileAsync(binaryPath, ["--json"], {
      timeout: timeoutMs,
      maxBuffer: MAX_BUFFER_BYTES,
      encoding: "utf8",
    });
    const snapshot = parseAplusSnapshot(stdout);
    return { snapshot, binaryPath };
  } catch (error) {
    if (error instanceof AplusError) {
      throw error;
    }

    const err = error as NodeJS.ErrnoException & { killed?: boolean; signal?: string; stderr?: string };
    if (err.code === "ENOENT") {
      throw new AplusError("NOT_FOUND", `aplus binary not found at ${binaryPath}.`, { searchedPaths: searched });
    }
    if (err.killed || err.signal === "SIGTERM" || err.code === "ETIMEDOUT") {
      throw new AplusError("TIMEOUT", `aplus timed out after ${Math.round(timeoutMs / 1000)}s.`, {
        detail: err.stderr?.trim() || err.message,
      });
    }
    throw new AplusError("EXEC_FAILED", `Failed to run aplus: ${err.message}`, {
      detail: err.stderr?.trim() || err.message,
    });
  }
}
