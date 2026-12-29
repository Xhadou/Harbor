#!/usr/bin/env python3
"""libmpv, FFmpeg and what they load, for a Mac older than the one that builds the app.

Homebrew installs the build made for the running macOS, so an app that ships those files only
promises to run there. Homebrew also publishes the same packages built for older ones. `lock`
notes one matching set of them (address and checksum), `fetch` puts that set in a folder of its
own, laid out like Homebrew's, and `stage` copies what the app loads out of it with load paths
that stay inside the app. The installed Homebrew is neither used nor changed.

  libraries.py lock  [--tag arm64_tahoe]     writes macos/libraries.json: do this to update
  libraries.py fetch                         prints the folder
  libraries.py stage --app FOLDER            Contents/Frameworks and the three tools beside the app
"""

from __future__ import annotations

import argparse
import hashlib
import json
import re
import shutil
import subprocess
import sys
import tarfile
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts"))
from macos_macho import dylib_loads, is_system, normalize_rpaths, rpaths, run  # noqa: E402

LOCK = ROOT / "macos" / "libraries.json"
CACHE = ROOT / "macos" / "Harbor" / ".build" / "libraries"
API = "https://formulae.brew.sh/api/formula/{}.json"
TOOLS = {"mpv": "mpv", "ffmpeg": "ffmpeg", "ffprobe": "ffmpeg"}
# Where the engine looks for each (src-tauri/src/thumbs.rs and transcode.rs).
PLACES = {"mpv": "Helpers", "ffmpeg": "MacOS", "ffprobe": "MacOS"}


def get(url: str) -> bytes:
    # ghcr.io wants a token even for public files; this is the anonymous one Homebrew sends.
    headers = {"User-Agent": "library-fetcher"}
    if url.startswith("https://ghcr.io/"):
        headers["Authorization"] = "Bearer QQ=="
    with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=300) as answer:
        return answer.read()


# ---------------------------------------------------------------- one package


def unpack(name: str, entry: dict, prefix: Path) -> Path:
    """The package's folder, downloaded and unpacked when it isn't there yet."""
    keg = prefix / "Cellar" / name / entry["version"]
    done = keg / ".unpacked"
    if not (done.is_file() and done.read_text() == entry["sha256"]):
        data = get(entry["url"])
        if hashlib.sha256(data).hexdigest() != entry["sha256"]:
            sys.exit(f"[libraries] {name}: the download does not match its checksum")
        shutil.rmtree(keg, ignore_errors=True)
        (prefix / "Cellar").mkdir(parents=True, exist_ok=True)
        archive = prefix / f"{name}.tar.gz"
        archive.write_bytes(data)
        with tarfile.open(archive) as tar:
            tar.extractall(prefix / "Cellar", filter="tar")
        archive.unlink()
        done.write_text(entry["sha256"])
        print(f"[libraries] {name} {entry['version']}", file=sys.stderr)
    opt = prefix / "opt" / name
    opt.parent.mkdir(parents=True, exist_ok=True)
    if opt.is_symlink():
        opt.unlink()
    opt.symlink_to(keg)
    return keg


def real(load: str, loader: Path, prefix: Path) -> tuple[str | None, Path]:
    """The package a load path names (None for the loader's own), and the file."""
    if match := re.match(r"(?:@@HOMEBREW_PREFIX@@|/opt/homebrew)/opt/([^/]+)/(.+)", load):
        return match[1], prefix / "opt" / match[1] / match[2]
    if match := re.match(r"(?:@@HOMEBREW_CELLAR@@|/opt/homebrew/Cellar)/([^/]+)/([^/]+)/(.+)", load):
        return match[1], prefix / "Cellar" / match[1] / match[2] / match[3]
    if load.startswith("@loader_path/"):
        return None, loader.parent / load.removeprefix("@loader_path/")
    if load.startswith("@rpath/"):
        name = load.removeprefix("@rpath/")
        for value in rpaths(loader):
            if value.startswith("@@") or value.startswith("/opt/homebrew"):
                package, folder = real(value, loader, prefix) if "/opt/" in value or "CELLAR" in value else (None, prefix)
                if (folder / name).exists():
                    return package, folder / name
        return None, loader.parent / name
    sys.exit(f"[libraries] {loader.name} loads {load}, which is no package's")


