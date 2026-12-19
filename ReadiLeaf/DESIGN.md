# ReadiLeaf — Liquid Glass design plan

Target: the iOS 26 design language (Liquid Glass), with plain-material fallbacks
down to the iOS 17 deployment target. Built with Xcode 27, so system controls
(navigation bars, toolbars, tab bars, sheets, menus, alerts) pick up the glass
look on their own. Custom glass is added only where the system doesn't supply
it: floating reader chrome, the mini player, the library's hero card.

## Rules

1. **Let the system do it.** Prefer `NavigationStack` + `.toolbar`, `TabView`,
   `.sheet`, `Menu`, `List`/`Form` over custom bars. Don't put `.background`
   or `.toolbarBackground` on system bars — that fights the glass.
2. **Glass is for controls floating above content**, never for content itself
   and never stacked on other glass. Group neighbouring glass in one
   `GlassEffectContainer` so it blends and morphs together.
3. **One helper, no `#available` at call sites.** `Design/Glass.swift` holds the
   modifiers (`.ptGlass(in:)`, `GlassButtonStyle`, `GlassGroup`), which
   use `glassEffect` on iOS 26 and `.ultraThinMaterial` before it.
4. **Content goes edge to edge** and scrolls under the bars; use
   `.scrollEdgeEffectStyle` rather than hard backgrounds.
5. **Leaf green, with colour from the cover.** The accent is the app's leaf green
   (`#8abf73` dark / `#3f6b3a` light); Now Playing is poured in the cover's colour and the book detail tints
   from it.
6. Dynamic Type, VoiceOver labels and Reduce Transparency must keep working:
   no fixed-height text, every icon-only button has an `accessibilityLabel`.

## The look (Dec 2026): poured — the suite's language

ReadiLeaf speaks the language BookMaster, Kindred and Quest Log speak on the web (BookMaster's `src/styles/suite.css`
is the reference). `Design/Theme.swift` holds it and every screen draws through it.

- **The room.** Warm paper (`ptPage`) with the seal pooled faintly in its top corner and the pour on the far side
  (`PTRoom`, behind `ptPage()`, `PTList` and `PTForm`) — the web's `body::before` wash.
