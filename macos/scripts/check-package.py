#!/usr/bin/env python3
"""Whether a packaged Harbor.app stands on its own. package-app.sh ends with this.

  check-package.py APP [--sdk-minimum 26.0] [--test-package]

Every program and library in it may load only macOS's own files and the ones it carries, must be
built for the macOS the app says it needs, and must be signed. The app has to say that it is the
Swift edition, and under the released id nothing in it may carry the name of a copy beside that one.
It may not read the development switches (HarborEnvironment.current), except in a package made to try
them. Then a copy of the app is started with Homebrew and the build out of reach and asked for its
engine and its player. A copy, because package-app.sh leaves the app itself among the build's files.
"""

from __future__ import annotations

import argparse
import plistlib
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
from macos_macho import is_macho, minimum_os, rpaths, verify_macho, version_text, version_tuple  # noqa: E402

# Where Homebrew, MacPorts and the build keep their files; nothing under them can be read while this holds.
SEALED = """(version 1)
(allow default)
(deny file-read* (subpath "/opt/homebrew") (subpath "/usr/local") (subpath "/opt/local") (subpath "{cache}"))
"""

# Names only a build with the development switches, or with scripted input, has in it.
DEVELOPMENT = (b"HARBOR_DEVELOPMENT_BUILD", b"HARBOR_DEV_DRIVE")
# What package-app.sh calls a package with an id of its own.
BESIDE = "Harbor Native"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("app", type=Path)
    parser.add_argument("--sdk-minimum", default="26.0")
    parser.add_argument("--test-package", action="store_true")
    args = parser.parse_args()
    app = args.app.resolve()
    contents = app / "Contents"
    info = plistlib.loads((contents / "Info.plist").read_bytes())
    advertised = version_tuple(info["LSMinimumSystemVersion"])

    if info.get("HarborEdition") != "swift":
        sys.exit(f"[check] the app's edition is {info.get('HarborEdition')}, not swift")
    if info["CFBundleIdentifier"] == "app.harbor.mac":
        for file in app.rglob("*"):
            if BESIDE in file.name or (file.is_file() and BESIDE.encode() in file.read_bytes()):
                sys.exit(f"[check] {file.relative_to(app)} says {BESIDE}")

    files = sorted(p for p in contents.rglob("*") if p.is_file() and not p.is_symlink() and is_macho(p))
    newest = (0, 0, 0)
    for file in files:
        verify_macho(file, contents / "Frameworks")
        for value in rpaths(file):
            if value.startswith("/"):
                sys.exit(f"[check] {file.name} looks for libraries in {value}")
        needs = minimum_os(file) or (0, 0, 0)
        newest = max(newest, needs)
        if needs > advertised:
            sys.exit(f"[check] {file.name} is built for macOS {version_text(needs)}, the app says {version_text(advertised)}")
    program = (contents / "MacOS" / info["CFBundleExecutable"]).read_bytes()
    if any(name in program for name in DEVELOPMENT) != args.test_package:
        sys.exit("[check] this is not a test package" if args.test_package else "[check] this build reads the development switches: not for release")
    subprocess.run(["codesign", "--verify", "--deep", "--strict", str(app)], check=True)

    with tempfile.TemporaryDirectory() as home:
        away = Path(home).resolve() / app.name
        subprocess.run(["cp", "-Rc", str(app), str(away)], check=True)
        carried = away / "Contents"

        def sealed(*command: str) -> str:
            rules = SEALED.format(cache=ROOT / "macos" / "Harbor" / ".build")
            environment = {"HOME": home, "PATH": "/usr/bin:/bin", "TMPDIR": home}
            done = subprocess.run(["sandbox-exec", "-p", rules, *command], env=environment, text=True, capture_output=True, timeout=120)
            if done.returncode:
                sys.exit(f"[check] {Path(command[0]).name} does not run on its own:\n{done.stdout}{done.stderr}")
            return done.stdout

        print(sealed(str(carried / "MacOS" / info["CFBundleExecutable"]), "--package-check").strip())
        for tool, flag in (("MacOS/ffmpeg", "-version"), ("MacOS/ffprobe", "-version"), ("Helpers/mpv", "--version"), ("Helpers/yt-dlp", "--version")):
            print(f"{Path(tool).name}: {sealed(str(carried / tool), flag).splitlines()[0]}")

    size = sum(p.stat().st_size for p in app.rglob("*") if p.is_file() and not p.is_symlink())
    print(f"[check] {len(files)} programs and libraries, built for macOS {version_text(newest)} or older; {size / 1e6:.0f} MB")


if __name__ == "__main__":
    main()
