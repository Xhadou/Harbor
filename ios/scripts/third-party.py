#!/usr/bin/env python3
"""The licence notices and the source download for the iPhone app.

Its film engine is mpv, FFmpeg and their libraries, linked in as the MPVKit project builds them. Which
those are, and at which version, is read from the build scripts of the MPVKit release that
Package.resolved names, so moving to another one needs only a new run. A library without an entry in
LICENCES stops it.

  notices             writes App/Harbor/Licences/Notices.txt, which the app shows; it is kept in the
                      repository, so that a build needs no network
  check               fails when that text is of another MPVKit than the build's
  source --out FILE   Harbor-iPhone-source.tar, attached to a release: this repository as committed, and
                      the source of everything above at the commit it was built from
"""

import argparse
import importlib.util
import json
import re
import subprocess
import sys
import tarfile
import tempfile
import tomllib
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
NOTICES = ROOT / "ios/App/Harbor/Licences/Notices.txt"
CACHE = ROOT / "ios/DerivedData/third-party"
REPO = "https://github.com/Xhadou/Harbor"

sys.path.insert(0, str(ROOT / "scripts"))
from ported_code import ported  # noqa: E402

spec = importlib.util.spec_from_file_location("mac_third_party", ROOT / "scripts/mac-third-party.py")
mac = importlib.util.module_from_spec(spec)
spec.loader.exec_module(mac)
mac.CACHE = CACHE

LGPL2, LGPL3 = "LGPL-2.1-or-later", "LGPL-3.0-or-later"
# By the name MPVKit's scripts give it: (name, licence, files with the notices, what its build adds of others).
# The last are by name: (licence, files, where the commit is written: a submodule, a file, or a name in DEPS).
KHRONOS = "https://github.com/KhronosGroup"
LICENCES = {
    "libmpv": ("mpv", LGPL2, ["Copyright", "LICENSE.LGPL"], {}),
    "FFmpeg": ("FFmpeg", LGPL3, ["LICENSE.md", "COPYING.LGPLv3", "COPYING.GPLv3", "COPYING.LGPLv2.1"], {}),
    "libass": ("libass", "ISC", ["COPYING"], {}),
    "libfreetype": ("FreeType", "FreeType License", ["docs/FTL.TXT"], {}),
    "libfribidi": ("FriBidi", LGPL2, ["COPYING"], {}),
    "libharfbuzz": ("HarfBuzz", "MIT", ["COPYING"], {}),
    "libunibreak": ("libunibreak", "zlib", ["LICENCE"], {}),
    "libplacebo": ("libplacebo", LGPL2, ["LICENSE"], {
        "fast_float": ("MIT", ["LICENSE-MIT"], "3rdparty/fast_float"),
        "glad": ("MIT", ["LICENSE"], "3rdparty/glad"),
        "Vulkan-Headers": ("Apache-2.0", ["LICENSE.md", "LICENSES/Apache-2.0.txt"], "3rdparty/Vulkan-Headers"),
    }),
    "spirvcross": ("SPIRV-Cross", "Apache-2.0", ["LICENSE"], {}),
    "libdovi": ("libdovi", "MIT", ["dolby_vision/LICENSE"], {}),
    "vulkan": ("MoltenVK", "Apache-2.0", ["LICENSE"], {
        "cereal": ("BSD-3-Clause", ["LICENSE"], "https://github.com/USCiLab/cereal"),
        "SPIRV-Cross": ("Apache-2.0", ["LICENSE"], f"{KHRONOS}/SPIRV-Cross"),
        "SPIRV-Headers": ("MIT", ["LICENSE"], f"{KHRONOS}/SPIRV-Headers"),
        "SPIRV-Tools": ("Apache-2.0", ["LICENSE"], f"{KHRONOS}/SPIRV-Tools"),
        "Vulkan-Headers": ("Apache-2.0", ["LICENSE.md", "LICENSES/Apache-2.0.txt"], f"{KHRONOS}/Vulkan-Headers"),
    }),
    "libshaderc": ("shaderc", "Apache-2.0", ["LICENSE"], {
        "glslang": ("BSD-3-Clause, MIT, Apache-2.0", ["LICENSE.txt"], f"{KHRONOS}/glslang"),
        "SPIRV-Headers": ("MIT", ["LICENSE"], f"{KHRONOS}/SPIRV-Headers"),
        "SPIRV-Tools": ("Apache-2.0", ["LICENSE"], f"{KHRONOS}/SPIRV-Tools"),
    }),
    "lcms2": ("Little CMS", "MIT", ["LICENSE"], {}),
    "gnutls": ("GnuTLS", LGPL2, ["COPYING.LESSERv2"], {
        "libtasn1": (LGPL2, ["COPYING.LESSERv2"], "devel/libtasn1"),
        # GnuTLS builds in its libunistring.
        "gnulib": ("LGPL-2.1-or-later, LGPL-3.0-or-later", ["COPYING"], "gnulib"),
    }),
    "nettle": ("Nettle", LGPL3, ["COPYING.LESSERv3", "COPYINGv3"], {}),
    "gmp": ("GMP", LGPL3, ["COPYING.LESSERv3", "COPYINGv3"], {}),
    "openssl": ("OpenSSL", "Apache-2.0", ["LICENSE.txt"], {}),
    "libdav1d": ("dav1d", "BSD-2-Clause", ["COPYING"], {}),
    "libuavs3d": ("uavs3d", "BSD-3-Clause", ["COPYING"], {}),
    "libuchardet": ("uchardet", "MPL-1.1 or GPL-2.0-or-later or LGPL-2.1-or-later", ["COPYING"], {}),
    "libbluray": ("libbluray", LGPL2, ["COPYING"], {"libudfread": (LGPL2, ["COPYING"], "contrib/libudfread")}),
}  # fmt: skip


