# iOS app — agent reference

This is the reference for the app, which sits at the top of the repository: the build and release
pipeline, the Readium gotchas that have cost builds, the Liquid Glass UI rules, the BookMaster link,
and read-aloud / audio internals. It is the detailed half of the repository's agent instructions; the
root `AGENTS.md` is the short index and the repo-wide gates. Read this file before changing anything
under `ReadiLeaf/`.

## iOS app (`ReadiLeaf/`)

`ReadiLeaf/` is the app and `ReadiLeaf.xcodeproj` its project: a native SwiftUI reader and
audiobook player built on the Readium Swift toolkit (pinned to 3.11.0), linked to BookMaster. It
replaced the web app (a PWA in `docs/`), which has been removed — the last commit that has it is
`f251bbf`. See `README.md` for the feature list and `ReadiLeaf/DESIGN.md` for the Liquid Glass
design rules.

### Building and checking

- There is no Mac on this machine — builds run on GitHub Actions macOS runners.
  `.github/workflows/ios.yml` installs XcodeGen, generates the project from `project.yml`,
  builds Release unsigned (`CODE_SIGNING_ALLOWED=NO`) and uploads `ReadiLeaf.ipa` (artifact
  `ReadiLeaf-ipa`). Install it with FlareStore (or Sideloadly) unless the project only needs a look:
  `ReadiLeaf.xcodeproj` **is committed** (Xcode 16 synchronized folders, so a new Swift file under
  `ReadiLeaf/` joins the target with no project edit), because Run and the app's build tool both need
  a project in the repository. CI still regenerates it from `project.yml` before building, so a
  *setting* added there belongs in the committed project too — `scripts/version.js` writes the version pair
  into both, and `npm run version:check` fails if either drifts.