def closure(prefix: Path, need) -> dict[Path, list[str]]:
    """Every file the app has to carry, by the names it is loaded under. `need` readies a package."""
    need("mpv")
    queue = [(prefix / "opt/mpv/lib/libmpv.2.dylib", "libmpv.2.dylib")]
    for tool, package in TOOLS.items():
        need(package)
        queue.append((prefix / "opt" / package / "bin" / tool, tool))
    found: dict[Path, list[str]] = {}
    while queue:
        path, name = queue.pop(0)
        file = path.resolve()
        if not file.is_file():
            sys.exit(f"[libraries] {path} is missing")
        known = file in found
        names = found.setdefault(file, [])
        if name not in names:
            names.append(name)
        if known:
            continue
        own = None if name in TOOLS else run("otool", "-D", str(file)).splitlines()[-1]
        for load in dylib_loads(file):
            if is_system(load) or load == own:
                continue
            package, target = real(load, file, prefix)
            if package:
                need(package)
            queue.append((target, Path(load).name))
    return found


# ---------------------------------------------------------------- commands


def lock(tag: str) -> None:
    prefix = CACHE / tag
    packages: dict[str, dict] = {}

    def need(name: str) -> None:
        if name in packages:
            return
        info = json.loads(get(API.format(name)))
        files = info["bottle"]["stable"]["files"]
        file = files.get(tag) or files.get("all")
        if not file:
            sys.exit(f"[libraries] Homebrew has no {tag} build of {name}")
        version = info["versions"]["stable"] + (f"_{info['revision']}" if info["revision"] else "")
        packages[name] = {"version": version, "url": file["url"], "sha256": file["sha256"]}
        unpack(name, packages[name], prefix)

    closure(prefix, need)
    LOCK.write_text(json.dumps({"tag": tag, "packages": dict(sorted(packages.items()))}, indent=2) + "\n")
    print(f"[libraries] {len(packages)} packages -> {LOCK}")


def fetch() -> Path:
    pinned = json.loads(LOCK.read_text())
    prefix = CACHE / pinned["tag"]
    for name, entry in pinned["packages"].items():
        unpack(name, entry, prefix)
    # What the Swift package links: the header, and a libmpv whose own name is the one in the app.
    link = prefix / "link"
    shutil.rmtree(link, ignore_errors=True)
    link.mkdir()
    shutil.copy2((prefix / "opt/mpv/lib/libmpv.2.dylib").resolve(), link / "libmpv.dylib")
    (link / "libmpv.dylib").chmod(0o755)
    subprocess.run(["install_name_tool", "-id", "@rpath/libmpv.2.dylib", link / "libmpv.dylib"], check=True, stderr=subprocess.DEVNULL)
    (link / "mpv.pc").write_text(
        f"Name: mpv\nDescription: mpv\nVersion: 2\nLibs: -L{link} -lmpv\nCflags: -I{prefix}/opt/mpv/include\n"
    )
    return prefix


def stage(app: Path) -> None:
    prefix = fetch()

    def need(name: str) -> None:
        if not (prefix / "opt" / name).exists():
            sys.exit(f"[libraries] {name} is not in {LOCK.name}: run libraries.py lock")

    files = closure(prefix, need)
    contents = app / "Contents"
    # One copy of each library, under the name most of the others load it by.
    placed = {file: contents / PLACES.get(names[0], "Frameworks") / names[0] for file, names in files.items()}
    if len({path.name for path in placed.values()}) != len(placed):
        sys.exit("[libraries] two different libraries share a name")
    for file, target in placed.items():
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(file, target)
        target.chmod(0o755)
        tool = target.name in TOOLS
        own = None if tool else run("otool", "-D", str(file)).splitlines()[-1]
        change = [] if tool else ["-id", f"@rpath/{target.name}"]
        for load in dylib_loads(file):
            if is_system(load) or load == own:
                continue
            change += ["-change", load, f"@rpath/{placed[real(load, file, prefix)[1].resolve()].name}"]
        for value in dict.fromkeys(rpaths(file)):
            change += ["-delete_rpath", value]
        change += ["-add_rpath", "@executable_path/../Frameworks" if tool else "@loader_path"]
        subprocess.run(["install_name_tool", *change, target], check=True, stderr=subprocess.DEVNULL)
        normalize_rpaths(target)
    print(f"[libraries] {len(placed) - len(TOOLS)} libraries and {', '.join(TOOLS)} -> {app}")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="what", required=True)
    commands.add_parser("lock").add_argument("--tag", default="arm64_tahoe")
    commands.add_parser("fetch")
    commands.add_parser("stage").add_argument("--app", type=Path, required=True)
    args = parser.parse_args()
    if args.what == "lock":
        lock(args.tag)
    elif args.what == "fetch":
        print(fetch())
    else:
        stage(args.app.resolve())


if __name__ == "__main__":
    main()