def fail(why: str) -> None:
    sys.exit(f"[third-party] {why}")


def git(folder: Path, *args: str) -> str:
    return subprocess.run(["git", "-C", str(folder), *args], check=True, capture_output=True).stdout.decode(errors="replace")


class Source:
    """A repository at the commit something was built from."""

    def __init__(self, name: str, licence: str, url: str, ref: str, texts: list[str], version: str = "", before: str | None = None):
        self.name, self.licence, self.url, self.version = name, licence, url.removesuffix(".git"), version
        self.folder = CACHE / "git" / re.sub(r"\W+", "-", f"{self.url.split('//')[1]}-{ref}")
        if not (self.folder / "ready").is_file():
            self.folder.mkdir(parents=True, exist_ok=True)
            git(self.folder, "init", "-q", "--bare")
            git(self.folder, "fetch", "-q", *([] if before else ["--depth", "1"]), url, ref)
            commit = git(self.folder, "rev-list", "-1", *([f"--before={before}"] if before else []), "FETCH_HEAD").strip()
            (self.folder / "ready").write_text(commit)
        self.commit = (self.folder / "ready").read_text()
        self.texts = [self.read(t) for t in texts]

    def read(self, path: str) -> str:
        return git(self.folder, "show", f"{self.commit}:{path}")

    def link(self, path: str) -> tuple[str, str]:
        """The address and the commit of a submodule."""
        commit = git(self.folder, "ls-tree", self.commit, path).split()[2]
        for part in re.split(r"^\[submodule", self.read(".gitmodules"), flags=re.M):
            if re.search(rf"^\s*path = {re.escape(path)}\s*$", part, re.M):
                return re.search(r"^\s*url = (\S+)", part, re.M)[1], commit
        fail(f"{self.name} has no submodule {path}")

    def packed(self) -> Path:
        path = CACHE / f"{self.folder.name}.tar.gz"
        if not path.is_file():
            git(self.folder, "archive", "--format=tar.gz", f"--prefix={self.name}-{self.commit[:12]}/", "-o", str(path), self.commit)
        return path


def pinned() -> tuple[str, str, str]:
    pins = json.loads((ROOT / "ios/Package.resolved").read_text())["pins"]
    if [p["identity"] for p in pins] != ["mpvkit"]:
        fail("Package.resolved names packages this script doesn't know")
    return pins[0]["location"], pins[0]["state"]["version"], pins[0]["state"]["revision"]