- **The hero — one per screen at most** (the Read tab's two books, read and listened to, excepted). `ptHero()` pours the app's leaf green (`ptHeroA` #3F7A3A → `ptHeroB`
  #1C3D1D) with a glow in its top corner, a shade in the bottom one, a faint ring off its
  edge, a lit top rim and a long soft shadow. Everything on it is white: `PTEyebrow(_, colour: .white.opacity(0.92))`,
  `PTRibbon(onHero: true)`, `PTHeroButtonStyle` (a white pill with the label in `ptHeroB`). Heroes: the book you are in
  (Read — with the latest book of the other kind, read or listened to, as a second one, the same, under it), the week (Reading
  Stats), the pitch (BookMaster before linking).
- **Cards.** `ptCard()` — 24 pt corners (16–30), a hairline edge, and a deep soft shadow cast by a copy behind it (so
  nothing on the card casts one and nothing clips it); a whisper of a book's colour when it is about one book.
- **Gems.** The one button that matters is `ptButtonStyle(prominent: true)` = `PTGemButtonStyle`: the seal poured top
  to bottom (`ptGemTop` → `ptGemBottom`), lit along its top edge, a soft shadow; `ptOnAccent` ink, 5:1 or better in
  both rooms. The shelf being shown is a gem chip (`ptChip(true)`); the play button is a gem; bars fill with it.
- **Tiles.** `PTIconTile` — a symbol on a small poured tile (the hero pour, or a colour of the book's poured the same
  way): Settings rows, the goal card, the partner and notes rows, the backup reminder. `ptTile(size:tint:)` pours the same
  tile under anything else (the account card's initial, an empty screen's symbol).
- **Lists and forms are paper too.** `PTList` / `PTForm` set every row on `ptCard` with `ptHairline` between rows, over
  `PTRoom` — never the system's white and grey. A section's head is `Section(head: "…")`, a `PTRunningHead`, never a
  `Text` in grey capitals. A row's value on the right is `ptMuted`.
- **Ink.** Quieter words are `Color.ptMuted` (a warm grey, 4.5:1 or better on page, card and raised), not `.secondary`,
  which reads cold and blue on the paper; `.secondary` stays only on glass, over a cover and in the reader's chrome, which
  follow the book's page rather than the room. What failed is `ptDanger` (brick), what needs a look is `ptWarning`
  (amber) — the system's red and orange are 3.2:1 and 2:1 on the paper.
- **Empty screens.** `PTEmpty` — the symbol on a poured tile, the title in the display serif, a muted line under it and
  the way out as a button — in place of `ContentUnavailableView`; `PTEmpty.search(text:)` for a search that found
  nothing.
- **Before the first screen.** The launch screen is the page's own colour (`LaunchBackground`: `ptPage` in both rooms),
  so the app opens on paper, not on white or black. The app icon is the leaf on the hero's pour (#3F7A3A → #1C3D1D, the
  glow top right), with a dark variant (the leaf in the accent on nothing) and a tinted one (a grey leaf on nothing) for
  iOS 18's Home Screen styles.
- **Type.** Titles are the display serif, bold (`Font.ptDisplay`, New York — the web's Fraunces), and so are the
  navigation titles (`PTAppearance.install`). Big figures are `Font.ptFigure`. A section's head and the label over a
  title are **eyebrows** — spaced capitals in the seal (`PTRunningHead`, `PTEyebrow`). Small figures are `ptFolio`.
- **Covers stay the loudest thing** on a screen that has them, and every cover is a **book**, drawn as BookMaster draws
  its own (`.book` in its `src/styles/app.css`): `ptBound` (`Design/BookBinding.swift`) gives it nearly square corners
  (`BookShape`, a hair softer at the fore-edge), a breath of light from the top leading corner, the spine as a strip at the
  leading edge (the cover's **most prominent colour** — the biggest family of colour in it, not the average, which is a mud on a
  two-colour cover; rolled, with the hinge's groove cut in it; the cloth with no art) and
  the page block past the fore-edge with the boards' edges in its cloth — **the art is the front board alone**: whole, never
  cropped by the spine (it keeps to its own side, narrowed 6%), with no roll or hinge groove drawn over it; art that is not
  near 2:3 (an audiobook's square) is shown whole on its own blurred colour, not filled — `BookCoverView` on the shelf, the
  catalogue's and OPDS's covers alike. A book with no art gets a jacket from BookMaster's twelve cloths. The one big cover
  on a screen (Book Info, the Reading tab's hero, the book's own opening) **stands**: `BookSolidView`, BookMaster's
  `solid` cover — turned -30° on its spine and seen from above, so the fore-edge, the head of the pages, the boards' edges
  and its shadow on the table show (`Library/BookSolid.swift` is the geometry, Linux-checked: each face is projected and
  drawn flat through `projectionEffect`) — its front board bound exactly as a flat cover is, spine strip and groove included,
  and its side spine the same band (`SpineBand`) seen edge-on, so a book is the same book in a grid and standing.
  The standing book is **lit by one window** at its upper left: each face brightens and dims as the turn takes it toward and
  from the light, a glossy cover throws the window back as a glare that crosses it as the book turns, the page block's leaves
  are uneven, the shadow is cast from the base where the book meets the table, and turning the phone sways the book the
  other way so the light moves over it (`BookSheen`, `BookSolid.lit`, `LeafMarks`, `BookMotion`).
  A corner is never the call site's to choose. Book Info pours the cover's colour
  in from the top (`CoverTintBackdrop`), lighter under the top fifth so muted text keeps 4.5:1.
- **What a book is hangs from its cover as a ribbon, never a glass orb — and where the reader is, a vine grows
  along its foot.** `BookRibbon` (`Library/BookCoverView.swift`): from the book's head, past the spine
  strip, a short ribbon each for the audiobook's headphones, a download in Google Drive (its ring the
  progress), a file missing or a text version, set aside — the poured leaf green (`LinearGradient.ptGem`)
  with `ptOnAccent` ink, or a quiet muted, amber or brick ribbon for the reader's own mark, one that needs
  a look or one that failed, rolled at its sides, cut to a point at its foot and casting a shadow on the
  art. `BookVine` (`BookVineStem`): a fine vine follows two shallow bends along the foot of the cover,
  growing from the spine as far as the reader is through the book and putting out small alternating leaves
  as it reaches them — the same leaf green rolled at its sides, each leaf's vein in ink, casting a shadow
  on the art: never a straight track or a bar of fill. A finished book ends in a small white bloom at the
  vine's tip, its petals rolled as the leaves are and its heart a warm gold. The art stays whole but for
  what hangs over it.
- **The player is a pour of the book's own colour.** Now Playing is the one screen poured edge to edge: `PTPour` (the
  hero's gradient, glow, shade and light, straight down) in the cover's average colour — or its jacket's — deepened by
  `PlayerPour` (`Audio/PlayerPour.swift`, Linux-checked) until white small text keeps 4.5:1 under the glow, hue kept,
  saturation held between mud and neon. Everything on it is white, as on any pour; the play button is the one solid
  thing, a white disc with its symbol in the pour's deep end. Every group keeps its own room (a spacer that never
  closes below its minimum between each), the cover giving up space first on a short screen, and the floating chat
  button steps aside over it. On the Read tab the player asks for the dark room
  (`preferredColorScheme`), so the status bar, the tab bar and its sheets take light ink over it.
- **Motion** — springs, never linear, and all of it in `Design/Motion.swift`: a screen asks for motion by name and never
  writes its own `withAnimation` or `#available` for it. Reduce Motion is honoured there (entrances fade, nothing moves
  by itself, no paper), and so is Low Power Mode for anything that moves on its own (`PTMotion.ambient`).
  - *Arriving:* a screen fills in from the top — each piece rises out of a soft blur a beat after the one above it
    (`ptEntrance(order)`); a standing book turns in on its spine as its screen opens (`PTArrival` driving `BookSolidView`'s turn; `ptTiltIn` for a flat cover); a figure counts up to
    its value (`PTCountUp`: the day's minutes, the hero's percent, the week); a ribbon fills from nothing (`PTRibbon`); a
    tile's symbol bounces once (`PTIconTile`); a gem catches a band of light once (`PTGemButtonStyle`).
  - *Alive:* the hero's cover floats — rising, settling, turning a degree (`ptFloat`); the light on the pour wanders and
    its rings breathe (`PTHeroLight`, `ptDrift`); the white Read pill gleams every few seconds; a streak's flame breathes;
    Now Playing's waveform lights while it plays and rings spread from behind the play button (`PTPulseRings`); the
    cover comes forward as it plays and settles back when paused.
  - *Answering:* skips, marks, ticks and stars bounce (`ptSymbolBounce`), symbols swap with `ptSymbolSwap`, numbers roll
    with `ptNumberRoll`, the shelf strip's gem slides to the shelf picked (`ptChip(_:in:)`), covers scroll up to full size
    as they come into view (`ptScrollReveal`), and Book Info grows out of the cover it was opened from and shrinks back
    into it on iOS 18 (`ptZoomSource` / `ptZoomDestination`, the shell's namespace in the environment).
  - *Celebrating:* paper in the suite's colours (`PTConfetti`) when a book is finished (and again for five stars) and the
    first time each day the goal is seen reached.
  - The player rises from the bottom when an audiobook starts (`ReadingTabView`); the reader is never animated in or out
    (its pages are laid out for the screen it opens on).

## Structure

```
TabView                       (its own bar hidden; the dock over it — the tabs and the mini player as one glass surface, folding on scroll)
├─ Read         the book you are in, as the screen's hero — its cover standing on the poured leaf green, the title and
│               what is left of it in white, a white Read pill — and the latest of the other kind (the audiobook, or the
│               book read when the audiobook was opened last) as a second hero the same; today's goal as a card with a big serif figure, the
│               next in a series as a half-width tile, the other reader, what you kept, and "Also reading" as a wall of covers
├─ Library      NavigationStack: a shelf strip across the top · the books below it in a soft grid of covers, one per
│               line, or a bookcase of spines, named on their own art (series sections, or the wall) · search finds passages too
├─ BookMaster   the reading year, bound as a book: its contents (the year book's cover, `BMYearCover`, and the chapters —
│               Today, Shelf, Together, Progress, Find a Book, Series, Wrapped, Profile, numbered in Roman) · a chapter is a
│               page of the almanac (`BMAlmanac.swift`): running head, masthead, sections ruled by hairlines, never cards
└─ Search       role: .search — library search, books and audiobooks
Mini player:  (audiobook or read-aloud) a row of the dock — the same glass as the tab bar, one surface that grows up out
  of the tabs when something plays, with a soft bar for its place under the row → Now Playing. Scrolling down folds the dock to
  one row in one move — the strip drops from above the tabs into their row as the tabs draw in to the tab you are on —
  and scrolling up opens it the same way back. The selected tab's lozenge slides between tabs.
Now Playing:   the book's colour poured over the screen: the book's percent and time left over everything, the book
               standing in the middle facing you — the same solid the Read tab stands (`BookSolidView`) — and tilting on its spine
               and leaning under a finger, the title and author, the chapter (a tap lists them) over a bar that spans
               it — or the whole book, by its Chapter / Book switch — white skips round a white play button, and one
               glass dock: Speed, Sleep, Mark and, with the ebook in the library, Read
Settings:  gear in the Library toolbar → sheet: the account card (BookMaster), then General (Appearance, Notifications),
           Reading (Reading, Goals & stats, Bookmarks), Listening (Read aloud, Audiobooks), Your library (Library & import,
           Google Drive, Backup) and About — each a page, each row saying its current value
```

## Screens

| Screen | Liquid Glass treatment |
|---|---|
| Reading | The hero: the cover on the poured leaf green, its title in the display serif, a white progress bar and a white pill (a second, the same, for the audiobook being listened to); the goal card, the next-in-series tile, the partner and notes cards, "Also reading" |
| Library | A wall of covers, named on their own art, under a strip of shelf chips and a glass nav bar with a serif title; or the same books as a **bookcase** — spines bound in each cover's most prominent colour with the title and author running down them, standing on paper shelves, a tapped spine pulled out under its shelf as a card with its cover and Read. Tapping a book opens Book Info, where Read opens its standing 3D book, turning to face you and growing to fill the screen as its cover swings open |
| Book detail | Large cover, the cover's colour poured from the top, an eyebrow (format · year · shelf) over a serif title, a gem Read / Listen button |
| Reader | Content full bleed. Top: back button, title capsule, grouped actions (contents, search, bookmark) as glass. Bottom: floating glass bar — text settings, read aloud, position scrubber. Tap toggles both. The glass takes a breath of the cover's colour (`ptGlassTint`, from `BookCoverView.tint`), so the chrome belongs to the book and not to the app. |
| Now Playing | The cover's colour poured edge to edge (`PTPour`, `PlayerPour`); the book (`BookSolidView`, the Read tab's solid) standing centred, facing you, tilting under a finger; the title in the display serif; a drawn bar spanning the chapter (ticks per chapter across the whole book); plain white skips round a white play disc; one glass dock whose tools say their setting under the symbol |
| BookMaster | The reading year, bound as a book: its root is the year book's cover (`BMYearCover`: the poured leaf green, a ruled frame, the year in the display serif) and its **contents** — a chapter for each page, numbered in Roman; each chapter is a page of the almanac (`BMAlmanac.swift`): a running head (the chapter and its numeral, the year), a masthead (the title in the display serif, a line that says what the page is), and sections, figures and entries **ruled by hairlines, never stacked as cards** — a book's cover is the only picture, a ribbon the only bar |
| Dock | The tab bar and the mini player as one glass surface (`App/Dock.swift`): the strip (art, title, play/pause, skip, a soft bar for its place under them) rises out of the tabs when something plays; the surface takes a breath of the playing book's colour; it folds to one row as the page scrolls down and opens as it scrolls up |
| Sheets | System detents; toolbar buttons use system glass; `PTForm` for settings |

## Phases (each one ends with a green macOS build) — all done

A ✅ B ✅ C ✅ D ✅ E ✅ F ✅ (see git history on `claude/native-overhaul`).

Since then: the reader's footer carries a draggable position scrubber, the reader's chrome follows the page's
light/dark theme (`preferredColorScheme`), and a **Back** chip floats above the footer after a jump.

The reader's page stays the reader's own colour (it is what is read on); its chrome carries the cover's tint instead. A
device pass is still owed — the CI simulator run
(`.github/workflows/ios-sim.yml`) photographs every screen from a Debug build, by hand, which is the nearest thing to
looking at it, but it is not a device.

- **A** `Design/Glass.swift` helpers, written against the SDK's own API names (the build probed them then).
- **B** App shell: `TabView`, Settings sheet, playback hoisted out of the full-screen
  view so audio survives leaving the player (needed for the mini player).
- **C** Library and book detail.
- **D** Reader chrome.
- **E** Now Playing and mini player.
- **F** Sheets, empty and error states, accessibility pass.

Nothing here can be seen from the Linux machine this is written on — there is
no simulator. Visual checks happen on a device from the CI-built IPA.
