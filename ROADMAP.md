# Roadmap

## Done
**v0.1 (24.09.2026)** — processes grouped by app; per-app CPU/memory/GPU/disk/network/energy; menu bar; CPU per core, memory, disk, network, GPU, battery, temperatures, fans; 30-day history; alerts; dev servers by project; quit/force quit; share card; per-app volume (beta); "Why is my Mac slow?"; startup items; storage by app; `aplus` CLI.

**v0.2 (25.09.2026)**
- Developer ID signing, notarization, Sparkle auto-updates
- Menu bar builder: any number of items, 11 styles, colors, labels, auto-hide, clock with time zones; panel tabs for Battery and Projects; quit from the panel
- Settings with tabs: units (°C/°F, bytes/bits), accent color, sidebar pages, Overview card order
- From Stats: CPU cluster clocks, GPU clock and power, every drive with SMART/NVMe health, full sensor list, network interfaces/Wi-Fi/router, public IP on request
- Process inspector, connections per app, sleep & battery drain, weekly report, automations, unusual-activity and memory-leak detection, freeze detection (beta)
- `aplus mcp`: read-only MCP server for AI agents

**v0.2.1–0.2.3 (25.09.2026)**
- Menu bar quick menu (modules, presets, symbols), dark screenshots, background mode that renders nothing while hidden (about 1.4 % CPU)
- Uninstall with leftovers, large and old files, disk speed test, panel editor with tiles and themes
- Privileged helper (SMAppService daemon + XPC, read-only) built and notarized
- Safety and accuracy fixes after an independent code review (0.2.3)

**v0.2.4 (26.09.2026)**
- Recording sessions with compare and CSV/JSON export; performance/efficiency cores and IPC per app; Neural Engine memory per app
- Connection quality (latency, jitter, loss; off by default); displays with held-back refresh warning; power adapter and drain-while-plugged-in alert
- Menu bar, Dock or both; settings export and import

**v0.2.5 (26.09.2026)**
- The history traces spikes to child processes (busiest processes per app, redacted command lines); alerts and sessions name the process; MCP `history` answers "what was busy around …"

**v0.2.6 (28.09.2026)**
- Charging detail: watts and percent per hour, time to full, power flow (adapter, Mac, battery, loss), negotiated USB-PD contract and offered voltages, charge sessions with curve, capacity in mAh, rated cycles, why the battery is not charging; menu bar watts; battery and adapter watts in the history; `aplus --json`/MCP

**v0.2.7 (06.10.2026)**
- Menu bar battery: bolt while charging, plug while on the adapter without charging

**v0.2.8 (06.10.2026)**
- Settings button in the main window toolbar

**v0.2.9 (07.10.2026)**
- GPU: find the app behind WindowServer's load (hide apps one at a time, measure, show them again); clock shown against the maximum

**v0.2.9.1 (07.10.2026)**
- Find the Cause keeps the focus on the app that had it, so apps that only redraw while active are not blamed on another app

**v0.3.0 (08.10.2026)**
- Why it was slow: heat, memory pressure and Wi-Fi (signal and noise) per minute in the history; call stacks of frozen apps (and freezes caught after ~6 s instead of 20 s with the window closed)
- Storage: purgeable space and APFS snapshots explained; Disk: SSD writes per app and years left at this pace; USB drives running at USB 2 speed
- Menu bar: combined item, automatically when items don't fit next to the notch
- VPN drop alert; Neural Engine power where the Mac reports it

**v0.3.1 (08.10.2026)**
- Localized into German, French, Spanish, Italian, Portuguese (Brazil), Japanese and Simplified Chinese, with locale-formatted numbers

**v0.4.0 (10.10.2026)**
- Storage overhaul: Explore (home/drive size map with treemap and growth tracking), System Data breakdown, Clean up (safe trash flow, open apps protected), Biggest (live filter query), Duplicates (content hash)
- Notch overlay & live hints on notched Macs
- Why is it slow: app crash summaries, Spotlight indexing cost + rebuild, fan spin-ups, leftover startup items
- Time Machine backup status & overdue alert, security checks (FileVault, SIP, Gatekeeper, firewall), mic/camera usage, Apple network quality test, pause/resume process, text size & density settings

**v0.4.1 (10.10.2026)**
- Menu bar visibility fixes across sleep, lock screen and full-screen apps; resizable Settings window; Homebrew `brew trust` note

**v0.5.0 (28.10.2026)**
- Other Macs and servers: read-only Mac sharing (Bonjour, 6-digit pairing code, Keychain tokens) and Linux/server monitoring via Prometheus `node_exporter`
- Background diagnosis: 30-day slow moments with top causes, wakes while asleep from the power log, apps stopped by macOS from the system log, history markers
- Scheduled Mac check-up (weekly / bi-weekly / monthly read-only report)
- Wi-Fi channel scan around you, iCloud Drive sync status, desktop WidgetKit widgets, generic multi-cluster CPU topology, 19 read-only MCP tools, helper health ping

**v0.6.0 (10.12.2026)**
- Universal build (`arm64` + `x86_64`) for Apple silicon and Intel Macs (macOS 15+)
- Menu bar item for any single hardware sensor (with picker, pin button in Sensors, sparkline and threshold)
- Live sleep assertions (`pmset -g assertions`) on the Sleep page and multi-year battery health ledger (manufacture date, age, daily mAh/health/cycle history)
- Network data usage per Wi-Fi SSID and interface (Today, 7 days, 30 days, 90-day SQLite daily totals, VPN deduplication)
- Optional local read-only web dashboard (`aplus serve`) with Sparklines, sortable apps, history charts and optional token auth
- USB & Thunderbolt topology tree (link speeds, current draw, bottleneck warnings) and dedicated external UPS status
- Raycast extension (`raycast/`) on top of `aplus --json` and 24 read-only MCP tools

**v0.7.0**
- New Overview: a verdict in words and every reading on one shared time axis; pointing at a moment shows what all of them read then
- ⌘K search for pages, apps and actions; ⌘1–9 for pages; three-step welcome on a new Mac
- Shorter sidebar (related pages share tabs), calmer cards, figures and chart in one card, VoiceOver labels
- About three quarters less CPU with the window open (15 % → 4 % on an M1 Max)
- Fixed: memory kills were blamed on the largest app instead of the one macOS ended; "unusual" alerts for trifles; Wi-Fi counted as Ethernet on German Macs; untranslated texts and dialogs

## Next
- [ ] CPU power: find a documented source (IOReport's CPU energy channels read 0 on macOS 27)
- [ ] Privileged helper & daily-use checks (per-app volume, freeze detection, accessory batteries)
