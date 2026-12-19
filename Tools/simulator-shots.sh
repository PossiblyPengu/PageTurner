#!/bin/bash
# Run the Debug build in the iOS Simulator and photograph every screen.
#   simulator-shots.sh <udid> <path to ReadiLeaf.app> <output dir>
# Each screen is a launch of the app with -PTDebugScreen (see Debug/DebugScenario.swift,
# compiled in Debug builds only). Also the first time the app is executed anywhere, so
# it reports whether it stayed alive and collects crash reports and the app's log.
set -u
UDID=$1; APP=$2; OUT=$3
# which half of the run this is: "screens" (every screen, the page turns, large text), "voices" (the neural voice
# download, read-aloud on the page and its probes — the slow part), or "all" (the default)
SET=${4:-all}
BUNDLE=io.github.possiblypengu.readileaf
mkdir -p "$OUT/logs"
FAILED=0

xcrun simctl boot "$UDID" 2>/dev/null || true
xcrun simctl bootstatus "$UDID" -b >/dev/null 2>&1
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 --cellularBars 4 --wifiBars 3 2>/dev/null || true
xcrun simctl ui "$UDID" appearance light 2>/dev/null || true
xcrun simctl install "$UDID" "$APP" || { echo "::error::install failed"; exit 1; }

# The app's own log lines come from its console, not the simulator's log: on the iOS 27 runtime `log show` finds the
# app's lines but decodes none of them (each is "<compose failure [shared UUID]>"), so the markers the checks look for
# (PTNarrated, PTInFront, …) never matched. Every launch is attached with --console-pty, and the app is told to print
# its log there too (NSLog by CFLOG_FORCE_STDERR, os_log by OS_ACTIVITY_DT_MODE, as in Xcode's console). One file for
# the run: `mark` before something, `since`/`applog` after it read only what came in between.
export SIMCTL_CHILD_CFLOG_FORCE_STDERR=1 SIMCTL_CHILD_OS_ACTIVITY_DT_MODE=YES
CONSOLE="$OUT/console.log"
: > "$CONSOLE"
mark() { wc -c < "$CONSOLE" | tr -d ' '; }
# Read as bytes (LC_ALL=C): two of the app's threads writing at once can cut a character in half, and macOS `tr` in a
# UTF-8 locale stops at the first byte that isn't text ("Illegal byte sequence") — every line after it was lost, so
# once a check missed a PTInFront the app had written 6 s after the cut.
since() { tail -c +"$(( $1 + 1 ))" "$CONSOLE" 2>/dev/null | LC_ALL=C tr -d '\r'; }
# applog <mark> <extended regex>: the app's lines since the mark that match
applog() { since "$1" | LC_ALL=C grep -aE -- "$2" || true; }
# await_count <mark> <regex> <n> <seconds>: wait up to that long for n of the app's lines since the mark to match. One
# small Perl reads only what is new, every quarter second (Dec 2026: re-reading all since the mark with tail|tr|grep each
# second cost 0.7 s a look on the runner, so a 20 s wait ran to 38). The patterns are plain words and (a|b).
await_count() {
  perl -MTime::HiRes=time,sleep -e '
    my ($file, $pos, $re, $want, $secs) = @ARGV;
    my $end = time + $secs; my ($rest, $got) = ("", 0);
    open my $fh, "<:raw", $file or exit 1;
    while (1) {
      seek $fh, $pos, 0; my $n = read($fh, my $chunk, 1 << 24) // 0; $pos += $n;
      my @lines = split /\n/, $rest . $chunk, -1; $rest = pop @lines;
      for (@lines) { $got++ if /$re/ }
      exit 0 if $got >= $want;
      if (time >= $end) { $got++ if $rest =~ /$re/; exit($got >= $want ? 0 : 1) }
      sleep 0.25;
    }' "$CONSOLE" "$1" "$2" "$3" "$4"
}
# await_log <mark> <regex> <seconds>: wait up to that long more for such a line — a slow runner can take longer than a
# shot's wait to get there (once on CI, with every shot slow, two checks failed that pass on a normal run)
await_log() { await_count "$1" "$2" 1 "$3"; }
# now: seconds, to a hundredth (the runner's /bin/bash is 3.2, without EPOCHREALTIME)
now() { perl -MTime::HiRes=time -e 'printf "%.2f", time'; }
took() { perl -e 'printf "%.1fs", $ARGV[1] - $ARGV[0]' "$1" "$2"; }
# photo <file>: the simulator's screenshot, given 20 s and then one more try (Dec 2026: one took 138 s on CI)
photo() {
  local try
  for try in 1 2; do
    perl -e 'alarm shift; exec @ARGV or exit 127' 20 xcrun simctl io "$UDID" screenshot "$1" >/dev/null 2>&1 && return 0
  done
  return 1
}
# launch [args…]: start the app with its console going to the file (simctl stays behind holding it until the app ends)
launch() { xcrun simctl launch --console-pty "$UDID" "$BUNDLE" "$@" >> "$CONSOLE" 2>&1 & LAUNCHED=$!; }
LAUNCHED=