- **Releasing:** every green build on `main` is a release (Dec 2026: the tagged stable releases, `ios-release.yml`,
  the `ios-stable` release and the app's Stable/Nightly switch were retired — do not bring a second channel back). CI
  versions each build in `ios-build.yml`: `MARKETING_VERSION` is the major.minor from `project.yml` and the run's number
  (2.20.495), and `CURRENT_PROJECT_VERSION` is the run's number too, so a release's version ends in its build number and
  only rises. **Built once:** `ios.yml`'s `built` job finds the green branch build of the commit main got, or of an
  earlier one with nothing the build reads changed since (a docs or scripts commit is not built on the branch), waiting
  for one still going, and main publishes that IPA, under the branch run's number, instead of building it again; main
  builds for itself only when there is none (a commit pushed straight to main, a merge commit, an IPA past its 14
  days). A pull request from a `claude/**` branch is not built either — its pushes are. FlareStore compares that version to choose the newest and against the one the installed app reports;
  iOS allows three numbers, which is why the build is the patch. Raise the minor for a bigger change
  (`npm run version 2.21.0`); the patch in `package.json` is not what ships. `Tools/publish-release.sh` makes the
  `v<version>` release (GitHub's "Latest"), then copies its files onto the rolling `ios-latest` release.
- Push, then read the run's result before pushing again — the workflow cancels an in-progress run
  on the same branch, so back-to-back pushes never report. Compiler errors are in the job log
  (`grep "error: "`); the job summary also lists diagnostics.
- Two gates in `ios-build.yml` keep that true: **No warnings in the app's own code** fails the build on any
  `warning:` whose path is under `ReadiLeaf/` (not `build/SourcePackages`, so a Readium or SDK deprecation
  cannot break a build the app can't fix), and **Committed Xcode project matches project.yml** *warns* when the
  project differs from what xcodegen makes, and uploads the project it made as the `xcodeproj-generated` artifact —
  commit that. It only warns (Dec 2026): the build uses the project xcodegen just made, so a stale committed one never
  made a build wrong, only stopped it; but it is what Run and Xcode open, so keep it in step. XcodeGen is installed at one exact version (`XCODEGEN_VERSION` in `.github/actions/ios-env`, from
  its GitHub release, not brew), so the gate is always strict; raising the version means committing its project too.
- **What has stopped the build** (Dec 2026, nearly every red run), so write it right the first time — the app is
  Swift 5 mode with concurrency warnings, and each of these is a warning the gate fails on, ten minutes in:
  - A plain constant (`static let key = "…"`, a number, a URL, a `Notification.Name`, a set of strings) on a
    `@MainActor` type, read from a background closure, a detached task, a delegate callback or a `Sendable` closure
    (an observer's block). Write it `nonisolated static let`. `Tools/check-actor-constants.py` finds a plain one that
    isn't, in seconds — it is part of `npm run lint` and `Checks/bookmaster/run.sh`, and the first step of the build.
    A constant built from main-actor state (`LibraryView.pickerTypes`) can't be nonisolated: read it on the main actor.
  - A `var` captured and changed inside `Task.detached` or a concurrent closure: give the closure a small
    lock-guarded box (as `BackupStore.Bytes`) or return the value instead.
  - `try` or `await` in front of a call that doesn't throw or suspend, and a `switch` case a pattern above already
    covers: the compiler warns on each.
  - In an `init`, reading `self` (a property, a method) before every stored property is set — an error, not a
    warning: work the value out in a local first, then assign it.
  - The Xcode project out of step with `project.yml` stopped five builds; it is only a warning now (the drift gate
    above), but after editing `project.yml` still commit the project xcodegen makes. Files added under `ReadiLeaf/`
    need nothing (a synchronized folder).
- **Xcode:** CI builds on GitHub's `xcode-27` runner image (macOS 27) with Xcode **27.2**, pinned to the minor
  (`xcode-version: "27.2"` in `ios-env`). It was pinned to the major ("27") until Dec 2026, when the image's default
  moved to 27.3 and every build failed resolving sherpa-onnx (`failed extracting onnxruntime-macos-shared…xcframework:
  symlink 'Resources' points to a nonexistent target`, exit 74) — a fresh package resolve, which also invalidated the
  compiled-package cache below, whose key names the Xcode build. 27.2 builds it. Moving on is a deliberate edit to
  `ios-env` (and `runs-on` in `ios-build.yml` and `ios-sim.yml` for a new major), made once a build has gone green on
  the newer one.
- **The compiled packages are cached between runs** (`.github/actions/ios-env` restores them, `ios-keep-packages` saves
  them after a build that worked): Readium, sherpa-onnx and the rest compile once per Xcode build and package versions,
  not on every push, so a run compiles only the app. The app's own outputs are never cached, so the app always
  compiles and the warnings gate always reads a fresh compile. A new entry is saved only when the resolved versions or
  `project.yml` change. Suspect a stale cache: raise `ios-packages-v2` in `ios-env` (or delete the `ios-packages-*`
  entries under Actions → Caches) and the next run compiles everything again. The entry holds paths under the checkout
  folder (`/Users/runner/work/ReadiLeaf/ReadiLeaf`), so a rename of the repository makes it stale too — v2 because the
  entry v1 saved under the old checkout folder could not be found.
- `Resources/espeak-ng-data` is espeak-ng's phoneme data, pruned to the languages `NeuralVoices.json` speaks by
  `Tools/prune-espeak-data.py` (dry run without arguments, `--write` to delete; keep `phondata`, `phontab`,
  `phonindex`, `intonations` and `phondata-manifest` whatever the language, and a kept language's regional files —
  the voices ask espeak for `en-us`, `en-gb-x-rp`, `pt-br`, `es-419` and `nb` by those files). Run it again when a voice
  is added.
- **Installed with FlareStore** on the phone, from the one source below; Sideloadly on a computer is the alternative
  (Dec 2026: the separate AltStore / SideStore sources and the combined "every app" source were removed — do not bring
  them back; the one store source is FlareStore's). Update feeds: `Tools/make-update-feed.py`
  writes `update.json`
  (`{app, bundleIdentifier, builds: [{version, build, date, notes, ipa, size, minOSVersion}]}`, newest first,
  fifteen at most, one row per build number, read off the IPA itself; each row's `ipa` is that release's own asset,
  never a rolling alias). Only ReadiLeaf's own builds are carried: a row whose IPA is not `ReadiLeaf.ipa` is a build
  of the app's earlier names, another install, and is dropped — and every link kept points at this repository
  whichever name it was published under. `ios.yml` publishes it with each release and rolls it onto `ios-latest`
  (`Tools/publish-release.sh`, tested in `tests/ios-release.test.js`). `docs/_redirects` exposes it as
  `readileaf.pages.dev/update.json` and the IPA as `/ReadiLeaf.ipa`.
- **The one store source FlareStore adds**: `Tools/make-altstore-source.py` writes `altstore.json` — one source, one
  address, **every release in one `versions` list**, newest first, fifteen kept, each row under its build's own version.
  FlareStore's version list shows only each row's `version`, date and size, compares `version` to choose the newest,
  and compares it with the installed app's. Rows from before every build was a release are relabelled: a nightly then
  carried 2.20.0 for every build, written "2.20.0 nightly 484" (which FlareStore read as a pre-release of 2.20.0 and
  offered below October's "2.20.0 stable") or "2.20.0.484 nightly", and is listed as 2.20.0.484; a release of then as
  its plain version. Dates are full UTC timestamps (a bare date showed a
day early in the US), and the update feeds are read too, so a build the source missed is filled in. Only ReadiLeaf's
  own builds and news are carried: a row whose IPA is not `ReadiLeaf.ipa`, and news of the app's earlier names, are
  another install and are dropped; every link points at this repository and calls the app ReadiLeaf. The app is
  listed as "ReadiLeaf Reader": FlareStore links an app to the App Store listing of the same name, and the App Store's
  "ReadiLeaf" is another developer's app (the home screen name is unchanged). Its
  `appPermissions.privacy` is the IPA's own `NS*UsageDescription` keys. Every release rewrites it, on its own tag and
  the rolling `ios-latest` release (`Tools/publish-release.sh`). `docs/_redirects` exposes it as
  `readileaf.pages.dev/flarestore.json`, which the install page's `flarestore://viewSource=` link opens. FlareStore
  signs with a certificate and installs on the phone; Sideloadly is the route that needs a computer. A copy signed one
  way is a different app to iOS from one signed the other (an empty library): the install page, the README and the
  Updates page's backup footer say to back up in the old copy and restore in the new.
  `Settings/Updater.swift` is the app's own check of the feed (Settings → Updates): it compares the feed's newest
  `build` with `CFBundleVersion` (every build number rises; `UpdateRule`, Linux-checked) and tells the reader a newer
  release is published, with
  **Install with FlareStore** (opens `flarestore://viewSource=` + the source; where that is not taken, the source's
  address is copied instead), **Copy the Download Link** (the build's own IPA, which FlareStore signs from a URL) and
  **Send the IPA to Your Computer** (a share sheet, for Sideloadly) — it never installs one, because a sideloaded app
  can't replace itself. There is one feed and no channel to follow (the `updater-channel` an older install saved is
  removed at launch). A version that ends in its build number is shown once ("2.20.495"); an older build's says its
  build beside it ("2.20.0 (490)"). A build the reader skipped (`updater-skip-build`, one number, not a
  watermark) is not offered again; the ones after it are. Screens are pinned from a simulator run (`screens-baseline/README.md`).
- `.github/workflows/ios-sim.yml` (two halves, `screens` and `voices`, artifacts `simulator-screens-<half>`; a push photographs the voices alone, the screens by hand) is the nearest thing to looking at the app: a **Debug** build in the
  iOS Simulator, launched once per screen (`Tools/simulator-shots.sh`) and photographed; the
  `simulator-screens` artifact holds PNGs, the app's log and any crash report. The launch arguments
  (`-PTDebugScreen`, `-PTDebugSeed`, `-PTDebugReaderSheet` (incl. `readaloud` with `-PTDebugHighlights sentence,line,word` and `-PTDebugVoice neural`), `-PTDebugReaderScroll` (scroll-mode layout for `reader`), `-PTDebugSettingsPush`, `-PTDebugVoiceSource`,
  `-PTDebugNeuralProbe <voice key>`, `-PTDebugSpeechProbe`) are read by `Debug/DebugScenario.swift`,
  which is `#if DEBUG` only — none of it is in the IPA. Download with
  `gh api repos/<owner>/<repo>/actions/artifacts/<id>/zip`. **A push to a `claude/**` branch photographs the `voices`
  half only**, never main, which gets the same commits (Dec 2026: main's second run was 4,000 of 6,500 Mac minutes in two
  weeks); **the `screens` half is photographed by hand, from Run workflow**, when a screen has changed — the chat's own Run
  is where a screen is tried, and its stream photographs nothing back — and a commit pushed straight to main is
  photographed there too. A commit already photographed and passed is not
  photographed again (for a push: its voices); a run that skipped its photographs does not count as one; a change to the notes alone
  (`ReadiLeaf/**/*.md`) starts neither this nor the IPA build. **A step that logs when it is done is photographed
  then** (`UNTIL=<regex> shot …`; the shot's seconds become the most it waits): the voice probes, read-aloud's first
  marked word, the finish sheet, the open-in checks (Dec 2026: the neural probe said ok at 8 s and was waited on for
  120). Read-aloud's steps get up to `SPEAKS` (45 s): on the runner the page takes ~20 s to show and the first word
  comes 16-36 s after launch, so a 20 s limit photographed the loading spinner for seven of them. The waiting is one small Perl reading only what is new in the console (`await_count`); re-reading it all each
  second with `tail | grep` cost 0.7 s a look on the runner. A screenshot gets 20 s and one more try (one took 138 s).
  Each shot's `ok` line gives its times (stop · wait · alive · photo); read them before cutting more. The photographs do not hold up a push to main: the IPA build and the checks do, and the
  photographs report after (the update feed never waited for them either).
- **A made-up BookMaster link** — `-PTDebugLinked 1`, Debug builds only: `DebugScenario.linkForPhotos` fills a fake
  account with a ten-row shelf (one book of which is in the seeded library), a partner with a suggestion waiting and
  notices from the rest of the suite, and a book's thread of three notes. `BookMasterClient`'s DEBUG `isFake` then answers
  every read from that and keeps every write on the phone — a status, rating or up-next change moves the fake row, a reading
  position moves its percent, a sent quote says so — so the BookMaster tab, the shelf, the partner strip, the chat dot, the
  settings rows and a book's notes all work in the simulator with no account, no bridge secret and no network. Nothing is
  sent, and a launch without the flag is unlinked again.
- `Checks/bookmaster/` compiles the app's **real** pure-logic sources (BookMaster client and
  models, the `Book` model, text→EPUB converter, chapters, audiobook grouping, resume offer, notification plan, jump
  history, highlight export, reading stats, voice lists, neural voice conversion, word timings, the playhead clock, the page-curl geometry, the standing book's, the chapter cache's stamp and the update rule's) on Linux or macOS with a Swift 6 toolchain and runs them: against a
  live local BookMaster (`run.sh`, needs a BookMaster checkout, `wrangler`, `python3`) or alone
  (`run.sh data`, ~2,200 checks, no servers). Anything that can be written without UIKit/Readium should
  be, so it can be checked there; `assemble.sh` lists the files it copies. `run.sh` stops if the target fails to
  build (it used to run the previous binary and report green).
  The live run (`BOOKMASTER_REPO=<checkout> run.sh`) starts two wrangler servers and can take minutes before the first check: run it in
  the background and read its output, not under a short timeout (a stack cut short leaves `wrangler` processes — `stack.sh stop`).
- **No XCTest target, by decision:** pure logic is covered by `Checks/bookmaster` on Linux (CI's
  `native-logic` job) and the screens by the `ios-sim` workflow's photographs. Do not add a UI test
  suite: it would duplicate those checks at much higher flake cost.
- When touching Readium calls, verify signatures against the toolkit source — the 3.x API changed a lot
  between releases. The `Archive Readium sources` CI step uploads the resolved checkout as the
  `readium-src` artifact.
- Deployment target is iOS 17. Stores that predate it (`LibraryStore`, `ReaderModel`, `AudioPlayer`,
  `ReadingLog`) are `ObservableObject`; newer code (`BookMaster`, `FolderWatcher`, `Notifier`,
  `AppRouter`, `PlaybackCoordinator`, `IntentRouter`) uses `@Observable`.

### Gotchas that have cost a build

- A long chain of view modifiers (sheets, alerts, onChange…) can exceed the type checker
  ("unable to type-check this expression in reasonable time"). Split it into helper functions that each
  take and return `some View` — see `RootView` (`screens`/`bookSheets`/`alerts`/`routing`) and `ReaderView`.
- `[String].union` doesn't exist: build a `Set([...])` first.
- `AnyURL ==` is deprecated: use `isEquivalentTo`. `ReadiumShared.PDFDocument` is a protocol that clashes
  with PDFKit's class — write `PDFKit.PDFDocument`. `Link` and `Color` clash with SwiftUI's: write
  `ReadiumShared.Link`; keep Readium's `Color` in files that don't import SwiftUI.
- Don't dock the mini player with `tabViewBottomAccessory`, nor beside the system's tab bar: with one up iOS draws the bar the
  full width of the screen and without it a compact capsule (so it jumped wider and narrower as the strip came and went), one
  switched on in the same transaction as a tab change sometimes never showed, and nothing drawn beside the system's bar can
  be joined to it. The tab bar is the app's own (`App/Dock.swift`): the `TabView` still holds each tab's state and its bar is
  hidden (`ptDocked`: `toolbarVisibility(.hidden, for: .tabBar)`, `toolbar(.hidden, …)` before iOS 18), and the strip is a
  row of the same glass surface. Don't call the old `tabBarChrome`: a screen that takes the bottom edge says `ptDockHidden`.
- `.backgroundTask` is a *Scene* modifier, not a View one.
- iOS 26 draws a `confirmationDialog` as a popover over the view the modifier is attached to. One attached to a whole
  grid or the root floated in the middle of the screen, over some other book. Attach a dialog about one thing to that
  thing's own view (`BookCellDialogs` on each cover, `RemoveBookDialog` on Book Info's row, the shelf's and duplicate
  group's own rows, the select bar's Remove), with an `isPresented` that compares ids.
- Locking the screen is `.inactive`, not necessarily `.background` — with the keep-awake idle timer or
  live read-aloud the app can be suspended without `.background` ever firing. Anything that must reach
  disk on lock (the reader's position) is saved on `.inactive` too (`ReaderView`); session-end bookkeeping
  still waits for `.background`.
- Logging: `App/Log.swift` writes a rolling `readileaf.log`/`readileaf.prev.log` plus `crash.log`
  (signal/exception trap with a backtrace, then re-raise so the .ips still exists) into
  `Documents/Logs` — shared from Settings → Diagnostics (the app's folder is no longer shown in the Files app, below) — and mirrors to `os.Logger`. A `.running` marker tells
  the next launch whether the previous run ended cleanly; Settings → Diagnostics shows the flag and
  shares a combined report (`Log.shareURL()`). The same deduped queue backs `Log.event`/`Log.error`;
  `Checks` stubs it.
- Catalogue dates are seconds since 1970 on disk but `JSONDecoder`'s default reads 2001-based, which
  moved dates forward 31 years per save. Anything with a `Date` inside `Book` decodes it through
  `StoredDate.read` (see the `Book`, `Bookmark` and `Highlight` decoders).
- Foundation `Process` can hang on Linux; `pkill -f <pattern>` can match its own command line.
- A `Set` literal with a repeated element traps at launch ("Duplicate elements of type … were found in a Set").
- ReadAloud observes `AVAudioSession.interruptionNotification` itself: the TTS engine reports a cancelled
  utterance as finished (`SystemTTSEngine` resumes `speak` on `didCancel`, just as Readium's `AVTTSEngine`
  did), so without it a phone call walks the synthesizer through sentences silently and the failure counter
  drops the chosen voice.
- Word ranges from a TTS engine index the text it was given; if that differs from `locator.text.highlight`,
  the spoken-word locator is garbage and the page follows it to the wrong place (fuzzy text anchoring finds
  *something*).
- The page anchors a locator's text *inside* the element its `cssSelector` names (`rangeFromLocator` in Readium's
  `utils.js`, hypothesis' `matchQuote`: up to half the quote may be wrong, and the best of the candidates wins). With no
  selector the search is the whole chapter, so a sentence the DOM spells slightly differently was "found" screens away and
  the narration follow went there for a second on every such sentence. Never drop `cssSelector` from a locator: Readium's
  iterator writes ids with a leading digit unescaped (`#1abc`, which `querySelector` rejects), and
  `Locator.anchorable` repairs that (`Reader/CSSSelectorRepair.swift`, Linux-checked) instead.
- Fuzz pure helpers with random Unicode and odd numbers before trusting them (a speech-range finder crashed on a
  sample rate of 0): 200k random strings through `SpokenWords.tokens/schedule` take seconds on Linux.
- Decoration templates (HTML + CSS for Readium highlights) can be tried without a device: Readium's compiled
  `readium-reflowable.js` (Sources/Navigator/EPUB/Assets/Static/scripts in the toolkit) runs in headless Chromium
  with a stub `window.webkit.messageHandlers`; call `readium.registerDecorationTemplates({...})` and
  `readium.getDecorations(group).add({id, locator, style, element})` the way `DecorationChange` does, then
  `chrome --headless --screenshot` (or `--dump-dom` to read results back). That is how the word locators and the
  line band were checked. **Load Readium CSS too** (`Assets/Static/readium-css/ReadiumCSS-{before,default,after}.css`,
  with `--USER__backgroundColor` / `--USER__textColor` set on `<html>`'s `style`, as the navigator does): its
  `:root[style*="--USER__backgroundColor"] * { background-color: transparent !important }` blanks any decoration
  whose background comes from a stylesheet, which a bare page does not show. Only a declaration in the element's own
  `style` (with `!important`) survives — the line band's whole look is inline for that reason.

### UI structure (Liquid Glass; see `ReadiLeaf/DESIGN.md`)

- The look is the suite's **poured** one (`ReadiLeaf/DESIGN.md`, `Design/Theme.swift`; BookMaster's `.hero`/`.tile`/`.eyebrow`
  are its twin): leaf green poured into a few surfaces, warm paper and ink everywhere else, and the covers stay the loudest
  thing on a screen that has them. The pieces: `ptHero()` the poured leaf green surface (white ink, grain, two rings) for
  the one thing a screen is about; `ptCard()` a lit-rim card with round corners (12–26) for everything else; the gem
  (`PTGemButtonStyle`, what `ptButtonStyle(prominent: true)` gives) and `PTHeroButtonStyle` (white pill, on a hero) for the
  one button that matters; `ptChip(_:)` for a filter; `PTIconTile` a symbol on a small poured tile; `PTEyebrow` and
  `PTRunningHead` spaced capitals in the seal for the word over a title and a section's head; `PTRibbon` a rounded bar that
  glides; `PTRoom`/`ptPage` the page's wash; `PTList`/`PTForm` instead of bare `List`/`Form` (their rows are `ptCard` paper
  with `ptHairline` between them, and `Section(head:)` puts a `PTRunningHead` over a section); `PTEmpty` instead of
  `ContentUnavailableView` (`PTEmpty.search(text:)` for a search that found nothing); `Color.ptMuted` instead of `.secondary`
  for quieter words, and `ptDanger`/`ptWarning` instead of `.red`/`.orange` for what failed or needs a look (the system's
  are under 3:1 on the paper) — `.secondary` stays only on glass, a cover or the reader's chrome; and `Font.ptDisplay` (the
  display serif, bold — also the navigation titles), `ptFigure` and `ptFolio` for titles, big figures and small ones.
  `Font.ptSerif` is a book's own name. **A corner is always rounded, and text on the poured leaf green is white** — small
  text keeps 4.5:1 (the doc comments in `Theme.swift` say how). Covers are books, as BookMaster draws them: `BookCoverView` bound by `ptBound` (`Design/BookBinding.swift`:
  near-square corners, the spine as a band at the leading edge (6% of the width, in the cover's **most prominent colour**, not
  its average — `ProminentColour` (pure, Linux-checked) sorts a 24×36 copy of the art into hue families and takes the largest,
  a pale or grey one having to lead clearly; `SpineTone` reads it once per image, and the face tells `ptBound` through `spineTone`/`SpineToneKey`
  (`BoardArt`, `RemoteCover`; the cloth with no art) — rolled, with the hinge's groove cut in it; the board is narrowed by
  the same, never cropped) and the page block past the fore-edge, the art itself the front board and nothing else —
  nothing is drawn across it but a breath of light, so no crease bends the lettering. Art near 2:3 fills the board; any
  other shape (an audiobook's square art, a letter-size PDF page) is shown whole on a blurred copy of itself (`BoardArt`,
  rule in `Design/CoverFit.swift`, Linux-checked); the shape is never a `corner` of the call site's), and the one big
  cover on a screen standing turned on its spine (`BookSolidView`, geometry in `Library/BookSolid.swift`, Linux-checked) —
  with a jacket in one of twelve cloths where there is no art (`Library/BookJacket.swift`, the same
  hash and palette as BookMaster's `src/lib/cloth.ts`, Linux-checked), and the shelf names each book **on its own art** in
  white with a soft shadow, never a block over it (`BookGrid.coverName`). The standing book answers a hand: a finger
  tilts it on its spine toward the touch and holds it down slightly (`BookSolidView`'s simultaneous drag, on a
  `contentShape` because `SolidBook` itself is hit-test free). A tap still reaches whatever the book sits in, so Book
  Info's cover picker and the Reading tab's card are unaffected. Now Playing stands the same book facing you
  (`rest: 0`, a finger across it turns it ±28° and top to bottom leans it ±8° — `maxTilt`/`maxLean`; `BookSolid.fitted`'s `lean`
  moves nothing in the box, Linux-checked), its spine and boards' edges in the cover's most prominent colour (`SpineTone`). **The standing book has the flat cover's spine**: its front board
  is `ptBound` like any cover (the strip and groove beside the art) and its side spine is the same `SpineBand`, so the two never differ.
  **The standing book is lit, not drawn flat** (all pure and Linux-checked: `BookSolid.lit`/`relit`/`footprint`, `Library/BookLight.swift`):
  there is one light, a window to the book's upper left (`BookSolid.lightDirection`), and every face is brightened or dimmed
  by how the book's turn has taken it toward or from the light, *relative to where the book rests* (`relit`: the faces' own
  gradients are their light at rest, so a book at rest looks as it did and only a turn changes it); a glossy board throws the
  window back as a glare that crosses the cover as the book turns (`BookSheen` — the board bowed 44°, the glare where its
  surface bisects light and eye; `Glare` draws it, inside the front board's clip); the page block's lines are uneven and gathered
  in signatures (`LeafMarks`, seeded, so a book's edge never changes between draws); the shadow is cast from the base
  where it meets the table (`footprint`: contact, pool, throw), so it turns with the book; and the viewer stands nearer and
  higher than BookMaster's (`BookSolidView.distance`/`eyeHeight` passed to `fitted`, so the fore-edge looms). A turn of the
  phone sways the book the other way and it settles (`BookMotion` feeds `BookSway`, a leaky integral of the gyroscope's
  rate about the phone's long axis — no permission needed; off under Reduce Motion and Low Power Mode, and the
  simulator has no gyroscope). The sign of the sway could not be tried on a device: if the book turns *with* the phone,
  flip the sign in `BookSway.turn`. An ebook opened **opens from the actual 3D book on its page**
  (`Design/BookOpeningLayer.swift`, in a window of its own over everything — `BookOpeningHost`): the standing book on
  Book Info (`BookDetailSheet`'s `coverFrame`, the page's own book hidden while it opens) turns to face the reader and
  grows to fill the screen while its front board swings open on its spine (`BookSolid.open`, hinged at the spine's
  front edge) over the first page inside the book, in the reader's own colour, growing to fill the screen behind it;
  the page then fades into the reader. The timeline is `Library/BookOpening.swift` (pure, Linux-checked; BookMaster's
  `src/lib/bookOpening.ts` is its twin, same numbers; the board's swing is taken on to 180°). The page of Book Info
  stays up under the opening until it is covered (`AppRouter.openingFilled`), which puts it away unseen;
  `AppRouter.launch` holds the reader back until the page fills the screen (`openingCovered`), and the loading reader
  then shows that page alone (`openedByCover`), not the standing book leaning in again. A tap on a book — a cover, a
  list row, or a book pulled out of the bookcase — opens its page (Book Info) in every layout, and the page's Read
  button opens the book from its standing model; a book opened from elsewhere (search, Siri, after the resume
  question) opens as before, under Reduce Motion too. `-PTDebugScreen opening` (with `-PTDebugOpeningAt 0.45`, held
  part way) is its photograph. A screen on `List`/`Form` writes
  `PTList`/`PTForm`; a card is `ptCard()`, never a `secondarySystemGroupedBackground`. Motion goes through `Design/Motion.swift`
  (`ptAnimation`, `ptEntrance`, `ptFloat`, `ptGleam`, `PTCountUp`, `PTConfetti`, the zoom helpers… — `ReadiLeaf/DESIGN.md` lists
  them): the one place Reduce Motion is honoured, and Low Power Mode for anything that moves by itself (`PTMotion.ambient`).
  New motion is added there, not as a `withAnimation` or `#available` at a call site.
- **The wall gathers its series by itself** (`SeriesShelf.gathered`, Linux-checked; on under `libraryGroupSeries`):
  every series of more than one volume stands under its own name, in reading order with what is next, and the books
  outside such a series follow under **Other books**, in the sort chosen; a series of a single volume is no group to make.
  The sort menu's **Group by Series** turns it off and on; the Series shelf and the Series sort show the same groups
  (the Series shelf, single volumes too), and a shelf put in **Your Order** is never gathered — the order arranged is the
  one shown. Only a search or an author's books hide it, as they filter. Held, a series' heading offers **Queue the
  Series**: the series' audiobooks on the phone, not yet finished, go on the audio queue in reading order (`SeriesShelf.queueable`,
  `AudioQueueOrder.addingSeries`), after anything already waiting — when two or more audiobooks of the series are on the phone.
- Fewer places, not fewer things (the UX pass of Nov 2026 — keep it that way when adding): three tabs (Read, Library,
  BookMaster), each a wall of covers. The library has three layouts in the sort menu's own **Layout** menu, named as it
  stands (`Layout: Covers`; `LibraryLayout` in `Library/BookcaseView.swift`, remembered under `libraryLayout`, with the old
  `libraryListView` read until one is chosen; the choices are buttons in a submenu of their own, so the bookcase can be
  turned on from the sort menu): covers, one book per line, and a **bookcase**
  (`BookcaseView.swift`) — each book a spine in its cover's most
  prominent colour (`SpineTone`) or its jacket's cloth, title and author running down it, standing on paper shelves that
  wrap to the width (`BookGrid.bookcaseRows`). A spine wears the book's short marks at its head in its own ink
  (`SpineMarks`: headphones for an audiobook, a cloud for a Drive book, a quiet archive box for a removed file, a quiet
  closed book for one set aside), a finished book's white bloom at its foot, and its title between the two — never across
  them. A spine tapped pulls its book out under that shelf as `BookcasePullout`
  (cover, title, Read/Listen/Download); tapping the book or the spine again opens its page (Book Info), as a cover
  does in the wall, and its Read button opens it — the pullout's own Read button opens it at once. Select mode ticks spines
  instead, and the hold menu, drag-to-shelf, search, sort and the shelf chips are the same as in the grid. **A shelf the reader made can be arranged** (`ShelfArrangeView`, from the sort menu's or the shelf chip's hold menu's Arrange Shelf…, or the sheet's drag handles): the order is kept per shelf in `shelf-orders` (`LibraryStore.shelfOrders`, `setShelfOrder` — renamed and deleted with the shelf), the sort menu then offers **Your Order** for it (`BookSort.Order.yours`, `BookSort.inOrder`), and the grid, the list and the bookcase all read it; a book added since stands at the end, and a book taken off leaves the others where they were. The library's shelves are **one** strip across the top of the wall
  (`LibraryView.smartShelves`/`laterShelves`, then series, Up next and the reader's shelves); the sort menu only sorts. A cover
  lifted off the wall and dropped on a chip is filed on that shelf (`BookGrid.dragsToShelves`; `BookDrag` carries the
  book's id, `LibraryView.file(_:on:)` puts it on) — only a shelf of the reader's own takes one, and a book already there is
  left as it is, so a drop never takes a book off a shelf. Ticking books puts those actions in the select bar for the whole selection — Shelves,
  Status ▸ (Want to Read and Reading with BookMaster linked, Finished here, Set Aside and Pick It Up Again; the rules are `BulkStatus` and
  `SetAside`, Linux-checked),
  Find Details, Download for the books still in Google Drive, and Remove… (one dialog). Every entry is 84 pt wide; the bar is
  centred while they fit and scrolls sideways when they do not, with the row faded into the glass at its trailing edge and a
  chevron at the end while there is more that way — both go the moment the last entry is in view (`SelectBarEdge.more`,
  Linux-checked) — so an entry the edge cuts through reads as continuing rather than as a sliver of a letter. A new entry must
  not re-cut the ones already there (`LibraryView.barEntries`). A book's hold menu carries six things — open, Status ▸, Shelves, Book Info, Edit Details,
  Remove… (each cover's own dialog offers what removing can mean: a Drive book can keep itself without its download) — and Book Info
  the same, with Edit and Share in its bar. **A `.toolbar` must go inside the `NavigationStack`** (on its content): Book Info's was
  put on the stack from a modifier outside it, so its Edit and Share were never drawn and a book's details could not be edited at all.
  Edit Details has the series name and number (the Series shelf and next-in-series go by them). Book Info's author shows
  that author's books in the library as the strip's lit shelf (`LibraryView.authorFilter`,
  `BMShelf.sameAuthor`); ✕ or any other shelf goes back. It used to fill the search field, and iOS hides the field's clear
  button once it isn't being edited: no way back to all the books. In the reader the selection menu is iOS's own + Highlight + More… (`SelectionChoicesSheet`,
  `ReaderModel.act(_:on:)`: the choices take the selection they were given, it is cleared before the sheet); search is a Contents tab;
  the Reading sheet is one short screen with More Options (`ReaderMoreOptions`), and read-aloud's settings open from the read-aloud
  bar (`ReadAloudSheetContent`). A new action goes into one of these, not a new button or menu.
- A book can keep a look of its own (`ReaderModel.usesOwnLook`, `BookLooks` in `Reader/ReaderSettings.swift`): **Use for
  this book** in the Reading sheet stores the whole `ReaderSettings` — theme, type, layout, read-aloud speed and the rest —
  under the book's id in `reader-looks`, and what is changed while it is open is saved there rather than for every book
  (`saveSettings()`). A book with no entry follows the shared `ReaderSettings`, which is what Settings → Reading edits, and
  opens in it. **Reset to the Shared Look** forgets the book's own and takes the shared one up at once (an audiobook's
  speed, `Book.audioRate`, is the audiobook's own — the reader never opens one). Everything outside the reader that
  speaks of how a book reads — the Reading tab's time left, the opening's page colour, Highlights' theme — reads
  `BookLooks.settings(for:)`, the book's own look or the shared one. The looks decode one by one: an entry this build
  can't read (from a newer one) is skipped, never all of them. A font removed in Settings → Reading leaves every look
  that used it (shared and each book's) on the book's own face, and a look naming a font not on this phone (a backup
  restored elsewhere: the fonts aren't in it) opens in the book's own face.
- A page palette can be made too (`ReaderSettings.ThemeChoice` is a raw string; `PageThemes`/`PagePalette` in
  `Reader/ReaderSettings.swift`): the Reading sheet's tiles end in **New Theme…** (`ThemeComposer` in
  `ReaderSettingsView.swift`) — a medium sheet with a live sample paragraph in the reader's face and ink over the page's
  colour, five page colours and five ink colours to pick, and a name; Save is the only leaf green on it. Palettes are kept by
  name in `reader-themes` and a built-in's own is worked out in code. `background`, `text`, `isDark` (read from the page's
  lightness) and `readium` all come from the palette, so a book with its own look takes a palette of the reader's exactly like
  a built-in one; a tile swiped away is forgotten and a book set in it goes back to Paper.
- **Night Light** (`NightLight` in `Reader/NightLight.swift`, Linux-checked; `ReaderSettings.nightLight` with its `warmth`
  and `dim`, kept with the rest and never on unless the reader turned the switch on — a look saved before the switch with
  a warmth or dimmer already set decodes as on): the Reading sheet's light section (`NightLightControls`, also in the quick
  Light sheet — the footer's Night Light… hold menu, a long press of the settings button; its height follows its rows, short
  with Night Light off and tall with the sliders out) holds the switch, a warmth slider and a dimmer. Turning it
  on starts the warmth and dimmer at `NightLight.startWarmth`/`startDim` when nothing has been set yet. On, `ReaderVeil` —
  the page view's own layer, under every control and sheet — lays a soft tint of the theme's leaf green (`Color.ptAccent`,
  multiplied, at most `NightLight.stain` of the warmth) and a black lowering (up to 0.6), and nothing shows while it is off.
  The warmth slider says how warm it is as it moves (`NightLight.warmthLabel`). The narration's `ScreenDimmer` is untouched
  by it and goes on working with it. Its **schedule** (`ReaderSettings.nightLightSchedule`, a `NightLight.Schedule` —
  Off, Times or Follow the Sun; a look saved with the old switch on decodes as Times — with `nightLightFrom`/
  `nightLightTo`, minutes after midnight — 10 pm to 7 am to begin with — and `nightLightPausedDay`, the day the reader
  turned the light by hand; per look as the rest, and edited in Settings → Reading's Night Light section,
  `NightLightScheduleRows` — a menu of the three: the two times, `NightLight.date(minute:)`/`minute(_:)`, or the day's
  sunset and sunrise, and the footer saying the light is given back outside the window): while the app is open and the
  schedule is on, the page is lit inside the window and given back outside it — `ReaderModel.refreshNightLight()`,
  when the book opens, every 30 s and after a settings change (`SunWatch.changed` too) — by `NightLight.scheduleNow`
  over `scheduled` (a window across midnight runs to the end of the day, both ends the same the whole day). **Following
  the sun** (`NightLight.sun(latitude:longitude:on:calendar:)`, SunCalc's arithmetic, Linux-checked; `SunWatch` in
  `Reader/SunWatch.swift` asks CoreLocation, with `NSLocationWhenInUseUsageDescription` in `Info.plist`): chosen, it asks
  the phone for its location and works out today's sunset and sunrise — `NightLight.Sun` is a `window`, or a day the sun
  never sets or never rises — shown in place of the two times; the day's sun is kept in `night-light-sun`
  (`NightLight.SunDay`) so it works offline and the phone is asked no more than once a day. A day without a window
  (refused, lost, or a sun that never sets or never rises) says why in the row and keeps the two times set
  (`NightLight.window(for:from:to:sun:)`). Turning Night Light by hand pauses the schedule for the rest of that day
  (`setNightLight`); the schedule's own turn (`setScheduledNightLight`) starts the warmth and dimmer when neither is set,
  as the switch does, and never pauses. The quick Light sheet is taller again with the schedule on
  (`NightLight.sheetHeight`).

- `Design/Glass.swift` is the only place that touches `glassEffect` / `GlassEffectContainer` and the
  `.glass` button styles — call its `ptGlass`, `PTGlassGroup`, `ptButtonStyle` helpers, never
  `#available(iOS 26, *)` at a call site. Glass is for controls floating over content, not content.
- `App/RootView.swift` is the tab shell: a `TabView` with its own bar hidden and the dock over it (`App/Dock.swift`, one
  path on every iOS). **The dock is the tab bar and the mini player as ONE glass surface**: `DockView` draws the strip
  (`MiniPlayer`/`NarrationMiniPlayer`, with its ribbon *under* its row) above the three tabs, rising out of them when something
  plays; `DockState` (an `@Observable` in the environment) holds whether it is folded, how tall it stands and who has asked it
  to step aside. A tab's content leaves its room with `ptDockRoom` (a bottom safe-area inset the height of the dock, `0` while
  it is hidden), a screen that takes the bottom edge — the reader with its chrome down, the select bar, a web page — says
  `ptDockHidden(_:)`, and the three scroll views a page is read in (`LibraryView`'s wall, `ReadingNowView`, `BMPageScroll`) say
  `ptDockScroll()`: it folds on the way down and opens on the way up (iOS 18's `onScrollGeometryChange`; before that it stays
  open), by `DockScroll`'s rule (pure, Linux-checked: 28 pt of travel, always open within 16 pt of the top, the bounce at the end
  of a page ignored). Folded, it is one row: the tab you are on (tap it to open) and the strip beside it — alone, a round pill at
  the leading edge. **The fold is one move, not one picture swapped for another**: the strip drops from above the tabs into
  their row as the tabs draw in to the round button (and back up as it opens). `App/DockLayout.swift` (pure, Linux-checked)
  says where every part is at any `fold` 0…1 — each is a straight line between its open and folded places — and `DockSurface`
  is `Animatable` over fold, the strip's presence and the selected tab's index, so one spring carries the surface, the strip,
  the lozenge and the icons together, and the same drives the strip's arrival and the lozenge's slide. Don't go back to an
  `if folded { … } else { … }` of two trees: it cross-fades them and the strip jumps. The glass is one `SurfaceShape`
  (a rounded rect at the surface's rect in a fixed, transparent frame), and the touch area is that same shape, so a folded
  dock blocks nothing above it. The strip tells the dock its cover's colour through `DockTintKey`, and the glass takes a breath of it.
  `App/AppRouter.swift` decides what presents over
  the tabs (reader, book sheets, settings, the "continue from BookMaster?" prompt).
- Audiobooks play through `Audio/PlaybackCoordinator.swift`; `NowPlayingView` and `MiniPlayer` observe
  it. **The queue** (`Audio/AudioQueue.swift`, its rules pure in `AudioQueueOrder.swift` and Linux-checked): another
  audiobook's hold menu offers **Play Next** (front of the line) and **Add to Queue** (end), and the same two are in
  Now Playing's ⋯ menu, the Chapters sheet's Up Next section and the queue sheet (`AudioQueueSheet.swift`) — which
  reorders by drag, swipes to remove and clears. The line is kept between launches in `audio-queue`; a book added twice
  moves instead of doubling, and the book on stage never queues behind itself. A book removed or set aside is dropped
  (`AppRouter.putAway`, `LibraryStore.setAside`), and the line is pruned against the library as it changes
  (`RootView`). **Queue the Series**: a series heading in the Library, held, offers it (`LibraryView.seriesSection`,
  `runHeading`) when two or more of the series' audiobooks are on the phone (`SeriesShelf.audiobooks(…, away:)`, Linux-checked
  — `away` is every book in Google Drive or without a file). It puts the series' audiobooks not yet finished
  (`SeriesShelf.queueable`) on the line, in reading order, after anything already waiting (`AudioQueueOrder.addingSeries`):
  one already queued moves, the book on stage is not put behind itself, and a finished audiobook is left out. The count
  queued is said for a few seconds (`LibraryView.queueNote`, the banner) and announced. Now Playing says what is next under the title, and the dock strip says it under the book while the queue
  has one. **The hand-off:** when an audiobook plays out, the finished prompt still asks once; answering it (dismissing
  the sheet) takes the next book from the line, starts it over (`LibraryStore.restart`) and plays it
  (`PlaybackCoordinator.start(…, playing: true)` → `AudioPlayer.startsPlaying`), unless the prompt opened another book
  first. Chapters (`Audio/AudioChapter.swift`) are an m4b's embedded markers or one per file. Now Playing's bar spans
  the chapter being played unless the listener switches it to the whole book (`player-bar-book`); what it spans and
  the place a finger asks for are `PlayerSpan` (`Audio/PlayerPour.swift`, pure, Linux-checked), and the span is held
  while a finger is on it, so dragging to a chapter's end doesn't move the bar under the finger. The player's colour
  is `PlayerPour`, in the same file (DESIGN.md says how).
  The sleep timers are one bell rung once at the deadline (`Audio/SleepTiming.swift` is the pure
  arithmetic, Linux-checked): whatever can move it — a seek, the rate, a resume — re-arms it, and
  chapter-end fires exactly on the boundary (a paused player keeps the bell set for `play()` to
  re-aim). A player paused ten minutes gives the audio session back, but only when
  `AudioFocus.soleOwner` says the session is really its own. The length of sleep timer chosen last is kept
  (`audio-sleep-min`) and ticked in the menu, and the mini player says the time left while it runs — Off leaves the
  memory alone. A speed can be set for every book (`audio-rate-every-book`, the speed menu's own switch): each book then
  opens at the speed last set, and a change is not written onto the book it was made in (`AudioPlayer.rate`'s didSet skips it).
- Read-aloud outlives the reader (`Reader/ReadAloudHost.swift`, `Audio/NarrationMiniPlayer.swift`, `Audio/NowPlayingBar.swift`): leaving the
  reader (a tab switch, the Back button) used to stop the voice. Now `ReaderView.onDisappear` hands the `ReaderModel` to `ReadAloudHost`
  while narration is under way (`leave`), so the navigator, the publication and the voice stay alive, and the now-playing strip — the same
  bottom-accessory slot as `MiniPlayer`, with the book, chapter, previous/play/next sentence, and Stop + sleep timer on a long press — is
  shown for `host.held`. Tapping it (`AppRouter.openNarration`) opens the book again and the same reader is taken back (`take(for:)`). While
  the reader is away `ReadAloud.onScreen` is false: nothing is followed, painted or measured per word. Whether it is away or not, each new
  sentence is reported (`onNarrated` → `ReaderModel.narrated(to:)`) so the saved place, the BookMaster progress and the sitting move with the
  voice: the page only follows it, so while `narrationAhead` holds, a place the navigator reports *behind* the narrated one — a page still
  catching up, or a webview reloaded to where it was when the phone locked — is ignored and never saved (`NarrationLead`, Linux-checked); a
  jump the reader asked for (`navigate`, Back) gives the page the lead back, and when the voice ends the page is taken to where it stopped.
  When the reader is back (`show`) the page catches up to the sentence being said. One voice: showing a reader for another book stops what is held; deleting a book stops its narration. Which strip
  shows when an audiobook is loaded too is `NowPlayingBar.choose` (pure, Linux-checked): whichever last took the stage, i.e.
  `AudioFocus.holder` (now `@Observable`; it mirrors `RemoteControls.activeOwner`) — read aloud in the reader on screen
  counted as contending too (`ReadAloudHost.shown` is observed), and neither the audiobook's full player nor the narration's
  reader docking a strip for itself while its own controls are on screen. **The lock screen's Now Playing card is the
  holder's alone**: `ReadAloud.publishNowPlaying` and `AudioPlayer.updateNowPlaying` (and their playback-state writes) write
  only when `RemoteControls.activeOwner` is theirs, so a narration paused by an audiobook — or a paused audiobook — cannot
  write its book over the stage holder's card. `RemoteControls`' `refresh` puts the holder's own card back when the stage
  changes hands or an owner unregisters. The simulator run (`-PTDebugReaderSheet readaloudaway`)
  starts the voice, leaves the reader and fails if no `PTNarrated` line follows; `68-readaloud-strip` is the photograph.
  Play asks the page where its first sentence on screen is (`ReadAloud.firstOnScreen`, Readium's `firstVisibleElementLocator`, which
  waits for the page to load and then for its script). A page out of its window may not answer until it is back, so that ask is given up
  the moment the reader is left or the phone locked, and after 12 s in any case. The voice then starts at the navigator's own place. Without
  that, Play followed quickly by Back was a voice that never began, and the strip's Play asked the hidden page again; this was the
  simulator run's "read-aloud did not go on after the reader was left" in about half the runs.
- One voice, always known to a reader (`ReadAloud.current`, `ReadAloud.stray`): a voice's play loop holds itself alive (its task retains the
  synthesizer), so a reader that is torn down mid-sentence leaves it speaking with nobody's controls showing it — and Play, offered afresh, started a second
  beside it (the double play after unlocking). `begin` now stops whatever `current` voice there is first (also cutting the shared `NeuralPlayer` and the
  shared `AVSpeechSynthesizer` at once, `SystemTTSEngine.silence`), and a reader that finds a voice with no reader (`ReaderModel.adoptStray`, at
  `readerShown` and when it has opened) stops it and starts its own from the sentence it was on. `ReadAloud.owner`/`bookID` are set by the reader that
  starts it. The log's "reader in front" line (every `.active`) says what the reader and the app each think the voice is doing — read it first when the
  controls and the sound disagree. A reader coming back to the front does not move the page at once: `ReadAloud.afterSettling` waits 450 ms for the web
  views to wake, then paints the marks afresh and moves the page once, without the slide (`followQuietly`), and `ReaderModel.refreshAwakeSoon` asks for
  a repaint again as they come up. The neural voice times each sentence's words whenever words are wanted and only says them while the page is watched
  (`NeuralTTSEngine.watched`), so a sentence that was half said when the phone was unlocked has its word mark at the next tick, not after the sentence.
  Ten seconds after the app is back in front with a voice going (`ReadAloud.checkUpSoon`, from the app's `.active`) the log says `10 s back in front: …`
  — speaking or paused, sentences begun and marks sent in those ten seconds, whether the page is watched, the page's answer, whether the neural voice is
  sounding, and whose reader is in front. Read it first when the voice and the page disagree after another app was used ("Open in" a book while one is
  read aloud): a dash ends a mismatch it found — the controls paused while the voice is heard (logged only), its own reader in front but hidden from it
  (given back, `setOnScreen(true)`), or two sentences said on a watched page with no mark sent (`takeUpPage`: whatever held the marks is let go). The
  simulator's Open-in runs (`openin` in `Tools/simulator-shots.sh`, 95–99) read aloud with the neural voice, go to Settings and come back as a file is
  handed in the way "Open in" does (`-PTDebugOpenInOnReturn`): a text file, with the keep-alive's silent loop, an EPUB handed over before the app is
  active with BookMaster linked, the open book's own file again (the "Already in Your Library" alert), and the book's web page processes ended behind
  the app (as iOS does for memory). Each fails if a second reader or voice appears, the reader's controls disagree with the voice, the page stops being
  marked, the sleep photograph stays up, or the look ten seconds on found a mismatch. None of these reproduced the report that set them up (Dec 2026:
  after a book was added from another app, the controls acted as if nothing played and the highlights froze while the neural voice went on).
- Marks and page turns keep up with the voice (`ReadAloud.syncMarks` / `lookAtPage`): the page runs what it is sent in order, so a mark per word
  that takes longer to anchor than a word takes to say piles up, the highlight trails the voice by more and more, and the `go` that turns the page
  waits behind it. Now one update is in flight: paint, wait ~45 ms (Readium draws on the next animation frame), then ask the page for the first mark
  (`markScript`: "on", "off" the page's width, or "none") — the answer comes after everything sent before it, so how long it takes is how far behind
  the page is — and words said meanwhile are skipped (the next mark is the word then being said). A mark found off the page turns it at once (at most
  one such turn per 0.7 s; three turns in a row that did not bring it in view switch the shortcut off and the old throttled `go` a second takes over,
  which also runs whenever there is no mark to find, in sentence-only highlighting's case always). The log says, at the end of a session and when the
  page is left, how many marks were sent and skipped, the page's slowest answer and the main thread's longest hold-up (`logSession`; slow ones are
  logged as they happen) — read it first when the highlighting or the page turning lags.
- The word and its line are drawn by the page itself (`Reader/SpokenMarkScript.swift`, the `offsets` half Linux-checked): the sentence is found once
  (its characters, spaces left out, inside the element its `cssSelector` names), a word is then two UTF-16 counts into it, and one call moves two boxes
  that are already there and answers "on"/"off" the page — no 45 ms wait, no second ask, about a tenth of what a Readium decoration per word costs in a
  long chapter. The boxes sit in a container that looks like Readium's (`data-group="tts-word"`, children with `data-writing-mode`, the band first) and
  are taken out of the document when hidden, so `markScript` and `keepSpokenInView` find either kind. `ReadAloud.markInPage` answers nil — and the marks
  are Readium's decorations as before — when the voice is in another chapter than the page, the sentence is not found, the writing is vertical, or it is
  Low Power Mode; four sentences refused in a row (fixed layout) and it is not tried again. The sentence mark is always Readium's. The script was run in
  headless Chromium beside Readium's own `readium-reflowable.js` and Readium CSS: same rectangles as its decorations for the same words.
- The neural voice's words: `SpokenWords.Timeline` (when each word starts, and where it is in the page's text; Linux-checked) is made with the sound, in
  the make-ahead task and off the main thread (`NeuralTTSEngine.timeline`). `NeuralPlayer`'s `progress` answers how long until the next word starts and
  the ticker wakes then, not at the next 66 ms. Sentences made ahead run at `.utility` on `NeuralSynth`'s queue; `hurry()` (an empty urgent block behind
  them — a serial queue lends its priority) is called when one is waited for, or when the sentence being said has under 2.5 s (or six tenths of itself, if more) left.
- A page that will not turn (`ReadAloud.pageIsStuck` → `ReaderModel.reloadPages`): Readium's navigator is a state machine (`EPUBNavigatorViewController.State`):
  `go(to:)` takes it to `.jumping` and back only when `PaginationView.goToIndex` returns, and while it is `.jumping` or `.moving` every other `go` answers
  false at once. A move that never finishes — the target spread never loads, a web view stops answering `evaluateJavaScript` — so refuses every later turn
  for good: the voice reads on pages nobody sees, for minutes, then something lays the pages out again (a rotation, a killed web process) and the page
  comes up half painted. (`fadeToView` also leaves the whole pagination view at alpha 0 while it waits: a blank page.) Only `.load` leaves a stuck state,
  and the public way to send it is a layout preference changing: `reloadPages` flips `fit` (`EPUBPreferences.fit` is for fixed-layout books only, so nothing
  the reader sees changes but the pages being made again, place kept; `pagePreferences` keeps the flip so the next setting change does not flip it back).
  Triggered by six turns in a row refused or unanswered, or the voice's mark off the page for ten seconds, at most once in 45 s, with the page then taken to
  the voice without the slide. Turns are made without the slide after any failure, too: a long smooth scroll to catch up left the web view half painted.
  The log says `the page is not following the voice (…)` and `laying the pages out again`.
- Battery while it reads aloud: `ReadAloud.spoken` is a plain subject, not `@Published` (it changes per word and no SwiftUI view shows it — published,
  the controls were laid out again per word); the place is written at most every 20 s while the voice moves it (`ReaderModel.scheduleSaveForVoice`; a
  pause or leaving writes at once) instead of the whole catalogue per sentence; and the neural player's ticker runs at 120 ms, not per word, while
  nobody is watching (`follow` answers nil when `watched` is false).
  "Dim the screen while it reads" (on by default) really dims now: it used to set `UIScreen.wantsSoftwareDimming`, which only lets the screen
  go below its lowest step and dims nothing, so with "Keep screen awake" (also on by default) a book read aloud held the screen at full
  brightness for as long as the voice went on. Fifteen seconds hands-off (`NarrationDim.delay`; `ReaderView.wantsDim`: controls hidden, no
  sheet) turns it down to about a third (`NarrationDim`, Linux-checked; `ScreenDimmer` moves `UIScreen.brightness`); a tap gives the light
  back at once, unless the brightness was moved meanwhile (theirs stands). An app's brightness outlives it on the home screen, so it is
  given back at `.inactive` and on leaving the reader. Also cut: the stall watch runs only while the voice goes and its page is watched (it
  woke the app five times a second behind the lock); the lock screen's playback state is written when it changes, not per word; the
  neural player passes its time-stretch unit by at 1× and ticks four times a second, not eight, with no word to come; and the device voice
  reports only each sentence's first word while nobody watches (`SystemTTSEngine.watched`; the first still proves the voice works).
- Neural voices' processor time (`NeuralSynth`): a voice is loaded with **one** ONNX Runtime thread unless it has shown it cannot keep up on one
  (`threads(for:)`, remembered per voice in `neural-threads-<key>`). Two were the rule: ORT's second thread spins rather than sleeps between the
  model's many small steps (sherpa-onnx does not expose `allow_spinning`), and a thread the queue does not run is not held to the queue's
  priority — so sentences made ahead at `.utility` still ran on the performance cores. On one thread all of it runs on `NeuralSynth.queue`'s own
  thread at the block's QoS, which `hurry()` lifts. A made-ahead sentence still being made at its turn after one of 3 s or more
  (`NeuralTTSEngine.noteWait`, > 150 ms) twice in ten minutes gives that voice two threads for good (`needsMoreThreads`, reloaded at once; never in
  Low Power Mode). The log says, per voice, how long each load took and on how many threads, and every 100 sentences the seconds of speech made
  against the seconds of processor time it took ("0.30 of real time" = busy a third of the time it speaks) and how many were made ahead.
  A voice listened to at 1.25× or more makes its sentences at that pace (`NeuralPace`, Linux-checked: quarter steps up to 1.75×), not at its own
  pace for the player to squeeze: VITS's cost goes with the sound it makes, so at 1.5× it was making half as much sound again as was heard. VITS
  does not reach the pace it is asked for exactly (each sound's length rounds up to a whole frame, the short gaps stay), so what a pace really
  gives is measured once per voice and pace on the language's sample (`NeuralSynth.calibrate`, stored in `neural-pace-<key>-<pace×100>`; 1 = not
  worth it) and the player stretches by the rest (`NeuralPace.stretch`), keeping the speed exact; until it is measured, sentences are made at the
  voice's own pace as before. Each made sentence carries how much faster it was made (`Made.achieved`), so a speed change mid-listen stays exact.
  The log line `voice … asked for 1.50× speaks 1.38×` is the measurement.
  Read the cost line first when a long listen drains the battery: 50% in two hours with the screen off (an iPhone 15 Pro Max) is ~4 W, far above what
  audio playback costs. "Stay connected" (`BackgroundKeepAlive`) looks every two minutes rather than every half minute while a book of ours
  is playing (`BMKeepAlive.pollInterval(lowPower:bookPlaying:)`): the sound keeps the app running anyway, and a look every 30 s kept the radio
  awake for the whole listen. While a voice reads, the reading place goes to BookMaster when the voice pauses (the lock screen, headphones, a
  call — the playing sink in `ReaderModel.readAloud`, `pushProgress(every: 0)`, sent only if it moved) and when the listening ends (`endSession`
  forces it), with a send every 15 minutes as the net for iOS ending the app mid-listen (`ReaderModel.voiceProgressEvery`,
  `BookMaster.wantsProgress/syncProgress(every:)`; page turns keep 30 s). It moves every sentence, and a push every half minute did the same to the radio.
- Battery: presence beats run every 90s in front (120s under Low Power Mode) with one retry on a
  miss — BookMaster holds presence for two minutes. `App/LowPower.swift` names the mode: it slows
  the neural voice's playhead ticker, throttles the curl's animated finishes to 15fps, and drops the
  marks that move per spoken word (the sentence mark stays). Grid covers come from
  `LibraryStore.coverThumbnail(for:maxPixels:)` — ImageIO-decoded at cell size and NSCache'd —
  never `cover(for:)` in a list.
- Turning a page from code (`ReaderModel.turnPage(forward:)`) goes the way a tap at the edge does — the chosen turn,
  rustle and tap — and is what the volume buttons and the hands-free turner use. The volume buttons
  (`Reader/VolumeButtonPager.swift`, Reading sheet switch, off by default) watch `outputVolume` and put the volume back
  through an off-screen `MPVolumeView` (which also keeps iOS's volume banner away). Only while nothing of ours plays
  (asked at each press); with nothing of ours holding the session it takes an `.ambient` mixing one, so no one's
  music stops, and a paused voice's or audiobook's session category is left alone. `ReaderView.wantsVolumeTurns`
  turns it off with a sheet up, the voice speaking or the app inactive.
- Hands-free turning (More menu ▸ Turn Pages for Me; `ReaderModel.startHandsFree`, pace in `HandsFreePace`,
  Linux-checked): a page stays up for the share of the book a page is (the middle of the recent page steps within a
  chapter) times this reader's minutes per book (`ReadingPace`), 5 s–5 min, 45 s until there is enough to go on. The
  tortoise/hare steps are kept per book (`handsfree-seconds-<id>`) and then win over the measured pace. A page the
  reader turns restarts the page's time (a place reported within 1.5 s of the turner's own turn is its own); a sheet
  or the app away holds it (`ReaderView.holdsHandsFree`); the voice starting stops it. It keeps the screen on.
- The reader (`Reader/`): `ReaderModel` owns the Readium navigator; `JumpHistory` drives the Back chip;
  page turns are `PageTurnStyle`: Readium's slide, a hinge `flip`, a `fade`, and `curl` — a finger-tracked
  peel. `PageCurl` is the pure geometry (fold line, cylinder roll, warped mesh — Linux-checked);
  `PageCurlOverlay` warps a photographed page with `SKWarpGeometryGrid` over the live navigator, which
  is silently moved underneath so the reveal is real content. The leaf is **two sprites** (`PageCurl.layers`): one warped
  sheet folds back over itself, and the GPU draws overlapping cells in grid order, so the back and the front showed
  through each other in stripes on a diagonal pull — split at the roll's crest each layer runs one way only, and the
  back (washed with the page's colour) is drawn whole over the front. `SKWarpGeometryGrid` positions are
  **normalized (0…1), row-major from the bottom-left** — the page math is point space, rows top-first,
  so the overlay flips both. While a curl runs, `ReaderModel.curling` holds position saves, jump
  history and BookMaster sync; a commit replays the landed location, a cancel restores `curlBefore`. The leaf is always the page being
  left, peeled from the edge the finger caught (a backward turn too: the page peels away to the right over the one before it), and the
  page beneath is the navigator moved silently to where the turn lands. A web view says it has moved before it has painted: the leaf
  stays flat until a small photograph of the navigator (`fingerprint`) differs from the cover's (`waitForNewPage`) — lifted earlier it
  peeled off a copy of itself — a flick that ends first waits for that (`armTask`), and a cancel keeps the cover until the original page is
  painted again. `-PTDebugTurn curl [-PTDebugTurnBack YES]` poses a tap-turn; the log's `PTCurlReveal` lines say how long the paint took.
  A release settles the leaf with an overshoot settle — past where it lands, then softly back — both when the turn commits (it settles flat
  face-down beyond the spine) and when it springs back. A tap turn (and the simulator's `-PTDebugTurn`) uses the same settle on a softer arc.
  A finger-tracked drag keeps the crease off the spine (`PageCurl.constrained`) and the leaf under the finger all along.
  Where the reader is, the footer's one track (`Reader/ReaderScrubber.swift`): a thumb a finger can hold, a dot where each
  chapter begins and a page either side. A tap that lands on a dot goes to that chapter (only while the dots are far enough
  apart to mean something — 24 at most), an arrow held moves a chapter at a time (`stepChapter`, back to the section's own
  start first), and VoiceOver gets the same as Next/Previous chapter actions while its adjustable action stays a page.
  A book that gives its print pages — an EPUB that ships a page list, a PDF — says "page 214 of 452" where the footer's
  readout shows the percent, and a tap takes a number and turns there (`GoToPageSheet`); a book with none keeps the percent,
  a tap swapping it for the time left. Where each page begins is read from the page list once (`ReaderModel.learnPageSpots`,
  or a PDF's positions, one a page) and kept with the chapter ticks (`ChapterCache.pageTicks`), so a second open does not walk
  the list again. Readium places a page-list link only in its file — `locate(link)` gives no `totalProgression` — so an
  EPUB's entries are placed from where each file begins in the book, the entries of one file spread evenly through it
  (`PageNumbers.spread`), one place per entry so the footer's page n is the list's n; the reader's Go to Page turns to the
  list entry itself (its fragment), as Book Info's does (`OpenAt.Place.page`). The numbers are the list's order, not the
  printed labels (a book whose list starts with roman front matter counts those pages too); which page a place is on, and where a page begins, are `PageNumbers` (`Reader/PageNumbers.swift`, pure and
  Linux-checked), and a number the book does not have says so (0, the 453rd of 452) rather than turning to the nearest page.
  Book Info's progress says the page under the percent, and a tap there opens the book at it (`OpenAt.Place.page`).
  Where those dots come from: `learnChapterTicks` places each top-level contents entry once and keeps the ticks and their
  marks on the `Book` (`ChapterCache`) with its first file's size and date — a book opened again reads them back instead,
  and one whose file has changed (restored, imported again) places them again. A cache with no ticks is never written, and
  one with neither ticks nor marks is not read back. An entry is placed from Readium's positions (`BookPlaces` in
  `Reader/ChapterTicks.swift`, Linux-checked), not `locate(link)`: that names only the file and fragment and leaves
  `totalProgression` nil, so until Dec 2026 no book had chapter ticks, captions, a story end or a chapter for the
  audiobook's way back. A file's first entry is where the file begins; a PDF's `page=N` is that page; a second entry inside
  a file already begun is not guessed at, and then the captions and the story end are left out (a wrong chapter is worse
  than none). The same placing serves the companion jump (`OpenAt.Place.companion`).
  The reader saves only what it changed (`LibraryStore.saveReading(_:since:)`, a three-way merge against `ReaderModel.stored`,
  lists merged by id) and takes in changes made elsewhere (`libraryChanged`, from `library.$books` after the write lands): a
  reader lives for hours, and writing its whole copy back undid Mark as Finished, Start Over and deleted words. A place moved
  elsewhere wins: narration stops and a book started over goes to its start. A sitting idle for over five minutes ends there
  (`closeIdleSitting`). The sleep cover goes up only on active → inactive, the reader is hidden from the voice at `.inactive`
  (a locked screen may never reach `.background`), and the cover always comes off at `.active`.
  highlights live on the `Book` (colour, note, chapter, progression) and are painted as decorations;
  `HighlightExport` writes them as Markdown — a book's own, from the reader's Contents, and the Highlights screen's
  Share button (`HighlightsHubView.share`): exactly the highlights shown there (its search words and colour filter
  respected), a heading for each book with its title and author, then each highlight and its note newest first, shared
  as a file named for the one book (“Dune — highlights.md”) or for the app (“ReadiLeaf — highlights.md”), offered only
  while something is shown. **Group by Book** (a switch in the bar's filter menu, `groupedByBook`) lists the same
  grouping the Markdown writes (`HighlightExport.grouped`, Linux-checked): each book's highlights under a heading with its
  title, author and count — the book with the newest highlight first, its highlights newest first — the Revisit card and
  Saved Words row staying where they are, a book with nothing shown having no heading, and the flat list one tap back.
  A highlight on the Highlights screen with words to draw is shared as a picture too — held
  for its menu or swiped for **Share as Image** (`HighlightsHubView.shareImage`): the reader's quote card (`QuoteCard`)
  in the book's own look theme, or the shared one, handed to the share sheet; one with no text is not offered it.
  A highlight's note and colour are changed there too, without opening its book: a swipe from the leading edge — or a
  hold, the Revisit card's included — offers **Edit Note** when it has a note and **Add Note** when it has none
  (`HighlightNote.label`), opening a small sheet (`HighlightNoteSheet`) — the passage in a quote block at the top
  with its colour down the leading edge, the reader's five colour swatches under it, the note field under those, and
  Cancel and Done in its bar. Tapping a swatch paints the passage's leading edge at once. Done keeps the new colour
  and the note trimmed on the book in the catalogue — a note emptied removes it, and the standard yellow is kept as no
  colour (`HighlightNote.saving`, Linux-checked) — the reader paints it when the book is next opened, and the
  highlight's row takes the new colour when the sheet closes; Cancel leaves both the colour and the note as they were.
  A highlight with something to copy — its passage, or its note alone when it has no text — is offered **Copy** in
  its hold menu and on the leading swipe (`HighlightsHubView.copy`): the pasteboard is given the passage with
  its note under it, a blank line between (`HighlightCopy.words`, Linux-checked), or the note alone; one with no
  text and no note is not offered it, and the row goes on opening the book at the highlight either way.
  Book Info's **Highlights** row (under Your History, with how many highlights the book has — no row for a book with
  none) opens the screen narrowed to that book (`HighlightsHubView(bookID:)`): its title reads the book's name, only its
  highlights are listed — flat or grouped by the switch, the Saved Words row left out — and the search words, colour
  filter, Markdown share and Share as Image work within them; Done or the ✕ goes back to every book's highlights
  (`narrowed`). A highlight tapped there closes Book Info under it too, as its Open does, so the reader is not behind it. A highlight or bookmark taken away in the reader — the swipe on Contents ▸ Highlights or
  Bookmarks, Delete in a highlight's sheet, or the bookmark button switching the page's off — is undoable for eight
  seconds (`ReaderModel.undoable`, a `Removal` holding what was removed; `offerUndo` announces it once to VoiceOver):
  the shell's glass `UndoNote` is drawn at the top of the page and inside the Contents sheet (`ReaderUndoNote` in
  `ReaderView`) and Undo puts it back exactly as it was and writes the book at once (`undoRemoval`), painting a
  highlight again; leaving the reader lets the deletion stand (`finishRemoval`). **A bookmark carries a note and a colour of its own**
  (`Bookmark.note`/`color`, both optional: an old bookmark decodes with neither; a highlight's five colours, the
  standard yellow kept as no colour — `BookmarkNote`, pure and Linux-checked). Holding the reader's bookmark button —
  or its VoiceOver action — names the page's bookmark (`ReaderView.namingBookmark` → `BookmarkNoteSheet`, the page's
  place at the top in the chosen colour, the five swatches, then the field), making the bookmark first if the page has
  none (`ReaderModel.bookmarkHereForEditing`), and Contents ▸ Bookmarks offers **Add/Edit Note** and **Change Colour**
  on a bookmark's row (a swipe from the leading edge, or a hold; the sheet opens once Contents has gone,
  `bookmarkAfterContents`). Rows there and in the library's Bookmarks list wear the colour down their leading edge and
  say the note under the place; that list's Edit Note / Change Colour write through `LibraryStore.setBookmark`, and a
  bookmark's row still opens the book at its place. Both fields ride in the catalogue and so in a backup (`Bookmark`'s
  `init(from:)` reads them leniently). PDFs are searched by Readium itself (its PDF parser
  registers a content search service). **An audiobook's bookmark** (`Bookmark.audioPosition`, read leniently too;
  `AudioBookmark` in `Audio/PlaybackProgress.swift`, Linux-checked): Now Playing's ⋯ menu's **Bookmark This Moment…**
  marks the moment playing at once (`AudioPlayer.addBookmark`) — named for its chapter and the time into it
  ("Chapter 3 · 1:02", or the time into the book when there is no chapter there), keeping the moment in the book and
  how far through it was (`progression`) — and opens the same `BookmarkNoteSheet` with the book's title under the
  place; the book's place is left as it was. The library's Bookmarks list shows it with a headphones mark, its chapter
  and time, and a tap plays the book from that moment, never the reader: `AudioStartAt.request(moment:for:)` waits
  for `AudioPlayer.open()`, or `play(from:)` when the book is already on stage, and a Drive audiobook streams from
  there (`AppRouter.stream`). Its notes, colours and swipe-to-delete are the page's own, and the moment rides in the
  catalogue and in a backup.

### BookMaster link (`ReadiLeaf/BookMaster/`)

- `BookMasterClient` pushes to
  `https://readileaf.pages.dev/api/bookmaster/<route>`; the Pages Function holds `READILEAF_SECRET`.
  Route names must be in that function's `ROUTES` set. Since BookMaster migration 0024,
  redeem also mints a per-device key (`BMUser.deviceKey`, sent as `x-tl-key` on every call);
  once `READILEAF_REQUIRE_KEY = "1"` lands on BookMaster a missing or stale key answers
  `404 "Unknown reader"` — the dead-link path already walks the reader through relinking.
- Payloads follow BookMaster's `functions/_lib/routes/readileaf.ts`: ids are strings, `at` on a session
  is milliseconds (a number), percents are 0–100. BookMaster is never a lookup *source*: **Hardcover leads** catalogue
  and metadata search (Dec 2026, in both apps; `HardcoverCore` pure and Linux-checked, `HardcoverClient` holds the
  token — the reader's own from the Keychain, else the build's `HARDCOVER_API` secret — and paces calls to its sixty a
  minute; BookMaster asks it server-side with `HARDCOVER_TOKEN`). The others fill only what it lacks: Open Library +
  Apple Books through `Library/CatalogueSearch.swift` (a port of BookMaster's `src/lib/search.ts` over
  `BookMatching`/`BookRanking`, pure and Linux-checked) plus Google Books in `MetadataLookup`. Find a Book puts
  Hardcover's hits first with `CatalogueSearch.leadWithHardcover` (search.ts's `leadWithHardcover`: a hit the others
  also hold folds into Hardcover's, taking Open Library's work id — what BookMaster's row is known by — and what else it
  lacks). `MetadataLookup.search` lists Hardcover's slots first, so `dedupe` keeps its rows; a reader watching is shown
  nothing until Hardcover answers or 2.5 s pass, and `stopWhen` waits for Hardcover, so a faster catalogue cannot take
  the card or the unattended match. A card keeps what it showed when it came (`keep`): the same book later, with a work
  id, is that card (`cardKeys`), and a pick takes what later sources added (`completed`). Without a token every source
  answers as before. Whether a record *is* the book is one test in both apps, `BookMatch.sameBook` (matching.ts's
  `sameBook`, Linux-checked against the same cases): a subtitle only after a colon, dash or ", or"; no box set,
  summary, companion, graphic novel or half of a split audiobook that shares the title; the catalogue's own series
  position; and no translation (a language code, "Spanish Edition" in the title, or a blurb in another language).
  `sureMatch`, the merges and `arrange` (the book's cards first, translations last) use it, and `dedupeKey` keeps a
  translation's card apart so its blurb and jacket never fill the English one. Google is asked with `langRestrict=en`,
  Open Library with `lang=en` (its ISBN is the English edition's, `BookRank.editionISBN`), Apple's US store in English. A hit that is already shelved is pinned by matching it against
  `BookMaster.shelfRows` (`BMShelf.match`) — the same ladder the bridge ran, but on the local copy. A match by
  title needs both sides to name the same kind of author (an unknown one is not a known one), or a candidate's
  card would take another book's jacket, and its pick that art. The lookup grid keeps every card's identity and
  place while the sources answer (`BookLookupSheet.cardKey`, `keep`): a card rebuilt or moved under the finger
  was tapped for another book.
  `shelve` is still the only write for a found book.
- Offline: progress is coalesced by book identity (BookMaster / Open Library / ISBN, then title and author).
  Sessions and quotes always queue, oldest first, a 4xx is dropped. Presence beats are never queued.
  Only a push reply or a shelf pull may change a book's `bm*`
  fields (`LibraryStore.updateBookMaster` / `applyShelf`); `update()` always keeps the stored ones.
- Details edited here reach BookMaster (`BookMaster/BMCatalogueEdit.swift`, Linux-checked; the live run in `Checks` proves the round
  trip and the offline path): saving Edit Details on a book that is on the shelf (pinned, and the pin not changed by the edit) sends what
  changed — title, author, pages, year, ISBN — to the bridge's `edit-book`. A push (progress, session…) never did this: it only fills blanks
  in the row (`fillBookGaps`), so an edit stopped at the phone. `edit-book` writes BookMaster's **shared** catalogue row (the web's own
  book edit does the same, for both readers) and **clears what it isn't sent** — the genres (the cover is not `edit-book`'s: it goes by its own
  route and rule, below) — so the app reads the row
  (`GET book?ub=<pin>`) at send time and lays the change over it (`BookMaster.completeEdit`, `BMCatalogueEdit.merged`): a field the reader
  did not change keeps BookMaster's value (a title edited there since is not written over), and genres are sent back as they
  are. The edit rides the offline queue as a diff (`kind: "edit-book"`, merged with another parked for the same row); a row that is gone
  (404) is dropped, a struggling server waits. The description and the series have no place on BookMaster's page, so they stay here.
- Covers follow **one rule in both apps** (`Library/CoverRule.swift`; BookMaster's `shared/covers.ts`), held to the same cases in
  `contracts/covers.json` (BookMaster's file, copied byte for byte; `CoverRuleChecks` runs it on Linux, BookMaster's vitest runs it there).
  Every cover is a kind and a time: `pick` (the reader chose it, in either app), `file` (the art inside the book's own file), `found` (a
  lookup's). A pick beats everything but a later pick; a file's art beats a lookup's; between two of a kind the one already there stays;
  square art (an audiobook's) loses to any book-shaped cover that is not a pick. The kind lives on the book (`coverSource`/`coverAt`/
  `coverSquare`; a cover from before the rule counts as `file` at 0) and is written only with the image — `LibraryStore.setCover` (with
  `ifStill:`, a compare-and-set: a download takes seconds), `offerCover` (lands only where it beats the one there — a Drive book's art
  when its file arrives), `markFileCover` (an import's moved or copied file), `removeCover`; `update()` keeps the stored kind.
- Cover sync (`BookMaster/BookMasterCovers.swift`): every shelf pull starts `syncCovers`, and a pick starts it at once (`coverChosen`).
  Each shelved book is weighed by `CoverRule.move` against its row's cover (`BMShelfRow.coverState`; a row from an older BookMaster with
  no kind reads as BookMaster reads its own: its `/api/covers/` jacket a `file`, any other link `found`) and the plan
  (`BMCoverPlan`, Linux-checked) says push, pull or guess. A push sends the cover at up to 1200px with its kind
  (`BMCoverPush` → `POST cover`), BookMaster applies the same rule and answers with the cover the book wears there now, which goes
  into the cached row (`noteRowCover`); what was sent is remembered per reader (`bm-cover-sent-<user>`) so a cover not taken is not
  sent again until it changes here. A pull downloads the row's cover and writes it with the row's kind and time, only if the book's
  cover is still what the plan saw. A book neither side has a cover for tries the row's ISBN/work guesses as `found`; a download that
  came to nothing waits six hours (`noteCoverMiss`). "Send my covers" off stops pushes, never pulls. The live run pushes real covers
  through the bridge and checks what BookMaster kept.
- A book added without a cover gets one (`Library/CoverFinder.swift`, after every import batch; Drive adds do the same through
  `enrichDriveBooks`): BookMaster's shelf first (the same `syncCovers`, narrowed to the new books), then the catalogues —
  `MetadataLookup.sureMatch`, the agreement `autoApply` uses, so only a match that is the book — with Hardcover's jacket first,
  then Apple's publisher art (`CatalogueSearch` puts it over Open Library's, at 1200px), written as `found`. Forty books a batch, three
  at a time. A jacket a lookup finds is a fallback, not a choice: `MetadataLookup.applyCover(onlyIfMissing:)` asks whether a cover is
  there inside the write itself (`CoverWrite.mayWrite`, Linux-checked), because the download takes seconds — the old check,
  made before it started, let a fetched cover land on one the reader picked while it ran.
- **Every cover is the physical book's: a jacket, never an album's square art.** `CoverFinder.portraitCovers` (after every import
  batch for the new books, and on every return to the app for the whole shelf, forty a go, three at a time) gives a book that wears square
  art the reader did not pick (`PortraitCover.wants`, Linux-checked) its print edition's jacket: the same book's ebook on the shelf
  first (`Companion.match`), else the catalogues' — `sureMatch(physical: true)`, which asks the print search (no Audible, not the audio
  ISBN) — landing as `found` through `offerCover`, so the rule has it replace square art and never a pick; a book the lookup could not place
  is not asked again for three days (`portrait-cover-tries`). A lookup never brings square art in: `applyCover(portraitOnly:)` skips an
  image that is not jacket-shaped (`PortraitCover.isJacket`) for the next link in the chain. What no jacket could be found for is shown
  whole on a blurred copy of itself (`BoardArt`), never cropped. BookMaster's own shelf cover does not replace square file art on the phone
  (`CoverRule.move` keeps a file's art against anything but a pick) — the lookup does, and goes up at the next sync.
- Linking: `BookMasterLinkSheet` (a `WKWebView` on the shared default data store, so the sign-in it ends with is also the one BookMaster's tabs use) opens
  bookmaster.pages.dev/link/readileaf?from=https://readileaf.pages.dev; BookMaster signs the user in and
  sends the browser to `readileaf.pages.dev/?bm-link=<code>`, which the sheet's navigation delegate cancels,
  reading the code off the URL (`BMLinkURL.code(fromReturn:)` — only that host, https, a plausible code).
  Nothing of the web site is involved — the address is never loaded. (`readileaf://link?code=`, which the removed
  web app used to hand over, is the older route; the app still handles both.) Why not
  `ASWebAuthenticationSession`: its callback came from a page that was never deployed, so linking never completed.
- **The BookMaster tab is the reading year, bound as a book** (`BookMasterTabView` in `BMWebTabs.swift`; Dec 2026 — BookMaster's pages,
  drawn natively). Its root is the year book's contents (`BMContentsPage`): the cover (`BMYearCover`), its title page, and a chapter for each
  page — Today, Shelf, Together, Progress, Find a Book, Series, Wrapped, Profile (`BMPage`, Linux-checked: BookMaster's own pages, with its
  `REDIRECTS` kept in `BMPage.formerPaths`; `BMChapter` numbers the chapters in Roman, Linux-checked). Choosing a chapter pushes it on the
  tab's stack (`AppRouter.bmPath` of `BMDestination`: a chapter, a book, a series, the notifications, the badges, this phone's figures, the
  quotes), and what lies below a chapter is pushed on top of it. Go there with `router.showBookMaster(_:then:)` or
  `router.showBookMasterContents()`; `router.bmPage` is the chapter on screen (nil at the contents). **Every page is a page of the almanac**
  (`BMAlmanac.swift`: `BMRunningHead`, `BMMasthead`, `BMSection`, `BMRule`) — ruled by hairlines, never stacked as cards — with a pour kept
  for the year book's cover (`BMYearCover`) and the books' covers. The page's frame is `BMPageScroll(chapter:above:title:deck:folio:refresh:)`:
  a chapter's running head names the chapter and its numeral and the year; a page below one names the page above it (`above:`); the masthead
  is the page's title in the display serif, a line that says what it holds, and a figure at the far end.
  The layers: `BMNative.swift` (pure, Linux-checked — the answers' shapes, decoded leniently through `BMKey`/`BMLossy` because D1 sends
  snake_case and camelCase side by side, a boolean as 0/1 and a list row this build cannot read must not take the answer with it; and the
  arithmetic the pages show: `BMShelfView`, `BMToday`, `BMUpNext`, `BMBadgeWall` — the badges shelved as BookMaster's
  trophy wall shelves them —, `BMPercent`, `BMNumber`, `BMChapter`), `BookMasterPages.swift` (one call per bridge
  route: `read`/`readData`/`write` in `BookMasterClient`; writes are never queued — a page shows what came back), `BMAlmanac.swift` (the
  almanac's page: `BMRunningHead`, `BMMasthead`, `BMSection`, `BMRule`, `BMYearCover`), `BMNativeKit.swift` (the
  pieces every page uses: `BMPageScroll`, `BMCover`, `BMStars`, `BMFigure`, `BMRowCard`, `BMRowMenu` + `BMRemoveDialog` — the one hold menu for a shelf
  row — `BMGoalCard`, `BMBars`, `BMFlow`, `BMShelfMatchKey`, and `BookMaster.setStatus/rate/unshelve/toggleUpNext`), and a file per page
  (`BMContentsPage`, `BMTodayPage`, `BMNativePages` (Shelf, Together, `BMPhoneStatsPage`), `BMBookScreen`, `BMProgressPage`, `BMFindPage`, `BMSeriesPages`,
  `BMWrappedPage`, `BMProfilePage`). Each route must be in the bridge function's `ROUTES` (they all are: link … import). A change of
  status on a row whose book is on this phone goes through `moveToShelf` so the book's own fields follow (Want to read forgets the place).
  The shelf's library match is worked out in `.task(id: BMShelfMatchKey)`, not in `body`: a row × book match per redraw was a
  thousand-book shelf squared per keystroke. A suggestion is answered on Together (`nudge-answer`: accept shelves it on Want to read;
  then the shelf is pulled and its inbox item read). Every notice or link into BookMaster goes where it names (`AppRouter.present`,
  `BMRoute`, Linux-checked): a page to that chapter, `/library/<id>` to its book under Shelf, `/series/<id>` to that series, the chat to
  `BMChatScreen`; only an address none of these is (a `/link/…` hand-off, a page BookMaster adds later) opens BookMaster's own page
  over the app (`router.browser`). With `-PTDebugLinked 1`, `BMFake.answer` gives every read a fixture (`Checks` decodes each one), and
  `-PTDebugScreen today|shelf|together|progress|find|series|seriesdetail|wrapped|profile|badges|kept|bmbook` photographs them.
  **The chat is the one page that stays BookMaster's own** (`BMWebTab.chat`, the only case left): Quest Log's room in it is Quest Log's
  encrypted page and the app holds no keys or cipher. Unlinked, the tab shows `BMLinkPrompt`. The bar is the same on every page: the
  bell (pushes the notifications), Kindred/Quest Log (not BookMaster — this is it), the contents and the chapters as the title (a menu, with
  Chat at its foot), Settings.
  A link out of a page into Kindred or Quest Log opens that app full screen (`router.browser`, `BMWebBrowserScreen`), as do notices and
  `readileaf://open`. A new BookMaster page is a `BMPage` case, its route call in `BookMasterPages.swift`, its shapes in `BMNative.swift`
  with a fixture in `BMFake` and a decode check, and its view — not a web view. `BMDot` (`BMDot.swift`) is the notification dot.
- Chat: the suite's one shared room and Quest Log's own are BookMaster's chat page (`/embed/chat?close=readileaf`, with its two rooms), shown
  full screen by `BMChatScreen` (`BMWebTabs.swift`) — reached from the floating chat button below, and from a chat notice. Once the page is on
  screen and has said so — it posts `{type: "chat-header"}` to `window.webkit.messageHandlers.readileaf` (`BMWebPolicy.announcesOwnClose`,
  `BMWebPage.hasOwnClose`) — its own header (name, status, the room switch, an X) is the only one, as in Kindred and Quest Log. Until then (loading,
  a failure, an older page that never says it, a sign-in) the app's bar stays, so the chat can never be left without a way out. With the
  bar hidden, the strips above and below the page (status bar, home indicator) wear the page's `theme-color` (`BMWebPage.pageColor`, KVO on
  `WKWebView.themeColor`) — the app's paper there was a white or black band against a page of the other colour. The X leaves for `/embed/chat/close`,
  which `BMWebDelegate` catches (`BMWebPolicy.isChatClose`, `BMWebPage.onClose`) and never loads: the screen closes. Quest Log's room inside it is Quest Log's
  own page (`/quest-log/?embed=chat`, framed same-origin), so it asks for its passphrase itself and is the same screen as in Quest Log and
  BookMaster; the app holds no keys and no cipher. Receipts, typing and reactions are those apps' business. `BMChat` (pure, Linux-checked) is what
  is left here: the feed's `bookmaster:chat:<id>` notice that says a message waits (`BMChat.unreadNotice`), which the dot on the button shows and
  opening the chat clears (`Notifier.chatUnread` / `noteChatOpened`, also called while the chat is open so a message that arrives is read as it
  comes). Unlinking, or signing out of the web apps, clears the web sign-ins (`BMWebPages.clearSignIns`), Quest Log's unlocked room among them.
  The chat is also one tap from anywhere but the reader and the audiobook's full player: `BMChatButtonLayer` (`BMChatButtonView.swift`) is a draggable round button laid
  over the whole shell in `RootView`, opening the chat as a full-screen page (`router.showChat`, `.fullScreenCover`) — a sheet read as a pop-up. When it shows and where it rests are pure
  (`BMChatButton`, Linux-checked); it steps aside over the reader (`router.readerOpen`), over the full player (`router.playerOpen`, whose tools sit where it
  rests) and over any screen marked `.hidesChatButton()`;
  Settings → Chat & web apps turns it off. Gestures and accessibility go on the small face *before* `.position`, or they stand over the whole screen.
- Settings (`Settings/SettingsView.swift`) is a short list of topics, each its own page (`SettingsDestination`), not one long form.
  At the top is the account card (`SettingsAccountRow`: who is linked and whether it syncs, or what linking gives) opening the
  BookMaster page, with Chat & web apps under it once linked. Then General (Appearance as an inline menu — no page for one
  choice — and Notifications), Reading (Reading — pages, type, The Story So Far — Goals & stats, Bookmarks), Listening (Read
  aloud, Audiobooks), Your library (Library & import, Google Drive, Backup) and About (Diagnostics, the version). Each row says
  its current value on the right (the reminder's time, the voice's speed, the backup's interval…), so a page is opened to change
  something, not to find out. A page puts what is used most first and anything that undoes or removes (Sign Out, Unlink, Clear…,
  Reset Reading Stats…) in a section of its own at the end. The search field finds a page by the settings on it
  (`SettingsEntry.words`) and shows which one matched. A new setting goes on the page for its topic and its words in that page's
  entry; a new topic is a case in the enum, a row in the list, an entry and a view in `SettingsPages.swift` (or beside the
  feature). The simulator run screenshots the pages (`-PTDebugSettingsPush <page>`).
- Whose dot it is: a notice or count about Quest Log is blue and square, every other round in the accent — `BMDotTone` / `BMSuite.dotTone`
  (pure, Linux-checked) and `BMDot` (the view), used for the inbox and the floating chat button's dot.
  BookMaster, Kindred and Quest Log draw the same rule; change all four together.
- Deploys are not automatic for BookMaster/Kindred/Quest Log: a push to main runs CI only, and the code reaches production with
  `npm run deploy` in that repo (migrations first, `npm run db:migrate:remote`). ReadiLeaf's own Pages deploy (the bridge function) runs
  from CI with `--branch=main`; without that the deploy lands as a *preview* and the bridge in production silently stays old — the app then
  answers "Unknown bridge route" for anything newer than the last real deploy.
- Web apps in the app (`BMWebApps.swift` is pure and Linux-checked; `BMWebBrowser.swift` is the WebKit layer): BookMaster, Kindred and Quest Log
  open inside ReadiLeaf — BookMaster's chat as its own screen, and each app full screen from the BookMaster tab's other-apps menu, a notice or a link
  out of a tab (`router.browser`, one `BMWebBrowserView` with a switch between the three). All three live on
  `bookmaster.pages.dev` (BookMaster at the root, `/kindred/`, `/quest-log/`), so one persistent `WKWebsiteDataStore.default()` signs in once for
  all; Settings → Chat & web apps clears it. One `WKWebView` per app, and one for the chat, is kept alive (`BMWebPages`, shed on a memory warning). `BMWebPolicy.decide` is the
  only rule for where a page may go: our host is shown, a link into another of the three switches the browser to that app, every other site, `mailto:`
  and `tel:` go to iOS, and `readileaf://`, `file:`, `javascript:` and plain `http` are refused. The web view needs the app to supply what Safari does:
  JS alert/confirm/prompt panels (without them `confirm()` silently answers no), `target=_blank` links, and `WKDownload` for files a page saves
  (BookMaster's CSV/JSON export is a blob download) — handed to the share sheet. The sign-in is the web's own (BookMaster's password) — the link sheet makes it, in the shared store, so the tabs
  need no second one; the bridge's device key itself is never tied to a web session. Kindred and Quest Log keep their own (BookMaster's `/link/*` pages hand a signed-in reader across). Things this layer has to get right (each was a real bug in review): Quest Log's notice
  paths already say `/quest-log` while Kindred's are relative to `/kindred` (`BMWebApp.noticePrefix`); BookMaster's `/link/*` pages only hand the
  reader on, so after a cross-app switch the source page is sent back to its front door (`isHandoff`) or it stays on "Linking…"; `window.open`
  of `about:blank`/`blob:` must be refused (`newWindow`) or it blanks the page; the pages are held by `BMWebPages` and the host view follows the
  page (`BMWebHost.updateUIView`), because a page shed for memory or reset by sign-out is replaced while a view may still be showing it.
- Notifications are **local** (`Notifications/`). A free or shared certificate carries no push entitlement, so the app
  registers for a remote token only when the reader wants notifications and BookMaster is linked (`Push`; the entitlement is
  FlareStore's distribution plans', in the signing profile), keeps it on this phone for that account, and shows it in
  Settings → Diagnostics. **Nothing sends to it yet** — APNs delivers only for the certificate's team — so what tells the
  reader is still iOS's background refresh (best effort, its schedule), asking BookMaster for new suggestions and posting
  them; a push that does arrive behind the app is answered through the same path (`Push.received` → `Notifier.refresh`), and
  Settings → Diagnostics' **Test a Push** hands the app both halves — the notification one would put up, and the look it wakes
  (`Push.test`: the app's own notification, `push-test-`, which the delegate shows even over a book since the reader asked for
  it, and then `Notifier.refresh`'s answer counted, with a token or why there is none).
- Notifications are ReadiLeaf's own — no push service, no third-party app (a free-Apple-ID sideload has no push entitlement, and relaying
  through ntfy.sh or Bark was tried and dropped: ntfy.sh limits Cloudflare's shared address, and a notification made by another app wears
  *its* icon, which iOS will not let a payload replace). **Everything the app makes is one register** (`Notifications/NoticeKind.swift`,
  pure and Linux-checked): the reminder to read, a plan running out, a book that has come down, a download that stopped, a reading
  timer, a BookMaster item and Diagnostics' test push. A kind names its identifiers (`prefixes` — `namesAreDistinct` is checked, so no kind's name can shadow
  another's from the first letter), its thread, the words on it, **whether it may be shown with the app in front**
  (`showsInFront`: a suggestion never — the banner already said it; a reminder unless a day is read or a book is open; a plan's morning
  unless the book is open or the plan has gone; a download either way, and the reading timer the reader set), and **where a tap leads** (`destination`: a book, an inbox item,
  or Together). `NoticePost.swift` is the one place one is made — `now` (delivered at once) and `schedule` (a day, an hour and a second) — and it
  decides that last question from the moment it is posted, so the delegate and the poster cannot disagree. A new notification is a case
  there, never a prefix somewhere else.
  What tells the reader: `Notifier` asks BookMaster what is waiting (`together`) every 30 s while the app is open (`ReadiLeafApp`), and
  tells what is new — a **banner** (`BMBannerHost` over the shell, not over the reader, not for a message arriving while the chat is open)
  when the app is active, a **local notification** when it is not (and the reader allowed it). Everything told is kept in the **inbox**
  (`BMInbox` pure and Linux-checked, `BMInboxStore` saves it per account, `BMInboxView` is the list: the BookMaster tab's bell and
  Settings → Notifications); `AppRouter.open(_ item:)` is where an item leads (the chat, the Together page, or a page of a web app,
  `AppRouter.openSuite`), used by banner and list alike; a tapped local notification carries its item's id (`tappedItemID`). `NotificationDelegate` answers iOS through the
  completion handlers, called on the main thread — not Swift `async` methods, whose handler ran off it and iOS 26 stopped
  the app for (Dec 2026: every tapped notification closed it). The
  BookMaster tab's badge and the app icon count the inbox's unread. An item cleared while BookMaster still lists it is held back
  (`dismissed`, saved with the history), or the next look would bring it back unread.
  Behind the app, iOS wakes ReadiLeaf for a background refresh when it likes; **Stay connected** (`BackgroundKeepAlive`, off by default,
  `BMKeepAlive` holds the rules) loops a silent sound so the app is kept running and looks every 30 s (90 s in Low Power Mode). It mixes
  with other sound, leaves a book's audio session alone (the category is only set when it is not already `.playback`), and stops when the
  app is in front. Unverified on a device: how long iOS keeps it alive. `readileaf://open` (`BMDeepLink`) still opens the chat or a web
  page. BookMaster no longer has an ntfy or Bark channel (its tables are left, unused).
- The app's own notifications ahead of time (`Notifications/Reminders.swift`; the rules in `Library/ReadingReminder.swift` and
  `PlanNotice` in `Library/ReadingStats.swift`, both Linux-checked): one `Reminders.refresh()` makes everything iOS holds in its list,
  so the nights and the plan mornings cannot be made from different ideas of the library. It is called at launch and on coming to the
  front, when a switch or the hour changes, and when a plan is set or cleared (`FinishBySheet`). The log speaks through
  `NotificationCenter` — `ReadingLog.changed` and `LibraryStore.plansChanged` — rather than calling it, because those files are
  compiled by the Linux checks and `Reminders` is not; both are listened for and come through `refresh`, so a sitting and a plan
  setting a moment apart cannot miss each other. Behind another app, or with the phone locked, the nights and the mornings stay
  in iOS's hands — that is when the reminder is for — and what is taken back to line a kind up again is only what is still pending
  (`NoticePost.cancel(_:)`), so a notification already delivered stays in Notification Center. **The reminder to read** — Settings →
  Notifications gives it a switch and an hour (`read-remind` / `read-remind-at` in `AppPrefs`, 8:00 pm to start) and it posts "“Dune” is
  waiting", the book you are in (`LibraryStore.continueBook`), or "Your shelf is waiting", on a night no sitting has been logged (the
  minute a streak counts), never while a book is open in front, and never for one arriving on a day read since its night was made. The
  next seven nights are one-shot triggers, made again at launch and on coming to the front, when the switch or the hour changes, and
  when a sitting ends (`ReadingLog.record`); a tapped reminder opens the book it named, through `IntentRouter` as a Spotlight result
  does. **A plan running out** — two mornings before a date on a book, at 9:00 am (`PlanNotice.moment`: `lead` 2, `hour` 9:00), “Dune” by
  20 March · about 28 pages a day, the same words the Reading tab uses. A plan set inside those two mornings says nothing (it is already
  in hand); clearing it, finishing the book or letting the date pass takes the morning back (`Reminders.refreshPlans`, which leaves one
  already lined up where it is rather than making it again on every look). **A download** — a Drive book says so when its last file is
  in, and a download that **stopped** says so with why: a folder added with Download Too is forty books nobody is watching. **A reading
  timer** — the reader's ⋯ menu sets one for 15, 30, 45 minutes or an hour (`ReadingTimer` in `Library/ReadingTimer.swift`,
  Linux-checked): a small countdown chip sits over the page beside the top bar (`ReaderView.timerChip`, shown whether or not the chrome
  is) and a tap on it takes the timer back; its notification (`NoticeKind.timer`, `read-timer-<book>`) is lined up at the deadline through
  `NoticePost.schedule` and shows even over a book, since the reader asked for it (Time’s Up — “Dune” · 30 minutes read). Leaving the
  reader clears it with its notification; coming back to one that ran out while the app was away clears it without lining anything up
  again (`ReaderModel.timerShown`, `ReadingTimer.moment(until:from:)`), and the sitting goes into the log as any other. Setting one
  asks iOS for permission the first time (`NoticePost.ask`), and one running out with the reader in front buzzes as its chip goes.
  Unlinking BookMaster takes back only BookMaster's notifications (`Notifier.reset`), so a running timer keeps its Time's Up. **The
  day’s goal reached** — as a sitting is recorded (`ReadingLog.changed` with `recordedKey`, through `Reminders.logChanged`; a sitting
  taken back, an undo, a backup merged or the log cleared never says it again), a sitting that has
  just taken the day's minutes to the goal (`GoalNotice.reached`, in `Library/ReadingStats.swift` and Linux-checked: under it
  before the sitting, at or above it after) says so (`NoticeKind.goal`, `NoticePost.now`), once a day, named for its day so a
  second one replaces the first — Goal Reached, “20 min today — goal met”. It is never shown over an open book (the Reading
  tab's confetti already says it there) and says nothing when stats are off; a tap on it opens the Reading tab, and a reminder that
  named no book opens the library — the app's own never lead to BookMaster's Together (`NoticeKind.destination`,
  `IntentRouter.Request.show`). **Settings → Notifications** lists them all, one switch each (`NoticeKind.listed`,
  `AppPrefs.noticeOn`, which starts each where its `@AppStorage` does — `noticeDefault`: the reminder off, the rest on): the
  reminder, a plan running out, a book that has come down, a download that stopped, the day's goal. It is in Settings whether or
  not BookMaster is linked — with BookMaster's rows when linked, under Reading when not, showing then only the app's own switches.
  A plan's morning already lined up is made again when what it says has moved (the pace is worked out from where the book was).
  A BookMaster item keeps its own bold line on the lock screen (`NoticePost.now`'s `title`: “Alex suggested a book”). A BookMaster suggestion or chat message has no switch of its own — it is only ever shown
  with the app behind another — nor has the reading timer, and the test push lives on Settings → Diagnostics.
- Siri/Shortcuts (`Intents/`) and Spotlight (`Library/SpotlightIndexer.swift`) hand requests to the shell
  through `IntentRouter`, which holds them until the first screen exists. What the index is keyed on is
  `SpotlightSignature` (Linux-checked): a book's details **and its cover file**, so a jacket picked here reaches
  Spotlight instead of waiting for its title to be edited.
- Read-aloud voices (`Reader/` and `Neural/`): `SpeechVoices.swift` is Foundation-only (list, group, search, "best
  voice for a language", the speed scale) and checked on Linux. `SpeechText.swift` (Linux-checked) is what every
  sentence passes through before a voice: printed-line hyphens, ligatures, footnote markers, `etc.`/`e.g.`,
  en-dash ranges and roman chapter numerals, plus `shouldJoin`, which glues back sentences the tokenizer cut at a
  title ("Dr.") or before a lower-case continuation. Device voices go through `SystemTTSEngine` (ours, not
  Readium's `AVTTSEngine`, whose utterance text can't be changed): it speaks `SpeechText.spoken(text)` and maps
  each reported range back onto the page's text with `SpeechText.originalRange`; `NeuralTTSEngine` does the
  same. Words the reader taught the voice (`Reader/Pronunciations.swift`, Linux-checked; kept by
  `PronunciationStore`, edited from the selection menu's "Pronounce" and Settings → Read Aloud → Pronunciations) go in
  last, in `SpeechText.prepared`, which keeps where each went so `WordMap` marks every part of "her-MY-oh-nee" on the
  printed "Hermione"; the cache is keyed on `Pronunciations.generation`, so a word taught is heard from the next
  sentence. Every book's entries apply, and the voice's book's own over them (`ReadAloud.begin` says which book).
  The tokenizer never rewrites a segment's text — Readium slices `locator.text.highlight` with the
  ranges the engine reports, so the two must be one string. Device voices: `SystemVoices.swift`; the shared list
  and the Settings/Reading-sheet rows: `VoiceListView.swift`; **always use `SpeechPreview.shared`** — an
  `AVSpeechSynthesizer` freed while iOS is still calling back into it crashes inside TextToSpeech.
  `VoiceListView` pauses every `AudioFocus` owner on appear so a sample never overlaps narration. The play loop is
  ours (`Reader/SpeechSynthesizer.swift`, Readium's `PublicationSpeechSynthesizer` kept to the main actor — Readium's
  wrote its state on a background executor while read-aloud read it per word, the SIGBUS after long sessions): one
  `while` loop per play task (not a call chain — that held every sentence's frames until a pause), nothing set after a
  cancel (so no "ghost" `.playing` after a pause; read-aloud drops any report that doesn't match the current state),
  and one content-iterator call at a time (`loading`: a skip waits for the call a cancelled task left running and
  takes its paragraph — two calls at once raced the iterator and lost a paragraph). A `.stopped` the synthesizer
  reports by itself (the book's end, unreadable text) ends the session like Stop. Automatic (no voice chosen) speaks a
  sentence with an installed neural voice for its language (`CompositeTTSEngine`, the `.right(language)` case).
  Neural voices (Piper on sherpa-onnx, the official SwiftPM package `k2-fsa/sherpa-onnx`):
  `NeuralVoiceCatalog.swift` (the bundled `NeuralVoices.json`, made by `scripts/make-neural-catalog.py`, pinned to a
  commit of rhasspy/piper-voices so URLs and MD5s stay true), `NeuralVoiceFormat.swift` (turns a Piper download
  into what sherpa loads: `tokens.txt`, and the voice's facts appended to the `.onnx` as protobuf `metadata_props`
  — byte-identical to sherpa's own conversion, verified by loading it with sherpa-onnx and transcribing the speech),
  `NeuralVoiceStore.swift` (download, MD5 check, install into Application Support, delete), `NeuralSynth.swift`
  (loads a model, makes a sentence on one serial queue), `NeuralPlayer.swift` (AVAudioEngine + time-stretch, so speed
  is exact and changes mid-sentence), `NeuralTTSEngine.swift` (Readium `TTSEngine`, and a composite that routes a voice
  to the right engine; it also makes the *next* sentence while one is said — `Reader/SentenceLookahead.swift` walks the
  book's content the way Readium's synthesizer does to find it — so Readium's state stays equal to what is audible). espeak-ng's phoneme data (`Resources/espeak-ng-data`, GPL-3) is bundled; sherpa exits the
  process on a model it can't load, so only files this code wrote itself are ever handed to it.
- Read-aloud highlights (`Reader/ReadAloud.swift`): three independent options, `ReaderSettings.highlights`
  (`ReadAloudHighlights`, stored tolerantly — `ReaderSettings.init(from:)` must list every new key): sentence (Readium's
  `.highlight`, group `tts`), line (`tts-line`: a custom `HTMLDecorationTemplate`, `width: .page`, drawn in `currentColor` so it
  suits every theme, with its look inline in the element's `style` — see the Readium CSS note above) and word (`tts-word`). Both templates are registered in `ReaderModel` (`ReadAloudStyle.swift`). The word
  comes from Readium's state for device voices and from `NeuralTTSEngine` for neural ones, which has no word callbacks:
  `SpokenWords` (pure, Linux-checked) estimates each word's start from its length plus a pause per comma / full stop, spread over
  the audio's speech part, and `NeuralPlayer` reports how far the audio has played (~30×/s). The constants were fitted against
  ~190 sentences by three Piper voices with an ASR's word timestamps as the reference (about 105 ms mean error; a plain
  proportional-by-character estimate scores 136 ms). The ASR lags the sound by ~0.33 s — measured with isolated words.
  Scroll-mode follow centres on the painted mark — in Readium's decorator DOM a group's `> div` is a *static* wrapper
  parked at the end of the document (centring on it throws the page to the chapter's last screen); only the positioned
  mark children carry `data-writing-mode`, which is what the script selects.
- Page curl (`Reader/PageCurl*.swift`, `ReaderContainerViewController`): the container's pan must beat Readium's paging
  scroll views, which are deeper in the hierarchy and win by default — `shouldBeRequiredToFailBy` makes them wait for
  it. The leaf's edge is the page's own edge at the finger's height; the finger's travel moves it, wherever on the
  page the drag began. It stands aside while text is selected. The page is bound at its spine: the finger's place is held
  to where the paper can go (`PageCurl.constrained`, Linux-checked — both spine corners stay on the flat side of the
  crease; a pull up or down flipped the sheet top over bottom, and one past the spine lifted it), and a committed
  release swings the pull round to straight across as it finishes, so the leaf settles flat beyond the spine.
- Audiobook sound (`Audio/VoiceDSP.swift`, `VoiceTap.swift`): voice boost and trimmed silence are an
  `MTAudioProcessingTap` on the playing item. `VoiceDSP` is pure (Linux-checked); trimming works by the player running
  faster than the chosen speed while the tap reports quiet, never by cutting audio.
- Bionic reading (`Reader/BionicReading.swift`): a user script in each chapter's web view
  (`navigator(_:setupUserScripts:)`), reversible, checked in headless Chromium. OpenDyslexic is Readium's own bundled font.
- The reader's own fonts (`Reader/CustomFonts.swift`, Add a Font… in Settings → Reading and the Reading sheet, picked with
  `FontFilePicker` as a copy): those there when a book opens are Readium font declarations; one added while it is open
  is an `@font-face` script (`ReaderModel.applyCustomFont`). Readium builds a web view per spread and asks for its
  scripts per view, so the script goes to every view built after it (`setupUserScripts`) and, on a move into another
  chapter, to the page in front (`injectFonts`) — a neighbour was often loaded before the font came in.
- Online catalogues (`Library/OPDSFeed.swift` parses, Linux-checked; `OPDSBrowser.swift` browses and downloads through the
  normal importer; passwords in the Keychain). Plain http is allowed only on the local network (Info.plist).
- Listening to The Story So Far and Who's This? (`Reader/RecapNarrator.swift`, what is said and whether a voice fits in
  `StoryListen`, Linux-checked): the sheet's speaker button reads the paragraph, then each chapter under its name (Who's
  This? reads the name, then the answer), in the reader's own
  read-aloud voice and speed — a downloaded neural voice or a device voice — and lights and scrolls to the row being
  read. The voice is the reader's only when it speaks the recap's language (`NLLanguageRecognizer`; the model may answer
  in English for a book in French), else the phone's own for that language, and Automatic goes to a downloaded neural
  voice for it, as the reader does. The taught pronunciations (a character's name) apply (`PronunciationStore.reading`).
  A device voice is handed every paragraph at once; a neural voice makes the next while it says the one before
  (`NeuralSynth.generate(ahead:)`), so chapters follow without a silence; if it cannot make one, the phone's own voice reads
  from there instead of going quiet. One narrator for the whole app, like
  `SpeechPreview` (an `AVSpeechSynthesizer` must never be freed mid-callback); an audiobook or read-aloud gives way
  (`AudioFocus`) and is not resumed. The simulator run photographs the sheet with a made-up recap
  (`-PTDebugReaderSheet story` / `storylisten` / `who` / `wholisten`: the second row lit, no sound).
- The Story So Far and Who's This? (`Reader/StoryTeller.swift`, `StoryViews.swift`; the text handling and every
  prompt in `StoryRecap.swift`, Linux-checked): Apple's on-device model first (`FoundationModels`, iOS 26 with Apple
  Intelligence — weak-linked in `project.yml`, every use behind `#available`), made with `.permissiveContentTransformations`;
  each request it still refuses (novels have sex and violence: Maeve Fly lost dozens of chapters), or every request where
  Apple Intelligence is off, goes to the server (`Reader/StoryServer.swift` → `functions/api/story.js`, an open model on
  Cloudflare Workers AI through the `AI` binding in `wrangler.toml`, model in `DEFAULT_MODEL` or the `STORY_MODEL`
  variable; vitest in `tests/story-function.test.js`). Its quotas — 120 and 2,000 a window/day per reader, 240 and 4,000 per
  address (`functions/api/story.js`) — are counted in the KV namespace bound as `STORY_QUOTA` (the block in `wrangler.toml`),
  where every isolate can see them, so the day's limit is the account's and not a multiple of however many isolates the edge
  runs; unbound, or a KV that fails, each isolate falls back to its own memory windows.
  The server is asked only when Settings → Reading's "Summarize What
  Apple Won’t" is on (default) and BookMaster is linked — the username (`x-tl-user`) and device key (`x-tl-key`) are the credential, checked against BookMaster (its `readileaf/quotes` route, through `READILEAF_SECRET`; a good pair is remembered an hour per isolate) before the model is asked; otherwise the sheets
  say what was left out and why (`StoryServerSection.note`). `StoryAI.isAvailable` is either one, and neither sheet is offered
  without it. Only text up to the reader's place goes in, to either (`ReaderModel.textSoFar`: reading-order
  files before the place whole, the current one cut at it), so nothing it says can give the book away. The window is
  about 4,000 tokens in all, so a request carries at most `StoryRecap.pieceLength` characters; a long chapter is
  recapped piece by piece and joined; a fresh session per request. **Refusals:** novels have sex and violence, and the
  default guardrails refused whole chapters (Maeve Fly lost dozens), so the model is made with
  `.permissiveContentTransformations` (it then writes a refusal instead of throwing — `StoryRecap.isRefusal` catches it,
  and `mayBeRefusal` keeps one being streamed off the sheet). A piece still refused is cut in thirds, down to
  `StoryRecap.smallestPiece`, and what it takes is kept (`StoryRecap.summary`, Linux-checked with a fake model): a chapter is
  `declined` only when none of it is taken; a join too long is made in halves, a refused one is the parts side by side. Recaps of whole chapters are kept
  (`Application Support/Recaps/<book>.json`, keyed by file, dropped when `StoryRecap.version` changes); by default only
  the latest `StoryTeller.recent` chapters are made fresh, the rest on "Recap From the Beginning". What the model writes
  streams into the sheet (`StoryAI.ask(onPartial:)`: `StoryTeller.draft`/`story`, `WhoTeller`'s `.writing`; a stream that said
  nothing is asked again the plain way). **Kept, not made again** (`StoryRecap.Kept`, Linux-checked, in the same
  `Recaps/<book>.json`; files from before still load): the recap of the chapter the reader is in as it was cut at their place, the
  last six "In Short" paragraphs and the last forty Who's This? answers, each filed under `StoryRecap.fingerprint` (FNV-1a, never
  `hashValue`) of what the model was asked — so the same place opens instantly and a changed question is asked again.
  `RecapFile` (Foundation only, Linux-checked: `RecapFileChecks`) holds `Recaps/<book>.json`: `load`, and `update` as the only way
  to write — it reads the file, changes it and writes it back with nothing awaited in between (a recap and an answer made together
  don't undo each other). The tell loop reads the file once for its lookups but saves each fresh recap through `update`, never by
  writing that copy back, or an answer saved meanwhile would be wiped. The front of the book (contents, dedication, copyright,
  "Praise for…", a short page of "all rights reserved":
  `StoryRecap.isFrontMatter`) is left out in `ReaderModel.textSoFar`. A chapter's row goes to that chapter
  (`ReaderModel.goToChapter`), holds "Make Again"/"Try Again" (`StoryTeller.remake`: temperature 0.8, the paragraph made afresh),
  and Share sends `StoryRecap.shareText`. Who's This? (`StoryRecap.found`) gives the model the sentences naming the person (the
  first few and the latest, each with the sentence after it when that names no one — a description follows the name — within
  `budget` letters), answers for places and things too, and shows, from the book's own text and not the model's, where they were met
  (`Mentions.trail`: "First met in … · last seen in … · named 47 times"), even when the model can't answer. "People So Far" is a
  chip row of the people named in what has been read, each opening Who's This? over the sheet: names are found by NaturalLanguage's
  name tagger (`StoryPeople`, up to 500,000 letters, 30,000 a chapter, every chapter an even share), cleaned and ranked by
  `StoryRecap.people` (a title and a possessive off; "Ned" and "Ned Stark" one person unless two names share the shorter).
  Everyone found is listed, a character named once too: ten chips left the rest of a book's cast out, and a name said once was
  dropped (a character met on one page is still a character), so only a passing false positive can add a stray chip.
  The tagger missed "Captain Ahab" in the simulator's made-up prose, so a name that follows a title (`StoryRecap.titledNames`: Mr, Mrs,
  Dr, Captain, Lord…, capitalized only) and that the tagger did not give for that chapter is added, counted wherever it is named.
  A language the tagger has no names for shows no row. The simulator run finds the people in made-up prose
  (`StoryPeople.debugChapters`, the real tagger; the log's `PTPeople` line) and fills the rest.
- Ebook and audiobook of one book (`Library/Companion.swift`, Linux-checked): `Companion.match` finds the other
  edition (same title by `BMShelf.titlesAgree`, authors agreeing either way round, the very same title first). The
  reader's More menu has "Listen from Here" and Now Playing's "Read from Here": the place goes over as a chapter name,
  how far into it and how far through the book (`Companion.Place`), and is found in the other edition by the chapter's
  folded name (`chapterKey`: "Chapter Three", "03 - Chapter 3" and "III" are all "3"; the one nearest the same share
  when several match), else by the same share. The audiobook takes it through `AudioStartAt` (in `open()`, or
  `go(to:)` when it is loaded already), the ebook through `OpenAt.Place.companion`, resolved against its contents.
- Saved words (`Library/SavedWordsView.swift`; pure parts in `WordStudy.swift`, Linux-checked): each word gets a short
  definition from Wiktionary's REST API when saved (`WordDefinitions`, only the word is sent, a Wikimedia-style
  User-Agent; "" marks "looked, none", nil "not asked yet", so a failure offline is retried when the list next opens).
  In the reader the definition goes onto the reader's own `book` copy, or its next save would undo it. Review: boxes of
  1/3/7/16/35/90 days (`WordStudy.graded`), a word not known comes round again in the same review; a box a backup or a
  hand-edited file carried is held to the boxes there are, never an index that traps. A swipe adds the
  reader's own meaning. The search finds a word by the word, the meaning saved with it, its line of context and its
  book's title — not by the definition Wiktionary gave it.
- Series (`Library/SeriesShelf.swift`, Linux-checked): the library's "Series" shelf chip shows each series under its
  name with "2 of 5 read" and a Next button, counted by volume (the ebook and audiobook of one number are one volume,
  read when either is). The finished-book sheet offers `SeriesShelf.next(after:)` — the next unread volume, the same
  kind as the one finished when the library has both — and that alone makes the sheet worth showing.
- Author lines (`Library/AuthorNames.swift`, Linux-checked): every place that builds one from several names (EPUB details,
  FB2, OPDS entries) goes through `AuthorNames.joined` — each person once, joined by " & " (a comma reads as "Last,
  First"). A book's details often name one person twice ("John doe" and "John Doe", "Doe, John" and "John Doe"), and the
  line read "John doe & John Doe". The catalogue cleans lines saved before this when it loads (`AuthorNames.cleaned`).
- `OpenAt` (`Library/HighlightsHub.swift`) carries a one-shot "open at this place" from the hub to the reader.
- Every bookmark in the library (`Library/BookmarksView.swift`): the bookmarks each book already keeps, newest first,
  each with its book, chapter (`Bookmark.title`), a line from the locator's own text and the date it was made. A row opens
  the book there through `OpenAt` — the library's sheet or Settings is put away first — and a swipe removes it with
  `library.mutate`. Reached from the library's ⋯ menu (`BookmarksSheet`) and Settings → Bookmarks.
- Scheduled backup (`Library/AutoBackup.swift`, planning in `AutoBackupPlan.swift`, Linux-checked): the same zip as the manual
  export, named by day into a Files folder kept as a bookmark, oldest copies pruned. Made on opening the app when due, and by a
  `BGProcessingTask` (needs `processing` + the identifier in Info.plist; handler registered in `ReadiLeafApp.init`) — iOS picks
  the time, so the foreground run is the reliable one. It checks free space first: a backup is every book file.
- Backup by hand (`Library/BackupStore.swift`, the format in `docs/backup-format.md`): `exportBackup` answers with an
  `Export` — the archive for the share sheet, how many books went in, whether their files came too and how big it is — and the
  page says it in one line under the button. `Restore Backup…` (and `Restore a Backup…` on Settings → Updates) reads the
  archive first (`contents(of:)`: books, `filesIncluded`, the settings, when it was made) and shows `RestorePreviewSheet`;
  its own Restore is what puts it back, so picking a file is never half a restore already. The result's settings line is
  only said when the archive carried them (`RestoreResult.settings`). Both pages run this one flow, `BackupByHand`
  (`Settings/BackupByHand.swift`: export, pick, preview, restore, Drive restore), and put its sheets up with
  `.backupByHand(_:library:)` on the page — a presentation modifier hung on a form `Section` is repeated on each of its
  rows, so keep sheets and pickers on the page.
- **Picking in Files** is always `DocumentPicker` (`Library/DocumentPicker.swift`), UIKit's document picker put up over
  whatever is on screen, wrapped once for each kind of pick: `BookFilePicker` (books, several at once, no folder),
  `BackupFilePicker` (one zip), `FontFilePicker` (one font) and `FolderPicker`. Never SwiftUI's `.fileImporter`: on iOS 26
  a file tapped in a picker put up that way never came back, and it did nothing for a folder either (Dec 2026). Files come
  back **as copies** in tmp (`asCopy`), which `DocumentPicker.discard` removes once they are used: opened in place, the
  FlareStore install was never given the file (Dec 2026: the picker's Open did nothing, no error, nothing in the log), as
  "Open in" from Files wasn't. `present` waits a few seconds for a scene in front with a screen in its window (the Home
  Screen's Add Books on a cold launch asks before there is one, and a picker presented then was refused without a word),
  and hands the pick back only once the picker has gone. Every step is logged (put up, gave, cancelled), so a pick iOS
  never hands back shows as a picker put up with nothing after it. "Open in ReadiLeaf" from Files copies too:
  `LSSupportsOpeningDocumentsInPlace` is false, so iOS puts a copy in `Documents/Inbox` (removed after its batch) — in
  place, the app came up and nothing came in. It costs the app's folder in the Files app, which needs that key. A folder —
  the one Auto-import watches (Settings → Library & import → Watch a Folder…), the one automatic backups go to — can't be
  a copy, so `FolderPicker` is the one pick still made in place, the way the books' picker failed on the FlareStore
  install; its steps are logged under "folders", with the bookmark and any scan without its scope after them.
- **Google Drive** (`Drive/`): browse and add books, watch a Drive folder, and back up to Drive. `DriveCore` is the pure part
  (Linux-checked: Drive v3 decoding, queries, sign-in URLs, sync plan, backup pruning, error wording); `GoogleAuth` is OAuth for an
  installed app — `ASWebAuthenticationSession` + PKCE with ReadiLeaf's own **iOS-type client ID, built in**
  (`GoogleDrive.defaultClientID`; no client secret exists and the ID is public), so a reader only ever sees "Sign in with Google", redirect
  scheme = the client ID reversed (`com.googleusercontent.apps.…:/oauth2redirect`, no Info.plist entry needed), the refresh token in the
  Keychain (this device only). Scopes: `drive.readonly` (browse/download what is picked; a restricted scope, so the app is "unverified"
  and a project in *Testing* mode expires the sign-in after a week — Publish it) and `drive.file` (write only what the app made). The
  `drive.file` scope can write only to folders the app created, so backups go to a "ReadiLeaf Backups" folder it makes and remembers
  by id (`DriveClient.backupFolder`), never one found by name. `DriveClient`: 401 renews the token once, 429/5xx retry with backoff,
  uploads are chunked resumable (8 MiB pieces, offset asked for after a failure, 308 not followed).
  **Books are never downloaded by adding them.** Ticking books or folders in the browser (a circle on a folder row ticks everything under it,
  to 8 levels and 1000 books) and `DriveSync` (a watched folder: a folder id, each file's id+checksum remembered, a file touched in the last
  30 s waits, at most every 10 minutes on opening) put **entries in the library**: `Book.drive` (`GoogleDrive.Source`: the Drive files in play
  order, each with id/name/size/md5, and the first title guess) with the local file names planned up front (`<id>.<ext>`, `<id>-<n>.<ext>`).
  `DriveBooks.plan` (pure, Linux-checked) groups the files the way the Files importer does (sibling "CD n" folders merge, file-name stems keep
  two books in one folder apart, `AudioGrouping.folderTitle`) and skips what the library holds (`LibraryStore.driveFileIDs`); a zip or a
  text file cannot be an entry before it is opened, so the browser still downloads those at once and the watcher leaves them (and says so).
  **One audiobook must never become several cards.** A chapter file whose name differs from its siblings' used to be a book of its own,
  and the lookup then named all of them for the same book (six identical cards). Two guards: `AudioGrouping` reads "(2 of 6)" / "Part 2 of 6"
  as numbering and joins three or more numbered, differently named files of one folder (`joinChapters`; never `.m4b`, never a repeated
  number — "01 Mistborn.m4b", "02 The Well of Ascension.m4b" are a series), and `DriveMerge` (pure, Linux-checked) folds cards the lookup
  has named alike: `LibraryStore.joinDrivePieces` runs at the end of `enrichDriveBooks` and on every return to the front, for Drive
  audiobooks with the same folded title + author and the same `Source.folder`, nothing on the phone, nothing downloading, nothing the
  reader has made (no place, opened, marks, set aside), and not a lone `.m4b` (that is a whole book: two of a title are two editions).
  The first card (by file name, or the one with a picked cover) takes every file in natural name order, the others go; Drive is untouched.
  A Drive book without its files is `LibraryStore.inCloud` (not `missing`): its cover wears a cloud ribbon, a tap opens its page
  (`AppRouter.open` → `detail`) with **Download**, and the context menu and select bar have it too. `DriveDownloads` does the work with a
  **background `URLSession`** (iOS runs it: it goes on with the app closed, waits for connectivity, and is reconnected at launch —
  `ReadiLeafApp.init` + `ReadiLeafAppDelegate.handleEventsForBackgroundURLSession`): one task per part (taskDescription
  `book|index|name|size|file` outlives the app), the finished file is moved into the Books folder inside the delegate call and size-checked,
  a failed part is asked for again 3 times (fresh token on 401, resume data when iOS kept some), then the book shows why and "Try Again"
  asks only for what is missing. **A couple of books come down at a time** (`DriveDownloads.maxRunning` = 2), in the order they were asked
  for: the rest wait their turn (`State.waiting`, badge `.waiting`: "Waiting…" under the cover, "Waiting to download" on its page), and a
  book that finishes, fails or is called off starts the next one (`advance`). So a folder added with **Download Too** (the chip beside
  "Add … to Library" in the browser, `DriveBrowserModel.download`) is a queue of fifty books rather than fifty connections asked for at
  once. `DownloadsSheet` (opened from the library's bar at the head of the wall while any book is on its way, waiting or stopped) lists
  each one — its progress, **Cancel**, **Try Again** — with "Cancel All". When the last part is in, `LibraryStore.driveDownloadFinished` reads the file (Readium / audio tags) for
  title, author, cover, blurb — onto what the reader has not changed (`Source.guessedTitle`) — and a local notification says so when the app
  is not in front. Settings → Google Drive has "Download over mobile data". "Remove Download" frees the files and keeps the book and its
  place. **Listen Now** plays a Drive audiobook without downloading it: `AudioPlayer` streams each part not on the phone with an
  `AVURLAssetHTTPHeaderFieldsKey` bearer (refreshed every 45 min; a refused stream is re-asked once or twice from where it was). A book
  already on the phone whose files are the very same size as a Drive file is linked to it (`LibraryStore.existing(for:)`), not duplicated.
  The watcher's automatic look first asks the Drive's change feed (`changes.list`, one entry) and lists nothing when nothing changed.
  A backup holds Drive books without their files and restores them as waiting entries. `AutoBackup` has a destination
  ("backup-auto-dest": folder | drive; Drive needs the network, so the background task asks for it); `DriveBackupsView` restores one. The
  library's + is a menu (Files / a Link / Google Drive / an Online Catalogue). The simulator run photographs the cloud badges (02), a book's
  page not started (03a), part way down (03b) and the link sheet (04a).
- From a Link… (`Library/LinkBookSheet.swift`; the rules in `Library/LinkRule.swift`, Linux-checked): the + menu's field, and Add. A book
  file — an EPUB, a PDF, a zip of books, an audiobook — comes down with its progress on the library's bar (and in the Downloads sheet,
  where its Cancel is: `LinkDownload`, one file at a time) and then goes through the same import queue as a file picked in Files
  (`LibraryStore.add`), so a zip becomes its books, a re-add lands on the duplicate guard, and what came in is said with Open. An
  `.opds` address opens the online catalogues instead — once the sheet has gone (`AppRouter.whenFree`) — and an address that is not a book
  file, or a server that refuses it (401, 404, an HTML page answered 200 for a link that did not name one —
  `LinkRule.refusesWebPage`; an `.html` link is the book), says why under the alert that names what was being done
  (`LibraryStore.report`). Each download has a token (`LinkDownload.current`): a transfer replaced by another, or a file still
  being imported when a second link starts, is not listened to once it is no longer the current one. `-PTDebugScreen link` photographs the sheet.
- Page-turn sound (`Reader/PageTurnSound.swift`, `Resources/Sounds/pageturn.wav`, synthesised noise): a *system* sound so it
  follows the ringer switch and never touches the audio session an audiobook is using.
- Trends (`ReadingTrends` in `Library/ReadingStats.swift`, Linux-checked): weekly totals and the finish-date forecast, which
  spreads what a book gained over the days since its first sitting in the last three weeks (days off count against the pace).
- A plan to finish by a date (`FinishPlan` in `Library/ReadingStats.swift`, Linux-checked; set on Book Info, said under the Reading
  tab's ribbon): the days from today to the date, today counted (a year at the furthest), and what a day would hold — about 28
  pages from the book's own print pages, or 15 minutes at the reader's own pace (`ReadingPace`) — with a date that would take more
  than they have ever read in a day said plainly ("more than you read in a day", from `mostMinutesInDay` over the sittings kept)
  rather than as a figure they cannot keep. Book Info's **Finish By…** (`FinishBySheet`) sets the date, kept with the book in the
  catalogue (`Book.planDue`), and clears it, and a date whose day has gone or a book that is finished clears it too
  (`FinishPlan.isStale`); the reading tab says it as "Finish by 20 March · about 28 pages a day" under the ribbon. An audiobook's
  plan is in listening time at the speed it plays (`FinishPlan.listeningPlan`, with `AudioPlayer.startingRate` — its own, the last
  one used, or 1×), so a 12-hour recording a quarter heard at 1.5× is "about 12 min a day" for a month, said in hours when a day
  runs long ("2 h 15 min"), and held to the most they listen to in a day (`mostListenedInDay`).
- The year's calendar (`ReadingCalendar` in `Library/ReadingStats.swift`, Linux-checked; drawn in `ReadingStatsSheet`): the last
  twelve months, oldest first, each with every day of it, the minutes read on that day and the sittings that made them
  (`Day.sessions`, oldest first) — `Day.date` is the start of the day. A month nothing was read in is kept, empty, and the
  blank days that finish its first and last weeks line the grid up under the weekday names (a blank is not a day). The
  sheet shades a day by the month's busiest one, rings today, moves a month by a swipe or a chevron, and lists a tapped
  day's sittings; the grid is one line to VoiceOver for the whole month.
- Taking a sitting back (`ReadingLog.remove`, `ReadingStatsSheet`'s day sheet; the rule in `SittingEdit`, `Library/ReadingStats.swift`,
  Linux-checked): a sitting swiped asks Delete, which takes it out of the log and offers Undo for the same eight seconds a book's
  removal gets (`RemovalUndoHost`, one note at a time, its `ReadingLog.undoable` — and, since that note is under the stats
  sheet and the day sheet over it, the same note drawn inside the day sheet, `SittingUndoNote`, the shell's keeping the
  timer); `SittingEdit.remove` takes the one whose id it
  names and `restore` puts it back by the end it had, in order. The file is written at once, so it is gone either way, and the day,
  the week, the streak, the calendar and the year are worked out again from what is left (`ReadingStats`, `ReadingCalendar.day`,
  `ReadingYear`) — a day whose only sitting went is blank and loses its shading — as is Book Info's history for the book, and the
  reminder to read (`Reminders.readingsChanged`, a day read no longer has one tonight).
- The year in books (`ReadingYear` in `Library/ReadingStats.swift`, Linux-checked; `Library/YearInBooksView.swift`): a year's
  sittings add up to its minutes and the listen part of them, the books a sitting reached the end of (`progressEnd` ≥ 0.995),
  the longest run of days that count for a streak, the month read most, the books and the authors (by book, through the authors
  passed in) most time first, and the minutes of the year before for the comparison. `ReadingYear.years` is what the picker reaches
  back through, oldest first. Share draws `YearInBooksCard` at 360 × 640, three times its size, in the light room's paper and
  leaf green (`ImageRenderer`, as `QuoteCard` does); the sheet opens from Reading Stats' "Year in Books" row.
- The month in share (`ReadingMonth` in `Library/ReadingStats.swift`, Linux-checked; `MonthInBooksCard` in
  `Library/YearInBooksView.swift`): Reading Stats' ⋯ menu gains **Share This Month…** (`ReadingStatsSheet.shareMonth`,
  which draws the month so far with the year in books' card — the month's name, its minutes and the part listened to, the
  days read, the books finished, the longest streak and the day read most (`busiest`, the calendar's own) — at 360 × 640,
  three times its size, in the light room's paper and leaf green, and hands it to the share sheet. A month nothing was read
  in is not worth drawing (`worthDrawing`) and the item is not offered; the text share is in the menu too.
- When a book is finished (`Reader/BookEnding.swift`, Linux-checked): the place a page reports is where it *starts*, so the
  last page saved 99% and the book never finished. Readium's viewport (`navigator(_:viewportDidChange:)`, the bottom of what is
  on screen) is what counts: its upper bound at the end of the story (`BookEnding.showsEnd`) — the book's end, or the start of
  the back matter that closes the contents (`storyEnd`: acknowledgements, "About the Author", "Also by", previews, credits… a
  trailing run of them, never half the book) — finishes it, if it was read to rather than jumped to (`ReadingSpan.reachedByJump`;
  a tap forward from the last page counts either way). Then `endReached` saves the place as 1 (`ReaderModel.shareRead`) until
  the reader goes back more than `finishedReach` before the story's end. A tap past the last page, or a page that is all back
  matter, asks about the finish there and then (`offerFinish`), once (`FinishedAsk`). Audiobooks: the closing credits (a trailing
  "Credits" chapter) or the last 30 s are all of it (`heardShare`), and reaching them asks too.
- Finishing a book (`App/FinishedBook.swift`): `FinishedBookSheet` asks once per finish (`FinishedAsk`, forgotten by
  `LibraryStore.restart` and an audiobook played again from its end) for a BookMaster rating and what to do with the file —
  Remove File / Remove Download (the book stays: `LibraryStore.removeFile`), Remove from Library (book and file), or Keep It. It comes on leaving a reader in which the book was finished (`ReaderModel.finishedHere`, `ReaderView.onDisappear`),
  when an audiobook plays out (`AudioPlayer.advance`), both through `IntentRouter.Request.bookFinished`, and after Mark as
  Finished (`AppRouter.markFinished`); `AppRouter.offerFinished` never puts it up at once — 0.6 s, then after whatever sheet is up
  goes (a minute at most): a sheet asked for while a menu or another sheet is still going away is refused by iOS without a word,
  and the `finished` left set held every later one back. The log says why a book was or wasn't asked about ("finished" lines).
  The simulator run checks both ways in (`85-finished-reading`: `-PTDebugReaderSheet finishbook` turns past Moby-Dick's last page;
  `86-finished-marked`: `-PTDebugScreen finished`) by the Debug-only `PTFinishedAsked` line. The sheet leads with the rating (always —
  kept with the book, sent to BookMaster when linked) and the file, then what to read next. Settings' "Clear files without asking" (`auto-clear-finished`) clears on leaving instead — reading the library's
  record, not the reader's opening copy, which never looked finished.
- Undoing a finish (`LibraryStore.finishedUndo`, `FinishedRestore`, in the library so it is offered wherever the finish
  was made): marking a book finished — Book Info's Status, a cover's hold menu, the select bar — or reading or hearing it
  to its end (`saveReading`, `mutate`) keeps the record as it was before, and `RemovalUndoHost` puts up the shell's glass
  `UndoNote` — “Dune” marked finished · Undo, or “5 books marked finished” for the select bar's, one Undo for the lot
  (`markFinished(_ ids:)`) — for eight seconds; a removal or a sitting taken back is one note at a time with it: whichever
  undo is offered last takes the note (`RemovalUndoHost`), and the others stand (a removal's files deleted, a sitting's
  kept). Undo (`undoFinished`) puts each book back as it was — its
  place, locator, audio position, plan, set-aside and the BookMaster percent and status it had — pushes that place back to
  BookMaster (below the finished margin) so the shelf says reading again rather than read, and lines the plan's morning up
  again (`plansChanged`). When the note goes (`finishFinishedUndo`), or another undo takes the note — a removal's or a
  sitting taken back out of the log's — the finish stands. A book finished by reading to its end and one marked finished
  are the same.
- A book set aside (`SetAside` in `Library/BulkStatus.swift`, Linux-checked; `Book.setAside`, kept in the catalogue and never
  sent to BookMaster): one the reader has stopped reading, without finishing it. Book Info's Status ▸, a cover's hold menu and
  the select bar's Status ▸ offer Set Aside, and Pick It Up Again clears it; finishing the book, starting it over or reaching its
  end (`saveReading`, `markFinished`, `restart`, the player's save) clears it too (`SetAside.cleared(at:)`), and reading on — the
  place written further on than it stood by more than `SetAside.readOnMargin` (`SetAside.readOn`, in `saveReading` and the
  player's save) — brings it back as one you are reading. A set-aside book is not one you are reading (`SetAside.isReading`): it
  is left out of `LibraryStore.continueBook` (the Reading tab's hero, the book the reminder names, Continue), Also reading and
  the library's Reading shelf (`~reading`); its place is kept — picking it up again goes back to where the reader stopped — it is
  not finished, and the streak, the goal, the plans and the reminders go on counting it either way. A set-aside book wears a quiet
  closed-book ribbon on its cover (and a mark in a list row), says Set Aside under its title in Book Info (and as its Status), and
  the library's strip gains a Set Aside shelf (`~setaside`), shown while any book is on it rather than only some of the library.
- Removing (`Library/BookDialogs.swift`, `LibraryStore.remove`/`removeFiles`): every Remove dialog (a cover's hold menu, Book Info, the
  select bar) and the finish sheet offer the file alone — "Remove File, Keep the Book" (a Drive book: "Remove Download") — beside Remove
  from Library. A book kept without its file has `Book.fileRemoved` (a quiet archive-box ribbon on its cover,
  not the missing-file warning); tapping it,
  or any book whose file has gone (`LibraryStore.hasNoFile`), opens Book Info with "Find the File…" (`relink`: copied back under the
  book's own name, place and notes as they were; one-file books) and Remove. The settings sweep and "Clear files without asking" keep
  the books too (a book whose file was its only copy used to leave the library with it). Both kinds of removal are undoable for 8 s:
  the files and covers are moved to `Application Support/Removed/` (emptied by the app's own launch, once per process — a
  second store in the same process, the scheduled backup's, never clears it: `HeldFiles`), and `RemovalUndoHost` — over the whole shell, at
  the top — offers Undo, which puts the books back where they stood (`undoRemoval`); when the note goes, `finishRemoval` deletes.
- Hand-offs between presentations: iOS refuses, without a word, a sheet or alert asked for while another is going away, so nothing
  waits a guessed pause any more. `AppRouter.whenFree(settling:)` (the finish sheet, notices into the chat or a web app, the Home
  Screen's Add Books, "read next", a PDF's text version) waits until nothing of ours is up, then for its slide; a sheet chained from
  a sheet of the same view opens from the first one's `onDismiss` (the reader's highlight editor from Contents); and Book Info opens
  Edit Details and the shelves over itself and comes back to them. Leaving a book goes back to the tab it was opened from
  (`AppRouter.openedFrom`). Books the reader adds (the picker — `BookFilePicker`, iOS's own document picker, as copies
  removed once their books are in — and "Open in") are shown: the library's filters go off and "Added …" with
  Open says what came in (`AppRouter.justAdded`). An error says what was being done (`LibraryStore.report(_:title:)`), not "Import
  problem" for everything. The import holds its files for 800 ms so a multi-part delivery lands as one, and every call
  carries a ticket (`Library/ImportQueue.swift`, Linux-checked): the batch that takes a call's files answers the ticket, so a
  call whose wait a later one took over (a watched folder closing its scope, a Drive temp file being deleted) is never let
  go before its files are copied, and never left waiting for a batch that is not coming. Matching waiting calls on their URL
  was the old way, and a re-delivered or folder-expanded file could miss it for good. The same ticket says which books a
  call brought (`ImportLedger`, in the same file): a book made from a file, a zip or an audio group goes to every call whose
  file was part of it, and `add` answers only with its own, once — the store used to keep them in one array for every call,
  so two adds at once could hand each other's relinked book back or lose their own in the resets. A file two calls gave is
  also one import in the batch, owned by both: imported twice the second lands on the duplicate guard, and the reader gets
  an error alert for a book that arrived fine. The same holds after a folder is expanded (`ImportFold`, same file): picking a
  folder and a file inside it is one url twice, folded back to one file owned by both calls. Two batches need a memory:
  `ImportMemo` (same file) holds the book each file made for two minutes, so a folder picked and a file inside it picked a
  moment later is one import answered with that book, while a file that is a book already — imported longer ago, or before
  the app was opened — is a genuine re-add and still reaches the duplicate guard's alert. Audiobooks get the same guard
  (`ImportDuplicate`, beside `DuplicateRule`): a re-add is the same title and author with the same parts of the same sizes
  in order, refused and told with the same alert — while another rip, or an edition with a different number of parts, stays
  a book of its own. Its copied parts and cover are removed again. A kept book whose parts are gone is relinked instead
  (`ImportRelink`, same file): the parts just copied become that book's, keyed on title, author, part count and kind of file
  — sizes are what went — so its place, chapters and bookmarks stay; deliberately not `canRelink`, which is the single-file
  screen's question. A duplicate is not a failure: `ImportReport` (same
  group of files) gives it its own alert, "Already in Your Library", with what really failed leading when a batch did both,
  and the guard records the book that is there for the call's ticket so `add` answers with it — a genuine re-add tells the
  reader without reading as an error. That decision is made **before anything is copied** (`FileIdentity`, same file set):
  the size and the first and last 64 KB of every part, which is what a checksum would say for a book picked again, at two
  short reads a side instead of copying hundreds of megabytes to delete them — for one file and for an audiobook's parts
  alike. The import memory claims a file when its import **starts** (`ImportMemo.divide`), not when it lands, so two
  batches running at once cannot both import it; the claim is released when the import fails or the file is a book
  already, and forgotten by itself if the app closed mid-import. A path is the same file only while it holds the same thing
  (`ImportMemo.stamp`: size and date written, read through `FileManager` — a `URL` answers `resourceValues` with the values
  it read the first time, so the same address rewritten kept the stamp it had at first — as `FileIdentity` and
  `SpotlightSignature` do): the picker's copies and "Open in"'s land in one folder under their own names
  and are removed once in, so another book of the same name a minute later comes in at the same path and is imported.
- Saved words (`SavedWord` in the Book model region, `Library/SavedWordsView.swift`): "Save Word" in the selection menu keeps
  the word and a line of context on the book; the list opens iOS's dictionary. `Highlight.quoted` stops "Send new highlights
  as quotes" (off by default) from posting one twice.
- Not built, on purpose: a Home Screen widget (app extension + App Group, which free-Apple-ID signing
  doesn't reliably provide) and CarPlay (entitlement).

- **Searching inside the books** (`Library/LibrarySearch.swift`, pure and Linux-checked; `LibraryTextSearch` asks Readium): the
  library's search field finds passages as well as titles. Every book with text is opened in turn — most recently opened
  first (`BookSort .recent`), searched with Readium's own `Publication.search` (the call the Contents sheet makes) and let
  go, so a half-remembered line is found without knowing the book. The newest query alone writes (a keystroke cancels the
  one before, after a 450 ms settle); each book gives at most `LibrarySearch.perBook` results and the list `total`, its
  snippet cut at a word either side of the match (`before`/`after`, a paragraph flattened to one line), and a tap opens the
  book there through `OpenAt.request(locatorJSON, for:)` — closing the reader first when it is that book already.
  What each query found is kept on disk in `Library/LibrarySearchCache.swift` under `Application Support/SearchCache`,
  keyed by query + the library's stamp (`library.books.count`), so reopening the app answers a typed-again query without
  opening a book; a query with a slash in it is escaped (a slash made a folder that was not there, so its answer was never
  kept); a book added or removed stamps it stale and the walk runs once more. Nothing is indexed between launches
  except those answers — opening every book still costs a few seconds on a large library on a new query, and the list fills
  as it goes ("Found in 3 of 12 books so far"). Audio-only books are skipped (no text to find).
  The same query finds **highlights and notes** too (`LibrarySearch.found`, `Found`, Linux-checked): a section under the
  passages lists each highlight whose words or note hold every word of the query (two letters or more, its words, its note
  and its book), newest first, at most `LibrarySearch.foundLimit` (ten), a tap opening the book at the highlight
  (`OpenAt.request`) with the search cleared — its row carries the highlight's colour down the side, its words, its note and
  its book's name. The search words and clearing them work as the passages' section does.
- **Reading goals** (`Settings/AppPrefs.swift`, `Library/ReadingExtras.swift`, `ReadingStatsSheet`): a daily goal
  (`daily-goal-min`, the Reading tab's ring) and, when the reader sets one, a week's (`weekly-goal-min`, 0 for off) — "2 h 10
  min of 3 h this week" under the ring and in the stats sheet, which also says it when shared. The goal menu offers both.
  The **year's goal** is there too (`annual-goal-kind` "books" or "hours", `annual-goal-amount` 0 for off; `ReadingYear.Goal` in
  `Library/ReadingStats.swift`, Linux-checked, set in Settings → Goals & stats (`YearGoalSection`) and the card's menu): a number of
  books finished or of hours read and listened to. The card draws its own bar for the year, the Year in Books screen and the
  shared card draw a "12 of 20 books" bar, and Reading Stats' "This year" row says it beside the year's totals. Moving the kind
  puts the amount back to Off — 20 books is no 20 hours.
- **A book's history** (`Library/ReadingHistory.swift`, `Library/ReadingHistoryView.swift`, Linux-checked): Book Info's
  **Your History** lists that book's sittings from this phone's own log (`ReadingHistory.of`), newest first — the day, how long,
  whether it was read or listened to and where it stopped, with the first and last time it was read and the days they fall on.
  Nothing leaves the phone, and a book never opened here says so rather than showing an empty list. Where a sitting stopped comes
  from `ReadingSession.progressEnd`, and a sitting whose numbers cannot be read keeps its place with the place it stopped unsaid.
- The Reading tab's stage (`Library/ReadingNowView.swift`): the book most recently opened — **Continue reading**, or **Keep
  listening** for an audiobook — is one `ContinueStage` (the pour, the book standing on it, the title and author, what is
  left at this reader's pace and the finish forecast, the progress ribbon and one white pill: Read or Play). An audiobook in
  progress that is not the most recent book gets the same stage below the goal card, never a smaller tile, so continue
  listening looks like continue reading — and an audiobook's time left comes from its listening sittings
  (`ReadingPace.minutesPerBook(_:bookID:audio:)`), not its text ones.
