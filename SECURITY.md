# Pageturner Security Notes

Pageturner is a local-first iPhone app. Books, covers, positions, highlights and
settings live in the app's container on the device; there is no account system and
no server that holds a library. (There used to be a web version too; it was removed,
and nothing here describes it.)

## What the app sends, and where

- **Metadata lookups** send a book's title, author or ISBN to Hardcover (asked
  first, with the build's token or the reader's own from the Keychain), BookMaster,
  Open Library, Apple Books or Google Books, and covers come from those hosts.
- **Neural read-aloud voices** download once from Hugging Face and stay on the
  device. Speech itself is made on the phone.
- **BookMaster** (optional): reading progress, sessions, ratings, quotes, shelf
  changes and chat go to BookMaster through the Cloudflare Pages Function
  `/api/bookmaster/*` (`functions/api/bookmaster/[path].js`), which holds
  `PAGETURNER_SECRET` so the app never does. The app's link to an account is a
  one-time code traded for a token kept in the Keychain.
- **The Story So Far / Who's This?** are written on the phone by Apple's model.
  What it refuses (or everything, where Apple Intelligence is off) is sent to
  `/api/story` (`functions/api/story.js`, Cloudflare Workers AI) when BookMaster is
  linked and Settings → Reading → "Summarize What Apple Won't" is on (the default).
  Only text the reader has already read is sent; the function stores none of it.
- **Google Drive** (optional): sign-in is Google's own; the token is kept in the
  Keychain, and only your own Drive is read from or written to. See
  `docs/privacy.html`.
- No analytics, advertising or third-party SDKs are embedded.

## The site

`pageturner.pages.dev` serves the two functions above, the install page and privacy
policy, and the stable redirects to the IPAs, the app's update feeds and the store
source FlareStore adds. Cloudflare Pages
sends `X-Content-Type-Options: nosniff`, `X-Frame-Options: DENY`,
`Referrer-Policy: no-referrer` and a `Permissions-Policy` denying
camera/microphone/geolocation (`docs/_headers`). The functions are deployed only
after CI is green on `main`.

## Untrusted content

Imported books are parsed by the Readium toolkit and the app's own importers;
nothing imported is executed. Archive import reads the central directory before
unpacking, and entry names are display strings only, never written out as paths.

## Reporting

Open an issue at https://github.com/PossiblyPengu/PageTurner/issues.
