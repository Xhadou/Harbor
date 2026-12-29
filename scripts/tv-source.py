#!/usr/bin/env python3
"""Gathers the source of the libraries inside a Harbor Android APK, to attach to its release.

The APK includes GPL code, so a release offers the matching source beside it. Harbor's own
source is the release's tag; this archive holds the rest, for the exact versions the build
packs (read from the notices the build writes). Run from anywhere:

    python3 scripts/tv-source.py              # Harbor TV
    python3 scripts/tv-source.py --app phone  # Harbor for Android phones

It prints the archive to attach to the `tv-v<version>` or `android-v<version>` release next to the APK.
"""

import argparse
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
    "1.8.0+1": ("d388c347d41e4eb516dec05910551c5461e65615", "b7bbc6e2bc3e45ff3ed99884c114c50f03bba5c9"),
}
# The subtitle drawer's library is compiled from C sources its sources jar doesn't hold: what
# peerless2012/libass-android's tag of the same version builds, through libass-cmake's submodules.
LIBASS = {
    "0.5.1": (
        ("peerless2012/libass-android", "504f64a325059ab5188c4c9d0eddc99c9356a23a"),
        ("peerless2012/libass-cmake", "d3f00a43ca66e42a2c34de964b1a7dbbfa9dbc8b"),
        ("libass/libass", "bbb3c7f1570a4a021e52683f3fbdf74fe492ae84"),
        ("fribidi/fribidi", "68162babff4f39c4e2dc164a5e825af93bda9983"),
        ("harfbuzz/harfbuzz", "c3fcbffa651cea70400552f2a8bd695ad11023c1"),
        ("adah1972/libunibreak", "304585d8e2d63187507368d612c3d5fff1486368"),
        ("libexpat/libexpat", "f9a3eeb3e09fbea04b1c451ffc422ab2f1e45744"),
        ("freetype/freetype", "42608f77f20749dd6ddc9e0536788eaad70ea4b5"),
        ("fontconfig/fontconfig", "daa175d234b8a362eedd4c18c33537cc2d19cd98"),
    ),
}
# These two are not on GitHub.
FREEDESKTOP = {"freetype/freetype", "fontconfig/fontconfig"}
# Each app: its Gradle module, what its release tags and files start with, and its name.
APPS = {"tv": ("app", "tv", "harbor-tv", "Harbor TV"), "phone": ("phone", "android", "harbor-android", "Harbor for Android phones")}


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


def libraries(module: str) -> list[tuple[str, str, str]]:
    java_home = os.environ.get("JAVA_HOME", "/opt/homebrew/opt/openjdk@17/libexec/openjdk.jdk/Contents/Home")
    subprocess.run(
        ["./gradlew", "--offline", "-q", f":{module}:licenceNoticesRelease"],
        cwd=TV, env={**os.environ, "JAVA_HOME": java_home}, check=True,
    )
    listed = next((TV / module / "build/generated/assets/licenceNoticesRelease/licences").glob("* Libraries in this app.txt"))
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
    if name == "ass-kt":
        parts = LIBASS.get(version) or sys.exit(f"[tv-source] add the commits for libass-android {version} to LIBASS")
        wanted = []
        for project, commit in parts:
            short = project.split("/")[1]
            url = (
                f"https://gitlab.freedesktop.org/{project}/-/archive/{commit}/{short}-{commit}.tar.gz"
                if project in FREEDESKTOP
                else f"https://github.com/{project}/archive/{commit}.tar.gz"
            )
            wanted.append((url, f"{short}-{commit[:10]}.tar.gz"))
        return [(fetch(url, file) or sys.exit(f"[tv-source] no source at {url}"), url) for url, file in wanted]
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
    parser = argparse.ArgumentParser(description="Gathers the source of the libraries inside a Harbor Android APK.")
    parser.add_argument("--app", choices=APPS, default="tv")
    module, tag, files, name_of_app = APPS[parser.parse_args().app]
    version = re.search(r'versionName = "([^"]+)"', (TV / module / "build.gradle.kts").read_text()).group(1)
    CACHE.mkdir(parents=True, exist_ok=True)
    taken, absent = {}, []
    for group, name, library_version in libraries(module):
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
        f"Source of the libraries in {name_of_app} {version}.\n"
        f"Harbor's own source, with the build scripts, is the tag {tag}-v{version} of\n"
        "https://github.com/Xhadou/Harbor\n\n"
        + "".join(f"{c}\n  {path.name}\n  {url}\n" for c, (path, url) in sorted(taken.items()))
        + ("\nPermissively licensed, with no separate source archive published:\n"
           + "".join(f"  {c}\n" for c in sorted(absent)) if absent else "")
    )
    out = TV / "build" / f"{files}-v{version}-source.tar"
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
