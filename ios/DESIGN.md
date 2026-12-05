# Pageturner — Liquid Glass design plan

Target: the iOS 26 design language (Liquid Glass), with plain-material fallbacks
down to the iOS 17 deployment target. Built with Xcode 26, so system controls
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
   modifiers (`.pageturnerGlass(in:)`, `GlassButtonStyle`, `GlassGroup`), which
   use `glassEffect` on iOS 26 and `.ultraThinMaterial` before it.
4. **Content goes edge to edge** and scrolls under the bars; use
   `.scrollEdgeEffectStyle` rather than hard backgrounds.
5. **Colour comes from the cover.** The accent is BookMaster's terracotta
   (`#cd844f` dark / `#a0532a` light); Now Playing and the book detail tint
   from the cover's dominant colour.
6. Dynamic Type, VoiceOver labels and Reduce Transparency must keep working:
   no fixed-height text, every icon-only button has an `accessibilityLabel`.

## The look (Aug 2026 overhaul): calm

Soft shapes, warm quiet colours, and movement that settles rather than snaps. The covers are the loud thing on a
screen; everything the app draws around them stays quiet. `Design/Theme.swift` holds it, and every screen draws through
it, so the app feels one way from end to end.

- **Rounded, generously.** A corner is never sharp: `ptCard()` takes a radius into the app's soft range (12–26) and
  adds a wide, faint shadow — a card resting on the page. `ptLeaf()` is the same for a section across the width.
  `ptIndexTab(active)` is a capsule with a suggestion of an edge, never a rule. `PTRibbon` is a rounded bar that
  glides to each new place (`spring`), and `PTRule` is a single hairline rather than a drawn line.
- **Warm, quiet colour.** Screens sit on warm paper (`ptPage`), cards on `ptCard`, a surface behind content on
  `ptRaised`, the softest edge on `ptHairline`. The one colour that is not the book's is the seal (`Color.ptAccent`),
  used small: a figure, the filter being shown, a button's fill.
- **The book's colour, washed.** The Continue card takes a wash of the cover's colour (`BookCoverView.tint`,
  `ptCard(cornerRadius:tint:)`); a grid cell names each book on its own art in white with a soft shadow behind the
  lettering, never a block over the picture. `ptStage(colour)` puts a book's light faintly behind a whole screen.
- **Soft type.** A book's name is the one serif (`Font.ptSerif`); the app's own titles are rounded and semibold
  (`Font.ptDisplay`); figures are rounded (`Font.ptFolio`). Navigation titles are rounded (`PTAppearance.install`). No
  heavy weights, no drawn rules, no small-capital tracking.
- **Fluid motion.** Changes settle with springs (`spring(duration:bounce:)`) through `ptAnimation`, which is the one
  place Reduce Motion is honoured — a place that changes eases into the new one rather than jumping.
- **A cover is a bound book** (`BookCoverView`): 6 pt corners, a hinge along the spine and a sheen over the paper, a
  hairline so a white page still reads, a tight shadow and a soft one. A book with no art gets a **jacket**: one of twelve
  book-cloth colours picked from its title and author (the web's `generatedCover` picks the same way — FNV-1a over the
  UTF-16 code units, mod 12 — so a book is one colour in both; `BookJacket` holds it and `ios/Checks` pins both sides).
- **The inks** are the seal (terracotta, `ptAccent`) and its softer companions — brass (`ptBrass`) for a goal reached,
  verdigris for what is listened to, plus `ptDenim`/`ptPlum`/`ptSage`/`ptBrick` for tags and Settings icons. Inks
  colour small shapes and figures — never a paragraph of text.

## Structure

```
TabView                       (iOS 26: minimises on scroll, mini player docks above it)
├─ Read         the book you are in, as a soft card — its cover resting on a wash of its own colour, the title and what
│               is left of it beneath — today's goal as a leaf, the two tiles beside it (what you are listening to, what
│               comes next), the other reader, what you kept, and "Also reading" as a softly spaced wall of covers
├─ Library      NavigationStack: a shelf strip across the top · the covers below it in a soft grid, named on their own
│               art (series sections, or the wall) · search finds passages too
├─ BookMaster   tracking: this phone's reading time always; linked: streak, goals, achievements, shelf, partner,
│               suggestions — badge = suggestions waiting
└─ Search       role: .search — library search, books and audiobooks
tabViewBottomAccessory:  mini player (audiobook or read-aloud) with a soft bar for its place → Now Playing;
  before iOS 26 the same strip rides as a floating glass capsule in a bottom safe-area inset instead
Now Playing:   a spread — the jacket on the left page and its name on the right (kicker with the percent, the title,
               the author, the chapter) — then the scrubber, transport and extras, over a flat cover-tinted backdrop
Settings:  gear in the Library toolbar → sheet (BookMaster, read-aloud voice, speed and highlights, watched folder, backup)
```

## Screens

| Screen | Liquid Glass treatment |
|---|---|
| Reading | The soft card: the cover resting on a wash of its colour, its title beneath, a rounded progress bar and one glass button, the goal as a leaf, two tiles, "Also reading"; no glass but the buttons |
| Library | A softly spaced wall of covers, named on their own art, under a shelf strip and a glass nav bar; rounded progress on covers |
| Book detail | Large rounded cover, tinted backdrop (`backgroundExtensionEffect`), glass action buttons (Read / Listen) |
| Reader | Content full bleed. Top: back button, title capsule, grouped actions (contents, search, bookmark) as glass. Bottom: floating glass bar — text settings, read aloud, position scrubber. Tap toggles both. |
| Now Playing | A spread: jacket and its name side by side over a flat cover-tinted backdrop, scrubber under them, glass transport cluster in one container, speed/sleep as glass menus |
| Mini player | `tabViewBottomAccessory`: art, title, play/pause, skip, with a soft bar along its bottom edge |
| Sheets | System detents; toolbar buttons use system glass; `PTForm` for settings |

## Phases (each one ends with a green macOS build) — all done

A ✅ B ✅ C ✅ D ✅ E ✅ F ✅ (see git history on `claude/native-overhaul`).

Since then: the reader's footer carries a draggable position scrubber, the reader's chrome follows the page's
light/dark theme (`preferredColorScheme`), and a **Back** chip floats above the footer after a jump.

Not done: cover-tinted backdrops for the reader. A device pass is still owed — the CI simulator run
(`.github/workflows/ios-sim.yml`) photographs every screen from a Debug build, which is the nearest thing to
looking at it, but it is not a device.

- **A** `Design/Glass.swift` helpers; SDK probe confirms the API names.
- **B** App shell: `TabView`, Settings sheet, playback hoisted out of the full-screen
  view so audio survives leaving the player (needed for the mini player).
- **C** Library and book detail.
- **D** Reader chrome.
- **E** Now Playing and mini player.
- **F** Sheets, empty and error states, accessibility pass.

Nothing here can be seen from the Linux machine this is written on — there is
no simulator. Visual checks happen on a device from the CI-built IPA.