def number(tag: str) -> str:
    """"VER-2-14-3" is 2.14.3."""
    return re.search(r"\d+(?:[._-]\d+)*", tag)[0].replace("_", ".").replace("-", ".")


def cases(script: str, name: str) -> dict[str, str]:
    """What `var <name>` of a build script's libraries answers."""
    part = re.split(r"\n    var ", script.split(f"var {name}", 1)[1])[0]
    return dict(re.findall(r'case \.(\w+):[^\n]*\n(?:\s*//[^\n]*\n)*\s*return "([^"]+)"', part))


def builds() -> tuple[list[Source], list[Source], str]:
    """MPVKit's repositories with the scripts and patches, what they built, and the address of libdovi's file."""
    url, version, revision = pinned()
    kit = Source("MPVKit", LGPL3, url, revision, ["LICENSE"], version)
    package = kit.read("Package.swift")
    # The product the app takes, not its GPL sister.
    named = re.findall(r'"([^"]+)"', "".join(re.search(rf'name: "{t}",\s*dependencies: \[(.*?)\n            \]', package, re.S)[1] for t in ("_MPVKit", "_FFmpeg")))
    files = {n: (u, c) for n, u, c in re.findall(r'name: "([^"]+)",\s*url: "([^"]+)",\s*checksum: "([^"]+)"', package) if n in named and n != "Libluajit"}
    if any(n.endswith("-GPL") for n in files):
        fail("the build takes GPL parts of MPVKit")
    scripts, built = [kit], []
    for address in sorted({u.rsplit("/", 1)[0] for u, _ in files.values()}):
        repo, tag = address.split("/releases/download/")
        script = kit if repo.endswith("/MPVKit") else Source(repo.split("/")[-1], "MPVKit's", repo, f"refs/tags/{tag}", [], tag)
        if script is not kit:
            scripts.append(script)
        code = script.read("Sources/BuildScripts/XCFrameworkBuild/main.swift")
        versions, urls = cases(code, "version"), cases(code, "url")
        for key, ref in versions.items():
            if "github.com/mpvkit/" in urls.get(key, "github.com/mpvkit/"):
                continue  # built by another of these
            if key not in LICENCES:
                fail(f"{key} is new in MPVKit: add its licence")
            name, licence, texts, inside = LICENCES[key]
            if "pullLatestVersion = true" in code:  # built from what was newest on that day
                day = git(script.folder, "log", "-1", "--format=%cI", script.commit).strip()
                whole = Source(name, licence, urls[key], "HEAD", texts, f"as of {day[:10]}", before=day)
            else:
                whole = Source(name, licence, urls[key], f"refs/tags/{ref}", texts, number(ref))
            built.append(whole)
            for part, (part_licence, part_texts, at) in inside.items():
                if not at.startswith("https"):
                    link, commit = whole.link(at)
                elif key == "vulkan":
                    link, commit = at, whole.read(f"ExternalRevisions/{part}_repo_revision").strip()
                else:
                    link, commit = at, re.search(rf"'{part.lower().replace('-', '_')}_revision': '(\w+)'", whole.read("DEPS"))[1]
                built.append(Source(part, part_licence, link, commit, part_texts, f"in {name}"))
    return scripts, built, files["Libdovi"]