alive() {
  # simctl holding the launch's console is still there: the app is (a quick look; the simulator is asked only when not)
  [[ -n "$LAUNCHED" ]] && kill -0 "$LAUNCHED" 2>/dev/null && return 0
  # launchctl lists the app as "<pid> <status> UIKitApplication:<bundle>[…]" while it runs
  local pid
  pid=$(xcrun simctl spawn "$UDID" launchctl list 2>/dev/null | grep "UIKitApplication:$BUNDLE" | awk '{print $1}' | head -1)
  [[ "$pid" =~ ^[0-9]+$ ]]
}

# Before any check leans on them: a debug launch's first line (PTDebugRun) must come through. Without it every check
# that reads the app's log would fail on its own, half an hour later and for the wrong reason, so the run stops here.
# The first launch on a freshly booted simulator can sit silent past the wait (once on CI, with nothing at all in the
# console), so a silent first launch is ended and the app launched once more, with longer to answer, before failing.
for wait in 30 90; do
  launch -PTDebugEmpty 1
  for _ in $(seq 1 "$wait"); do [[ -n "$(applog 0 PTDebugRun)" ]] && break; sleep 1; done
  [[ -n "$(applog 0 PTDebugRun)" || $wait == 90 ]] && break
  echo "::warning::no log line from the app within ${wait}s of its first launch; launching it again"
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  sleep 2
done
if [[ -z "$(applog 0 PTDebugRun)" ]]; then
  echo "::error::the app's console carried none of its log lines, so the checks that read them cannot work"
  head -c 4000 "$CONSOLE"
  exit 1
fi
echo "ok     the app's log lines come through its console"
xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true

# ready <seconds>: the shot's wait. With UNTIL (an extended regex) set, it ends SETTLE seconds (default 2) after the
# app logs such a line, the seconds being only the most it waits: a step that says when it is done is photographed then,
# not at a guess made for the slowest run (Dec 2026: the neural probe said ok after 8 s and was waited on for 120)
ready() {
  if [[ -z "${UNTIL:-}" ]]; then sleep "$1"
  elif await_log "$SHOT_MARK" "$UNTIL" "$1"; then sleep "${SETTLE:-2}"
  fi
}

# shot <name> <seconds to wait> [launch args…] — SHOT_MARK is where its lines start in the console. Its "ok" line
# gives the time each part took (stopping the last launch, the wait, the photograph), for finding what is slow.
shot() {
  local name=$1 wait=$2 t0 t1 t2 t3 t4; shift 2
  t0=$(now)
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  SHOT_MARK=$(mark)
  t1=$(now)
  launch "$@"
  ready "$wait"
  t2=$(now)
  if alive; then
    t3=$(now)
    photo "$OUT/$name.png" || echo "::warning::no screenshot for $name"
    t4=$(now)
    echo "ok     $name  (stop $(took "$t0" "$t1") · wait $(took "$t1" "$t2") · alive $(took "$t2" "$t3") · photo $(took "$t3" "$t4"))"
  else
    echo "::error::the app is not running after launching $name"
    FAILED=1
    photo "$OUT/$name-DEAD.png" || true
  fi
  since "$SHOT_MARK" | tail -n 150 > "$OUT/logs/$name.txt" || true
}

