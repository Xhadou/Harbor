#!/usr/bin/env python3
"""The license notices and the source download for the Mac app.

The app ships Homebrew's mpv, FFmpeg and their libraries, so the download as a whole is under the
GPL: it has to carry the licenses, and the matching source has to be offered beside it (GPL 3,
section 6d). Both are made from what is on this Mac rather than from a list kept by hand: every
installed Homebrew package keeps the recipe it was built from, with the address and checksum of
its source.

  notices --frameworks DIR --out FILE    the notices file that goes inside the app
  source  --frameworks DIR --out FILE    the source archive attached to a release

The Swift edition (macos/scripts/package-app.sh) adds --native, for its own Rust crates and no
JavaScript, and --homebrew with the folder macos/scripts/libraries.py laid its packages out in. Its
source archive also holds this repository as committed.
"""

import argparse
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import urllib.request
from pathlib import Path

from ported_code import line, ported

ROOT = Path(__file__).resolve().parents[1]
CACHE = ROOT / "src-tauri" / "target" / "source-cache"
REPO = "https://github.com/Xhadou/Harbor"
LICENSE_NAME = re.compile(r"(?i)^(copying|license|licence|notice|copyright|unlicense)")
TOOLS = ("ffmpeg", "ffprobe", "mpv")
HOMEBREW = Path("/opt/homebrew")
NATIVE = False


def run(*cmd: str) -> str:
    # On Windows pnpm is a .cmd file, which is only found by its full name.
    cmd = (shutil.which(cmd[0]) or cmd[0], *cmd[1:])
    return subprocess.run(cmd, check=True, capture_output=True, text=True, cwd=ROOT).stdout


def version() -> str:
    return json.loads((ROOT / "package.json").read_text())["version"]


def archive_name() -> str:
    """The source archive's name on the release, without .tar (scripts/mac-edition.sh)."""
    return "Harbor-source" if NATIVE else f"harbor-react-v{version()}-macos-source"


def host_target() -> str:
    return re.search(r"^host: (\S+)", run("rustc", "-vV"), re.M)[1]


# ---------------------------------------------------------------- Homebrew packages


def kegs(frameworks: Path) -> list[tuple[str, str, Path, list[str]]]:
    """(package, version, folder, files) for every library and tool the app takes from Homebrew."""
    names = [p.name for p in frameworks.glob("*.dylib")] + list(TOOLS)
    found: dict[tuple[str, str], list[str]] = {}
    for name in names:
        folder = "bin" if name in TOOLS else "lib"
        hits = sorted({p.resolve() for p in (HOMEBREW / "opt").glob(f"*/{folder}/{name}")})
        if not hits:
            sys.exit(f"[third-party] {name} is not from a Homebrew package; add its source by hand")
        match = hits[0].relative_to((HOMEBREW / "Cellar").resolve()).parts
        found.setdefault((match[0], match[1]), []).append(name)
    return [(f, v, HOMEBREW / "Cellar" / f / v, sorted(files)) for (f, v), files in sorted(found.items())]


def recipe(keg: Path, formula: str) -> Path:
    path = keg / ".brew" / f"{formula}.rb"
    if not path.is_file():
        sys.exit(f"[third-party] {formula} kept no recipe, so its source can't be named")
    return path


def license_of(text: str) -> str:
    start = re.search(r"^  license ", text, re.M)
    if not start:
        return "see the license text"
    rest = text[start.end() :]
    if rest.startswith('"'):
        return rest.split('"')[1]
    block = re.split(r"\n  (?=[a-z_]+[ (]|$)", rest, maxsplit=1)[0]
    block = re.sub(r"#.*", "", block)
    names = re.findall(r'"([^"]+)"', block) + (["public domain"] if ":public_domain" in block else [])
    return (" or " if block.startswith("any_of") else " and ").join(names)


# ---------------------------------------------------------------- license texts


def texts_in(folder: Path) -> list[str]:
    out = []
    for path in sorted(folder.iterdir()) if folder.is_dir() else []:
        if LICENSE_NAME.match(path.name):
            for file in sorted(path.rglob("*")) if path.is_dir() else [path]:
                if file.is_file() and file.stat().st_size < 200_000:
                    out.append(file.read_text(errors="replace").strip())
    return out