def crates(built: list[Source], file: tuple[str, str]) -> list[tuple[str, str, str, list[str], Path]]:
    """libdovi's Rust packages: what it asks for, and what its file shows of the standard library's own."""
    dovi = next(s for s in built if s.name == "libdovi")
    found = set()
    with tempfile.TemporaryDirectory() as folder:
        with tarfile.open(dovi.packed()) as tar:
            tar.extractall(folder, filter="data")
        manifest = next(Path(folder).glob("*/dolby_vision/Cargo.toml"))
        meta = json.loads(subprocess.run(
            ["cargo", "metadata", "--format-version", "1", "--features", "capi", "--filter-platform", "aarch64-apple-ios", "--manifest-path", str(manifest)],
            check=True, capture_output=True, text=True, cwd=folder).stdout)  # fmt: skip
    nodes = {n["id"]: n for n in meta["resolve"]["nodes"]}
    queue, seen = [meta["resolve"]["root"]], set()
    while queue:
        node = queue.pop()
        if node not in seen:
            seen.add(node)
            queue += [d["pkg"] for d in nodes[node]["deps"] if any(k["kind"] is None for k in d["dep_kinds"])]
    found = {(p["name"], p["version"]) for p in meta["packages"] if p["id"] in seen and p["source"]}
    with zipfile.ZipFile(mac.download(*file)) as archive:
        library = archive.read("Libdovi.xcframework/ios-arm64/Libdovi.framework/Libdovi")
    found |= {(a.decode(), b.decode()) for a, b in re.findall(rb"registry/src/[^/]+/([\w-]+?)-(\d[\w.+-]*)/", library)}
    out = []
    for name, version in sorted(found):
        path = mac.download(f"https://static.crates.io/crates/{name}/{name}-{version}.crate", None)
        with tarfile.open(path) as tar:
            files = {m.name.split("/", 1)[1]: m for m in tar.getmembers() if m.isfile()}
            read = lambda n: tar.extractfile(files[n]).read().decode(errors="replace")  # noqa: E731
            licence = tomllib.loads(read("Cargo.toml"))["package"].get("license", "see its text")
            out.append((name, version, licence, [read(n) for n in sorted(files) if "/" not in n and mac.LICENSE_NAME.match(n)], path))
    return out


# ---------------------------------------------------------------- the two files


HEAD = """Harbor for iPhone: licence notices

Harbor's own source code is under the MIT License. The app also contains the software named below, linked into it. mpv, FFmpeg and several of their libraries are under the GNU Lesser General Public License (LGPL). You may change them and build the app again with your own; everything needed for it is in the source download. Nothing in the app is under the GPL alone: that text is here because version 3 of the LGPL is written as an addition to it.

This software comes with no warranty, to the extent the law allows.

SOURCE CODE
The matching source is offered for download, at no charge, on the page the app itself is on. That page is named after the version you see under Settings, About:
{repo}/releases (ios-v and the version)
The file is Harbor-iPhone-source.tar. It holds Harbor and all libraries named here.

Portions of this software are copyright (C) The FreeType Project (www.freetype.org). All rights reserved.
This software is based in part on the work of the Independent JPEG Group, as far as FFmpeg and mpv use it.
"""


def write_notices() -> None:
    _, version, revision = pinned()
    scripts, built, dovi = builds()
    rust = crates(built, dovi)
    parts = [HEAD.format(repo=REPO), f"BUILT BY MPVKIT {version}\n{scripts[0].url}\n{revision}\n", "LIBRARIES\n"]
    texts: dict[str, list[str]] = {}
    for s in [scripts[0], *built]:
        label = f"{s.name} {s.version}"
        parts.append(f"{label}\n{s.licence}\n{s.url}\n{s.commit}\n")
        for t in s.texts:
            texts.setdefault(t.strip(), []).append(label)
    parts.append("RUST PACKAGES IN LIBDOVI\n")
    parts.append("The Rust standard library\nMIT or Apache-2.0\nhttps://github.com/rust-lang/rust\n")
    base = "https://raw.githubusercontent.com/rust-lang/rust/1.92.0"
    for name in ("COPYRIGHT", "LICENSE-MIT"):
        texts.setdefault(mac.download(f"{base}/{name}", None).read_text().strip(), []).append("The Rust standard library")
    for name, ver, licence, own, _ in rust:
        parts.append(f"{name} {ver}\n{licence}\nhttps://crates.io/crates/{name}/{ver}\n")
        for t in own:
            texts.setdefault(t.strip(), []).append(f"{name} {ver}")
    parts.append("PARTS OF HARBOR'S OWN FILES TAKEN OVER FROM OTHER PROJECTS\n")
    for name, ver, licence, page, what, text in ported():
        parts.append(f"{name} {ver}\n{licence}\n{what}\n{page}\n")
        texts.setdefault(text, []).append(f"{name} {ver}")
    parts.append("NOTICES AND LICENCE TEXTS\n")
    for text, owners in texts.items():
        parts.append("\n".join(f"[{o}]" for o in dict.fromkeys(owners)) + f"\n\n{text}\n")
    NOTICES.write_text("\n".join(parts).replace("\r\n", "\n").replace("\f", ""))
    print(f"[third-party] {len(built)} libraries, {len(rust)} Rust packages -> {NOTICES} ({NOTICES.stat().st_size >> 10} KB)")


