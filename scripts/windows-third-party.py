#!/usr/bin/env python3
"""The license notices and the source download for the Windows app.

The Windows installer carries builds made by others: mpv, FFmpeg and yt-dlp, with some hundred
libraries linked into them. windows-binaries.json pins those builds, windows-sources.json names
the exact source of everything in them, and windows-licenses.json keeps their license texts, so
that writing the notices needs no network. The Rust crates and JavaScript packages are read from
the build, as for the Mac.

  notices  --out FILE    the notices file that goes inside the installer
  source   --out FILE    the source archive attached to a release
  licenses               collects windows-licenses.json again, after windows-sources.json changed
"""

import argparse
import hashlib
import importlib.util
import io
import json
import os
import re
import shutil
import subprocess
import sys
import tarfile
import tempfile
import tomllib
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

SCRIPTS = Path(__file__).resolve().parent
_spec = importlib.util.spec_from_file_location("mac_third_party", SCRIPTS / "mac-third-party.py")
shared = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(shared)

ROOT, CACHE, REPO, rule = shared.ROOT, shared.CACHE, shared.REPO, shared.rule
TARGET = "x86_64-pc-windows-msvc"
BINARIES = json.loads((SCRIPTS / "windows-binaries.json").read_text(encoding="utf-8"))
SOURCES = json.loads((SCRIPTS / "windows-sources.json").read_text(encoding="utf-8"))
LICENSES = SCRIPTS / "windows-licenses.json"
GPL = ROOT / "src/assets/licenses/GPL-3.0-or-later.txt"
SHIPPED = {
    "mpv": "libmpv-2.dll, mpv.exe",
    "ffmpeg": f"ffmpeg.exe, ffprobe.exe, {', '.join(BINARIES['ffmpeg']['libraries'])}",
    "yt-dlp": "yt-dlp.exe",
}
TOKEN = re.compile(r"@[A-Z][A-Z0-9_]+@|<CONTACT[^>]*>")


# ---------------------------------------------------------------- what the sources are


def identity(part: dict) -> str:
    """The one name a component's file and license texts go by: name and what pins it."""
    pin = part.get("commit") or part.get("sha256")
    return f"{part['name']}-{pin[:12]}"


def pinned_version(part: dict) -> str:
    if "version" in part:
        return part["version"]
    if "tag" in part:
        return part["tag"]
    if "revision" in part:
        return f"r{part['revision']}"
    return f"commit {part['commit'][:12]}" if "commit" in part else f"sha256 {part['sha256'][:12]}"


def every_part() -> list[dict]:
    return sorted(
        [*SOURCES["repositories"], *SOURCES["subversion"], *SOURCES["files"]],
        key=lambda part: (part["name"].lower(), identity(part)),
    )


def crates_in(lock: str) -> list[tuple[str, str, str]]:
    """(name, version, checksum) for each published crate a Cargo.lock names."""
    out = []
    for package in tomllib.loads(lock)["package"]:
        source = package.get("source", "")
        if source and not source.startswith("registry+"):
            sys.exit(f"[third-party] {package['name']} comes from {source}; name its source by hand")
        if source:
            if "checksum" not in package:
                sys.exit(f"[third-party] {package['name']} has no checksum in its Cargo.lock")
            out.append((package["name"], package["version"], package["checksum"]))
    return out


def names_linked(manifest: dict) -> set[str]:
    """The crates a Cargo.toml links into a Windows program: not what only tests or builds need."""
    tables = [manifest.get("dependencies", {})]
    for condition, table in manifest.get("target", {}).items():
        if not re.search(r"wasm|wasi|linux|macos|apple|android|^cfg\(unix\)$|not\(windows\)", condition):
            tables.append(table.get("dependencies", {}))
    out = set()
    for table in tables:
        for name, value in table.items():
            out.add(value.get("package", name) if isinstance(value, dict) else name)
    return out