def rust_packages(
    kinds: tuple[str | None, ...] = (None,), target: str | None = None
) -> list[tuple[str, str, str, Path]]:
    """The crates linked into the app: `target` or this machine's, the features both apps use.

    `kinds` is the kinds of dependency to follow; None is the ordinary one, which reaches the
    app, and "build" adds what only runs while it is built.
    """
    crate = ["macos/HarborEngine/Cargo.toml"] if NATIVE else ["src-tauri/Cargo.toml", "--no-default-features", "--features", "plugins,silero-vad"]
    meta = json.loads(
        run(
            "cargo", "metadata", "--format-version", "1", "--offline", "--locked",
            "--filter-platform", target or host_target(), "--manifest-path", *crate,
        )
    )  # fmt: skip
    nodes = {n["id"]: n for n in meta["resolve"]["nodes"]}
    seen, queue = set(), [meta["resolve"]["root"]]
    while queue:
        node = queue.pop()
        if node in seen:
            continue
        seen.add(node)
        queue += [d["pkg"] for d in nodes[node]["deps"] if any(k["kind"] in kinds for k in d["dep_kinds"])]
    own = meta["resolve"]["root"]
    return sorted(
        (p["name"], p["version"], p["license"] or "see the license text", Path(p["manifest_path"]).parent)
        for p in meta["packages"]
        if p["id"] in seen and p["id"] != own
    )


def js_packages() -> list[tuple[str, str, str, Path]]:
    if NATIVE:
        return []
    listed = json.loads(run("pnpm", "licenses", "list", "--prod", "--json"))
    out = set()
    for license_name, entries in listed.items():
        for entry in entries:
            for v, path in zip(entry["versions"], entry["paths"]):
                out.add((entry["name"], v, license_name, Path(path)))
    return sorted(out)


# ---------------------------------------------------------------- notices


def rule(title: str) -> str:
    return f"\n{'=' * 80}\n{title}\n{'=' * 80}\n"


def write_notices(frameworks: Path, out: Path) -> None:
    v = version()
    components = kegs(frameworks)
    packages = "Rust crates" if NATIVE else "Rust and JavaScript packages"
    gpl = (ROOT / "src/assets/licenses/GPL-3.0-or-later.txt").read_text()
    ytdlp = run(f"src-tauri/binaries/yt-dlp-{host_target()}", "--version").strip()
    parts = [
        rule(f"Harbor {v} for Mac: license notices"),
        "Harbor's own source code is under the MIT License. This download also contains software\n"
        "under the GNU General Public License (GPL), among it mpv, FFmpeg, x264, x265, Rubber Band\n"
        "and yt-dlp, so the app as a whole is distributed under the GPL, version 3 or later.\n"
        "It comes with NO WARRANTY, to the extent the law allows. You may copy, change and share it\n"
        "under that license, whose full text is below.\n\n"
        "SOURCE CODE. The matching source is offered for download, at no charge, beside the app:\n\n"
        f"  {REPO}/releases/tag/v{v}\n\n"
        f"  - Harbor itself: the tag v{v} ({REPO}/tree/v{v}), with the scripts that build it\n"
        f"  - The libraries, tools and {packages}{', and Harbor once more' if NATIVE else ''}:\n"
        f"    {archive_name()}.tar on that page\n",
        rule("Native libraries and tools (built by Homebrew)"),
    ]
    texts: dict[str, list[str]] = {}
    for formula, ver, keg, files in components:
        parts.append(f"{formula} {ver}  [{license_of(recipe(keg, formula).read_text())}]\n  {', '.join(files)}\n")
        for text in texts_in(keg):
            texts.setdefault(text, []).append(f"{formula} {ver}")
    parts.append(
        f"yt-dlp {ytdlp}  [GPL-3.0-or-later as packaged; its own code is Unlicense]\n"
        "  yt-dlp, from https://github.com/yt-dlp/yt-dlp\n"
    )
    javascript = js_packages()
    # The React app runs one of these as a package, which is listed with the others.
    taken = [entry for entry in ported() if entry[0] not in {name for name, *_ in javascript}]
    parts.append(rule("Parts of Harbor's own files taken over from other projects"))
    for *entry, text in taken:
        parts.append(line(*entry))
        texts.setdefault(text, []).append(f"{entry[0]} {entry[1]}")
    for title, items in (("Rust crates", rust_packages()), ("JavaScript packages", javascript)):
        if not items:
            continue
        parts.append(rule(title))
        for name, ver, license_name, folder in items:
            parts.append(f"{name} {ver}  [{license_name}]\n")
            for text in texts_in(folder):
                texts.setdefault(text, []).append(f"{name} {ver}")
    parts += [rule("GNU General Public License, version 3"), gpl]
    parts.append(rule("Copyright notices and license texts of the components above"))
    for text, owners in texts.items():
        if text.strip() == gpl.strip():
            continue
        parts.append(f"\n{'-' * 80}\n{', '.join(dict.fromkeys(owners))}\n{'-' * 80}\n{text}\n")
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text("".join(parts))
    print(f"[third-party] notices for {len(components)} packages -> {out}")


