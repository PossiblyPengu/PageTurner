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

## The look (Dec 2026 refresh): paper and ink

The suite is one family: BookMaster's palette and type, drawn natively. `Design/Theme.swift` holds it.

- **Paper.** Screens sit on `ptPage` (BookMaster's `paper-950`, warm cream / warm near-black), cards and cells on `ptCard`,
  chips at rest on `ptRaised`, every edge a `ptHairline`. `ptCard(cornerRadius:tint:)` is the one card (paper, hairline, a
  breath of shadow, an optional wash of a book's colour); `PTList`/`PTForm` are `List`/`Form` on the page — use them, not the
  bare ones, or a screen is system grey. System bars, sheets, menus and glass stay the system's.
- **Serif is the book, sans is the controls.** Navigation titles (large and inline, lettering only — `PTAppearance.install`),
  a book's title anywhere it is shown, and section headings like "Also reading" are New York (`Font.ptSerif`); buttons, labels
  and settings rows are San Francisco. The web apps do the same with Fraunces (`PageHeader`, a book's page).
- **A cover is a bound book** (`BookCoverView`): 6 pt corners, a hinge along the spine and a sheen over the paper, a hairline so a
  white page still reads, a tight shadow and a soft one. A book with no art gets a **jacket**: one of twelve book-cloth colours
  picked from its title and author (the web's `generatedCover` picks the same way — FNV-1a over the UTF-16 code units, mod 12 —
  so a book is one colour in both; `BookJacket` holds it and `ios/Checks` pins both sides), a ruled frame, the title in serif and
  the author in small capitals, lettering sized to the cover.
- **Colour comes from the book.** Book Info's backdrop, Now Playing's, and the Continue card's wash take the cover's average
  colour, or the jacket's when there is none (`BookCoverView.tint`). The player shows the jacket, not a headphones tile.
- **Earthy hues** for tags and Settings icons: `ptDenim`, `ptPlum`, `ptSage`, `ptBrick` (the web's ramps), the terracotta for
  the rest. Never for text.

## Structure

```
TabView                       (iOS 26: minimises on scroll, mini player docks above it)
├─ Reading      the book you are in (Continue card, time left) and the others you have begun — one tap back in
├─ Library      NavigationStack: shelf chips · filter (All / Books / Audiobooks) · status · cover grid
├─ BookMaster   tracking: this phone's reading time always; linked: streak, goals, achievements, shelf, partner, suggestions — badge = suggestions waiting
└─ Search       role: .search — library search, books and audiobooks
tabViewBottomAccessory:  mini player (audiobook or read-aloud) → tap opens Now Playing sheet;
  before iOS 26 the same strip rides as a floating glass capsule in a bottom safe-area inset instead
Settings:  gear in the Library toolbar → sheet (BookMaster, read-aloud voice, speed and highlights, watched folder, backup)
```

## Screens

| Screen | Liquid Glass treatment |
|---|---|
| Library | Grid under a glass nav bar; hero "Continue" card; progress ring on covers |
| Book detail | Large cover, tinted backdrop (`backgroundExtensionEffect`), glass action buttons (Read / Listen) |
| Reader | Content full bleed. Top: back button, title capsule, grouped actions (contents, search, bookmark) as glass. Bottom: floating glass bar — text settings, read aloud, position scrubber. Tap toggles both. |
| Now Playing | Cover-tinted backdrop, large art, glass transport cluster in one container, speed/sleep as glass menus |
| Mini player | `tabViewBottomAccessory`: art, title, play/pause, skip |
| Sheets | System detents; toolbar buttons use system glass; `Form` for settings |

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
