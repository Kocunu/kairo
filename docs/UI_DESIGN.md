# Kairo on macOS

The German desktop shell uses Blood UI throughout. In [Apple's sidebar guidance](https://developer.apple.com/design/human-interface-guidelines/sidebars) the sidebar represents high-level destinations. Kairo keeps five library lenses at the top, inserts available platforms from imported titles and places administration below. The toolbar contains actions shared across collections. Opening a game preserves the search, page and navigation destination for the return trip.

## Interaction

- Choose **Spiel hinzufügen** or ⌘O to import a file. **Ordner scannen** selects a folder. The first run has an empty state and no demo entries.
- Search a collection with ⌘F. Text is lowercased before substring matching. **Neueste zuerst** switches to title order. Recent games sort descending by the persisted ISO date. Missing play times do not appear in **Weiterspielen**.
- Open a card to play, mark a favorite, edit the title, choose artwork, reveal the original, or manage saves. A save restore requires a second click. Escape returns to the preceding level. ⌘, opens settings.
- A drive glyph indicates a staged game. A down arrow indicates staging is required. Neither glyph asserts any cloud upload status. Game details display the worker's save status separately.
- Emulator selection is restricted to the supported adapter. The app does not expose inactive downloads, metadata or controller screens.

## Rendering

The standard window uses a unified macOS toolbar, AppKit traffic lights and a 214 pt sidebar. The left header leaves space for native controls. The main panel uses 28 pt horizontal insets, 30 pt headings, 20 pt section headings, 14 pt game names and 12 pt captions. Colors come from the light/dark palette in `src/ui.blood`. SF Symbols use `View.system_symbol`. Version and toolbar actions are Blood controls. File and rename panels use AppKit.

Cards respond to hover and keyboard focus. The renderer uses short entry fades. Reduce Motion and Increase Contrast are read at startup. The status text exposes a polite accessibility region. Cards and navigation rows declare click labels. Keyboard and VoiceOver coverage still need manual auditing. Large text scaling, drag and drop, context menus and native sidebar vibrancy have no dedicated implementation.

The grid recomputes column count from available points. Overview rows show a single viewport of up to ten games. The collection paginates at 20 entries to bound render work. This is pagination, with all metadata in memory, and does not provide continuously scrolling virtualization. ImageIO decodes thumbnails off the UI thread. Blood uploads 384 × 384 RGBA textures and releases unused IDs when the visible set changes. Low resolution embedded icons stay low resolution. Alpha masking affects only the transient texture. Game art never enters the repository.

## Local visual checks

For a populated library set `KAIRO_ROUTE` to `library`, `detail`, `history` or `emulator`. Set `KAIRO_SNAPSHOT` to a new private PNG path, then run the built executable directly. It writes the most recently presented frame as the screen changes. Wait for worker and thumbnail results. Unset both variables for normal use. Blood's Metal capture excludes OS window chrome, other apps and system panels. Rendered frames may show private titles and paths. Keep them out of source control.