# probe <name> <seconds to wait> [launch args…]: an experiment — logs are kept, but the app dying
# (or finding nothing) is reported, never failed on
probe() {
  local name=$1 wait=$2; shift 2
  xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  SHOT_MARK=$(mark)
  launch "$@"
  ready "$wait"
  alive && echo "ok     $name (still running)" || echo "::warning::the app is not running after the $name probe"
  since "$SHOT_MARK" | tail -n 400 > "$OUT/logs/$name.txt" || true
}

if [[ $SET != voices ]]; then
# first launch: an empty library (ordinary local Debug launches seed one for testing)
shot 01-empty 6 -PTDebugEmpty 1

# seeded library (the first launch with -PTDebugSeed fills it; later launches reuse it)
shot 02-library 26 -PTDebugSeed 1 -PTDebugScreen library
shot 03-detail 6 -PTDebugScreen detail
# books waiting in Google Drive: the page of one not started, and of one part way down (the library, 02, shows both badges)
shot 03a-detail-cloud 6 -PTDebugScreen clouddetail
shot 03b-detail-downloading 6 -PTDebugScreen clouddetail -PTDebugCloudState downloading
shot 04-edit 6 -PTDebugScreen edit
# the library's + → From a Link: the sheet with a book's address already in the field
shot 04a-link 12 -PTDebugScreen link
# the metadata/cover lookup over a fixed answer set: shelf pin, contributors, a multi-edition card
shot 45-lookup 16 -PTDebugSeed 1 -PTDebugScreen lookup
shot 05-shelves 6 -PTDebugScreen shelves
shot 06-stats 6 -PTDebugScreen stats
shot 07-together 6 -PTDebugScreen together
shot 72-reading-now 8 -PTDebugScreen reading
shot 70-bookmaster 8 -PTDebugSeed 1 -PTDebugLinked 1 -PTDebugScreen together
shot 71-bookmaster-shelf 10 -PTDebugSeed 1 -PTDebugLinked 1 -PTDebugScreen shelf
shot 73-bookmaster-progress 10 -PTDebugSeed 1 -PTDebugLinked 1 -PTDebugScreen stats
# the rest of the BookMaster tab, every page drawn natively from the made-up account's fixtures
shot 73a-bookmaster-today 10 -PTDebugSeed 1 -PTDebugLinked 1 -PTDebugScreen today
shot 73b-bookmaster-book 10 -PTDebugSeed 1 -PTDebugLinked 1 -PTDebugScreen bmbook
shot 73c-bookmaster-find 10 -PTDebugSeed 1 -PTDebugLinked 1 -PTDebugScreen find
shot 73d-bookmaster-series 10 -PTDebugSeed 1 -PTDebugLinked 1 -PTDebugScreen seriesdetail
shot 73e-bookmaster-wrapped 10 -PTDebugSeed 1 -PTDebugLinked 1 -PTDebugScreen wrapped
shot 73f-bookmaster-profile 10 -PTDebugSeed 1 -PTDebugLinked 1 -PTDebugScreen profile
shot 73g-bookmaster-badges 10 -PTDebugSeed 1 -PTDebugLinked 1 -PTDebugScreen badges
shot 08-search 6 -PTDebugScreen search
shot 08a-library-author 8 -PTDebugScreen author
shot 08b-library-added 4 -PTDebugScreen added
shot 09-settings 6 -PTDebugScreen settings
# the settings list as a linked reader sees it (the BookMaster suite rows), and the pages behind it
shot 09a-settings-linked 8 -PTDebugSeed 1 -PTDebugLinked 1 -PTDebugScreen settings
shot 09k-settings-drive 10 -PTDebugSeed 1 -PTDebugScreen settings -PTDebugSettingsPush drive
shot 09b-settings-bookmaster 10 -PTDebugSeed 1 -PTDebugLinked 1 -PTDebugScreen settings -PTDebugSettingsPush bookmaster
shot 09c-settings-notifications 10 -PTDebugSeed 1 -PTDebugLinked 1 -PTDebugScreen settings -PTDebugSettingsPush notifications
shot 09d-settings-chat 10 -PTDebugSeed 1 -PTDebugLinked 1 -PTDebugScreen settings -PTDebugSettingsPush chat
shot 09e-settings-reading 10 -PTDebugScreen settings -PTDebugSettingsPush reading
shot 09f-settings-library 10 -PTDebugScreen settings -PTDebugSettingsPush library
shot 09g-settings-backup 10 -PTDebugScreen settings -PTDebugSettingsPush backup
shot 09h-settings-goals 10 -PTDebugScreen settings -PTDebugSettingsPush goals
shot 10-player 8 -PTDebugScreen player
shot 10b-player-chapters 12 -PTDebugScreen player -PTDebugPlayerSheet chapters
shot 11-reader 14 -PTDebugScreen reader -PTDebugKeepChrome 1
shot 12-reader-contents 14 -PTDebugScreen reader -PTDebugKeepChrome 1 -PTDebugReaderSheet contents
shot 13-reader-settings 14 -PTDebugScreen reader -PTDebugKeepChrome 1 -PTDebugReaderSheet settings
shot 14-reader-search 14 -PTDebugScreen reader -PTDebugKeepChrome 1 -PTDebugReaderSheet search
# no flag: the controls step aside on their own a few seconds after the book opens
shot 80-page-flip 20 -PTDebugScreen reader -PTDebugTurn flip
shot 81-page-curl 20 -PTDebugScreen reader -PTDebugTurn curl
shot 82-page-curl-corner 20 -PTDebugScreen reader -PTDebugTurn curl -PTDebugCorner YES
# the turn back: the page peels away over the one before it. The log says whether the navigator had painted the
# page beneath before the leaf lifted (the sample book repeats its paragraphs, so two pages can look alike: a
# "not painted" here is a timeout, not a failure)
shot 83-page-curl-back 20 -PTDebugScreen reader -PTDebugTurn curl -PTDebugTurnBack YES
applog "$SHOT_MARK" PTCurlReveal > "$OUT/curl-reveal.txt"
cat "$OUT/curl-reveal.txt"
shot 15-reader-autohide 14 -PTDebugScreen reader
# Read tapped on a book's page: half way through the 3D book opening from it (held there), and the reader it ends in
shot 93-book-opening 8 -PTDebugScreen opening -PTDebugOpeningAt 0.45
shot 94-book-opened 16 -PTDebugScreen opening
shot 16-reader-jump 18 -PTDebugScreen reader -PTDebugKeepChrome 1 -PTDebugReaderSheet jump
shot 17-reader-footnote 14 -PTDebugScreen reader -PTDebugKeepChrome 1 -PTDebugReaderSheet footnote
shot 18-reader-highlight 14 -PTDebugScreen reader -PTDebugKeepChrome 1 -PTDebugReaderSheet highlight
# The Story So Far with a made-up recap (the run has no Apple Intelligence), and while it is read aloud: the second
# chapter's row lit, the button a Stop (no sound: only the state is posed)
shot 89-story-so-far 14 -PTDebugScreen reader -PTDebugKeepChrome 1 -PTDebugReaderSheet story
shot 90-story-listening 14 -PTDebugScreen reader -PTDebugKeepChrome 1 -PTDebugReaderSheet storylisten
# Who's This? with a made-up answer, idle and read aloud
shot 91-who-this 14 -PTDebugScreen reader -PTDebugKeepChrome 1 -PTDebugReaderSheet who
shot 92-who-listening 14 -PTDebugScreen reader -PTDebugKeepChrome 1 -PTDebugReaderSheet wholisten
shot 19-resume-prompt 8 -PTDebugScreen resume
shot 19b-library-select 10 -PTDebugScreen library -PTDebugLibraryMode select
# the same bar scrolled to its trailing edge: nothing is more that way, so no fade and no chevron
shot 19c-library-select-end 12 -PTDebugScreen library -PTDebugLibraryMode select-end
# BookMaster's sign-in sheet: the real site, and then the redirect home intercepted — a data: page
# sends the web view to the return address with a made-up code, so the app should close the sheet,
# try to spend the code and report that BookMaster refused it
shot 50-link-sheet 20 -PTDebugScreen link
shot 51-link-intercept 18 -PTDebugScreen link -PTDebugLinkStart "data:text/html,%3Cscript%3Elocation.replace('https://readileaf.pages.dev/?bm-link=0123456789abcdef0123456789abcdef')%3C/script%3E"
# read-aloud voices: the voice list pushed from Settings → Read Aloud, and the reader's voice sheet
shot 52-voices 12 -PTDebugScreen settings -PTDebugSettingsPush voices
shot 53-reader-voices 16 -PTDebugScreen reader -PTDebugKeepChrome 1 -PTDebugReaderSheet voices
# the other two readers: a PDF (and Readium's own search through it) and a CBZ comic
shot 40-pdf 14 -PTDebugScreen pdf -PTDebugKeepChrome 1
shot 41-pdf-search 20 -PTDebugScreen pdf -PTDebugKeepChrome 1 -PTDebugReaderSheet pdfsearch
shot 42-cbz 14 -PTDebugScreen cbz -PTDebugKeepChrome 1