# ---------------------------------------------------------------- source


def download(url: str, sha256: str | None, mirrors: list[str] | None = None) -> Path:
    CACHE.mkdir(parents=True, exist_ok=True)
    name = f"{hashlib.sha256(url.encode()).hexdigest()[:10]}-{url.split('?')[0].rstrip('/').split('/')[-1]}"
    path = CACHE / name
    failures = []
    for address in [] if path.is_file() else [url, *(mirrors or [])]:
        request = urllib.request.Request(address, headers={"User-Agent": "source-archiver"})
        try:
            with urllib.request.urlopen(request, timeout=300) as response, open(f"{path}.part", "wb") as file:
                shutil.copyfileobj(response, file)
        except OSError as error:
            failures.append(f"  {address}: {error}")
            continue
        os.replace(f"{path}.part", path)
        break
    if not path.is_file():
        sys.exit("[third-party] could not fetch:\n" + "\n".join(failures))
    if sha256 and hashlib.sha256(path.read_bytes()).hexdigest() != sha256:
        path.unlink()
        sys.exit(f"[third-party] checksum mismatch for {url}")
    return path


def checkout(url: str, revision: str) -> Path:
    path = CACHE / f"{url.rstrip('/').split('/')[-1].removesuffix('.git')}-{revision[:12]}.tar.gz"
    if not path.is_file():
        work = CACHE / "git"
        shutil.rmtree(work, ignore_errors=True)
        subprocess.run(["git", "clone", "--quiet", url, str(work)], check=True)
        subprocess.run(["git", "-C", str(work), "archive", "--format=tar.gz", "-o", str(path), revision], check=True)
        shutil.rmtree(work)
    return path


def homebrew_patch(name: str, keg: Path) -> Path:
    """A patch Homebrew keeps beside its recipes, as it was when the package was built."""
    built = json.loads((keg / "sbom.spdx.json").read_text())["creationInfo"]["created"]
    repo = "Homebrew/homebrew-core"
    last = download(f"https://api.github.com/repos/{repo}/commits?path={name}&until={built}&per_page=1", None)
    commits = json.loads(last.read_text())
    if not commits:
        last.unlink()
        sys.exit(f"[third-party] {name} is not in {repo}")
    return download(f"https://raw.githubusercontent.com/{repo}/{commits[0]['sha']}/{name}", None)


def sources_of(text: str, keg: Path) -> list[Path]:
    """Every source the recipe names: the main one, its patches and its extra resources."""
    # A bottle's checksum and a development head are not sources of what was built.
    text = re.sub(r"^( *)(?:bottle|head|livecheck) do\n.*?^\1end\n", "", text, flags=re.M | re.S)
    out = []
    pattern = re.compile(
        r'^\s*url "(?P<url>[^"]+)"(?P<opts>(?:,\s*\n?\s*[a-z_]+:\s+[^,\n]+)*)\s*\n'
        r'(?P<extra>(?:\s*(?:mirror|version) "[^"]*"\s*\n)*)(?:\s*sha256 "(?P<sha>[0-9a-f]{64})")?',
        re.M,
    )
    for match in pattern.finditer(text):
        url, opts = match["url"], match["opts"]
        revision = re.search(r'(?:revision|tag):\s+"([^"]+)"', opts)
        if url.endswith(".git") or "using: :git" in opts:
            if not revision:
                sys.exit(f"[third-party] {url} names no revision")
            out.append(checkout(url, revision[1]))
        else:
            out.append(download(url, match["sha"], re.findall(r'mirror "([^"]+)"', match["extra"])))
    if not out:
        sys.exit("[third-party] a recipe names no source")
    return out + [homebrew_patch(name, keg) for name in re.findall(r'^\s*file "(Patches/[^"]+)"', text, re.M)]


def packed(folder: Path, name: str) -> Path:
    """`folder` as a .tar.gz in the cache, without any dependencies installed inside it."""
    path = CACHE / name
    if not path.is_file():
        with tarfile.open(f"{path}.part", "w:gz") as tar:
            tar.add(folder, name.removesuffix(".tar.gz"), filter=lambda i: None if {"node_modules", ".git", "target"} & set(i.name.split("/")[1:]) else i)
        os.replace(f"{path}.part", path)
    return path