def crates_linked(lock: str, root: str, manifest_of) -> list[tuple[str, str, str]]:
    """The published crates of a Cargo.lock that `root` leads to on Windows.

    Which optional parts a build switched on is not known here, so this can name a crate too many
    but never one too few. `manifest_of(package)` hands over the Cargo.toml of a locked package.
    """
    packages = tomllib.loads(lock)["package"]
    by_name: dict[str, list[dict]] = {}
    for package in packages:
        by_name.setdefault(package["name"], []).append(package)
    queue, seen = list(by_name[root]), set()
    while queue:
        package = queue.pop()
        if (package["name"], package["version"]) in seen:
            continue
        seen.add((package["name"], package["version"]))
        linked = names_linked(manifest_of(package))
        for dependency in package.get("dependencies", []):
            name, _, rest = dependency.partition(" ")
            if name in linked:
                queue += [p for p in by_name[name] if not rest or p["version"] == rest.split()[0]]
    return [entry for entry in crates_in(lock) if entry[:2] in seen]


def digest_of(value) -> str:
    """Tells apart what the cache kept for an earlier description of the same source."""
    return hashlib.sha256(json.dumps(value, sort_keys=True).encode()).hexdigest()[:8]


def tree_digest(folder: Path) -> str:
    """One SHA-256 over the names and contents of a folder, for sources that have no commit."""
    total = hashlib.sha256()
    for path in sorted(folder.rglob("*"), key=lambda p: p.relative_to(folder).as_posix()):
        if path.is_file():
            content = hashlib.sha256(path.read_bytes()).hexdigest()
            total.update(f"{content}  {path.relative_to(folder).as_posix()}\n".encode())
    return total.hexdigest()


# ---------------------------------------------------------------- fetching


def git(folder: Path, *args: str, **options) -> subprocess.CompletedProcess:
    command = ["git", "-C", str(folder), "-c", "protocol.version=2", *args]
    return subprocess.run(command, check=True, capture_output=True, **options)


def repository(repo: str, commit: str, paths: list[str] | None = None) -> Path:
    """A bare repository holding exactly `commit`; git checks everything in it against the hash."""
    folder = CACHE / "git" / (f"{commit}-{digest_of(paths)}" if paths else commit)
    done = folder / "done"
    if done.is_file():
        return folder
    shutil.rmtree(folder, ignore_errors=True)
    folder.mkdir(parents=True)
    git(folder, "init", "--quiet", "--bare")
    git(folder, "remote", "add", "origin", repo)
    # Of the few huge repositories only some folders are needed.
    only = ["--filter=blob:none"] if paths else []
    try:
        git(folder, "fetch", "--quiet", "--no-tags", "--depth", "1", *only, "origin", commit)
    except subprocess.CalledProcessError:
        # Not every server hands out a commit by its hash.
        git(folder, "fetch", "--quiet", "origin", "+refs/*:refs/*")
        git(folder, "cat-file", "-e", commit)
    if paths:
        listed = git(folder, "ls-tree", "-r", commit, "--", *paths, text=True).stdout
        wanted = {line.split()[2] for line in listed.splitlines() if line.split()[1] == "blob"}
        git(
            folder, "-c", "fetch.negotiationAlgorithm=noop", "fetch", "--quiet", "--no-tags",
            "--no-write-fetch-head", "--filter=blob:none", "--stdin", "origin",
            input="\n".join(sorted(wanted)), text=True,
        )  # fmt: skip
    done.write_text(repo)
    return folder


def subversion(part: dict) -> Path:
    folder = CACHE / "svn" / f"{part['name']}-{part['revision']}"
    if not folder.is_dir():
        if not shutil.which("svn"):
            sys.exit(f"[third-party] {part['name']} is kept in Subversion: install svn")
        folder.parent.mkdir(parents=True, exist_ok=True)
        work = Path(tempfile.mkdtemp(dir=folder.parent))
        # A server open to everyone can still ask for a name; its recipe gives this one.
        anonymous = ["--username", part["username"], "--password", "", "--no-auth-cache"] if "username" in part else []
        subprocess.run(
            ["svn", "export", "--quiet", "--force", "--non-interactive", "--ignore-keywords",
             "--native-eol", "LF", *anonymous, f"{part['url']}@{part['revision']}", str(work)],
            check=True,
        )  # fmt: skip
        os.replace(work, folder)
    if tree_digest(folder) != part["sha256"]:
        shutil.rmtree(folder)
        sys.exit(f"[third-party] checksum mismatch for {part['url']}@{part['revision']}")
    return folder


