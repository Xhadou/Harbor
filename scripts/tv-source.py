#!/usr/bin/env python3
"""Gathers the source of the libraries inside the Harbor TV APK, to attach to its release.

The APK includes GPL code, so a release offers the matching source beside it. Harbor's own
source is the release's tag; this archive holds the rest, for the exact versions the build
packs (read from the notices the build writes). Run from anywhere:

    python3 scripts/tv-source.py

It prints the archive to attach to the `tv-v<version>` release next to the APK.
"""

import os
import re
import shutil
import subprocess
import sys
import tarfile
import urllib.error
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
TV = ROOT / "android-tv"
CACHE = TV / "build" / "source-cache"
MAVEN = ("https://dl.google.com/dl/android/maven2", "https://repo1.maven.org/maven2")
# Maven has no source archive for these, so it comes from the project's repository.
DESUGAR_COMMITS = {"2.1.4": "50d9c1fb3e85fa4c00161525a45484f712c1f003"}
# The sound decoder is compiled from C sources its sources jar doesn't hold: the FFmpeg and
# androidx/media commits that Jellyfin's tag of the same version pins.
FFMPEG_DECODERS = {
    "1.5.0+1": ("b98349b2055a93b2a22381bc1a4c09c229f2b3cb", "df887a942222914836081f868067960eb0149547"),
}


def fetch(url: str, name: str) -> Path | None:
    """The file at `url`, kept as `name`; None if the server has no such file."""
    path = CACHE / name
    if path.is_file():
        return path
    request = urllib.request.Request(url, headers={"User-Agent": "source-archiver"})
    try:
        with urllib.request.urlopen(request, timeout=300) as response, open(f"{path}.part", "wb") as file:
            shutil.copyfileobj(response, file)
    except urllib.error.HTTPError as error:
        if error.code == 404:
            return None
        sys.exit(f"[tv-source] could not fetch {url}: {error}")
    except OSError as error:
        sys.exit(f"[tv-source] could not fetch {url}: {error}")
    os.replace(f"{path}.part", path)
    return path


def libraries() -> list[tuple[str, str, str]]:
    java_home = os.environ.get("JAVA_HOME", "/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home")
    subprocess.run(
        ["./gradlew", "--offline", "-q", ":app:licenceNoticesRelease"],
        cwd=TV, env={**os.environ, "JAVA_HOME": java_home}, check=True,
    )
    listed = next((TV / "app/build/generated/assets/licenceNoticesRelease/licences").glob("* Libraries in this app.txt"))
    return [tuple(line.split(":")) for line in listed.read_text().splitlines() if line.count(":") == 2]


def source_of(group: str, name: str, version: str) -> tuple[Path | None, str]:
    """The source of one library and where it came from."""
    if name == "NewPipeExtractor":
        url = f"https://github.com/TeamNewPipe/NewPipeExtractor/archive/refs/tags/{version}.tar.gz"
    elif name == "nanojson":
        url = f"https://github.com/TeamNewPipe/nanojson/archive/{version}.tar.gz"
    elif name == "desugar_jdk_libs_nio":
        commit = DESUGAR_COMMITS.get(version) or sys.exit(
            f"[tv-source] add the google/desugar_jdk_libs commit for {version} to DESUGAR_COMMITS"
        )
        url = f"https://github.com/google/desugar_jdk_libs/archive/{commit}.tar.gz"
    else:
        file = f"{name}-{version}-sources.jar"
        for repository in MAVEN:
            url = f"{repository}/{group.replace('.', '/')}/{name}/{version}/{file}"
            if found := fetch(url, file):
                return found, url
        return None, ""
    return fetch(url, f"{name}-{version}.tar.gz"), url


def native_sources(name: str, version: str) -> list[tuple[Path, str]]:
    """What else one library is compiled from, beyond its source archive. All of it must be there."""
    if name != "media3-ffmpeg-decoder":
        return []
    commits = FFMPEG_DECODERS.get(version) or sys.exit(f"[tv-source] add the commits for {name} {version} to FFMPEG_DECODERS")
    ffmpeg, media = commits
    tag = version.replace("+", "%2B")
    wanted = [
        (f"https://github.com/FFmpeg/FFmpeg/archive/{ffmpeg}.tar.gz", f"ffmpeg-{ffmpeg[:10]}.tar.gz"),
        (f"https://github.com/jellyfin/jellyfin-androidx-media/archive/refs/tags/v{tag}.tar.gz", f"jellyfin-androidx-media-{version}.tar.gz"),
    ] + [
        (f"https://raw.githubusercontent.com/androidx/media/{media}/libraries/decoder_ffmpeg/src/main/jni/{file}", f"decoder_ffmpeg-{file}")
        for file in ("ffmpeg_jni.cc", "build_ffmpeg.sh", "CMakeLists.txt")
    ]
    return [(fetch(url, file) or sys.exit(f"[tv-source] no source at {url}"), url) for url, file in wanted]


def main() -> None:
    version = re.search(r'versionName = "([^"]+)"', (TV / "app/build.gradle.kts").read_text()).group(1)
    CACHE.mkdir(parents=True, exist_ok=True)
    taken, absent = {}, []
    for group, name, library_version in libraries():
        path, url = source_of(group, name, library_version)
        coordinate = f"{group}:{name}:{library_version}"
        if path:
            taken[coordinate] = (path, url)
        else:
            absent.append(coordinate)
        for extra, extra_url in native_sources(name, library_version):
            taken[f"{coordinate} ({extra.name})"] = (extra, extra_url)
    # Anything under the GPL or the MPL has to be here; the permissive ones are listed if missing.
    required = [c for c in absent if re.search(r"NewPipeExtractor|desugar_jdk_libs|org\.mozilla|org\.jellyfin", c)]
    if required:
        sys.exit("[tv-source] no source found for:\n  " + "\n  ".join(required))

    readme = CACHE / "README.txt"
    readme.write_text(
        f"Source of the libraries in Harbor TV {version}.\n"
        f"Harbor's own source, with the build scripts, is the tag tv-v{version} of\n"
        "https://github.com/Xhadou/Harbor\n\n"
        + "".join(f"{c}\n  {path.name}\n  {url}\n" for c, (path, url) in sorted(taken.items()))
        + ("\nPermissively licensed, with no separate source archive published:\n"
           + "".join(f"  {c}\n" for c in sorted(absent)) if absent else "")
    )
    out = TV / "build" / f"harbor-tv-v{version}-source.tar"
    folder = out.stem
    with tarfile.open(out, "w") as archive:
        archive.add(readme, f"{folder}/README.txt")
        for path in sorted({path for path, _ in taken.values()}):
            archive.add(path, f"{folder}/{path.name}")
    print(f"[tv-source] {len(taken)} libraries, {len(absent)} without a source archive")
    for coordinate in absent:
        print(f"[tv-source]   none for {coordinate}")
    print(out)


if __name__ == "__main__":
    main()