def own_source() -> Path:
    """This repository as committed, which has to be what was built."""
    if run("git", "status", "--porcelain", "--untracked-files=no").strip():
        sys.exit("[third-party] there are changes that aren't committed, so the source would not be the app's")
    path = CACHE / f"harbor-{run('git', 'rev-parse', '--short=12', 'HEAD').strip()}.tar.gz"
    if not path.is_file():
        run("git", "archive", "--format=tar.gz", f"--prefix=harbor-{version()}/", "-o", f"{path}.part", "HEAD")
        os.replace(f"{path}.part", path)
    return path


def add_packages(tar: tarfile.TarFile, root: str, target: str | None = None) -> None:
    """The Rust crates and JavaScript packages, from the copies the build used."""
    crates = rust_packages((None, "build"), target)
    for name, ver, _, folder in crates:
        if folder.is_relative_to(ROOT):
            continue  # kept in the repository, so in the release's tag
        published = folder.parents[1].parent / "cache" / folder.parent.name / f"{name}-{ver}.crate"
        if "registry/src" in folder.as_posix():
            if not published.is_file():
                sys.exit(f"[third-party] no downloaded crate for {name} {ver}: run `cargo fetch` and try again")
            tar.add(published, f"{root}/rust/{published.name}")
        else:
            tar.add(packed(folder, f"{name}-{ver}.tar.gz"), f"{root}/rust/{name}-{ver}.tar.gz")
    scripts = js_packages()
    for name, ver, _, folder in scripts:
        file = f"{name.replace('/', '+')}-{ver}.tar.gz"
        tar.add(packed(folder, file), f"{root}/javascript/{file}")
    print(f"[third-party] {len(crates)} Rust crates, {len(scripts)} JavaScript packages")


def write_source(frameworks: Path, out: Path) -> None:
    v = version()
    ytdlp = run(f"src-tauri/binaries/yt-dlp-{host_target()}", "--version").strip()
    root = archive_name()
    out.parent.mkdir(parents=True, exist_ok=True)
    readme = CACHE / "README.txt"
    CACHE.mkdir(parents=True, exist_ok=True)
    readme.write_text(
        f"Source for what is built into Harbor {v} for Mac.\n\n"
        f"{'rust/ holds' if NATIVE else 'rust/ and javascript/ hold'} the packages as published, at the versions the app was built\n"
        "with. Each other folder holds one component: the source its Homebrew package was built from, any\n"
        "patches, and the recipe (.rb) with the build commands. `brew install --build-from-source`\n"
        f"builds a recipe. Harbor's own source and build scripts ({'macos/scripts/package-app.sh' if NATIVE else 'scripts/mac-build.sh'}) are at\n"
        f"{REPO}/tree/v{v}{' and in harbor/' if NATIVE else ''}.\n"
    )
    with tarfile.open(out, "w") as tar:
        tar.add(readme, f"{root}/README.txt")
        if NATIVE:
            tar.add(own_source(), f"{root}/harbor/harbor-{v}.tar.gz")
        for formula, ver, keg, _ in kegs(frameworks):
            rb = recipe(keg, formula)
            for path in sources_of(rb.read_text(), keg):
                tar.add(path, f"{root}/{formula}-{ver}/{path.name.split('-', 1)[1] if re.match(r'[0-9a-f]{10}-', path.name) else path.name}")
            tar.add(rb, f"{root}/{formula}-{ver}/{formula}.rb")
            print(f"[third-party] {formula} {ver}")
        base = "https://github.com/yt-dlp/yt-dlp/releases/download"
        tar.add(download(f"{base}/{ytdlp}/yt-dlp.tar.gz", None), f"{root}/yt-dlp-{ytdlp}/yt-dlp.tar.gz")
        # The GPL part inside yt-dlp's packaged executable.
        meta = json.loads(download("https://pypi.org/pypi/mutagen/json", None).read_text())
        sdist = next(f for f in meta["urls"] if f["packagetype"] == "sdist")
        tar.add(download(sdist["url"], sdist["digests"]["sha256"]), f"{root}/yt-dlp-{ytdlp}/{sdist['filename']}")
        add_packages(tar, root)
    print(f"[third-party] source -> {out} ({out.stat().st_size >> 20} MB)")


def main() -> None:
    global HOMEBREW, NATIVE
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("what", choices=["notices", "source"])
    parser.add_argument("--frameworks", type=Path, required=True)
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--homebrew", type=Path, default=HOMEBREW)
    parser.add_argument("--native", action="store_true")
    args = parser.parse_args()
    HOMEBREW, NATIVE = args.homebrew.resolve(), args.native
    (write_notices if args.what == "notices" else write_source)(args.frameworks.resolve(), args.out.resolve())


if __name__ == "__main__":
    main()
