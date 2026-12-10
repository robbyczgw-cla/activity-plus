/// <reference types="@raycast/api">

/* 🚧 🚧 🚧
 * This file is auto-generated from the extension's manifest.
 * Do not modify manually. Instead, update the `package.json` file.
 * 🚧 🚧 🚧 */

/* eslint-disable @typescript-eslint/ban-types */

type ExtensionPreferences = {
  /** aplus Binary Path - Optional custom path to the aplus CLI binary. Leave empty to auto-detect from Activity+.app, Homebrew, or PATH. */
  "aplusPath"?: string,
  /** Temperature Unit - Unit for CPU, GPU, and battery temperatures. */
  "temperatureUnit": "celsius" | "fahrenheit"
}

/** Preferences accessible in all the extension's commands */
declare type Preferences = ExtensionPreferences

declare namespace Preferences {
  /** Preferences accessible in the `system-overview` command */
  export type SystemOverview = ExtensionPreferences & {}
  /** Preferences accessible in the `top-apps` command */
  export type TopApps = ExtensionPreferences & {}
  /** Preferences accessible in the `battery-power` command */
  export type BatteryPower = ExtensionPreferences & {}
  /** Preferences accessible in the `menubar-summary` command */
  export type MenubarSummary = ExtensionPreferences & {
  /** Battery - Append battery charge percentage to the menu bar title when a battery is present. */
  "showBattery": boolean,
  /** Temperature - Append CPU temperature to the menu bar title when reported by sensors. */
  "showTemperature": boolean
}
}

declare namespace Arguments {
  /** Arguments passed to the `system-overview` command */
  export type SystemOverview = {}
  /** Arguments passed to the `top-apps` command */
  export type TopApps = {}
  /** Arguments passed to the `battery-power` command */
  export type BatteryPower = {}
  /** Arguments passed to the `menubar-summary` command */
  export type MenubarSummary = {}
}

