# Pageturner

An e-reader and audiobook player for iOS, linked to [BookMaster](https://bookmaster.pages.dev).
Everything runs on the device — books, covers, positions and the library live in the app.

## The iOS app

A native SwiftUI app (iOS 17+) built on the [Readium](https://readium.org) toolkit. The Xcode project is at the top of this repository.

- **Reading:** EPUB, PDF and CBZ comics, plus FB2/FBZ, RTF, plain text, Markdown and HTML (converted to EPUB on import — an FB2 keeps its chapters, notes, blurb and cover).
  Page themes — Paper, Sepia, Gray, Night and Black, or one you make yourself — with the chrome following the page; fonts, sizes, spacing and margins;
  any book can keep a look of its own — theme, type, layout, read-aloud speed — apart from the rest, and go back to the shared look when you like;
  in-book search; a draggable position scrubber whose chapter dots can be tapped (and an arrow held moves a chapter at a time);
  footnotes and endnotes open in a sheet instead of throwing you to the end of the chapter,
  and any jump — contents, search hit, link, scrubber — leaves a **Back** chip; a **Page turn** choice — page curl, slide, book flip or fade (a swipe follows your finger; Reduce Motion gets a fade); bookmarks, every one of them in a list from the library's ⋯ menu; highlights in five colours with notes (tap one to edit it),
  exported as Markdown; select text → Look Up / Translate / Share like any iOS reader;
  a PDF can be given a **text version** (Book Info → Make a Text Version): its words laid out again to flow like a book's — running heads and page numbers dropped, lines joined into paragraphs, larger lines made chapters — with your fonts, themes and read-aloud
- **Listening:** multi-file audiobooks (M4B/M4A/MP3/FLAC/OGG/OPUS/WAV) with chapters (an m4b's embedded markers, or a file each), a chapter list,
  previous/next chapter, time left in the chapter, speed (one for every book, if you would rather), a sleep timer that
  remembers its last length and shows the time left on the mini player, and lock-screen controls. Read-aloud and an audiobook never talk over each other
- **Read aloud keeps going when you leave the book:** go to the library or another tab and the voice carries on, with a now-playing strip above the tab bar (the audiobook's place) — previous/play/next sentence, tap to open the book at the sentence being said, hold for the sleep timer or Stop. Your place and BookMaster progress follow the voice.
- **Read aloud, in your choice of voice:** Settings → Read Aloud (and the voice button on the read-aloud bar) — every voice installed on the iPhone by language with a sample button
  on each (Automatic picks the best Enhanced/Premium voice for the book's language; add them in Settings → Accessibility → Spoken Content), or **neural voices** —
  Piper's, 170 of them in 50 languages. A neural voice downloads once (20–140 MB, most about 63), is checked, and lives on the iPhone, so it works offline and with the
  screen locked; **Saved Voices** lists and deletes them. Speed 0.75–3× (0.5× too for neural voices), changeable while it speaks. **Highlight as it reads** — three switches, any mix: the
  **sentence**, the **line** (a soft band across the page at the line the voice is on) and the **word**. Device voices report each word; for a neural voice the word is worked out from
  how far the audio has played, and the next sentence is made while the current one is said so they follow without a gap. Voices are labelled Siri / Enhanced / Premium (iOS decides which of Siri's
  voices apps may use; whatever it offers is listed), and the neural ones cover the rest
- **Reading tab:** the book you are in — cover, how far along, time left at your pace (or the read-aloud voice's at its set speed, for a book you have been listening to) — one tap back to where you stopped, and the others you have begun.
  Reading Stats adds today and the week, the streak, the books behind them, a calendar of the last year whose days open for their sittings, and a year in books — the books and authors a year went into, its month read most, and the year before — shared as one picture. A daily, weekly or year's goal, set from the Reading tab's card or Settings, is counted against each.
- **Library:** All / Books / Audiobooks, a status filter, **shelves** (named collections, and a cover dragged onto one is filed there), an **Up next** shelf from BookMaster, search, sort, a **select mode** for
  bulk shelves / find details / remove, covers (designed jackets when there's no art), book details with description, year and ISBN, a book's own reading history (its sittings, newest first, from this phone's log), metadata lookup
  (Hardcover first, then Open Library, Google Books and Apple Books for what it lacks — a hit already on the BookMaster shelf is pinned, never duplicated), mark as finished / start over; import from Files, a **zip of books**, or "Open in Pageturner";
  **Watch a Folder…** in Settings auto-imports whatever lands in a Files folder; **Google Drive** (Settings → Google Drive: one tap to sign in) browses My Drive and Shared with me and adds files or whole folders to the library *without downloading them* — each book shows a cloud badge and downloads on its own, in the background and resumably, when you tap Download (or tick **Download Too** in the browser to bring them down as they are added); a couple come down at a time in the order you asked, the rest wait their turn, and a bar at the top of the library shows each one's progress, with Cancel and Try Again — watches a Drive folder the same way, and backs the library up to a Drive folder of its own
- **Liquid Glass:** built for iOS 26 — a tab bar that shrinks as you scroll, a mini player docked above it, floating glass controls in the reader and the player.
  Earlier versions (iOS 17+) get plain materials.
- **BookMaster:** link once and your progress and finished sessions go to BookMaster as you read or listen (with a switch to pause that without unlinking);
  see the other reader, accept their suggestions, comment on a book, send a passage as a quote, and see your streaks, goals and badges (the BookMaster tab, below). When BookMaster has you further on
  than this phone, opening the book asks whether to jump there. Everything the other apps tell you — a suggestion, a chat message, news from Kindred or Quest Log — comes as a **banner** while Pageturner is open and is kept in a **notification list** (the bell at the top of the BookMaster tab); with it closed, Pageturner posts its own notification (with its own icon), and **Stay connected** (off by default) keeps it running quietly in the background so that happens within about a minute. Books are matched by ISBN / Open Library id as well as title.
  Pushes made offline are queued and replayed in order.
- **BookMaster tab — all of BookMaster, native:** with BookMaster linked, every page of it is drawn by the app from one menu —
  **Today** (streak, the year so far, what's on the go with a Continue button for books on the phone, Up next, goals, badges),
  **Shelf** (filters, search and order; hold a book to move it, rate it, queue it on Up next or take it off), a page for every
  **book** (stars, status, sittings, quotes and the shared thread, with notes further on sealed until you ask),
  **Together** (the other reader, suggestions you accept or turn down right there, their shelf), **Progress** (level, figures,
  goals you set and remove, the last 30 days, badges, and this phone's own reading time), **Find a Book** (the catalogues, a
  barcode, the other reader's favourites), **Series**, **Wrapped** and **Profile** (your name, all your quotes, CSV/JSON export).
  Only the chat is still BookMaster's own page, because Quest Log's encrypted room lives inside it. Unlinked, the tab offers the link.
- **Siri, Shortcuts and Spotlight:** "Continue reading in Pageturner", "Open *Dune* in Pageturner"; every book is a Spotlight result (switch it off in Settings)
- **Home Screen quick actions:** press and hold the app icon — continue the book you're in, open one of the others you have going, or add books
- **Backup:** export the whole library to one zip and restore it here — also restores a backup made by the old web app (the format is in `docs/backup-format.md`)

Not in the app, on purpose: a Home Screen widget (it needs an app extension and an App Group, which free-Apple-ID sideloading doesn't reliably provision),
CarPlay (needs an Apple entitlement), real push notifications (same), MOBI/AZW3/CBR, and Kokoro's "HQ" voice (too large to keep resident).

### Install (sideload)

The app isn't on the App Store. Releases on GitHub carry an unsigned `Pageturner.ipa`:

- **Stable:** the [latest release](https://github.com/PossiblyPengu/PageTurner/releases/latest) — cut from the *iOS release* workflow (Actions → Run workflow; it makes the `v*` tag) or a pushed `v*` tag.
- **Nightly:** the [ios-latest build](https://github.com/PossiblyPengu/PageTurner/releases/tag/ios-latest) — every green build on `main`.

Install it on the phone with [FlareStore](https://flarestore.app), which needs no computer: add Pageturner's source once (**App Repositories** → `https://pageturner.pages.dev/flarestore.json`, or the **Add to FlareStore** button on [pageturner.pages.dev](https://pageturner.pages.dev/about.html)) and pick a build. FlareStore signs it with your certificate, so it doesn't lapse after 7 days.

Moving from Sideloadly: a copy signed another way is a different app to iOS, with an empty library. Back up first (**Settings → Updates → Back Up Everything First**, with **Settings → Backup → Include book files** on if the books aren't in Files or Google Drive too), install from FlareStore, then **Restore a Backup…** in the new copy.

[Sideloadly](https://sideloadly.io) on a Mac or PC still works: download the IPA (`pageturner.pages.dev/Pageturner.ipa` for the latest release, `/Pageturner-beta.ipa` for the nightly), plug the iPhone in, and sign it with your Apple ID. A free Apple ID's signature lasts 7 days.

To link BookMaster, tap the gear in the library → **Link BookMaster** (or the button on the BookMaster tab).

### Updates

**Settings → Updates** says whether a newer build is published, which channel it is from (stable or nightly — you pick which to follow; a newer build on the other is mentioned quietly) and what changed. **Install with FlareStore** opens Pageturner's source in FlareStore (or, where FlareStore doesn't take the link, copies the source's address); **Copy the Download Link** gives that build's own IPA, which FlareStore can sign from a URL; **Send the IPA to Your Computer** is for Sideloadly. A build you skip is not offered again. The app can't install the update itself (a sideloaded app can't replace itself); FlareStore installs it over the app, which keeps your library when it is signed with the same certificate.

It reads two small feeds, `pageturner.pages.dev/update.json` (stable) and `/update-nightly.json` (nightly), which redirect to `update.json` on the rolling `ios-stable` and `ios-latest` releases. Each lists the newest builds first — version, build, date, notes and that build's own IPA — written out of the IPA itself by `Tools/make-update-feed.py`.

FlareStore updates the app from one source added once (**App Repositories**) at `https://pageturner.pages.dev/flarestore.json`, which redirects to `altstore.json` on the rolling `ios-latest` release. It carries **both channels in one list** — every tagged release and every green build, newest first, each row's version saying which it is ("2.20.0.484 nightly", "2.20.0 stable" — the build number is part of the number, so FlareStore ranks a nightly above the release it follows), ten of each kept so neither crowds the other out, with the permissions the IPA declares beside them. `Tools/make-altstore-source.py` writes it out of the IPA, and every build rewrites it — the nightly in `Tools/publish-release.sh`, a release in `ios-release.yml` — so the one link always has the newest build and the latest release. [pageturner.pages.dev](https://pageturner.pages.dev/about.html) has the tap-to-add button, and FlareStore signs with a certificate, so a build signed there does not lapse after 7 days.

Before updating, **Settings → Updates → Back Up Everything First** saves the whole app — books, covers, reading log, goals and settings — to Files or iCloud Drive and says what went into it, and **Restore a Backup…** shows what an archive holds before it puts it back on any install. The book files are left out (they are the big part, and they stay in Files or Google Drive) unless **Settings → Backup → Include book files** is on; a book restored without its file can be given it again.

Every green build on `main` publishes the nightly; every release (the **iOS release** workflow, or a pushed `v*` tag) refreshes the stable one. Every build has a higher build number than the one before, which is what makes the app offer it as an update. A tag must equal `version` in `package.json` — `npm run version 2.8.0`, commit, tag `v2.8.0`, push both.

### Build

`Pageturner.xcodeproj` is in the repo — open it, or build it with `xcodebuild -scheme Pageturner`.
It uses Xcode 16's synchronized folders, so a Swift file added under `Pageturner/` joins the target
with no project file change. `project.yml` is the XcodeGen spec the same project is generated from
(CI regenerates it before every build; `brew install xcodegen && xcodegen` if you would rather
rebuild it from there):

```bash
xcodegen   # optional: regenerates Pageturner.xcodeproj from project.yml
```

On a Mac without signing set up, the CI workflow (`.github/workflows/ios.yml`) is the reference build.

### How BookMaster is reached

The app never holds BookMaster's bridge secret. Its calls go to a Pages Function at
`https://pageturner.pages.dev/api/bookmaster/*` (`functions/api/bookmaster/[path].js`),
which adds the secret and forwards to BookMaster. Linking opens BookMaster's own sign-in page
(`/link/pageturner`) in a sheet inside the app; when BookMaster sends the browser home to
`https://pageturner.pages.dev/?bm-link=<code>` the app catches that address before it loads, closes the
sheet and trades the code for a link — so the web site doesn't have to be deployed for it to work.

## What is at pageturner.pages.dev

Pageturner used to ship a web app too, a PWA in `docs/`. It is gone: Pageturner is an iPhone app and nothing
else. The old web app is in git history (the last commit that has it is `f251bbf`). What still deploys to
Cloudflare Pages, because the app or its installs depend on it:

- **The backend** — `functions/`: the BookMaster bridge (`/api/bookmaster/*`) and `/api/story`. See **The iOS app** above.
- **Stable addresses** — `docs/_redirects`: the IPAs (`/Pageturner.ipa`, `/Pageturner-beta.ipa`), the update feeds the
  app reads (`/update.json`, `/update-nightly.json`) and the one store source FlareStore adds (`/flarestore.json`, both
  channels in one list). They redirect to the rolling GitHub releases.
- **Two pages** — `docs/about.html` (the install page, also served at `/`) and `docs/privacy.html` (the privacy policy).
- **`docs/sw.js`** — a service worker that only retires the old web app in a browser that still has it installed:
  it clears that app's caches and unregisters itself. Delete it once nobody could still have the app installed.

## Development

```bash
npm install          # install dev dependencies
npm test             # unit tests (vitest): the functions and the release scripts
npm run lint         # ESLint
npm run verify       # lint + version check + tests (the JavaScript gates CI runs)
npm run icons:ios    # regenerate the iOS app icon
npm run version      # rewrite the version into every file that carries it
```

CI runs `npm run lint`, `npm run version:check` and `npm test`, plus the Linux Swift checks
(`Checks/bookmaster/run.sh data`). `npm run verify` runs the JavaScript gates in one command; the Swift checks
need a Swift 6 toolchain and are not part of it. Pushes to `main` deploy the Pages project once CI is green.

Dependabot proposes security updates only. Readium upgrades stay manual: the 3.x API has changed between
releases, and every call is checked against the toolkit source (see `Pageturner/AGENTS.md`).

### Releasing

`package.json` holds the version people see and a `build` number; everything else is generated from them by
`scripts/version.js`:

| Written to | What it sets |
| --- | --- |
| `project.yml` | `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` |
| `Pageturner.xcodeproj/project.pbxproj` | the same pair, for the project Run and Xcode open |
| `package-lock.json` | the root package's own version (nothing else in the lockfile) |

```bash
npm run version:bump     # build only — ships the same version to installed apps
node scripts/version.js 2.5.0   # new version, build bumped with it
npm run version:check    # CI fails if any of them drifted apart
```

Every build has a higher build number than the one before, which is what makes the app offer it as an update.
