# Kairo 0.2 design review

## 0.3.0

Keep the featured game stable across visits. Runtime rows show platform, profile and a count when games are available. Discovery and import are distinct actions. The dedicated history view identifies the current profile, timestamp, device and integrity-managed version. Storage uses labeled amounts alongside the colored segments. Appearance, startup view, sorting, cover aspect and scale are local.

The local review compared three rounds including compact light and wide dark windows, long names and five detected bundles. Early and final screenshots are local artifacts. A later review required decoded artwork previews before explicit adoption. Full accessibility and physical display coverage remain open.

## Baseline and intent

The 0.1 overview repeated one of three titles, stretched the 48 px cartridge icons to hundreds of pixels and placed controls for importing files above the primary game action. Entire rows of the window remained unused. The revised hierarchy puts the active game first and treats artwork, titles and safe launch status as content. The sidebar and toolbar retain stable places for navigation and global actions.

The design follows Apple's [macOS guidance](https://developer.apple.com/design/human-interface-guidelines/designing-for-macos), [sidebars](https://developer.apple.com/design/human-interface-guidelines/sidebars), [toolbars](https://developer.apple.com/design/human-interface-guidelines/toolbars) and [materials](https://developer.apple.com/design/human-interface-guidelines/materials). Use short groups, familiar symbols, keyboard paths and a distinct navigation layer. Reserve any glass for system-provided controls. Repeated translucent overlays over cover images would reduce legibility.

## Concept comparison

Three static AppKit studies were rendered locally at 1280 × 800 pt, 2× scale, before implementation. They used the local collection and real provider art. The PNGs in build/p1/concepts are private mockups, separate from application captures. They are excluded from source control. Scores are design judgments from 1 to 5. The last row estimates rendering cost by surface count, with 5 indicating a low cost. Runtime measurements live in [performance](PERFORMANCE.md).

| Criterion | A · cinema | B · desktop | C · Kairo |
|---|---:|---:|---:|
| Visual hierarchy and restraint | 4 | 4 | 5 |
| Legibility | 4 | 5 | 5 |
| Useful content per window | 3 | 5 | 4 |
| Ease of navigation | 3 | 5 | 5 |
| macOS conventions | 3 | 5 | 5 |
| Window scaling | 3 | 4 | 5 |
| Blood implementation fit | 4 | 5 | 4 |
| Estimated rendering cost | 3 | 5 | 4 |

A fills the width with a featured title and moves navigation into centered tabs. It maximizes image area at the cost of navigation depth and duplicates the featured title. B pairs a compact selection with a song-list-style table. It scans well, though it gives the collection little visual identity. **C is the preferred direction.** It pairs a stable sidebar and search with a single featured game and two landscape choices in a three-game collection. Larger libraries can expose dedicated shelves. The featured game never rotates on a timer.

## Layout contract

- Keep the system traffic lights in their reserved region. Use a roughly 220 pt sidebar, 26–28 pt main margins, a compact toolbar and 16–20 pt gutters. Preserve navigation labels in German. Reflow content at narrow widths.
- Use macOS system fonts and SF Symbols. Reserve the largest size for the featured title. Prefer two measured lines to clipped text. Maintain clear spacing between title, platform, duration, recovery state and actions.
- Anchor the hero subject on the right. Protect the text on the left with an opaque swatch that fades into the image. Never place raw text on high-frequency detail. A light theme may retain the dark hero for contrast. Avoid repeating a logo behind title text.
- A portrait library frame may contain square box art. Preserve original proportions. Use only a small native icon over a quiet field when no full-size image exists. Never enlarge a cartridge icon to full-cover size.
- Keep global actions above content. Group game-specific secondary actions on details or in an accessible menu. Do not rely solely on hover, motion or color to convey state. Confirmation is mandatory before a restore.
- A verified local ROM, a cloud source and cloud acknowledgment of a save describe different states. Use text for the last observation when a symbol might suggest more certainty than the provider reported.

## Verification method

Capture the live window through Blood's presented-frame API. It excludes OS chrome and system panels. Test each appearance with short and long titles, missing artwork and narrow and wide aspect ratios. Check that artwork loads without distorting sources and that status text remains available when controls are busy. UI tests that send pointer events through a Blood scene do not constitute a VoiceOver or native desktop input audit.

## Phase 1 visual review

### Pass 1

Reviewed ten presented frames in dark mode. Overview puts one clear action above two wide game choices. Preserve that rhythm. Extend the tint toward the center to hide the partial embedded logo behind the featured title. Convert dates to a familiar local display.

In the grid and on details, square 3DS boxes repeated behind themselves in portrait frames with visible seams, repeated labels and ghost lettering. Prefer original proportions for this library. When portrait is selected, keep flat quiet margins or use a defocused color field. Preserve the full spine in artwork selection, identify the active choice and provide provenance per variant. Move rarely used actions such as Finder reveal into overflow on compact windows.

Settings, profiles and packages are legible, with significant unused space. In history, separate date, size and synchronization status from device and version identifiers. In storage, distinguish actual cache consumption from original game sizes. Verify both differences with long labels in the next compact pass.

### Pass 2

Reviewed all ten dark frames again. The corrected box aspect ratio removes the double-image effect. The picker preserves the label spine and shows active artwork and resolution. Dates are easier to scan. History now separates primary and secondary information, and storage distinguishes cache from source. The reduced detail action row leaves room for compact widths. The hero still shows two faint clipped letters near the artwork transition. Adjust the mask at its midpoint. For exactly three games, try distributing covers across three columns to avoid an unused fourth slot. Check hover, compact layouts and light theme next.

### Pass 3

Reviewed eleven dark views at 1280 × 800 pt, overview, library, detail and artwork selection at 1440 × 900 pt in light mode, five compact light frames at 960 × 650 pt, large dark frames at 2560 × 1410 and 2560 × 1440 pt, and the active texture manager. Presented images measured twice the layout size on each axis. These last two layouts test large content areas. They cannot establish system full-screen transitions or window chrome behavior.

At standard sizes the three original boxes now fill a row with even gutters. The partial logo behind the featured title is gone. The dark hero retains contrast across appearances. The active pack row communicates size, state and lack of an explicit version. At compact width the longest shelf caption ends in an ellipsis. Use two lines there. At very wide sizes the featured crop clips heads and the small collection uses a narrow fraction of the available width. Prefer a top-biased crop, a wider shelf and larger bounded cells. Recheck after these changes.

### Follow-up on compact and large layouts

The compact light overview now wraps the long caption on two lines. Library labels remain readable, the action row fits in details and all three cover choices are visible. In the revised wide layouts the main illustration has room for faces, the secondary shelf fills more of the window, and the three library covers have grown. Very wide windows still leave space between the hero metadata and play controls and to the right of short shelves. The sample frames showed no overlapping labels. This check covers the tested local titles and static content, with motion, full keyboard access and assistive technology still needing interactive review.
