import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import path from "node:path";
import test from "node:test";
import {
  AplusError,
  expandTilde,
  fetchAplusSnapshot,
  getCandidateBinaryPaths,
  parseAplusSnapshot,
  resolveAplusBinary,
} from "../src/aplus-core";
import {
  buildMenuBarTitle,
  deriveCpuTotal,
  deriveDiskRates,
  deriveMemoryPercent,
  deriveNetworkRates,
  formatAppPrimaryMetric,
  formatAppStatsSummary,
  formatBytes,
  formatDuration,
  formatPercent,
  formatRate,
  formatRpm,
  formatTemp,
  formatWatts,
  sortApps,
} from "../src/format";

const fixturesDir = path.resolve(process.cwd(), "test", "fixtures");
const fullFixtureRaw = readFileSync(path.join(fixturesDir, "aplus-snapshot.json"), "utf8");
const legacyFixtureRaw = readFileSync(path.join(fixturesDir, "aplus-legacy-snapshot.json"), "utf8");

test("parseAplusSnapshot parses full v0.6 aplus --json payload", () => {
  const snapshot = parseAplusSnapshot(fullFixtureRaw);

  assert.equal(snapshot.processes, 585);
  assert.equal(snapshot.restricted, 190);
  assert.equal(snapshot.apps.length, 5);
  assert.equal(snapshot.cpu.cores.length, 10);
  assert.deepEqual(snapshot.cpu.loadAverage, [2.84, 2.51, 2.19]);
  assert.equal(snapshot.memory.pressure, "Normal");
  assert.equal(snapshot.gpu?.name, "Apple M-Series GPU");
  assert.equal(snapshot.gpu?.utilization, 18.4);
  assert.equal(snapshot.disk?.volumeName, "Macintosh HD");
  assert.equal(snapshot.network?.inRate, 786200);
  assert.equal(snapshot.sensors?.cpuTemperature, 51.2);
  assert.equal(snapshot.sensors?.fans.length, 2);
  assert.equal(snapshot.thermal, "Normal");
  assert.equal(snapshot.uptime, 266400);
  assert.equal(snapshot.battery?.percent, 78);
  assert.equal(snapshot.battery?.charging, true);
  assert.equal(snapshot.battery?.adapter?.rated_watts, 96);
});

test("parseAplusSnapshot supports legacy v0.5 JSON and desktop Macs without battery", () => {
  const snapshot = parseAplusSnapshot(legacyFixtureRaw);

  assert.equal(snapshot.battery, null);
  assert.equal(snapshot.gpu, undefined);
  assert.equal(snapshot.disk, undefined);
  assert.equal(snapshot.network, undefined);
  assert.equal(snapshot.sensors, undefined);

  assert.deepEqual(deriveDiskRates(snapshot), { readRate: 204800, writeRate: 102400 });
  assert.deepEqual(deriveNetworkRates(snapshot), { inRate: 5000, outRate: 2500 });
  assert.equal(buildMenuBarTitle(snapshot, { showBattery: true, showTemperature: true }), "CPU 12% · 11.0 GB");
});

test("parseAplusSnapshot rejects malformed or incomplete JSON", () => {
  assert.throws(() => parseAplusSnapshot("not json"), (err: unknown) => {
    assert.ok(err instanceof AplusError);
    assert.equal(err.code, "INVALID_JSON");
    return true;
  });

  assert.throws(() => parseAplusSnapshot("[]"), (err: unknown) => {
    assert.ok(err instanceof AplusError);
    assert.equal(err.code, "INVALID_JSON");
    return true;
  });

  assert.throws(
    () => parseAplusSnapshot(JSON.stringify({ cpu: { user: 1, system: 2, cores: [] } })),
    (err: unknown) => {
      assert.ok(err instanceof AplusError);
      assert.equal(err.code, "INVALID_JSON");
      return true;
    },
  );
});

test("resolveAplusBinary prioritizes custom path, app bundle, Homebrew, and PATH", () => {
  const homeDir = "/Users/example";

  const customResolved = resolveAplusBinary({
    customPath: "~/bin/aplus-custom",
    homeDir,
    envPath: "/usr/bin",
    isExecutable: (candidate) => candidate === "/Users/example/bin/aplus-custom",
  });
  assert.equal(customResolved.path, "/Users/example/bin/aplus-custom");

  const bundleResources = resolveAplusBinary({
    homeDir,
    envPath: "/opt/homebrew/bin:/usr/bin",
    isExecutable: (candidate) =>
      candidate === "/Applications/Activity+.app/Contents/Resources/aplus" ||
      candidate === "/opt/homebrew/bin/aplus",
  });
  assert.equal(bundleResources.path, "/Applications/Activity+.app/Contents/Resources/aplus");

  const bundleMacOS = resolveAplusBinary({
    homeDir,
    envPath: "/usr/bin",
    isExecutable: (candidate) => candidate === "/Applications/Activity+.app/Contents/MacOS/aplus",
  });
  assert.equal(bundleMacOS.path, "/Applications/Activity+.app/Contents/MacOS/aplus");

  const homebrew = resolveAplusBinary({
    homeDir,
    envPath: "/usr/bin",
    isExecutable: (candidate) => candidate === "/opt/homebrew/bin/aplus",
  });
  assert.equal(homebrew.path, "/opt/homebrew/bin/aplus");

  const fromEnvPath = resolveAplusBinary({
    homeDir,
    envPath: "/custom/tools:/usr/bin",
    isExecutable: (candidate) => candidate === "/custom/tools/aplus",
  });
  assert.equal(fromEnvPath.path, "/custom/tools/aplus");

  const missing = resolveAplusBinary({
    homeDir,
    envPath: "/usr/bin",
    isExecutable: () => false,
  });
  assert.equal(missing.path, null);
  assert.ok(missing.searched.includes("/Applications/Activity+.app/Contents/Resources/aplus"));
  assert.ok(missing.searched.includes("/opt/homebrew/bin/aplus"));
});