def pieces(part: dict) -> list[tuple[str, str, str, list[str] | None]]:
    """(folder inside the component, repository, commit, paths): the component, then its submodules."""
    return [
        ("", part["repo"], part["commit"], part.get("paths")),
        *((s["path"], s["repo"], s["commit"], None) for s in part.get("submodules", [])),
    ]


def fetch_repositories() -> None:
    jobs = {(repo, commit, tuple(paths or ())) for part in SOURCES["repositories"] for _, repo, commit, paths in pieces(part)}

    def fetch(job: tuple[str, str, tuple[str, ...]]) -> str | None:
        try:
            repository(job[0], job[1], list(job[2]) or None)
        except subprocess.CalledProcessError as error:
            detail = error.stderr if isinstance(error.stderr, str) else (error.stderr or b"").decode(errors="replace")
            return f"  {job[0]} {job[1]}: {detail.strip()[-300:]}"
        return None

    with ThreadPoolExecutor(8) as pool:
        failures = [message for message in pool.map(fetch, sorted(jobs)) if message]
    if failures:
        sys.exit("[third-party] could not fetch:\n" + "\n".join(failures))


def lock_of(part: dict) -> str:
    folder = repository(part["repo"], part["commit"], part.get("paths"))
    return git(folder, "show", f"{part['commit']}:{part['cargo']['lock']}", text=True, encoding="utf-8").stdout


def crate(name: str, version: str, checksum: str) -> Path:
    return shared.download(f"https://static.crates.io/crates/{name}/{name}-{version}.crate", checksum)


def linked_crates(part: dict) -> list[tuple[str, str, str, Path]]:
    """(name, version, license, file) for the crates built into a component."""
    lock = lock_of(part)
    folder, commit = repository(part["repo"], part["commit"], part.get("paths")), part["commit"]
    checksums = {(name, version): checksum for name, version, checksum in crates_in(lock)}
    own = {}
    listed = git(folder, "ls-tree", "-r", "--name-only", commit, "--", *part.get("paths", []), text=True).stdout
    for name in listed.splitlines():
        if name.endswith("Cargo.toml"):
            manifest = tomllib.loads(git(folder, "show", f"{commit}:{name}", text=True, encoding="utf-8").stdout)
            own[manifest.get("package", {}).get("name")] = manifest
    published = {}

    def manifest_of(package: dict) -> dict:
        key = package["name"], package["version"]
        if key not in checksums:
            return own[package["name"]]
        path = crate(*key, checksums[key])
        with tarfile.open(path) as tar:
            manifest = tomllib.loads(tar.extractfile(f"{key[0]}-{key[1]}/Cargo.toml").read().decode())
        published[key] = manifest["package"].get("license") or "see the license text", path
        return manifest

    linked = crates_linked(lock, part["cargo"]["root"], manifest_of)
    return [(name, version, *published[name, version]) for name, version, _ in linked]


def add_folders(out: tarfile.TarFile, source: Path, commit: str, paths: list[str], prefix: str) -> None:
    """Some folders of a commit. `git archive` would first fetch the rest of a huge repository."""
    listed = git(source, "ls-tree", "-r", "-z", commit, "--", *paths, text=True, encoding="utf-8").stdout
    entries = [(line.split("\t")[0].split(), line.split("\t")[1]) for line in listed.split("\0") if line]
    entries = [(mode, blob, name) for (mode, kind, blob), name in entries if kind == "blob"]
    when = int(git(source, "show", "-s", "--format=%ct", commit).stdout)
    request = "".join(f"{blob}\n" for _, blob, _ in entries).encode()
    contents = io.BytesIO(git(source, "cat-file", "--batch", input=request).stdout)
    for mode, _, name in entries:
        size = int(contents.readline().split()[2])
        content = contents.read(size)
        contents.read(1)
        member = tarfile.TarInfo(prefix + name)
        member.mtime = when
        if mode == "120000":
            member.type, member.linkname = tarfile.SYMTYPE, content.decode()
            out.addfile(member)
        else:
            member.size, member.mode = size, 0o755 if mode == "100755" else 0o644
            out.addfile(member, io.BytesIO(content))