# dark
xcrun simctl ui "$UDID" appearance dark 2>/dev/null || true
shot 20-dark-library 8 -PTDebugScreen library
shot 21-dark-stats 6 -PTDebugScreen stats
shot 22-dark-player 8 -PTDebugScreen player
shot 23-dark-reader 14 -PTDebugScreen reader -PTDebugKeepChrome 1
shot 24-dark-settings 6 -PTDebugScreen settings
shot 25-dark-voices 12 -PTDebugScreen settings -PTDebugSettingsPush voices
xcrun simctl ui "$UDID" appearance light 2>/dev/null || true

# large text
xcrun simctl ui "$UDID" content_size accessibility-extra-large 2>/dev/null || true
shot 30-large-library 8 -PTDebugScreen library
shot 31-large-stats 6 -PTDebugScreen stats
shot 32-large-settings 6 -PTDebugScreen settings
shot 33-large-player 8 -PTDebugScreen player
shot 34-large-voices 12 -PTDebugScreen settings -PTDebugSettingsPush voices
xcrun simctl ui "$UDID" content_size large 2>/dev/null || true

# the "you finished it" sheet — last, since both finish a book of the sample library. Read to the end of Moby-Dick and
# turn past its last page; then Mark as Finished on another book. Each must bring the sheet up (Debug builds log
# PTFinishedAsked when it is put up).
finished_check() {
  local name=$1 what=$2
  await_log "$SHOT_MARK" PTFinishedAsked 30 || true
  applog "$SHOT_MARK" PTFinished > "$OUT/$name.txt"
  if grep -q "PTFinishedAsked" "$OUT/$name.txt"; then echo "ok     $name: $what brought up the finish sheet"
  else echo "::error::$what did not bring up the finish sheet"; FAILED=1; fi
}
UNTIL=PTFinishedAsked shot 85-finished-reading 30 -PTDebugScreen reader -PTDebugReaderSheet finishbook
finished_check 85-finished-reading "reading to the end"
UNTIL=PTFinishedAsked shot 86-finished-marked 12 -PTDebugScreen finished
finished_check 86-finished-marked "Mark as Finished"
# a book whose file was deleted in the Files app: tapping it shows its page with Find the File… and Remove (last too:
# it deletes the file of a sample book)
shot 87-missing-file 10 -PTDebugScreen missing
# removing a book offers Undo at the top for a few seconds
shot 88-removed-undo 4 -PTDebugScreen undo

