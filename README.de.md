<p align="center"><img src="docs/media/banner.png" alt="Activity+ — Which app is slowing your Mac down?" width="900"></p>

<p align="center">
  <a href="https://activityplus.xyz"><b>Website</b></a> &nbsp;·&nbsp;
  <a href="https://activityplus.xyz/#download"><b>Download</b></a> &nbsp;·&nbsp;
  <a href="https://activityplus.xyz/assets/video/activityplus-trailer.mp4"><b>Film ansehen (1 Min.)</b></a> &nbsp;·&nbsp;
  <a href="README.md">English</a>
</p>

<p align="center">
  <img alt="macOS 15+" src="https://img.shields.io/badge/macOS-15%2B-15172B">
  <img alt="Universal (Apple silicon + Intel)" src="https://img.shields.io/badge/Universal-Apple%20silicon%20%2B%20Intel-3E6BFF">
  <img alt="Notarisiert" src="https://img.shields.io/badge/notarisiert-Apple-26A862">
  <img alt="MIT" src="https://img.shields.io/badge/Lizenz-MIT-8B5CF6">
</p>

# Activity+

**Ein Systemmonitor für macOS, der sagt, welche App verantwortlich ist – und was man dagegen tun kann.**

Die Aktivitätsanzeige listet rund 900 Prozesse. Activity+ fasst sie zu den rund 80 Apps zusammen, die Sie kennen, speichert 30 Tage Verlauf, warnt, wenn sich eine App danebenbenimmt, erklärt, warum der Mac langsam ist, und sitzt in einer Menüleiste, die Sie selbst zusammenstellen. Alle Daten bleiben auf dem Mac.

<p align="center"><img src="docs/media/fold.gif" alt="Prozesse falten sich zu den Apps, zu denen sie gehören" width="720"></p>

## Neu in 0.6

- **Universal-Binary (Apple silicon & Intel).** Activity+ läuft jetzt nativ auf Apple-silicon- und Intel-Macs ab macOS 15.
- **Jeder Einzelsensor in der Menüleiste.** Hefte jeden Temperatur-, Lüfter-, Leistungs-, Spannungs- oder Stromsensor direkt aus der Sensorliste oder über Einstellungen → Menüleiste an.
- **Live-Wachhalter & mehrjähriger Batterie-Verlauf.** Zeigt live, welche App deinen Mac gerade wach hält, und dokumentiert Herstellungsdatum, Alter und Kapazität (mAh) deiner Batterie über Jahre.
- **Datenverbrauch pro WLAN & Schnittstelle.** Tagessummen für Heute, 7 Tage und 30 Tage – ohne doppelte Zählung von VPN-Traffic.
- **USB-/Thunderbolt-Topologie & USV-Status.** Zeigt verbundene Hubs, Docks, ausgehandelte Link-Geschwindigkeiten sowie externe USB-USVs getrennt von der Mac-Batterie.
- **Lokales Web-Dashboard & Raycast-Extension.** `aplus serve` startet ein lokales Read-only-Web-Dashboard, dazu gibt es eine neue Raycast-Extension in `raycast/` und 24 Read-only-Tools im MCP-Server.

Alle Änderungen stehen in den [Release Notes](docs/release-notes/v0.6.0.md) (englisch).

## Download

