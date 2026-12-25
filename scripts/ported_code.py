#!/usr/bin/env python3
"""Code and data in Harbor's own files that come from somebody else's project.

No package manager knows of these, so the notices of every app that holds them take them from here:
mac-third-party.py imports `ported()`; other builds can print the finished section instead:

  python3 scripts/ported_code.py [--out FILE]

A port or a table taken over goes into the list with the change that brings it in. A licence that
is in no installed package is kept in scripts/licenses as its project has it.
"""

import argparse
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]

# name, version, licence, address, what of it is here, the licence's text
PORTED = [
    (
        "parse-torrent-title",
        "3.0.1",
        "MIT",
        "https://github.com/clement-escolano/parse-torrent-title",
        "rewritten in Swift; reads what a release's name says",
        "node_modules/parse-torrent-title/LICENSE",
    ),
    (
        "mpv-anime-build",
        "5.6",
        "MIT",
        "https://github.com/Chinna95P/mpv-anime-build",
        "its table of which shaders Smart picture runs",
        "scripts/licenses/mpv-anime-build.txt",
    ),
    (
        "f1-circuits",
        "as of 2026-09-20",
        "MIT",
        "https://github.com/bacinger/f1-circuits",
        "the outlines of the Formula 1 circuits",
        "scripts/licenses/f1-circuits.txt",
    ),
]


def ported() -> list[tuple[str, str, str, str, str, str]]:
    """The list, with each licence's text in place of its file."""
    return [(*entry[:-1], (ROOT / entry[-1]).read_text().strip()) for entry in PORTED]


def line(name: str, version: str, license_name: str, address: str, what: str) -> str:
    return f"{name} {version}  [{license_name}]\n  {what}\n  {address}\n"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    text = "\n".join(f"{line(*entry[:-1])}\n{entry[-1]}\n" for entry in ported())
    if args.out:
        args.out.write_text(text)
    else:
        print(text, end="")


if __name__ == "__main__":
    main()