def check() -> None:
    _, version, revision = pinned()
    if f"BUILT BY MPVKIT {version}\n" not in (text := NOTICES.read_text()) or revision not in text:
        fail(f"the licence notices are not those of MPVKit {version}: run ios/scripts/third-party.py notices")
    if missing := [p[0] for p in ported() if f"[{p[0]} {p[1]}]" not in text]:
        fail(f"the licence notices don't name {', '.join(missing)}: run ios/scripts/third-party.py notices")


README = """Source of Harbor for iPhone {version}.

harbor/      this version of Harbor, as committed ({commit})
libraries/   what is linked into the app, each at the commit it was built from
mpvkit/      the scripts and patches of the MPVKit project, which built those libraries
rust/        the Rust packages in libdovi, as published. The Rust standard library is its own, unchanged:
             https://github.com/rust-lang/rust

To build the app: unpack harbor/ and run ios/scripts/ipa.sh, on a Mac with Xcode. It takes the libraries
as MPVKit has built them. To use your own, build them with the scripts in mpvkit/ (`make build
platform=ios`) and name the files this makes in the Package.swift of mpvkit/MPVKit-..., as its README
shows. Then let harbor's ios/Package.swift take that folder: .package(path: "...").
"""


def write_source(out: Path) -> None:
    if git(ROOT, "status", "--porcelain", "--untracked-files=no").strip():
        fail("there are changes that aren't committed, so the source would not be the app's")
    check()
    version = re.search(r"MARKETING_VERSION = ([\d.]+);", (ROOT / "ios/HarborPhone.xcodeproj/project.pbxproj").read_text())[1]
    commit = git(ROOT, "rev-parse", "HEAD").strip()
    scripts, built, dovi = builds()
    root = "Harbor-iPhone-source"
    out.parent.mkdir(parents=True, exist_ok=True)
    CACHE.mkdir(parents=True, exist_ok=True)
    readme, own = CACHE / "README.txt", CACHE / f"harbor-{version}.tar.gz"
    readme.write_text(README.format(version=version, commit=commit))
    git(ROOT, "archive", "--format=tar.gz", f"--prefix=harbor-{version}/", "-o", str(own), commit)
    with tarfile.open(out, "w", format=tarfile.PAX_FORMAT) as tar:
        # Not whose Mac it was made on.
        plain = lambda i: (setattr(i, "uname", ""), setattr(i, "gname", ""), setattr(i, "uid", 0), setattr(i, "gid", 0), i)[-1]  # noqa: E731
        put = lambda path, name: tar.add(path, f"{root}/{name}", filter=plain)  # noqa: E731
        put(readme, "README.txt")
        put(own, f"harbor/{own.name}")
        for folder, all_ in (("mpvkit", scripts), ("libraries", {s.folder: s for s in built}.values())):
            for s in all_:
                put(s.packed(), f"{folder}/{s.name}-{s.commit[:12]}.tar.gz")
        for *_, path in crates(built, dovi):
            put(path, f"rust/{path.name.split('-', 1)[1]}")
    print(f"[third-party] source -> {out} ({out.stat().st_size >> 20} MB)")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("what", choices=["notices", "check", "source"])
    parser.add_argument("--out", type=Path, default=ROOT / "ios/build/Harbor-iPhone-source.tar")
    args = parser.parse_args()
    {"notices": write_notices, "check": check, "source": lambda: write_source(args.out.resolve())}[args.what]()


if __name__ == "__main__":
    main()
