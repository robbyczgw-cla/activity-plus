# Activity+ for Raycast

Monitor macOS CPU, memory, GPU, disk I/O, network I/O, battery/power, temperatures, fans, and running apps directly from Raycast using the `aplus` CLI bundled with [Activity+](https://activityplus.xyz).

All commands are read-only. They read live snapshots via `aplus --json` and can open the Activity+ app.

## Commands

- **System Overview** — Live view of CPU, memory (used/total/pressure/swap), GPU, disk I/O, network I/O, battery/power, temperatures/fans, and running process counts.
- **Top Apps** — Searchable, sortable list of running apps, tools, and system daemons sorted by CPU, Memory, Power, Disk I/O, Network I/O, or GPU, with a metadata panel and copy actions.
- **Battery & Power** — Charge state, health, cycle count, capacity (mAh), system and battery power flow, USB-C/MagSafe adapter details, and top energy-using apps.
- **Menu Bar Monitor** — Compact Raycast menu bar item showing CPU and memory (plus optional battery percentage and CPU temperature) with a dropdown of the top 5 apps and quick links. Refreshes every minute in the background.

## Requirements

- macOS with [Activity+](https://activityplus.xyz/#download) installed (or `aplus` installed via Homebrew or `PATH`).
- [Raycast](https://www.raycast.com).

The extension automatically searches for `aplus` in:
1. Custom **aplus Binary Path** preference (if configured)
2. `/Applications/Activity+.app/Contents/Resources/aplus` and `/Applications/Activity+.app/Contents/MacOS/aplus`
3. `~/Applications/Activity+.app/Contents/Resources/aplus` and `~/Applications/Activity+.app/Contents/MacOS/aplus`
4. `/opt/homebrew/bin/aplus` and `/usr/local/bin/aplus`
5. `PATH`

## Development

```bash
cd raycast
npm install
npm run dev
```

### Scripts

- `npm run dev` — Run the extension in Raycast development mode (`ray develop`)
- `npm run build` — Build the production bundle into `dist/` (`ray build -e dist`)
- `npm run typecheck` — Run TypeScript type checking (`tsc --noEmit`)
- `npm run lint` — Run Raycast ESLint checks (`ray lint`)
- `npm test` — Run unit tests (`node --test`)

Before publishing to the Raycast Store (`npm run publish`), set `"author"` in `package.json` to your registered Raycast Store username.