fi

if [[ $SET != screens ]]; then
# the voices half starts from a seeded library of its own
[[ $SET == voices ]] && shot 54-seed 26 -PTDebugSeed 1 -PTDebugScreen library
# neural voices: download one inside the simulator, make a sentence with it on sherpa-onnx (Piper on
# ONNX Runtime) and check there was speech — then the Neural tab, with that voice saved
UNTIL="PTNeuralProbe (ok|failed)" shot 55-neural-probe 120 -PTDebugNeuralProbe en_US-lessac-low
applog "$SHOT_MARK" PTNeuralProbe > "$OUT/neural-probe.txt"
cat "$OUT/neural-probe.txt"
grep -q "PTNeuralProbe ok" "$OUT/neural-probe.txt" || { echo "::error::the neural voice probe did not report ok"; FAILED=1; }
shot 56-neural-list 12 -PTDebugScreen settings -PTDebugSettingsPush voices -PTDebugVoiceSource neural

# read-aloud on the page: what each highlight option looks like while the voice speaks — with the
# voice iOS ships with, and with the neural voice that was just downloaded (its word positions are
# worked out from the sound). The log lists the words the voice reported.
RA="-PTDebugScreen reader -PTDebugReaderSheet readaloud -PTDebugKeepChrome 1"
# each is photographed three seconds after the voice reports its first word: speaking, the marks on the page.
# SPEAKS is the most a launch is given for that word. On the runner the page alone takes about 20 s to show and the
# first word comes 16-36 s after launch (Dec 2026: with 20 s, 61-63, 66, 67, 68 and 69 photographed the loading
# spinner); the wait ends at the word, so the limit costs nothing when the app is quicker.
SPEAKS=45
UNTIL="PTReadAloud word" SETTLE=3
shot 60-readaloud-all $SPEAKS $RA -PTDebugHighlights sentence,line,word
applog "$SHOT_MARK" PTReadAloud > "$OUT/readaloud-device.txt"
shot 61-readaloud-word $SPEAKS $RA -PTDebugHighlights word
shot 62-readaloud-line $SPEAKS $RA -PTDebugHighlights line
shot 63-readaloud-sentence $SPEAKS $RA -PTDebugHighlights sentence
shot 64-readaloud-neural $SPEAKS $RA -PTDebugVoice neural -PTDebugHighlights sentence,line,word
applog "$SHOT_MARK" PTReadAloud > "$OUT/readaloud-neural.txt"
shot 65-readaloud-neural-word $SPEAKS $RA -PTDebugVoice neural -PTDebugHighlights word
shot 66-readaloud-autohide $SPEAKS -PTDebugScreen reader -PTDebugReaderSheet readaloud -PTDebugHighlights sentence,line,word
# the scrolling layout's follow: the spoken line should sit mid-screen, not at the chapter's end
shot 67-readaloud-scroll $SPEAKS $RA -PTDebugReaderScroll 1 -PTDebugHighlights sentence,line,word
unset UNTIL SETTLE