def packed_repository(part: dict) -> Path:
    """The component at its commit, with the submodules its build uses in their places."""
    path = CACHE / f"{digest_of(pieces(part) + part.get('without', []))}-{identity(part)}.tar.gz"
    if path.is_file():
        return path
    left_out = tuple(f"{identity(part)}/{folder}/" for folder in part.get("without", []))
    with tarfile.open(f"{path}.part", "w:gz", compresslevel=6) as out:
        for folder, repo, commit, paths in pieces(part):
            prefix = "/".join(filter(None, [identity(part), folder])) + "/"
            source = repository(repo, commit, paths)
            if paths:
                add_folders(out, source, commit, paths, prefix)
                continue
            with tempfile.TemporaryFile() as raw:
                command = ["git", "-C", str(source), "-c", "core.autocrlf=false", "archive", "--format=tar", f"--prefix={prefix}", commit]
                subprocess.run(command, check=True, stdout=raw)
                raw.seek(0)
                with tarfile.open(fileobj=raw) as tar:
                    for member in tar:
                        if not f"{member.name}/".startswith(left_out):
                            out.addfile(member, tar.extractfile(member) if member.isreg() else None)
    os.replace(f"{path}.part", path)
    return path


# ---------------------------------------------------------------- license texts


def notice_in(name: str, content: bytes) -> str:
    """A license file whole, or the notice that opens a source file."""
    text = content.decode("utf-8", errors="replace")
    if not name.endswith((".h", ".c")):
        return text
    first = re.match(r"\s*(?:/\*.*?\*/|(?://[^\n]*\n)+)", text, re.S)
    if not first:
        sys.exit(f"[third-party] {name} opens with no notice")
    return re.sub(r"(?m)^\s*(?:/\*+/?|\*+/|\*|//+) ?", "", first[0])


def texts_at(part: dict, folder: str, commit: str, repo: str, paths: list[str] | None) -> list[str]:
    where = repository(repo, commit, paths)
    names = git(where, "ls-tree", "-r", "--name-only", "-z", commit, "--", *(paths or []), text=True, encoding="utf-8").stdout.split("\0")
    wanted = set() if folder else set(part.get("texts", []))
    found = []
    for name in names:
        if name in wanted or shared.LICENSE_NAME.match(name.split("/")[0]):
            found.append(name)
    if missing := wanted - set(found):
        sys.exit(f"[third-party] {part['name']} has no {', '.join(sorted(missing))}")
    return [notice_in(name, git(where, "show", f"{commit}:{name}").stdout) for name in found]


def texts_in_tar(path: Path, wanted: list[str]) -> list[str]:
    out = []
    with tarfile.open(path) as tar:
        for member in tar:
            name = member.name.removeprefix("./").split("/", 1)[-1]
            if member.isreg() and (name in wanted or shared.LICENSE_NAME.match(name.split("/")[0])):
                out.append(notice_in(name, tar.extractfile(member).read()))
    return out


def tidy(text: str) -> str:
    return "\n".join(line.rstrip() for line in text.replace("\r\n", "\n").replace("\f", "\n").split("\n")).strip()


def write_licenses() -> None:
    fetch_repositories()
    texts: dict[str, str] = {}
    of: dict[str, list[str]] = {}
    crates: dict[str, list] = {}

    def kept(raw: list[str]) -> list[str]:
        keys = []
        for text in filter(None, map(tidy, raw)):
            # The same license laid out with other line breaks counts once.
            keys.append(hashlib.sha256(" ".join(text.split()).encode()).hexdigest()[:16])
            texts.setdefault(keys[-1], text)
        return list(dict.fromkeys(keys))

    for part in every_part():
        if part.get("recipe"):
            continue
        if "repo" in part:
            raw = [text for folder, repo, commit, paths in pieces(part) for text in texts_at(part, folder, commit, repo, paths)]
        elif "revision" in part:
            folder = subversion(part)
            raw = shared.texts_in(folder) + [notice_in(name, (folder / name).read_bytes()) for name in part.get("texts", [])]
        else:
            raw = texts_in_tar(shared.download(part["url"], part["sha256"]), part.get("texts", []))
        of[identity(part)] = kept(raw)
        if not raw and "license-from" not in part:
            sys.exit(f"[third-party] found no license text for {identity(part)}; name its file under \"texts\"")
        if "cargo" in part:
            crates[identity(part)] = [
                [name, version, license_name, kept(texts_in_tar(path, []))]
                for name, version, license_name, path in linked_crates(part)
            ]
    found = {"of": of, "crates": crates, "texts": dict(sorted(texts.items()))}
    body = json.dumps(found, indent=1, ensure_ascii=False)
    LICENSES.write_text(body + "\n", encoding="utf-8", newline="\n")
    print(f"[third-party] {len(texts)} license texts for {len(of)} components -> {LICENSES}")


