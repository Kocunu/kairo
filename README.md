# Kairo

**0.3.0 · Build 4** — macOS engineering preview for Apple Silicon.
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
3. Unter **Emulatoren & Laufzeiten** die erkannte SORA-Installation, Datenquelle und den [passenden Startadapter](docs/SORA_COMPARISON.md) prüfen. SORA vor dem Start über Kairo beenden. Im Standardprofil liest der Adapter beim Start die aktuellen Einstellungen aus SORA. Für eigene Startargumente oder das isolierte Kairo-Profil am Spiel **Profil** wählen. Ein Profilwechsel verschiebt keine Dateien.
4. Über **Spielen** starten und SORA mit ⌘Q beenden. **SORA-Daten** zeigt die Pfade und bietet eine lokale [Sicherung](docs/SAVE_DISCOVERY.md). SORA verwaltet die Originaldaten. Die getrennten Savestate-Slots schützen vor unterschiedlichen Build-Versionen. Das isolierte Profil hat eine separate Versionsauswahl und [Paketverwaltung](docs/MODS.md). Für GBA wird mGBA unterstützt.
5. Optional unter **iCloud & Speicher** einen eigenen vertrauenswürdigen Ordner wählen. Das aktiviert den Abgleich von Sicherungen des isolierten Kairo-Profils. Ein Spiel wird erst über **Speicher → In Cloud-Ordner kopieren** nach Bestätigung veröffentlicht. Auf einem zweiten Gerät denselben Ordner wählen und **Spiele einlesen** verwenden. Ein erfolgreicher Dateischreibvorgang bestätigt noch keinen Upload. Die SQLite-Datenbank, Emulatorprofile und Savestates bleiben lokal.

6. Unter **Emulatoren & Laufzeiten → NXNative → Spiele suchen** die erkannten Installationen prüfen. **Hinzufügen** verknüpft genau eine App. Beim Import kann Nintendo die öffentliche Produkt-ID und deine IP-Adresse sehen. Eigene Apps, Konfigurationen und Spieldaten bleiben lokal. Siehe [Laufzeiten](docs/RUNTIMES.md) und [NXNative](docs/NXNATIVE.md).
7. Im Spiel unter **Sicherungen** den aktiven Stand und die Historie des Profils prüfen. Erst nach Wahl eines separaten Zielordners unter **iCloud & Speicher** und Aktivierung pro Profil synchronisiert Kairo diese [Sicherungen](docs/SAVE_MANAGEMENT.md). **Daten teilen** erlaubt die einzelne Übertragung von Titel, Spielzeit, Favorit oder Bildern. Der [Speicherbericht](docs/STORAGE.md) zeigt den belegten Platz.

Do not rely on this preview as the only copy of a save. See [known limitations](docs/KNOWN_ISSUES.md),
[architecture](docs/ARCHITECTURE.md), [iCloud](docs/ICLOUD_SYNC.md), [design](docs/UI_DESIGN.md),
[performance](docs/PERFORMANCE.md), [Blood evaluation](docs/BLOOD_EVALUATION.md)
[Windows study](docs/WINDOWS.md) and [roadmap](ROADMAP.md). No project license has been selected.