# read-aloud with the reader left: the voice must go on (the model logs each sentence begun while away) and the
# now-playing strip is up over the library
# PTNarrated comes with every spoken sentence, in the reader too: the 7 s after the first cover the 6 the launch
# waits before leaving the reader, so the photograph is the library either way
UNTIL=PTNarrated SETTLE=7 shot 68-readaloud-strip $SPEAKS -PTDebugScreen reader -PTDebugReaderSheet readaloudaway -PTDebugHighlights sentence
await_log "$SHOT_MARK" PTNarrated 30 || true
applog "$SHOT_MARK" PTNarrated > "$OUT/readaloud-away.txt"
grep -q "PTNarrated" "$OUT/readaloud-away.txt" || { echo "::error::read-aloud did not go on after the reader was left"; FAILED=1; }

# read-aloud sent to the background and brought back (the double play: a voice going on behind the lock that the
# reader, in front again, didn't know was its own). Back in front the reader must know what the app's voice is
# doing, and nothing may start a second voice. The voice going on while away is reported, not failed on: a
# simulator with no sound hardware may suspend an app whose voice makes no sound.
UNTIL="PTReadAloud word" shot 69-readaloud-return-before $SPEAKS -PTDebugScreen reader -PTDebugReaderSheet readaloud -PTDebugHighlights sentence
apppid() { xcrun simctl spawn "$UDID" launchctl list 2>/dev/null | grep "UIKitApplication:$BUNDLE" | awk '{print $1}' | head -1; }
BEFORE=$(apppid)
STARTED=$(mark)
xcrun simctl launch "$UDID" com.apple.Preferences >/dev/null 2>&1 || true
sleep 15
xcrun simctl launch "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
sleep 8
AFTER=$(apppid)
photo "$OUT/69-readaloud-return.png" || true
# the app brought back by a plain launch is the same process, still writing to the console of 69-before
applog "$STARTED" "PTNarrated|PTInFront|PTSecondVoice" > "$OUT/readaloud-return.txt"
if [[ -z "$AFTER" ]]; then
  echo "::error::the app is not running after coming back to read-aloud"; FAILED=1
elif [[ "$AFTER" != "$BEFORE" ]]; then
  echo "::warning::coming back relaunched the app (pid $BEFORE → $AFTER): the return could not be checked"