# ---------------------------------------------------------------- notices


def bundled_notices() -> str:
    """What the shared notices file says about models and other files that are in no package."""
    text = (ROOT / "src-tauri/THIRD-PARTY-NOTICES.txt").read_text(encoding="utf-8")
    after = text.split("END OF THIRD-PARTY NOTICES", 1)[1].split("\n", 2)[2]
    return after.replace("linked into the Mac app", "linked into the app").strip()


def write_notices(out: Path) -> None:
    v = shared.version()
    collected = json.loads(LICENSES.read_text(encoding="utf-8"))
    gpl = tidy(GPL.read_text(encoding="utf-8"))
    parts = [
        rule(f"Harbor {v} for Windows: license notices"),
        "Harbor's own source code is under the MIT License. This download also contains software\n"
        "under the GNU General Public License (GPL), among it mpv, FFmpeg, x264, x265, Rubber Band\n"
        "and yt-dlp, so the app as a whole is distributed under the GPL, version 3 or later.\n"
        "It comes with NO WARRANTY, to the extent the law allows. You may copy, change and share it\n"
        "under that license, whose full text is below.\n\n"
        "SOURCE CODE. The matching source is offered for download, at no charge, beside the app:\n\n"
        f"  {REPO}/releases/tag/v{v}\n\n"
        f"  - Harbor itself: the tag v{v} ({REPO}/tree/v{v}), with the scripts that build it\n"
        "  - mpv, FFmpeg, yt-dlp and what is built into them, the Rust crates and the JavaScript\n"
        f"    packages: {source_root(v)}.tar on that page\n",
    ]
    texts: dict[str, list[str]] = {}
    for key, title in (("mpv", "mpv"), ("ffmpeg", "FFmpeg"), ("yt-dlp", "yt-dlp")):
        build = BINARIES[key]
        parts.append(rule(f"{title} {build['version']}, and what is built into it"))
        parts.append(f"Files: {SHIPPED[key]}\nBuilt by others, and shipped unchanged: {build['page']}\n\n")
        for part in every_part():
            if key not in part["in"] or part.get("recipe"):
                continue
            parts.append(f"{part['name']} {pinned_version(part)}  [{part['license']}]\n")
            for text in collected["of"][identity(part)]:
                texts.setdefault(collected["texts"][text], []).append(part["name"])
            for name, ver, license_name, keys in collected["crates"].get(identity(part), []):
                parts.append(f"  with the crate {name} {ver}  [{license_name}]\n")
                for text in keys:
                    texts.setdefault(collected["texts"][text], []).append(f"{name} {ver}")
    parts.append(rule("Microsoft Visual C++ runtime"))
    parts.append(
        "Files: msvcp140.dll, msvcp140_1.dll, vcruntime140.dll, vcruntime140_1.dll\n"
        "Copyright (c) Microsoft Corporation. Redistributed unchanged under the Microsoft Visual\n"
        "Studio license terms, as listed in the Visual Studio distributable code list.\n"
    )
    parts.append(rule("Fonts"))
    for path in sorted((ROOT / "src-tauri/fonts").glob("LICENSE-OFL-*.txt")):
        name = path.stem.removeprefix("LICENSE-OFL-")
        parts.append(f"{name}  [OFL-1.1]\n")
        texts.setdefault(tidy(path.read_text(encoding="utf-8")), []).append(name)
    parts += [rule("Models and other parts that are in no package"), bundled_notices(), "\n"]
    for title, items in (("Rust crates", shared.rust_packages(target=TARGET)), ("JavaScript packages", shared.js_packages())):
        parts.append(rule(title))
        for name, ver, license_name, folder in items:
            parts.append(f"{name} {ver}  [{license_name}]\n")
            for text in shared.texts_in(folder):
                texts.setdefault(tidy(text), []).append(f"{name} {ver}")
    parts += [rule("GNU General Public License, version 3"), gpl, "\n"]
    parts.append(rule("Copyright notices and license texts of the components above"))
    for text, owners in texts.items():
        if text.split() != gpl.split():
            parts.append(f"\n{'-' * 80}\n{', '.join(dict.fromkeys(owners))}\n{'-' * 80}\n{text}\n")
    written = "".join(parts)
    if left := TOKEN.findall(written):
        sys.exit(f"[third-party] the notices still hold placeholders: {', '.join(sorted(set(left)))}")
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(written, encoding="utf-8")
    print(f"[third-party] notices -> {out}")


