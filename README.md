# Kairo

**0.2.0-alpha.1 · Build 2** — macOS engineering preview for Apple Silicon.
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

1. Über **+** eine eigene 3DS-, CCI- oder GBA-Datei, einen Spieleordner oder eine vertrauenswürdige Mac-App hinzufügen. Kairo erkennt identische Inhalte an der Prüfsumme. Beim ersten Start bleibt die bestehende Bibliothek erhalten.
2. Beim Import passender 3DS-Spiele ruft Kairo [Metadaten](docs/METADATA.md) und [Bilder](docs/ARTWORK.md) von GameTDB und Nintendo ab. Anbieter sehen die Produktanfrage und IP-Adresse. Spieldateien und lokale Pfade bleiben auf dem Mac. Unter **Artwork** lassen sich Alternativen und eigene Bilder auswählen. Ein optionaler SteamGridDB-Schlüssel gehört in den Schlüsselbund.
3. Unter **Emulatoren** den [separaten SORA-Build](docs/EMULATORS.md) auswählen. **Profil** am Spiel erlaubt eigene Argumente. Für GBA wird mGBA unterstützt. **Pakete** verwaltet [entpackte Texturen und Mods](docs/MODS.md) im eigenen SORA-Verzeichnis.
4. Über **Spielen** starten und SORA mit ⌘Q beenden. Kairo erfasst Spielzeit und sichert reguläre SORA-Spielstände. **Spielstände** zeigt Versionen, Export und Wiederherstellung. Bei zwei Zweigen eine Version zum Weiterspielen wählen. Beide bleiben erhalten.
5. Optional unter **iCloud & Speicher** einen eigenen vertrauenswürdigen Ordner wählen. Das aktiviert den Abgleich von SORA-Sicherungen. Ein Spiel wird erst über **Speicher → In Cloud-Ordner kopieren** nach Bestätigung veröffentlicht. Auf einem zweiten Gerät denselben Ordner wählen und **Spiele einlesen** verwenden. Ein erfolgreicher Dateischreibvorgang bestätigt noch keinen Upload. Die SQLite-Datenbank, Emulatorprofile und Savestates bleiben lokal.

Do not rely on this alpha as the only copy of a save. See [known limitations](docs/KNOWN_ISSUES.md),
[architecture](docs/ARCHITECTURE.md), [iCloud](docs/ICLOUD_SYNC.md), [design](docs/UI_DESIGN.md),
[performance](docs/PERFORMANCE.md), [Blood evaluation](docs/BLOOD_EVALUATION.md)
[Windows study](docs/WINDOWS.md) and [roadmap](ROADMAP.md). No project license has been selected.