test("getCandidateBinaryPaths deduplicates repeated paths and expandTilde expands ~", () => {
  assert.equal(expandTilde("~", "/Users/example"), "/Users/example");
  assert.equal(expandTilde("~/Tools/aplus", "/Users/example"), "/Users/example/Tools/aplus");
  assert.equal(expandTilde("/usr/local/bin/aplus", "/Users/example"), "/usr/local/bin/aplus");

  const candidates = getCandidateBinaryPaths({
    customPath: "/opt/homebrew/bin/aplus",
    envPath: "/opt/homebrew/bin:/usr/local/bin",
    homeDir: "/Users/example",
  });
  assert.equal(candidates[0], "/opt/homebrew/bin/aplus");
  assert.equal(new Set(candidates).size, candidates.length);
});

test("fetchAplusSnapshot throws NOT_FOUND when binary cannot be located", async () => {
  await assert.rejects(
    () =>
      fetchAplusSnapshot({
        homeDir: "/Users/example",
        envPath: "/usr/bin",
        isExecutable: () => false,
      }),
    (err: unknown) => {
      assert.ok(err instanceof AplusError);
      assert.equal(err.code, "NOT_FOUND");
      assert.ok(Array.isArray(err.searchedPaths) && err.searchedPaths.length > 0);
      return true;
    },
  );
});

test("formatting helpers match Activity+ conventions", () => {
  assert.equal(formatBytes(0), "0 B");
  assert.equal(formatBytes(1024, "binary"), "1.00 kB");
  assert.equal(formatBytes(1024 ** 3 * 16, "binary"), "16.0 GB");
  assert.equal(formatBytes(1_000_000_000 * 500, "decimal"), "500 GB");

  assert.equal(formatRate(0), "0 B/s");
  assert.equal(formatRate(1500), "1.50 kB/s");
  assert.equal(formatRate(12_500_000), "12.5 MB/s");

  assert.equal(formatWatts(null), "—");
  assert.equal(formatWatts(4.26), "4.3 W");
  assert.equal(formatWatts(24.7), "25 W");
  assert.equal(formatWatts(-15.7, { signed: true }), "-16 W");
  assert.equal(formatWatts(34.6, { signed: true }), "+35 W");
  assert.equal(formatWatts(0, { signed: true }), "0.0 W");

  assert.equal(formatPercent(21.54, 1), "21.5%");
  assert.equal(formatPercent(87, 0), "87%");
  assert.equal(formatPercent(null), "—");

  assert.equal(formatTemp(51.2, "celsius", 1), "51.2 °C");
  assert.equal(formatTemp(0, "fahrenheit", 0), "32 °F");
  assert.equal(formatTemp(100, "fahrenheit", 0), "212 °F");
  assert.equal(formatTemp(null), "—");

  assert.equal(formatDuration(2520), "42m");
  assert.equal(formatDuration(11520), "3h 12m");
  assert.equal(formatDuration(266400), "3d 2h");
  assert.equal(formatDuration(null), "—");

  assert.equal(formatRpm(0), "0 RPM (Off)");
  assert.equal(formatRpm(1450), "1,450 RPM");
  assert.equal(formatRpm(null), "—");
});

test("sortApps and summary helpers operate accurately on fixture data", () => {
  const snapshot = parseAplusSnapshot(fullFixtureRaw);

  assert.equal(deriveCpuTotal(snapshot), 21.5);
  assert.equal(Math.round(deriveMemoryPercent(snapshot)), 59);

  assert.equal(sortApps(snapshot.apps, "cpu")[0]?.name, "Xcode");
  assert.equal(sortApps(snapshot.apps, "memory")[0]?.name, "Safari");
  assert.equal(sortApps(snapshot.apps, "power")[0]?.name, "Xcode");
  assert.equal(sortApps(snapshot.apps, "disk")[0]?.name, "Xcode");
  assert.equal(sortApps(snapshot.apps, "network")[0]?.name, "node");
  assert.equal(sortApps(snapshot.apps, "gpu")[0]?.name, "Safari");

  const xcode = snapshot.apps[0];
  assert.equal(formatAppPrimaryMetric(xcode, "cpu"), "64.2%");
  assert.equal(formatAppPrimaryMetric(xcode, "memory"), "4.00 GB");
  assert.equal(formatAppPrimaryMetric(xcode, "power"), "6.4 W");

  const summary = formatAppStatsSummary(xcode);
  assert.match(summary, /Xcode \(app, 18 processes\)/);
  assert.match(summary, /P-Core Share: 88%/);
  assert.match(summary, /IPC: 2\.31/);

  assert.equal(
    buildMenuBarTitle(snapshot, { showBattery: true, showTemperature: true, temperatureUnit: "celsius" }),
    "CPU 22% · 19.0 GB · ⚡78% · 51 °C",
  );
  assert.equal(
    buildMenuBarTitle(snapshot, { showBattery: false, showTemperature: true, temperatureUnit: "fahrenheit" }),
    "CPU 22% · 19.0 GB · 124 °F",
  );
});
