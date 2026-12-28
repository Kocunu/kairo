# Kairo

**0.1.0-alpha.1 · Build 1** — Private macOS engineering preview for Apple Silicon.
Kairo is a German-language local game library built with Blood UI, Metal and Blood SQLite.
There is no Kairo login, telemetry or backend. No games, BIOS, keys or saves are supplied.

## Build and open

With Xcode Command Line Tools on macOS 15+ arm64, run the following in a checkout.
The tested SORA adapter requires macOS 26, a separate build and an authorized cartridge.

```sh
scripts/build.sh --release
scripts/test.sh
open build/Kairo.app
```

The build pins Blood 0.0.25 and verifies the installer, compiler and locked packages.
It does not change the global PATH. Signing is ad hoc. Do not distribute this bundle.
Default tests require Python 3 and run locally without cloud access. For live checks see
[Testing](docs/TESTING.md). Use a new directory when trying synchronization.

## Erste Schritte

1. **Spiel hinzufügen** importiert eine eigene lesbare 3DS- oder CCI-Datei. **Ordner scannen** durchsucht den ausgewählten Ordner rekursiv. Identische Inhalte erhalten dieselbe ID. Beim erneuten Import aktualisiert Kairo den Quellpfad.
2. Unter **Emulatoren** den [separaten SORA-Build](docs/EMULATORS.md) auswählen. Die reguläre SORA.app hat keinen Direktstart. Kairo startet Spiele mit einem eigenen Datenverzeichnis pro Inhalts-ID. Es übernimmt keine vorhandenen SORA-Spielstände automatisch.
3. Eine Spielkarte öffnen. **Spielen** prüft die lokale Kopie und startet SORA. SORA mit ⌘Q beenden. Spielzeit und Sicherungen werden danach aktualisiert.
4. **Spielstände** zeigt Sicherungen an. Vor der Wiederherstellung die Version prüfen und die Auswahl bestätigen. Bei zwei abweichenden Zweigen legt Kairo eine neue Version an und behält beide bisherigen Zweige.
5. Optional unter **Einstellungen** einen eigenen, vertrauenswürdigen Ordner in iCloud Drive auswählen. Die Auswahl aktiviert die Übertragung regulärer Spielstände beim nächsten Abgleich. **Aktualisieren** stößt ihn manuell an. Dieser Build synchronisiert weder die lokale Bibliotheksdatenbank noch automatisch ROMs oder Savestates. Ohne ausgewählten Ordner bleiben Sicherungen lokal.

Do not rely on this alpha as the only copy of a save. See [known limitations](docs/KNOWN_ISSUES.md),
[architecture](docs/ARCHITECTURE.md), [iCloud](docs/ICLOUD_SYNC.md), [design](docs/UI_DESIGN.md),
[performance](docs/PERFORMANCE.md), [Blood evaluation](docs/BLOOD_EVALUATION.md)
and [roadmap](ROADMAP.md). No project license has been selected.
