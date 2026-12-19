# ReadiLeaf

An e-reader and audiobook player for iOS, linked to [BookMaster](https://bookmaster.pages.dev).
Everything runs on the device — books, covers, positions and the library live in the app.

## The iOS app

A native SwiftUI app (iOS 17+) built on the [Readium](https://readium.org) toolkit. The Xcode project is at the top of this repository.

- **Reading:** EPUB, PDF and CBZ comics, plus FB2/FBZ, RTF, plain text, Markdown and HTML (converted to EPUB on import — an FB2 keeps its chapters, notes, blurb and cover).
  Page themes — Paper, Sepia, Gray, Night and Black, or one you make yourself — with the chrome following the page; fonts, sizes, spacing and margins; **Night Light** (a switch, a warmth slider and a dimmer in the reader's settings, also on a long press of the settings button, and a schedule that lights it by the clock — the times you set, or following the sun from sunset to sunrise where you are) warms the page in a soft leaf-green tint and lowers it, under the controls and sheets, for reading in the dark;
  any book can keep a look of its own — theme, type, layout, read-aloud speed — apart from the rest, and go back to the shared look when you like;
  in-book search; a draggable position scrubber whose chapter dots can be tapped (and an arrow held moves a chapter at a time);
  a book that gives its print pages — a page-listed EPUB, a PDF — says **page 214 of 452** at the foot of the page, and a tap on
  it takes a number and turns there (Book Info's progress says it too); a number the book doesn't have says so rather than
  turning to the nearest page;
  footnotes and endnotes open in a sheet instead of throwing you to the end of the chapter,
  and any jump — contents, search hit, link, scrubber — leaves a **Back** chip; a **reading timer** from the reader's ⋯ menu (15, 30, 45 minutes or an hour), counted down in a chip over the page that a tap cancels, with the app's own **Time’s Up** notification when it runs out; a **Page turn** choice — page curl, slide, book flip or fade (a swipe follows your finger; Reduce Motion gets a fade); bookmarks, every one of them in a list from the library's ⋯ menu, each able to carry a **note and a colour** — hold the bookmark button over the page to name it and pick one of the five; highlights in five colours with notes (tap one to edit it),
  exported as Markdown — a book's own from the reader, and on the **Highlights** screen whatever is shown there (its search words and colour filter respected), with a heading for each book and its highlights newest first, shared as one file, or listed **grouped by book** — a **Group by Book** switch in the filter menu, each book under a heading of its title, author and count; Book Info's **Highlights** row opens that screen on that book alone; a highlight's note and colour are changed right there without opening its book — **Edit Note** (or **Add Note**) on a swipe or a hold, the passage and the five colour swatches above the field in a small sheet, the new colour showing at once and kept on Done; a highlight with words to copy is offered **Copy** on a swipe or a hold; select text → Look Up / Translate / Share like any iOS reader;
  a PDF can be given a **text version** (Book Info → Make a Text Version): its words laid out again to flow like a book's — running heads and page numbers dropped, lines joined into paragraphs, larger lines made chapters — with your fonts, themes and read-aloud
- **Listening:** multi-file audiobooks (M4B/M4A/MP3/FLAC/OGG/OPUS/WAV) with chapters (an m4b's embedded markers, or a file each), a chapter list,
  previous/next chapter, time left in the chapter, speed (one for every book, if you would rather), a sleep timer that
  remembers its last length and shows the time left on the mini player, and lock-screen controls. A **queue** — Play Next
  or Add to Queue on an audiobook, **Queue the Series** from a series' heading in the Library (its audiobooks not yet
  finished, in reading order), reorder or clear it from Up Next, and the next book starts by itself when the finished
  prompt is answered. **Bookmark This Moment…** in Now Playing's ⋯ menu marks the moment playing — its chapter and
  the time into it, with a note and a colour — in the same Bookmarks list, and a tap of it plays on from there.
  Read-aloud and an audiobook never talk over each other
- **Read aloud keeps going when you leave the book:** go to the library or another tab and the voice carries on, with a now-playing strip above the tab bar (the audiobook's place) — previous/play/next sentence, tap to open the book at the sentence being said, hold for the sleep timer or Stop. Your place and BookMaster progress follow the voice.
- **Read aloud, in your choice of voice:** Settings → Read Aloud (and the voice button on the read-aloud bar) — every voice installed on the iPhone by language with a sample button
  on each (Automatic picks the best Enhanced/Premium voice for the book's language; add them in Settings → Accessibility → Spoken Content), or **neural voices** —
  Piper's, 170 of them in 50 languages. A neural voice downloads once (20–140 MB, most about 63), is checked, and lives on the iPhone, so it works offline and with the
  screen locked; **Saved Voices** lists and deletes them. Speed 0.75–3× (0.5× too for neural voices), changeable while it speaks. **Highlight as it reads** — three switches, any mix: the
  **sentence**, the **line** (a soft band across the page at the line the voice is on) and the **word**. Device voices report each word; for a neural voice the word is worked out from
  how far the audio has played, and the next sentence is made while the current one is said so they follow without a gap. Voices are labelled Siri / Enhanced / Premium (iOS decides which of Siri's
  voices apps may use; whatever it offers is listed), and the neural ones cover the rest
- **Reading tab:** the book you are in — cover, how far along, time left at your pace (or the read-aloud voice's at its set speed, for a book you have been listening to) — one tap back to where you stopped, a **date you mean to finish it by** and what a day of it takes (Book Info → Finish By…, in pages or at your pace, and in listening time at an audiobook's speed), and the others you have begun.
  Reading Stats adds today and the week, the streak, the books behind them, a calendar of the last year whose days open for their sittings (a sitting swiped away is taken back out of the log, with Undo), and a year in books — the books and authors a year went into, its month read most, and the year before — shared as one picture (and **Share This Month…** in its ⋯ menu draws the month so far the same way). A daily, weekly or year's goal, set from the Reading tab's card or Settings, is counted against each.
- **Library:** All / Books / Audiobooks, a status filter, **shelves** (named collections, and a cover dragged onto one is filed there; a shelf can be **arranged by hand** — Arrange Shelf… from its menu, **Your Order** in the sort menu, kept between launches and read the same in every layout), an **Up next** shelf from BookMaster, search, sort, **series gathered by themselves** — a series of more than one volume under its own name with what is next, the books outside one after it under **Other books** (turned off and on by **Group by Series** in the sort menu), **three layouts** in the sort menu's **Layout** menu — a wall of covers, one book per line, or a **bookcase** of spines bound in each cover's colour on paper shelves, each wearing its book's small marks — headphones, a Drive cloud, an archive box, set aside — and a white bloom when finished, where a tapped spine pulls out to show the cover, title and Read; tapping a book — a cover, a row or a spine — opens its **Book Info** page, where Read opens the actual 3D standing book, which opens and fills the screen — a **select mode** for
  bulk shelves / find details / remove, covers (designed jackets when there's no art), book details with description, year and ISBN, a book's own reading history (its sittings, newest first, from this phone's log), metadata lookup
  (Hardcover first, then Open Library, Google Books and Apple Books for what it lacks — a hit already on the BookMaster shelf is pinned, never duplicated), mark as finished (with **Undo** on the note at the top, which puts the book back where it was) / start over, or **set a book aside** (stopped reading it, with its place kept: a closed-book badge on its cover, a Set Aside shelf in the strip, and **Pick It Up Again** to clear it — a book set aside is left out of the book you are reading until it is picked up again or read on); search (titles, passages in the books, and **highlights and notes** whose words match — a tap opens the book there); import from Files, a **zip of books**, **a link** (an EPUB, a PDF, a zip of books or an audiobook, with its progress on the library's bar and Cancel in Downloads; an `.opds` link opens the online catalogues), or "Open in ReadiLeaf";
  **Watch a Folder…** in Settings auto-imports whatever lands in a Files folder; **Google Drive** (Settings → Google Drive: one tap to sign in) browses My Drive and Shared with me and adds files or whole folders to the library *without downloading them* — each book shows a cloud badge and downloads on its own, in the background and resumably, when you tap Download (or tick **Download Too** in the browser to bring them down as they are added); a couple come down at a time in the order you asked, the rest wait their turn, and a bar at the top of the library shows each one's progress, with Cancel and Try Again — watches a Drive folder the same way, and backs the library up to a Drive folder of its own
- **Liquid Glass:** built for iOS 26 — a tab bar that shrinks as you scroll, a mini player docked above it, floating glass controls in the reader and the player.
  Earlier versions (iOS 17+) get plain materials.
- **BookMaster:** link once and your progress and finished sessions go to BookMaster as you read or listen (with a switch to pause that without unlinking); see the other reader, accept their suggestions, comment on a book, send a passage as a quote, and see your streaks, goals and badges (the BookMaster tab, below). When BookMaster has you further on
  than this phone, opening the book asks whether to jump there. Everything the other apps tell you — a suggestion, a chat message, news from Kindred or Quest Log — comes as a **banner** while ReadiLeaf is open and is kept in a **notification list** (the bell at the top of the BookMaster tab); with it closed, ReadiLeaf posts its own notification (with its own icon), and **Stay connected** (off by default) keeps it running quietly in the background so that happens within about a minute. Books are matched by ISBN / Open Library id as well as title.
  Pushes made offline are queued and replayed in order.
- **Notifications of its own:** each with a switch in Settings → Notifications — a **reminder to read** at an hour you pick (never on a day you have already read, or while a book is open), a **plan running out** (two mornings before a **Finish By** date you set on a book, with what a day holds), a **book that has come down** from Google Drive, a **download that stopped**, with why, and **Goal Reached** (“20 min today — goal met”) when a sitting takes the day to its daily goal — never over an open book, where the Reading tab’s confetti says it. Every one opens what it is about; a tap on a reminder or a plan goes to that book, a reminder with no book in progress to the library, and Goal Reached to the Reading tab. The reminder starts off; the rest start on. The page is in Settings whether or not BookMaster is linked.
- **BookMaster tab — all of BookMaster, native:** with BookMaster linked, every page of it is drawn by the app from one menu —
  **Today** (streak, the year so far, what's on the go with a Continue button for books on the phone, Up next, goals, badges),
  **Shelf** (filters, search and order; hold a book to move it, rate it, queue it on Up next or take it off), a page for every
  **book** (stars, status, sittings, quotes and the shared thread, with notes further on sealed until you ask),
  **Together** (the other reader, suggestions you accept or turn down right there, their shelf), **Progress** (level, figures,
  goals you set and remove, the last 30 days, badges, and this phone's own reading time), **Find a Book** (the catalogues, a
  barcode, the other reader's favourites), **Series**, **Wrapped** and **Profile** (your name, all your quotes, CSV/JSON export).
  Only the chat is still BookMaster's own page, because Quest Log's encrypted room lives inside it. Unlinked, the tab offers the link.
- **Siri, Shortcuts and Spotlight:** "Continue reading in ReadiLeaf", "Open *Dune* in ReadiLeaf"; every book is a Spotlight result (switch it off in Settings)
- **Home Screen quick actions:** press and hold the app icon — continue the book you're in, open one of the others you have going, or add books
- **Backup:** export the whole library to one zip and restore it here — also restores a backup made by the old web app (the format is in `docs/backup-format.md`)

Not in the app, on purpose: a Home Screen widget (it needs an app extension and an App Group, which free-Apple-ID sideloading doesn't reliably provision),
CarPlay (needs an Apple entitlement), push that arrives by itself (the app registers for a token on an install whose certificate carries the
entitlement — FlareStore's distribution plans do — but nothing sends to it yet: APNs needs a key for the certificate's team), MOBI/AZW3/CBR, and Kokoro's "HQ" voice (too large to keep resident).

### Install (sideload)

The app isn't on the App Store. **Every green build on `main` is a release**: GitHub's [latest release](https://github.com/PossiblyPengu/ReadiLeaf/releases/latest) is the newest, and each carries an unsigned `ReadiLeaf.ipa`. Its version is the project's major.minor and the build number — 2.20.495 — so it only rises.

Install it on the phone with [FlareStore](https://flarestore.app), which needs no computer: add ReadiLeaf's source once (**App Repositories** → `https://readileaf.pages.dev/flarestore.json`, or the **Add to FlareStore** button on [readileaf.pages.dev](https://readileaf.pages.dev/about.html)) and pick a build. FlareStore signs it with your certificate, so it doesn't lapse after 7 days.

Moving from Sideloadly: a copy signed another way is a different app to iOS, with an empty library. Back up first (**Settings → Updates → Back Up Everything First**, with **Settings → Backup → Include book files** on if the books aren't in Files or Google Drive too), install from FlareStore, then **Restore a Backup…** in the new copy.

[Sideloadly](https://sideloadly.io) on a Mac or PC still works: download the IPA (`readileaf.pages.dev/ReadiLeaf.ipa`, the latest release), plug the iPhone in, and sign it with your Apple ID. A free Apple ID's signature lasts 7 days.

To link BookMaster, tap the gear in the library → **Link BookMaster** (or the button on the BookMaster tab).

### Updates

**Settings → Updates** says whether a newer release is published and what changed. **Install with FlareStore** opens ReadiLeaf's source in FlareStore (or, where FlareStore doesn't take the link, copies the source's address); **Copy the Download Link** gives that build's own IPA, which FlareStore can sign from a URL; **Send the IPA to Your Computer** is for Sideloadly. A build you skip is not offered again. The app can't install the update itself (a sideloaded app can't replace itself); FlareStore installs it over the app, which keeps your library when it is signed with the same certificate.

It reads one small feed, `readileaf.pages.dev/update.json`, which redirects to `update.json` on the rolling `ios-latest` release. It lists the newest releases first — version, build, date, notes and that release's own IPA — written out of the IPA itself by `Tools/make-update-feed.py`. Only ReadiLeaf's own builds are listed: a build of one of the app's earlier names is another install and is left out, and every link points at this repository.

FlareStore updates the app from one source added once (**App Repositories**) at `https://readileaf.pages.dev/flarestore.json`, which redirects to `altstore.json` on the rolling `ios-latest` release. It lists **every release, newest first** (fifteen kept), each under its own version — the one FlareStore compares to choose the newest, and the one the installed app reports, so FlareStore can tell whether you have the latest — with the permissions the IPA declares beside them. Only ReadiLeaf's own builds and news are listed — a build of one of the app's earlier names is another install and is left out — and every link points at this repository and calls the app ReadiLeaf. Builds from before every build was a release are listed as 2.20.0.490 (they all said 2.20.0, and a nightly's "2.20.0 nightly 490" read to FlareStore as a pre-release, below October's 2.20.0). `Tools/make-altstore-source.py` writes it out of the IPA, and every release rewrites it in `Tools/publish-release.sh`, so the one link always has the newest. [readileaf.pages.dev](https://readileaf.pages.dev/about.html) has the tap-to-add button, and FlareStore signs with a certificate, so a build signed there does not lapse after 7 days.

Before updating, **Settings → Updates → Back Up Everything First** saves the whole app — books, covers, reading log, goals and settings — to Files or iCloud Drive and says what went into it, and **Restore a Backup…** shows what an archive holds before it puts it back on any install. The book files are left out (they are the big part, and they stay in Files or Google Drive) unless **Settings → Backup → Include book files** is on; a book restored without its file can be given it again.

Every green build on `main` is published as a release (`v2.20.495`, marked Latest) by `Tools/publish-release.sh`. The IPA is built once: main publishes the one its branch built (under that run's number) instead of building it again, unless main has already published a build numbered above that run — then it builds its own, so a release is never numbered below the one before. Each release's files are copied onto the rolling `ios-latest` release the stable addresses point at. Its version is set in CI (`ios-build.yml`): the major.minor in `package.json` and the run's number, which is also the build number — so every release is above the one before, which is what makes FlareStore and the app offer it. For a bigger change raise the minor (`npm run version 2.21.0`, commit); the patch number in `package.json` is not used. There are no tagged releases or channels any more (the last, 2.20.0, is from October).

### Build

`ReadiLeaf.xcodeproj` is in the repo — open it, or build it with `xcodebuild -scheme ReadiLeaf`.
It uses Xcode 16's synchronized folders, so a Swift file added under `ReadiLeaf/` joins the target
with no project file change. `project.yml` is the XcodeGen spec the same project is generated from
(CI regenerates it before every build; `brew install xcodegen && xcodegen` if you would rather
rebuild it from there):

```bash
xcodegen   # optional: regenerates ReadiLeaf.xcodeproj from project.yml
```

On a Mac without signing set up, the CI workflow (`.github/workflows/ios.yml`) is the reference build.

### How BookMaster is reached

The app never holds BookMaster's bridge secret. Its calls go to a Pages Function at
`https://readileaf.pages.dev/api/bookmaster/*` (`functions/api/bookmaster/[path].js`),
which adds the secret and forwards to BookMaster. Linking opens BookMaster's own sign-in page
(`/link/readileaf`) in a sheet inside the app; when BookMaster sends the browser home to
`https://readileaf.pages.dev/?bm-link=<code>` the app catches that address before it loads, closes the
sheet and trades the code for a link — so the web site doesn't have to be deployed for it to work.

## What is at readileaf.pages.dev

ReadiLeaf used to ship a web app too, a PWA in `docs/`. It is gone: ReadiLeaf is an iPhone app and nothing
else. The old web app is in git history (the last commit that has it is `f251bbf`). What still deploys to
Cloudflare Pages, because the app or its installs depend on it:

- **The backend** — `functions/`: the BookMaster bridge (`/api/bookmaster/*`) and `/api/story`. See **The iOS app** above.
- **Stable addresses** — `docs/_redirects`: the IPA (`/ReadiLeaf.ipa`), the update feed the app reads (`/update.json`)
  and the one store source FlareStore adds (`/flarestore.json`, every release). They redirect to the rolling
  `ios-latest` release.
- **Two pages** — `docs/about.html` (the install page, also served at `/`) and `docs/privacy.html` (the privacy policy).
- **`docs/sw.js`** — a service worker that only retires the old web app in a browser that still has it installed:
  it clears that app's caches and unregisters itself. Delete it once nobody could still have the app installed.

## Development

```bash
npm install          # install dev dependencies
npm test             # unit tests (vitest): the functions, the release scripts, the iOS workflows' path lists
npm run lint         # ESLint, and the main-actor constant guard (Tools/check-actor-constants.py)
npm run verify       # lint + version check + tests (the JavaScript gates CI runs)
npm run version      # rewrite the version into every file that carries it
```

CI runs `npm run lint`, `npm run version:check` and `npm test`, plus the Linux Swift checks
(`Checks/bookmaster/run.sh data`). `npm run verify` runs the JavaScript gates in one command; the Swift checks
need a Swift 6 toolchain and are not part of it. Pushes to `main` deploy the Pages project once CI is green.

Dependabot proposes security updates only. Readium upgrades stay manual: the 3.x API has changed between
releases, and every call is checked against the toolkit source (see `ReadiLeaf/AGENTS.md`).

### Releasing

`package.json` holds the version people see and a `build` number; everything else is generated from them by
`scripts/version.js`:

| Written to | What it sets |
| --- | --- |
| `project.yml` | `MARKETING_VERSION` / `CURRENT_PROJECT_VERSION` |
| `ReadiLeaf.xcodeproj/project.pbxproj` | the same pair, for the project Run and Xcode open |
| `package-lock.json` | the root package's own version (nothing else in the lockfile) |

```bash
npm run version:bump     # build only — ships the same version to installed apps
node scripts/version.js 2.5.0   # new version, build bumped with it
npm run version:check    # CI fails if any of them drifted apart
```

In CI the version's patch number is replaced by the build's run number (2.20.495), and so is the build number:
every release is above the one before, which is what makes the app and FlareStore offer it as an update.