# ---------------------------------------------------------------- source


def source_root(version: str) -> str:
    return f"harbor-v{version}-windows-source"


def readme(version: str) -> str:
    lines = [
        f"Source for what is built into Harbor {version} for Windows.",
        "",
        "Harbor's own source and build scripts are at",
        f"{REPO}/tree/v{version}.",
        "",
        "native/       the source of mpv, FFmpeg, yt-dlp and every library built into them, one file",
        "              each, named after the exact commit or checksum",
        "recipes/      the build scripts, with their patches, that made the shipped programs from it",
        "crates/       the Rust crates that librsvg, rav1e, subrandr and Rust's own library use",
        "rust/         the Rust crates in Harbor itself, as published",
        "javascript/   the JavaScript packages in Harbor itself, as published",
        "windows-sources.json  where each file came from, and which program it is part of",
        "",
        "The builds these sources belong to:",
        "",
        *(f"  {name} {build['version']}: {build['page']}" for name, build in BINARIES.items() if name != "note"),
        "",
        "mpv was built with recipes/mpv-winbuild-cmake after recipes/mpv-winbuild had applied its",
        "patches to it; FFmpeg with recipes/ffmpeg-builds (`./makeimage.sh win64 gpl-shared 9.1`,",
        "then `./build.sh win64 gpl-shared 9.1`); yt-dlp with the scripts in its own archive.",
        "",
    ]
    return "\n".join(lines)


def write_source(out: Path) -> None:
    v = shared.version()
    root = source_root(v)
    out.parent.mkdir(parents=True, exist_ok=True)
    CACHE.mkdir(parents=True, exist_ok=True)
    fetch_repositories()
    with ThreadPoolExecutor(8) as pool:
        list(pool.map(packed_repository, SOURCES["repositories"]))
    intro = CACHE / "README-windows.txt"
    intro.write_text(readme(v), encoding="utf-8", newline="\n")
    crates: set[tuple[str, str, str]] = set()
    with tarfile.open(out, "w") as tar:
        tar.add(intro, f"{root}/README.txt")
        tar.add(SCRIPTS / "windows-sources.json", f"{root}/windows-sources.json")
        for part in every_part():
            folder = "recipes" if part.get("recipe") else "native"
            if "repo" in part:
                path = packed_repository(part)
                name = f"{identity(part)}.tar.gz"
                if "cargo" in part:
                    crates.update(crates_in(lock_of(part)))
            elif "revision" in part:
                name = f"{identity(part)}.tar.gz"
                path = shared.packed(subversion(part), name)
            else:
                path = shared.download(part["url"], part["sha256"])
                name = path.name.split("-", 1)[1]
            tar.add(path, f"{root}/{folder}/{name}")
        for name, version, checksum in sorted(crates):
            tar.add(crate(name, version, checksum), f"{root}/crates/{name}-{version}.crate")
        print(f"[third-party] {len(every_part())} components, {len(crates)} crates they use")
        shared.add_packages(tar, root, TARGET)
    print(f"[third-party] source -> {out} ({out.stat().st_size >> 20} MB)")


def main() -> None:
    # Python on Windows reads and prints in the system's old code page unless told otherwise.
    if os.name == "nt" and not sys.flags.utf8_mode:
        sys.exit(subprocess.run([sys.executable, "-X", "utf8", *sys.argv]).returncode)
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("what", choices=["notices", "source", "licenses"])
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()
    if args.what == "licenses":
        write_licenses()
        return
    if not args.out:
        parser.error("--out is needed")
    (write_notices if args.what == "notices" else write_source)(args.out.resolve())


if __name__ == "__main__":
    main()