else
  grep -q "PTNarrated" "$OUT/readaloud-return.txt" && echo "ok     69 the voice went on in the background" \
    || echo "::warning::read-aloud said nothing in the background (the simulator may have suspended it)"
  if ! grep -q "PTInFront" "$OUT/readaloud-return.txt"; then
    echo "::error::back in front, the reader never said it was in front"; FAILED=1
  elif grep "PTInFront" "$OUT/readaloud-return.txt" | grep "app=speaking" | grep -vq "mine=speaking"; then
    echo "::error::back in front, the app's voice was speaking and the reader didn't know it"; FAILED=1
  else
    echo "ok     69 back in front, the reader knows its voice: $(grep -o 'PTInFront.*' "$OUT/readaloud-return.txt" | tail -1)"
  fi
  if grep -q "PTSecondVoice" "$OUT/readaloud-return.txt"; then echo "::error::coming back started a second voice"; FAILED=1; fi
fi

# read aloud in the neural voice, the app sent behind another one and a book file handed to it on the way back, as
# "Open in ReadiLeaf" from Files does (-PTDebugOpenInOnReturn): the reader in front must still know its voice (its
# own, and speaking) and the marks must go on. 96 again with the background keep-alive's silent loop playing behind
# the other app, as on a phone linked to BookMaster.
openin() {
  local name=$1; shift
  UNTIL="PTReadAloud word" shot "$name-before" $SPEAKS -PTDebugScreen reader -PTDebugReaderSheet readaloud -PTDebugVoice neural \
    -PTDebugHighlights sentence,word -PTDebugOpenInOnReturn 1 "$@"
  local started; started=$(mark)
  xcrun simctl launch "$UDID" com.apple.Preferences >/dev/null 2>&1 || true
  sleep 10
  if [[ -n "${KILL_PAGES:-}" ]]; then
    # what iOS does to a background app's web pages when another app needs the memory: their processes are ended
    # (the simulator's are the Mac's own processes). Readium makes the pages again; the voice's marks must follow.
    local pages; pages=$(pgrep -f 'com.apple.WebKit.WebContent' | wc -l | tr -d ' ')
    pkill -9 -f 'com.apple.WebKit.WebContent' || true
    echo "       ended $pages web page processes behind the app"
    sleep 3
  fi
  xcrun simctl launch "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
  # back in front: until the app's three looks at the voice (five seconds apart) and its own look ten seconds on are
  # in — at most 22 s, as before — then a second for the log lines it adds after them
  local back=$SECONDS
  await_count "$started" "PTVoiceCheck" 3 22 && await_log "$started" "10 s back in front" $(( 22 - (SECONDS - back) )) && sleep 1
  photo "$OUT/$name.png" || true
  applog "$started" "PTOpenIn|PTVoiceCheck|PTInFront|PTReaderMade|PTSecondVoice|PTReadAloud word|PTNarrated|PTAppLog" > "$OUT/$name.txt"
  grep -E "PTOpenIn|PTVoiceCheck|PTInFront|PTReaderMade|PTSecondVoice" "$OUT/$name.txt" | sed 's/^.*\(PT[A-Za-z]*\)/\1/' || true
  if ! grep -q "PTOpenIn" "$OUT/$name.txt"; then
    echo "::warning::$name: the file was never handed in (the app may not have gone behind)"
    return
  fi
  local words; words=$(sed -n '/PTOpenIn/,$p' "$OUT/$name.txt" | grep -c "PTReadAloud word" || true)
  local first; first=$(grep -o 'PTVoiceCheck.*' "$OUT/$name.txt" | head -1)
  local last; last=$(grep -o 'PTVoiceCheck.*' "$OUT/$name.txt" | tail -1)
  # marks sent to the page by the reader in front, at the first check and at the last (ten seconds on)
  local m1 m2
  m1=$(sed -n 's/.* marks=\([0-9][0-9]*\).*/\1/p' <<<"$first"); m2=$(sed -n 's/.* marks=\([0-9][0-9]*\).*/\1/p' <<<"$last")
  if sed -n '/PTOpenIn/,$p' "$OUT/$name.txt" | grep -q "PTReaderMade"; then
    echo "::error::$name: a second reader was made for the book being read aloud"; FAILED=1
  elif [[ "$last" == *"app=speaking"* && "$last" != *"mine=speaking"* ]]; then
    echo "::error::$name: after the file came in, the voice went on and the reader didn't know it ($last)"; FAILED=1
  elif [[ "$words" -eq 0 && "$last" == *"app=speaking"* ]]; then
    echo "::error::$name: after the file came in, the voice went on and its marks stopped"; FAILED=1
  elif [[ "$last" == *"app=speaking"* && "$last" == *"covered=yes"* ]]; then
    echo "::error::$name: after the file came in, a photograph of the page was left over it ($last)"; FAILED=1
  elif [[ "$last" == *"app=speaking"* && "$last" == *"onScreen=false"* ]]; then
    echo "::error::$name: after the file came in, the reader in front was left hidden from its voice ($last)"; FAILED=1
  elif [[ "$last" == *"app=speaking"* && -n "$m1" && -n "$m2" && "$m2" -le "$m1" ]]; then
    echo "::error::$name: after the file came in, the page stopped being marked (marks $m1 → $m2: $last)"; FAILED=1
  else
    echo "ok     $name the reader knows its voice after the file came in ($last; $words words marked)"
  fi
  if grep -q "PTSecondVoice" "$OUT/$name.txt"; then echo "::error::$name: a second voice was started"; FAILED=1; fi
  # the app's own look ten seconds after coming back (`ReadAloud.checkUpSoon`): anything after a dash is a mismatch it found
  local checkup; checkup=$(grep -o '10 s back in front.*' "$OUT/$name.txt" | tail -1)
  if [[ -z "$checkup" ]]; then
    echo "::warning::$name: the app took no look ten seconds after coming back"
  elif [[ "$checkup" == *" — "* ]]; then
    echo "::error::$name: $checkup"; FAILED=1
  else
    echo "       $checkup"
  fi
}
openin 95-readaloud-openin
openin 96-readaloud-openin-keepalive -PTDebugKeepAlive 1
# as a real "Open in" comes: an EPUB, handed over before the app is active again, with BookMaster linked (its cover
# look and shelf sync run on the new book); and the book being read handed in again (the "Already in Your Library" alert)
openin 97-readaloud-openin-epub -PTDebugOpenInKind epub -PTDebugOpenInAt inactive -PTDebugLinked 1
openin 98-readaloud-openin-same -PTDebugOpenInKind same -PTDebugOpenInAt inactive
# the book's pages taken back behind the app (as iOS does when the other app needs memory) while it read on
KILL_PAGES=1 openin 99-readaloud-openin-pages-ended -PTDebugOpenInKind epub -PTDebugOpenInAt inactive

