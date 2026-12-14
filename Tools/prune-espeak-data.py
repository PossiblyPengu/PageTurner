#!/usr/bin/env python3
"""Keep only the espeak-ng phoneme data the neural voices can use.

`Resources/espeak-ng-data` is the whole of espeak-ng (about 130 dictionaries). The app ships the 170 Piper voices in
`Pageturner/Neural/NeuralVoices.json`, which speak about 50 languages, so the other dictionaries are weight no reader
can reach. This reads the catalogue and reports (or deletes, with `--write`) every dictionary, `lang/` folder and voice
file outside those languages, keeping the engine's own core files.

    python3 Tools/prune-espeak-data.py            # say what would go, delete nothing
    python3 Tools/prune-espeak-data.py --write    # delete it

Run it again when a voice is added to the catalogue (Tools/make-neural-catalog.py).
"""
import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
DATA = ROOT / "Resources" / "espeak-ng-data"
CATALOGUE = ROOT / "Pageturner" / "Neural" / "NeuralVoices.json"

# The engine loads these whatever the language: the phoneme table, its index, the manifest, and the intonation shapes.
CORE = {"phondata", "phondata-manifest", "phonindex", "phontab", "intonations"}

# A Piper language code is espeak's most of the time, and the few that differ are named here.
ALIASES = {
    "zh": {"cmn"},        # Mandarin
    "no": {"no", "nb"},   # Norwegian: the dictionary is no_dict, the language file lang/gmq/nb
}


def wanted_languages() -> set[str]:
    voices = json.loads(CATALOGUE.read_text())["voices"]
    codes = set()
    for voice in voices:
        base = voice["lang"].split("_")[0].lower()
        codes |= ALIASES.get(base, {base})
    return codes


def wanted_language_file(name: str, keep: set[str]) -> bool:
    """A language's file, or one of its regional forms: a Piper voice names espeak's voice for its region (en-us,
    en-gb-x-rp, pt-br, es-419, …), and espeak finds that voice by these files, so they stay with their language."""
    name = name.lower()
    return name in keep or name.split("-")[0] in keep


def main() -> int:
    write = "--write" in sys.argv
    keep = wanted_languages()
    if not DATA.is_dir():
        print(f"no {DATA}", file=sys.stderr)
        return 2

    doomed: list[Path] = []
    for entry in sorted(DATA.iterdir()):
        name = entry.name
        if name in CORE or name == "lang":
            continue
        if name.endswith("_dict"):
            if name[: -len("_dict")] not in keep:
                doomed.append(entry)
        elif name == "voices":
            # espeak's own voice definitions: the neural engine uses Piper's voices, never these
            doomed.append(entry)
        elif entry.is_file():
            # anything else at the top level is a language's data the catalogue does not use
            if name not in keep:
                doomed.append(entry)

    lang = DATA / "lang"
    if lang.is_dir():
        for family in sorted(lang.iterdir()):
            if not family.is_dir():
                continue
            codes = sorted(family.iterdir())
            gone = [code for code in codes if not wanted_language_file(code.name, keep)]
            doomed.extend(gone)
            if len(gone) == len(codes):
                doomed.append(family)

    total = 0
    for path in doomed:
        size = sum(f.stat().st_size for f in path.rglob("*") if f.is_file()) if path.is_dir() else path.stat().st_size
        total += size
        print(f"{'remove' if write else 'would remove'} {path.relative_to(ROOT)}")
        if write:
            if path.is_dir():
                for f in sorted(path.rglob("*"), reverse=True):
                    f.unlink() if f.is_file() else f.rmdir()
                path.rmdir()
            else:
                path.unlink()

    print(f"\n{len(doomed)} entries, {total / 1_048_576:.1f} MB {'removed' if write else 'to remove'}")
    print(f"languages kept: {' '.join(sorted(keep))}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
