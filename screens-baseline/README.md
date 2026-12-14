# Simulator screenshot baselines

The **iOS Simulator** workflow (`.github/workflows/ios-sim.yml`) photographs the screens with
`Tools/simulator-shots.sh` and uploads the PNGs as `simulator-screens-screens` and
`simulator-screens-voices`. A push photographs the `voices` half only: the `screens` half — which these
baselines come from, and which compares them — runs by hand, from Run workflow, when a screen has changed.
This directory pins the stable ones so a visual regression fails that run instead of waiting for someone to
notice it in an artifact.

`Tools/compare-shots.mjs` compares each PNG here with the same filename in `shots/`:

- a missing file or a different size is a failure;
- a pixel differs when any colour channel is more than 8/255 away;
- the image fails when more than 0.5% of its pixels differ (`--threshold` changes that).

Extra images that exist only in `shots/` are ignored, so the voices half of the matrix and any
new screen can photograph freely without a baseline.

**The check is skipped while this directory contains no PNGs** — the workflow step is guarded by
`hashFiles('screens-baseline/*.png')`. Seeding is therefore opt-in and cannot break a build
before there is something to compare against. It runs only in the `screens` half of the matrix
(the halves photograph different sets, and the baselines are taken from that artifact).

## Seeding (and refreshing) baselines

1. Run the **iOS Simulator** workflow from the Actions tab with *Pin the screens* ticked. The run
   photographs every screen, copies the shots into this directory and opens a pull request
   (`baselines/<run number>`) with them.
2. Review that pull request's PNG diff: what changed on purpose is pinned, anything else is a
   regression to fix before merging.
3. Leave the box unticked to compare against what is pinned: a push does not, since it photographs the
   voices half alone.

A baseline is a screen someone decided is right, so the workflow never commits here by itself — the
diff in the pull request is the review. Refreshing after an intentional design change is the same
pull request.

## Which shots are safe to pin first

Pin only screens whose every pixel is decided by the debug seed:

- `02-library` — the seeded library grid (covers are generated from the title, not downloaded);
- `11-reader` — the reader page with `-PTDebugKeepChrome 1`;
- `09-settings` and one or two `09*` settings pages pushed with `-PTDebugSettingsPush`;
- `05-shelves`, `06-stats` — seeded, no live data.

Avoid for now:

- anything animated or mid-gesture (`80-page-flip`, the curl scenarios, sheets still presenting);
- live data: `72-reading-now`, `73-bookmaster-progress`, `07-together`, the BookMaster web views —
  their content depends on the network and on today's date;
- the player/now-playing screens if the elapsed time is drawn (`10-player`);
- `-DEAD` crash shots.

`simulator-shots.sh` overrides the simulator status bar (time 9:41, full battery and signal) and
forces the light appearance before photographing, so the clock is not a source of drift. If a
pinned screen still differs on every run, it is not deterministic enough to pin — remove it and
rely on the artifact.

## Running it by hand

```bash
# after the workflow, with the artifact unzipped into shots/
node Tools/compare-shots.mjs shots screens-baseline --threshold 0.005

# write a red-on-grey heatmap of every failing image into shots/diff/
node Tools/compare-shots.mjs shots screens-baseline --diff-dir shots/diff
```

Exit codes: `0` match (or nothing pinned), `1` a screenshot differs/is missing, `2` a PNG this
decoder cannot read (it supports 8-bit, non-interlaced PNGs — what `simctl io screenshot` writes)
or bad arguments.