fi

# crash reports from the host (the simulator writes them there)
mkdir -p "$OUT/crashes"
find ~/Library/Logs/DiagnosticReports -name 'ReadiLeaf*' -newer "$APP" -exec cp {} "$OUT/crashes/" \; 2>/dev/null || true
if ls "$OUT/crashes"/* >/dev/null 2>&1; then echo "::error::crash reports found"; FAILED=1; fi

if [[ $SET != screens ]]; then
# experiments that can take the app down in a simulator with no sound hardware: their crash
# reports are kept apart and never fail the run
mkdir -p "$OUT/probe-crashes"
MARK=$(mktemp)
# what AVSpeechSynthesizer does at each speaking rate (the scale in SpeechRateMap), and playing a
# neural voice through AVAudioEngine
UNTIL="PTSpeechProbe done" probe 58-speech-probe 100 -PTDebugSpeechProbe 1
applog "$SHOT_MARK" PTSpeechProbe > "$OUT/speech-probe.txt"
UNTIL="PTNeuralProbe (played|failed)" SETTLE=3 probe 59-neural-play 60 -PTDebugNeuralProbe en_US-lessac-low -PTDebugNeuralPlay 1
find ~/Library/Logs/DiagnosticReports -name 'ReadiLeaf*' -newer "$MARK" -exec cp {} "$OUT/probe-crashes/" \; 2>/dev/null || true
if ls "$OUT/probe-crashes"/* >/dev/null 2>&1; then echo "::warning::a probe crashed the app (see probe-crashes)"; fi
fi

xcrun simctl terminate "$UDID" "$BUNDLE" >/dev/null 2>&1 || true
# the consoles simctl still holds end with the app; any left are let go
kill $(jobs -p) 2>/dev/null || true
exit $FAILED
