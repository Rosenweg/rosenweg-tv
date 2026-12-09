<p align="center"><img src="assets/logo/rosenweg-tv-512.png" width="96" alt="Logo"></p>
<h1 align="center">Rosenweg TV</h1>
<p align="center">Fernsehen im Rosenweg: Sender, Programm (Jetzt/Danach), im Haus direkt, unterwegs über den Streamer.</p>
<p align="center"><a href="docs/anleitung.md">Anleitung</a> · <a href="https://www.rosenweg4303.ch/apps">Herunterladen</a></p>

Angelegt mit `werkzeug/neue-app.sh` aus der App-Vorlage von
[rosenweg-basis](https://github.com/Rosenweg/rosenweg-basis). Anmeldung, API,
Gerüst, Updater und Logo kommen aus der Basis; hier steht nur, was diese App
eigen macht.

## Läuft auf

| Plattform | Datei | Grenzen |
|---|---|---|
| Linux (Debian 13, Stationen und eigene Rechner) | `rosenweg-tv_<version>_amd64.deb` | Stationen bekommen das Paket vom PXE-Server (os-stationen), dort ist der Updater aus |
| Android 8 und neuer, **Google TV / Android TV** | `rosenweg-tv-<version>.apk` (Rosenweg-Schlüssel) | dieselbe APK: auf dem Fernseher mit Leanback-Eintrag, Banner und Bedienung mit dem Steuerkreuz; auf geteilten Telefonen meldet Rosenweg Gerät an und ab |
| Windows 10/11 | `Rosenweg-TV-<version>-Setup.exe` | unsigniert, solange kein Code-Signing-Zertifikat da ist (SmartScreen fragt einmal) |
| macOS 11 und neuer | `Rosenweg-TV-<version>.dmg` | ohne Apple Developer ID ad hoc signiert (Gatekeeper fragt beim ersten Start) |
| iOS/iPadOS | – | baut in CI ohne Signatur, wird noch nicht verteilt und nicht auf /apps beworben (siehe unten, "Was für iOS fehlt") |

Herunterladen: [www.rosenweg4303.ch/apps](https://www.rosenweg4303.ch/apps).

## Bedienung

Siehe [docs/anleitung.md](docs/anleitung.md).

## Was die App macht

Löst `tv.html` ab (die Web-Seite bleibt). Immer rot (`gruppe: bewohner`, keine
Farbgruppen): die App schaltet für niemanden mehr frei. Wer schauen darf und wie
Ferien-Zugänge laufen, ist wie heute (API unverändert, `/api/tv/*`).

| Bereich | API |
|---|---|
| **Sender**: Liste mit Logo, Suche, Gruppen, Jetzt/Danach mit Fortschritt | `GET /api/tv/channels`, `GET /api/tv/jetzt` |
| **Player**: Vollbild, Sender wechseln (Wischen, Pfeil, Kanal +/-), Ton aus, Programm | `GET /api/tv/stream-url/:id` (nur ausser Haus) |
| **Programm** je Sender, 7 Tage, Beschreibung aufklappbar | `GET /api/tv/epg?kanal=<tvg>&von=&bis=` |
| **Ferien**: Playlist für Smart-TV/VLC/TiviMate, Ferien-Zugänge erstellen, kopieren, QR (lokal), verlängern, löschen. Nicht auf geteilten Telefonen | `/api/tv/extern/*`, `GET /api/tv/playlist.m3u` |
| **Einstellungen** (Konto-Menü): Weg (automatisch / immer Streamer), Qualität über den Streamer, Kindersicherung | lokal (`speicher.json`) |

Kein Replay, keine Aufnahme, kein Casten (Entscheid Stefan 28.11.2026). Kein
Technik-Bereich: Streamer-Status und Zugänge anderer gehören in die ISP-Verwaltung.

### Abspielweg

`lib/weg.dart` (`wegeFuer`) wählt selbst, `lib/steuerung.dart` probiert die Wege der
Reihe nach und fällt zurück:

1. **Im Haus** (Haus-Erkennung der Basis, DNS) **und udpxy erreichbar** (TCP-Probe): direkt
   `http://…/udp/<gruppe>:<port>` von udpxy (`udpxy_url` aus `/api/tv/channels`). libmpv
   (`media_kit`) decodiert HEVC, H.264, MPEG-2 und AC-3/MP2 selbst, keine Last für den Streamer.
2. **Sonst** (oder wenn udpxy nichts liefert): der **tv7-streamer** über
   `https://isp.rosenweg4303.ch/tv-stream/<id>?token=…`, Standard H.264 bis 720p ("Sparsam"),
   auf Wunsch HEVC als Kopie ("Original", `codec=hevc`). Das Stream-Token (1 h) wird bei jedem
   Aufbau und bei jedem Neuverbinden frisch geholt.
3. Reisst die Verbindung ab, verbindet die App bis zu dreimal neu, dann kommt eine Meldung.
4. **Kann das Gerät das Bild nicht darstellen** (meist HEVC ohne Hardware): Ton ohne Bild nach
   6 s gilt als Fehler des Wegs, der nächste Weg kommt (Streamer in H.264). Hilft nichts, steht da,
   dass das Gerät das Video nicht darstellen kann, und was man tun kann. Radiosender sind
   ausgenommen (Ton ohne Bild ist dort richtig).

Der Abspieler hängt hinter der Schnittstelle `Wiedergabe` (`lib/wiedergabe.dart`): echt
`MediaKitWiedergabe`, in Tests und für Bildschirmfotos `StandbildWiedergabe` mit Farbbalken.

### Kindersicherung

Optional, **je Gerät**, lokal in `speicher.json` (PIN als salziger, iterierter SHA-256, nie auf dem
Server). Gesperrt werden Gruppen (Einstellungen) oder einzelne Sender (langes Drücken in der
Liste, im Programm). Gesperrt heisst: PIN vor dem Schauen; nach 5 falschen Eingaben ruht die
Eingabe eine Minute. Auf geteilten Telefonen stellen sie nur Technik und Präsident ein; die PIN
bleibt beim Personenwechsel stehen.

### Geteilte Telefone

Der Stream stoppt sofort, wenn die Person abmeldet oder wechselt (`personStand`, Sitzung nicht mehr
bereit) und wenn die App in den Hintergrund geht. Keine Ferien-Zugänge. Die Anfragen laufen über
Rosenweg Gerät und die Telefonanlage; dafür muss `portal_pfade` für `ch.rosenweg4303.tv` die vier
Pfade `GET /api/tv/channels`, `jetzt`, `epg`, `stream-url/` freigeben (Standard seit der
Website-Änderung, siehe `pbx/api/app.py`; ist die Config gesetzt, dort nachtragen).

### Google TV

Dieselbe APK: `LEANBACK_LAUNCHER` und Banner (`android/app/src/main/res/drawable-xhdpi/tv_banner.png`),
`leanback`/`touchscreen` nicht verlangt. `TvModus` (UiModeManager, Kanal `ch.rosenweg4303.tv/geraet`)
macht Schrift grösser (1,25), Kacheln mindestens 72 hoch, Fokusrahmen dick. Fernbedienung im Player:
Pfeil hoch/runter oder Kanal +/- wechselt den Sender (die Anzeige danach hat keine Knöpfe, damit
man weiterzappen kann), OK zeigt die Leiste (dann bewegt das Steuerkreuz den Fokus), Zurück verlässt.

### Was für iOS fehlt

Der Bau läuft (CI, ohne Signatur) und `NSLocalNetworkUsageDescription` ist gesetzt. Es fehlt: das
Apple Developer Program (Signatur, TestFlight/Ad hoc), die Prüfung am Gerät, ob "Lokales Netzwerk"
für 100.64.x.x (CGNAT-Bereich) greift, die DNS-Server für die Haus-Erkennung (Basis: auf iOS noch
keiner, die App nimmt dann den Streamer), und die Klärung der Lizenz (App-Store-Richtlinie
5.2.2/5.2.3). Bis dahin steht iOS nicht auf /apps.

### Linux

Das Paket hängt von `libmpv2` ab (media_kit lädt es zur Laufzeit). Für den Bau braucht es
`libmpv-dev`; der Workflow der Basis kennt dafür den Eingang `systempakete`.

## Entwickeln

```sh
# rosenweg-basis daneben auschecken, dann lokal gegen sie bauen:
printf 'dependency_overrides:\n  rosenweg_basis:\n    path: ../rosenweg-basis\n' > pubspec_overrides.yaml
flutter pub get
flutter run -d macos                       # oder linux, windows, ein Handy
flutter run -d macos --dart-define=RW_ATTRAPPE=1   # ohne Server, mit Vorführdaten (lib/attrappe.dart)
flutter analyze && flutter test
RW_FOTO=$HOME/Downloads flutter test test/bildschirmfoto_test.dart   # Bildschirmfotos
```

Vor dem Commit `pubspec_overrides.yaml` entfernen und `flutter pub get` laufen lassen –
`pubspec.lock` darf nicht auf `../rosenweg-basis` zeigen (die CI bricht sonst ab).

| Ordner | Inhalt |
|---|---|
| `lib/app.dart` | `RosenwegApp`: Kennung `ch.rosenweg4303.tv`, Name, Logo |
| `lib/seiten/` | die Seiten: Sender, Player, Programm, Ferien; Einstellungs-Abschnitte für die Einstellungsseite der Basis (`RosenwegGeruest`: Handy unten, Desktop und Fernseher links) |
| `lib/steuerung.dart`, `lib/weg.dart`, `lib/wiedergabe.dart` | Abspielen: Wegwahl und Rückfall, Abspieler (libmpv über `media_kit`) hinter einer Schnittstelle |
| `lib/tv_api.dart`, `lib/daten.dart`, `lib/modell.dart` | API-Aufrufe, Modelle, Senderliste mit Jetzt/Danach |
| `lib/einstellungen.dart` | Weg, Qualität, Kindersicherung (lokal) |
| `lib/tv_modus.dart` | Fernseher erkennen, grosse Schrift und Fokus |
| `lib/attrappe.dart` | Vorführdaten und Testbild statt der API und des TV-Bilds (Tests, Bildschirmfotos) |
| `assets/logo/` | Logo aus dem Baukasten der Basis: `sh assets/logo/erzeugen.sh ../rosenweg-basis` |
| `linux/paket/` | Debian-Paket (`bauen.sh`, im Bau-Container `im-container.sh`), `paket.conf` = Vorlage für os-stationen |
| `macos/installer/` | DMG (`bauen.sh`) |
| `windows/installer/` | Inno-Setup-Installer |
| `.github/workflows/` | `app.yml` (Bau, Release) und `apps.yml` (an /apps) – die Arbeit macht rosenweg-basis |

## Veröffentlichen

1. Version in `pubspec.yaml` erhöhen (`version: x.y.z+n`, Baunummer immer mit).
2. Pull Request, CI grün (Linux und Android), Merge auf main.
3. Die CI baut alle fünf Plattformen, legt das Release `vx.y.z` an und schickt
   APK, `.deb`, DMG und Installer an `/apps`. Ohne neue Version passiert nach dem
   Merge nur die CI.
4. Stationen: `linux/paket/paket.conf` in os-stationen (`pakete/rosenweg-tv/`)
   mit Version und Prüfsumme nachführen.

## Lizenz

GPL-3.0-or-later, siehe [LICENSE](LICENSE). Logo-Zeichen: siehe rosenweg-basis
`werkzeug/logo/zeichen/LIZENZEN.md`.