Die aktuelle notarisierte Version gibt es auf **[activityplus.xyz](https://activityplus.xyz/#download)**. Entpacken, **Activity+.app** in den Programme-Ordner ziehen und öffnen. Updates kommen einmal am Tag automatisch; das lässt sich in den Einstellungen abschalten.

Oder mit [Homebrew](https://github.com/robbyczgw-cla/homebrew-tap):

```sh
brew trust --cask robbyczgw-cla/tap/activity-plus
brew install robbyczgw-cla/tap/activity-plus
```

Homebrew lädt Casks nur aus Taps, denen Sie vertrauen – daher die erste Zeile. Damit liegt auch das Kommandozeilen-Tool `aplus` im Pfad.

Voraussetzung ist ein Mac mit Apple silicon oder Intel und macOS 15 Sequoia oder neuer. Entwickelt und getestet auf Apple silicon (M1 Max & M4). Die App folgt der Sprache Ihres Macs: Deutsch, Englisch, Französisch, Spanisch, Italienisch, Portugiesisch (Brasilien), Japanisch oder vereinfachtes Chinesisch.

## Was es kann

### Sehen, welche App verantwortlich ist
- **Prozesse nach App gruppiert.** Aus den Hilfsprozessen von Chrome wird eine Chrome-Zeile. Activity+ nutzt dieselbe „verantwortlicher Prozess“-Information wie macOS für Berechtigungsabfragen: `node`, im Terminal gestartet, zählt zum Terminal, MCP-Server zählen zur App, die sie gestartet hat.
- **CPU, Speicher, GPU, Festplatte, Netzwerk und Energie pro App.** Energie wird in Watt aus den Zählern des Kernels gemessen, GPU-Zeit pro App aus dem Metal-Treiber.
- **Prozess-Inspektor.** Doppelklick auf einen Prozess zeigt Befehlszeile, Arbeitsordner, wer ihn gestartet hat, wer ihn signiert hat (und ob er notarisiert ist), offene Dateien und Netzwerkverbindungen.
- **Verbindungen.** Mit welchen Servern jede App gerade spricht. Hostnamen werden nur nachgeschlagen, wenn Sie das einschalten.
- **Leistungs- oder Effizienzkerne.** Pro App, wie viel der Rechenzeit auf Leistungskernen läuft und wie viele Befehle pro Takt sie schafft (IPC).
- **Neural-Engine-Speicher pro App**, damit Core ML und lokale Modelle sichtbar werden, statt sich hinter der GPU-Anzeige zu verstecken.

![CPU](docs/screenshots/metric-memory.jpg)

### Hardware
- CPU pro Kern (Effizienz- und Leistungskerne), **Takt pro Cluster**, Last, Temperaturzustand.
- Speicherdruck, Swap, Komprimierung.
- GPU-Auslastung, Takt (im Verhältnis zum Höchsttakt) und Leistung. **Die App hinter WindowServer finden**: Die meisten Apps zeichnen über WindowServer, ihre GPU-Last erscheint deshalb unter dessen Namen. Activity+ blendet Ihre Apps nacheinander für ein paar Sekunden aus, misst, wie stark die GPU-Zeit von WindowServer sinkt, und blendet sie wieder ein.
- **Alle Laufwerke** mit freiem Platz, Durchsatz, SMART-Status sowie NVMe-Verschleiß, -Temperatur, Betriebsstunden und geschriebenen Daten. Welche Apps am meisten auf die SSD schreiben und wie viele Jahre sie bei diesem Tempo hält, nach dem Verschleißzähler des Laufwerks selbst. Eine Warnung, wenn ein USB-Laufwerk USB 3 kann, aber nur mit USB-2-Tempo läuft (meist liegt es am Kabel).
- Netzwerk-Durchsatz, Schnittstellen, Adressen, WLAN-Signal, Rauschen, Kanal und Verbindungsgeschwindigkeit. Die öffentliche IP wird nur auf Klick abgefragt. Ein Netzwerk-Qualitätstest mit Apples eigenem `networkQuality` läuft auf Klick, und ein WLAN-Scan zeigt, wie voll Ihr Kanal ist (nur dafür fragt er nach dem Ortungsdienst).
- **Backup und Sicherheit**: wann Time Machine zuletzt gesichert hat (mit Warnung nach sieben Tagen), FileVault, Systemintegritätsschutz, Gatekeeper und Firewall, und welche App gerade Mikrofon oder Kamera nutzt.
- **Verbindungsqualität** (aus, bis Sie sie einschalten): Latenz, Jitter und Paketverlust zum Router alle 30 Sekunden, im Verlauf gespeichert – so lässt sich eine wackelige von einer langsamen Verbindung unterscheiden.
- **Bildschirme**: Bildrate, Auflösung, HDR und ProMotion pro Bildschirm, mit Warnung, wenn ein Kabel oder Dock einen Monitor unter seiner möglichen Bildrate hält.
- **Alle Sensoren**: mehrere hundert Temperaturen, Spannungen, Ströme und Leistungswerte, dazu die Lüfter.
- Akku-Zustand in mAh (jetzt, voll, neu) und Ladezyklen im Verhältnis zur Auslegung. Beim Laden: Watt und Prozent pro Stunde, Zeit bis voll, wohin die Leistung des Netzteils geht (Mac, Akku, Wandlerverlust), die mit dem Netzteil ausgehandelte Spannung und Stromstärke, die Ladekurve und warum der Akku nicht lädt (voll, optimiertes Laden, Ladelimit, Temperatur, Netzteil zu schwach). Eine Warnung, wenn der Akku trotz Kabel leerer wird. Dazu die Akkus von AirPods, Magic Mouse, Keyboard und Trackpad.

![Festplatte](docs/screenshots/metric-disk.jpg)

### Eine Menüleiste, wie Sie sie wollen
Beliebig viele Menüleisten-Einträge. Jeder zeigt eine Sache (CPU, Speicher, GPU, Festplatte, Netzwerk, Temperatur, Lüfter, Akku, Leistung oder eine Uhr mit Zeitzonen) in einem von elf Stilen: Wert, Beschriftung und Wert, Liniendiagramm, Balkendiagramm, Balken pro Kern, Ring, Tacho, Punkt, Up/Down-Geschwindigkeit, Akku oder Symbol. Farben passen sich der Menüleiste an, gehen mit der Last von Grün nach Rot oder folgen einer selbst gewählten Farbe. Ein Eintrag kann sich ausblenden, bis sein Wert hoch ist, und ein Akku-Eintrag kann statt der Prozent die Ladeleistung in Watt zeigen. Lädt der Mac, erscheint ein Blitz im Akku-Symbol; ein Stecker zeigt, dass er am Netzteil hängt, ohne zu laden. Ein Rechtsklick auf einen Eintrag schaltet Module ein und aus, wählt eine Voreinstellung (minimal, ausgewogen, alles) oder setzt Symbole vor die Werte; ein Klick öffnet ein kompaktes Panel auf dem passenden Reiter. Passen die Einträge nicht neben die Notch, werden sie zu einem zusammengefasst (oder immer, wenn Sie das möchten); ein Klick auf einen Wert öffnet weiterhin seinen Reiter. **Die Notch selbst** zeigt Live-Werte, wenn der Zeiger auf ihr ruht, und kurze Hinweise klappen herunter, wenn der Speicher knapp wird, der Mac heiß wird, eine App hängt oder das Netzteil angesteckt wird.

<p align="center"><img src="docs/media/menubar.gif" alt="Menüleisten-Einträge erscheinen nacheinander" width="720"></p>

![Menüleisten-Stile](docs/screenshots/widgets-dark.png)

<p>
<img src="docs/screenshots/menubar-panel.png" width="360" alt="Menüleisten-Panel">
<img src="docs/screenshots/settings-menuBar.png" width="480" alt="Menüleisten-Einstellungen">
</p>

Alles, was spürbar CPU kostet, hat einen eigenen Schalter unter **Einstellungen → Leistung**; nur mit der Menüleiste braucht Activity+ etwa 1,4 % eines Kerns.

Auch der Rest lässt sich einstellen: Textgröße und Dichte des Fensters, die Seite beim Öffnen, wie viele Minuten die Diagramme zeigen, welche Seiten die Seitenleiste zeigt, welche Übersichtskarten in welcher Reihenfolge erscheinen, die Akzentfarbe, °C oder °F, Bytes oder Bits für Netzwerk-Geschwindigkeiten, das Aktualisierungsintervall und die Reiter des Menüleisten-Panels.

### Warum ist mein Mac langsam?
Ein Klick liefert eine Antwort in klaren Worten: zu wenig Speicher, eine App unter Volllast, Drosselung wegen Hitze, fast volle Festplatte, Spotlight-Indizierung, untätige Dev-Server, lange Laufzeit mit viel Swap, verschlissener Akku, ein USB-Laufwerk mit USB-2-Tempo, eine App, die immer wieder abstürzt. Jeder Befund zeigt seine Belege und bietet die passende Abhilfe an. Die Seite zählt außerdem Abstürze pro App (mit dem Grund in klaren Worten), zeigt die Spotlight-Indizierung, solange sie läuft, und nennt die Apps, die vor dem Hochdrehen der Lüfter am meisten zu tun hatten. **Langsame Momente** werden im Hintergrund festgehalten: jede Phase ab 20 Sekunden mit knappem Speicher, starkem Auslagern, voller CPU oder GPU, Hitze oder einer hängenden App, mit den drei größten Ursachen. Auch ein iCloud Drive, das noch synchronisiert oder hängt, wird genannt.

![Diagnose](docs/screenshots/diagnosis.jpg)

### Wo ist mein Speicherplatz hin?
- **Entdecken**: Ihr Home-Ordner (oder ein anderes Laufwerk oder das ganze Startvolume) wird einmal zu einer Karte gelesen: die größten Ordner als Liste und Kachelkarte, eine Aufteilung nach Dateiart, ein Klick führt hinein. Die Karte bleibt gespeichert und öffnet sofort, und Activity+ zeigt, **was seit dem letzten Scan gewachsen ist**.
- **Systemdaten erklärt**: der graue Balken in Einstellungen → Speicher, aufgeteilt in Entwicklerdaten, Caches, Protokolle und das, was macOS selbst verwaltet – jeweils mit Begründung und Hinweis, wie vorsichtig man sein sollte.
- **Aufräumen**: eine angehakte Liste von allem, was in den Papierkorb darf, jeweils mit Grund. Caches geöffneter Apps bleiben gesperrt.
- **Größte**: die Karte beim Tippen durchsuchen, mit Filtern wie `ext:dmg size:>1gb opened:>1y`.
- **Duplikate**: Dateien, die mehrfach vorhanden sind, nach Inhalt verglichen; eine Kopie bleibt immer.
- **Platz, den der Finder nicht zeigt**: löschbarer Speicher und APFS-Snapshots (lokale Time-Machine-Backups, ein vorbereitetes macOS-Update), erklärt, mit der Einstellung, die sich darum kümmert.
- **Speicherplatz pro App**, inklusive allem, was die App in der Library ablegt, und **Deinstallieren** samt Resten (gemeinsame Daten anderer Apps bleiben).

Alles wandert nach Ihrer Bestätigung in den Papierkorb; gelöscht wird nichts.

### Verlauf, Warnungen und Auffälligkeiten
- **30 Tage Verlauf** in einer kleinen SQLite-Datei: Diagramme von 12 Stunden bis 30 Tage, welche Apps am meisten verbraucht haben, heute und diese Woche geschriebene und geladene Daten. Auf einen Ausschlag zeigen verrät die Prozesse dahinter: aus „Terminal“ wird `node vite` (Befehlszeilen werden gekürzt, alles, was nach Token oder Passwort aussieht, wird geschwärzt).
- **Bedingungen** unter dem Verlaufsdiagramm: Hitze, Speicherdruck sowie WLAN-Signal und -Rauschen für jede Minute. So lässt sich ein langsamer Nachmittag erklären, auch wenn keine einzelne App auffällt.
- **Warnungen**, wenn eine App die CPU dauerhaft belastet, ständig mehr Speicher braucht oder Festplatte bzw. Netzwerk stark beansprucht – und wenn der Speicher knapp wird, die Festplatte vollläuft, der Mac überhitzt, ein VPN abbricht oder eine App hängt. Bei einem Hänger nimmt Activity+ drei Sekunden lang die Aufrufstapel der App auf und nennt die Stelle, an der sie feststeckte.
- **Ungewöhnlich für diese App.** Activity+ lernt, was für jede App normal ist, und meldet deutliche Abweichungen („Slack braucht 3,2 × so viel Speicher wie sonst“). Gleichmäßiges Wachstum bei gleichbleibenden Prozessen wird als wahrscheinliches Speicherleck gemeldet, mit Prognose.
- **Mess-Sessions.** Vor einem Build, einem Rendering oder allem, was den Mac langsam macht, eine Aufnahme starten: Activity+ misst jede Sekunde, merkt sich die aktivsten Apps, vergleicht zwei Sessions und exportiert CSV oder JSON.
- **Wochenbericht** jeden Montag: die Apps mit dem meisten Energie-, Speicher-, CPU- und Netzwerkverbrauch, im Vergleich zur Vorwoche.
- **Schlaf und Akkuverbrauch.** Was den Mac gerade wach hält, wie oft er nachts aufgewacht ist und warum (Power Nap, Netzwerk-Pflege, eine geplante Aufgabe) samt den Prozessen dahinter, und welche Apps den Akku ohne Netzteil geleert haben.
- **Von macOS beendete Apps**, etwa wegen zu viel Speicher, aus dem Systemprotokoll gelesen und im Verlauf markiert.
- **Mac-Check-up** einmal pro Woche (oder alle zwei Wochen oder monatlich): eine kurze Mitteilung, was einen Blick wert ist. Er meldet nur.

### Ihre anderen Macs und Server
Einen Mac für Ihre anderen Macs freigeben (Einstellungen → Freigabe, standardmäßig aus) und mit einem sechsstelligen Code koppeln. Gekoppelte Macs lesen CPU, Speicher, Festplatte, Netzwerk, Temperaturen und die aktivsten Apps; von außen lässt sich nichts verändern. Linux-Rechner und Server erscheinen über ihre [Prometheus-node_exporter](https://github.com/prometheus/node_exporter)-Adresse. Gedacht für das lokale Netz oder ein VPN wie Tailscale.

### Dinge erledigen lassen
- **Automationen**: „Dev-Server stoppen, die seit einem Tag nichts tun“, „App beenden, wenn sie mehr als 4 GB braucht“. Jede Regel fragt zuerst per Mitteilung mit Knopf nach – außer Sie erlauben ausdrücklich, dass sie selbstständig handelt.
- **Dev-Server nach Projekt**, mit Ports und Angabe, ob sie arbeiten, ruhen oder kaum genutzt werden. Einen vergessenen Server mit einem bestätigten Klick stoppen.
- **Startobjekte** nach App gruppiert, mit Schaltern für die Einträge im eigenen Benutzerkonto. Reste gelöschter Apps sind markiert.
- **Festplatten-Speedtest**: sequenzielle Schreib- und Leserate der SSD.
- **Panel-Editor**: Kacheln des Menüleisten-Panels auswählen und sortieren, Anzahl der aktivsten Apps, Theme.
- **Menüleiste, Dock oder beides**, Schreibtisch-Widgets und **Einstellungen exportieren und importieren** für einen anderen Mac.
- **Lautstärke pro App** (Beta), Beenden, sofort Beenden, Anhalten und Fortsetzen aus jeder Liste sowie eine Share-Card (1200 × 630) mit dem Zustand des Macs.

Alles, was einen Prozess beendet, einen Server stoppt, ein Startobjekt ändert oder Dateien verschiebt, fragt vorher nach.

## Für KI-Agenten

`aplus mcp` ist ein [Model Context Protocol](https://modelcontextprotocol.io)-Server, der nur liest, mit 24 Tools: Übersicht, Top-Apps, Prozesse einer App, Diagnose, Dev-Server, Verlauf und Startobjekte; die Speicherkarte, was gewachsen ist, Systemdaten, Kandidaten zum Aufräumen und Duplikate (aus der Karte, die Activity+ gespeichert hat – gescannt oder verschoben wird nichts); Abstürze, Spotlight-Indizierung, hochgedrehte Lüfter und Reste gelöschter Apps; Sicherheit, Time-Machine-Backup, Mikrofon-/Kamera-Status, USB-/Thunderbolt-Topologie, USV-Status, Live-Sleep-Assertions, Batterie-Langzeitverlauf und Netzwerk-Datenverbrauch. Mit Claude Code:

```bash
claude mcp add activity-plus -- "/Applications/Activity+.app/Contents/Resources/aplus" mcp
```

Danach etwa fragen: „Warum ist mein Mac langsam?“, „Was füllt meine Festplatte?“ oder „Welche App stürzt ständig ab?“. Dasselbe Programm bietet eine Terminal-Ansicht (`aplus`, `aplus --memory`, `aplus --assertions`, `aplus --usb`, `aplus --net-usage`), JSON (`aplus --json`, auch Grundlage der [Raycast-Extension](raycast/README.md)) sowie ein optionales lokales Read-only-Web-Dashboard (`aplus serve`).

## Datenschutz

Activity+ hat kein Konto und keine Analyse. Die einzige automatische Netzwerkanfrage ist die tägliche Update-Prüfung, die sich abschalten lässt. Öffentliche IP und Hostnamen werden nur auf Wunsch abgefragt. Die Verbindungsqualität pingt, wenn eingeschaltet, Ihren Router; einen öffentlichen Host nur, wenn Sie einen eintragen – der sieht dann Ihre IP-Adresse. Der Verlauf liegt in `~/Library/Application Support/Activity+/`; wer diesen Ordner löscht, entfernt alles.

## Woher die Zahlen kommen

| Wert | Quelle |
|---|---|
| Prozessliste; CPU von Prozessen anderer Benutzer | `/bin/ps` (sieht alle Prozesse ohne privilegierten Helfer) |
| Speicher, Festplatten-I/O, Energie eigener Prozesse | `proc_pid_rusage` |
| Gruppierung nach App | verantwortlicher Prozess, dann App-Pfade, dann Elternprozesse |
| CPU, Speicher, Swap, Speicherdruck | `host_processor_info`, `host_statistics64`, `sysctl` |
| Takt, GPU-Leistung | IOReport (Leistungszustände und Energiemodell) |
| GPU-Auslastung und GPU-Zeit pro App | IOKit `IOAccelerator` |
| Die App hinter der GPU-Last von WindowServer | GPU-Zeit von WindowServer, während jede App ausgeblendet ist (`NSRunningApplication.hide`); Fenster von Hilfsprozessen über den verantwortlichen Prozess ihrer App zugeordnet |
| Aufrufstapel einer hängenden App | `/usr/bin/sample`, drei Sekunden, abgelegt in `~/Library/Logs/Activity+/Freezes` |
| Snapshots und löschbarer Speicher | `diskutil apfs listSnapshots`, `volumeAvailableCapacityForImportantUsage` |
| USB-Laufwerke unter ihrem Tempo | IOKit `IOUSBHostDevice` (`bcdUSB` gegen `Device Speed`) |
| VPN-Abbrüche | die lokale VPN-Liste (`scutil --nc list`), nichts wird gesendet |
| Temperaturen, Spannungen, Ströme, Lüfter | IOHID-Ereignissystem und SMC |
| Laufwerke und NVMe-Zustand | IOKit-Statistiken und NVMe-SMART-Log |
| Netzwerk | `sysctl NET_RT_IFLIST2`, `nettop` pro App, SystemConfiguration, CoreWLAN |
| Dev-Server und Verbindungen | `lsof` |

Prozesse anderer Benutzer (root, `_windowserver`) zeigen CPU und belegten Speicher, aber keine Festplatten- und Energiewerte; sie sind als „eingeschränkte Details“ markiert.

## Selbst bauen

Benötigt Xcode 26 oder neuer. Die Skripte verwenden `/Applications/Xcode.app`; mit `DEVELOPER_DIR` lässt sich ein anderes Xcode wählen.

```bash
scripts/build-app.sh --run      # Build in dist/ und starten
swift test                      # Unit-Tests
scripts/release.sh              # Developer-ID-Signatur und Notarisierung (braucht Zugangsdaten)
```

Der Code besteht aus `ActivityCore` (Messung, Verlauf, Regeln; ohne Oberfläche), der SwiftUI-App `ActivityPlus` und dem Kommandozeilenwerkzeug `aplus`.

## Stand

Activity+ ist jung. Lautstärke pro App, Hänger-Erkennung und die Zubehör-Akkus sind Beta: gebaut und geprüft, aber noch wenig im Alltag erprobt. Was als Nächstes kommt, steht in [ROADMAP.md](ROADMAP.md).

Inspiriert von der Aktivitätsanzeige, [Vitals](https://vitalsmac.com) und [Stats](https://mac-stats.com).

## Lizenz

MIT, siehe [LICENSE](LICENSE).
