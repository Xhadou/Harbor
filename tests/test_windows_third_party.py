"""The Windows notices and source list, without the network and without cargo."""

import contextlib
import importlib.util
import io
import json
import tarfile
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

SCRIPTS = Path(__file__).resolve().parents[1] / "scripts"
spec = importlib.util.spec_from_file_location("windows_third_party", SCRIPTS / "windows-third-party.py")
windows = importlib.util.module_from_spec(spec)
spec.loader.exec_module(windows)

LOCK = """
version = 4

[[package]]
name = "app"
version = "0.1.0"
dependencies = ["drawing 2.0.0", "harness", "sandbox"]

[[package]]
name = "drawing"
version = "1.0.0"
source = "registry+https://github.com/rust-lang/crates.io-index"
checksum = "aa"

[[package]]
name = "drawing"
version = "2.0.0"
source = "registry+https://github.com/rust-lang/crates.io-index"
checksum = "bb"

[[package]]
name = "harness"
version = "3.0.0"
source = "registry+https://github.com/rust-lang/crates.io-index"
checksum = "cc"

[[package]]
name = "sandbox"
version = "4.0.0"
source = "registry+https://github.com/rust-lang/crates.io-index"
checksum = "dd"
"""


@contextlib.contextmanager
def refusal(test: unittest.TestCase, words: str):
    with test.assertRaises(SystemExit) as caught:
        yield
    test.assertIn(words, str(caught.exception))


class ManifestTests(unittest.TestCase):
    def test_every_source_is_pinned_and_belongs_to_a_shipped_program(self):
        for part in windows.every_part():
            with self.subTest(part["name"]):
                self.assertTrue(part["in"])
                self.assertLessEqual(set(part["in"]), set(windows.PROGRAMS))
                self.assertTrue(part.get("license") or part.get("recipe"))
                for piece in [part, *part.get("submodules", [])]:
                    if "repo" in piece:
                        self.assertRegex(piece["commit"], r"^[0-9a-f]{40}$")
                    else:
                        self.assertRegex(piece["sha256"], r"^[0-9a-f]{64}$")

    def test_no_two_sources_share_a_file_name(self):
        names = [windows.identity(part) for part in windows.every_part()]
        self.assertEqual(len(names), len(set(names)))

    def test_every_shipped_package_has_the_source_of_its_version(self):
        versions = {name: part["version"] for part in windows.every_part() for name in part.get("packages", [])}
        pinned = {name: package["version"] for name, package in windows.PACKAGES.items()}
        self.assertEqual(versions, pinned)
        (ytdlp,) = [part for part in windows.every_part() if part["name"] == "yt-dlp"]
        self.assertEqual(ytdlp["version"], windows.BINARIES["yt-dlp"]["version"])
        self.assertIn(f"/{ytdlp['version']}/", windows.BINARIES["yt-dlp"]["url"])

    def test_license_texts_were_collected_for_exactly_these_sources(self):
        collected = json.loads(windows.LICENSES.read_text(encoding="utf-8"))
        wanted = {windows.identity(part) for part in windows.every_part() if not part.get("recipe")}
        self.assertEqual(set(collected["of"]), wanted)
        used = {key for keys in collected["of"].values() for key in keys}
        used |= {key for crates in collected["crates"].values() for crate in crates for key in crate[3]}
        self.assertEqual(used, set(collected["texts"]))
        for part in windows.every_part():
            if not part.get("recipe"):
                self.assertTrue(collected["of"][windows.identity(part)], part["name"])


class ParsingTests(unittest.TestCase):
    def test_crates_come_with_their_checksums(self):
        self.assertEqual(windows.crates_in(LOCK)[0], ("drawing", "1.0.0", "aa"))
        self.assertEqual(len(windows.crates_in(LOCK)), 4)

    def test_a_crate_from_elsewhere_or_without_a_checksum_is_refused(self):
        with refusal(self, "no checksum"):
            windows.crates_in(LOCK.replace('checksum = "cc"\n', ""))
        with refusal(self, "by hand"):
            windows.crates_in(LOCK.replace("registry+https://github.com/rust-lang/crates.io-index", "git+https://a.b/c"))

    def test_only_crates_that_reach_a_windows_program_are_named(self):
        manifests = {
            "app": {
                "dependencies": {"paint": {"package": "drawing"}},
                "dev-dependencies": {"harness": "3"},
                "target": {
                    'cfg(target_os = "linux")': {"dependencies": {"sandbox": "4"}},
                    "cfg(windows)": {"dependencies": {}},
                },
            }
        }
        found = windows.crates_linked(LOCK, "app", lambda package: manifests.get(package["name"], {}))
        self.assertEqual(found, [("drawing", "2.0.0", "bb")])

    def test_a_source_file_gives_only_the_notice_it_opens_with(self):
        code = b"/*\n * Copyright (c) Someone\n *\n * Some terms.\n */\n\nint main;\n"
        self.assertEqual(windows.tidy(windows.notice_in("a.h", code)), "Copyright (c) Someone\n\nSome terms.")
        self.assertEqual(windows.notice_in("COPYING", b"/* whole */ file"), "/* whole */ file")
        with refusal(self, "no notice"):
            windows.notice_in("a.c", b"int main;\n")


class ChecksumTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.base = Path(folder.name)

    def test_a_download_with_another_checksum_is_refused_and_removed(self):
        with patch.object(windows.shared, "CACHE", self.base / "cache"):
            source = self.base / "library-1.0.tar.gz"
            source.write_bytes(b"not what was pinned")
            with refusal(self, "checksum mismatch"):
                windows.shared.download(source.as_uri(), "0" * 64)
            self.assertEqual(list((self.base / "cache").iterdir()), [])


class NoticesTests(unittest.TestCase):
    def written(self) -> str:
        crate, script = Path(tempfile.mkdtemp()), Path(tempfile.mkdtemp())
        self.addCleanup(windows.shutil.rmtree, crate)
        self.addCleanup(windows.shutil.rmtree, script)
        (crate / "LICENSE-MIT").write_text("Copyright of the crate")
        with (
            tempfile.TemporaryDirectory() as folder,
            patch.object(windows.shared, "rust_packages", lambda *a, **k: [("tokio", "1.2.3", "MIT", crate)]),
            patch.object(windows.shared, "js_packages", lambda: [("hls.js", "4.5.6", "Apache-2.0", script)]),
            contextlib.redirect_stdout(io.StringIO()),
        ):
            out = Path(folder) / "licenses" / "windows-app.txt"
            windows.write_notices(out)
            return out.read_text(encoding="utf-8")

    def test_the_notices_name_what_ships_and_leave_no_placeholder(self):
        text = self.written()
        self.assertIsNone(windows.TOKEN.search(text.split("Copyright notices and license texts")[0]))
        for name in windows.BINARIES["msys2"]["absent"]:
            self.assertIn(name, text)
        self.assertNotIn("Mac", text.split("Models and other parts")[0])
        for package in windows.PACKAGES.values():
            self.assertIn(package["version"], text)
            for file in package["files"]:
                self.assertIn(file, text)
        self.assertIn(f"yt-dlp {windows.BINARIES['yt-dlp']['version']}", text)
        self.assertIn("vcruntime140.dll", text)
        self.assertIn(f"/releases/tag/win-v{windows.shared.version()}\n", text)
        for words in ("tokio 1.2.3", "Copyright of the crate", "hls.js 4.5.6", "Silero VAD model", "SIL OPEN FONT LICENSE", "names of its contributors \nmay not"):
            self.assertIn(words, text)

    def test_a_leftover_placeholder_stops_the_build(self):
        with patch.object(windows, "bundled_notices", lambda: "Version: @FFMPEG_VERSION@"):
            with refusal(self, "@FFMPEG_VERSION@"):
                self.written()


class SourceTests(unittest.TestCase):
    def test_the_archive_is_named_like_the_mac_one(self):
        self.assertEqual(windows.source_root("1.2.3"), "harbor-v1.2.3-windows-source")
        self.assertIn("/tree/win-v1.2.3", windows.readme("1.2.3"))

    def test_a_source_package_is_read_through_the_archives_in_it(self):
        def packed(entries: dict[str, bytes], mode: str) -> bytes:
            out = io.BytesIO()
            with tarfile.open(fileobj=out, mode=mode) as tar:
                for name, content in entries.items():
                    member = tarfile.TarInfo(name)
                    member.size = len(content)
                    tar.addfile(member, io.BytesIO(content))
            return out.getvalue()

        inner = packed({"lib-1/COPYING": b"Terms", "lib-1/Cargo.lock": b"lock", "lib-1/a/Cargo.toml": b"[package]"}, "w:gz")
        package = packed({"mingw-w64-lib/PKGBUILD": b"build() {}", "mingw-w64-lib/lib-1.tar.gz": inner}, "w")
        with tempfile.TemporaryDirectory() as folder:
            path = Path(folder) / "mingw-w64-lib-1-1.src.tar.zst"
            path.write_bytes(package)
            part = {"name": "lib", "url": "u", "sha256": "0" * 64, "cargo": {"lock": "Cargo.lock"}}
            with patch.object(windows.shared, "download", lambda *_: path):
                self.assertEqual(windows.texts_in_download(part), ["Terms"])
                self.assertEqual(windows.cargo_files(part), {"Cargo.lock": "lock", "a/Cargo.toml": "[package]"})

    def test_the_archive_holds_the_crates_of_every_component_written_in_rust(self):
        def lock(crate: str) -> str:
            return f'[[package]]\nname = "{crate}"\nversion = "1.0.0"\nsource = "registry+x"\nchecksum = "aa"\n'

        at_a_commit = {"name": "one", "repo": "r", "commit": "c" * 40, "cargo": {}}
        as_a_file = {"name": "two", "url": "u", "sha256": "d" * 64, "cargo": {}}
        with tempfile.TemporaryDirectory() as base:
            file = Path(base) / "0123-file"
            file.write_bytes(b"x")
            with (
                patch.object(windows, "CACHE", Path(base)),
                patch.object(windows, "every_part", lambda: [at_a_commit, as_a_file]),
                patch.object(windows, "fetch_repositories", lambda: None),
                patch.object(windows, "packed_repository", lambda _: file),
                patch.object(windows, "lock_of", lambda part: lock(f"crate-of-{part['name']}")),
                patch.object(windows, "crate", lambda *_: file),
                patch.object(windows.shared, "download", lambda *_: file),
                patch.object(windows.shared, "add_packages", lambda *_: None),
                contextlib.redirect_stdout(io.StringIO()),
            ):
                windows.write_source(Path(base) / "source.tar")
            with tarfile.open(Path(base) / "source.tar") as tar:
                names = tar.getnames()
        for name in ("crate-of-one-1.0.0.crate", "crate-of-two-1.0.0.crate"):
            self.assertTrue(any(entry.endswith(f"/crates/{name}") for entry in names), name)

    def test_a_component_is_packed_with_its_submodules_in_place(self):
        with tempfile.TemporaryDirectory() as base:
            commits = {}
            for name in ("outer", "inner"):
                folder = Path(base) / name
                folder.mkdir()
                (folder / f"{name}.c").write_text(name)
                (folder / "docs").mkdir()
                (folder / "docs/manual.txt").write_text(f"about {name}")
                windows.git(folder, "init", "--quiet")
                windows.git(folder, "add", ".")
                author = ["-c", "user.name=t", "-c", "user.email=t@example.org", "-c", "commit.gpgsign=false"]
                windows.git(folder, *author, "commit", "-qm", name)
                commits[name] = windows.git(folder, "rev-parse", "HEAD", text=True).stdout.strip()
            part = {"name": "lib", "repo": "outer", "commit": commits["outer"]}
            part["submodules"] = [{"path": "third_party/inner", "repo": "inner", "commit": commits["inner"]}]
            with (
                patch.object(windows, "repository", lambda repo, *_: Path(base) / repo),
                patch.object(windows, "CACHE", Path(base)),
            ):
                path = windows.packed_repository(part)
                some = windows.packed_repository({**part, "name": "some", "paths": ["docs"], "submodules": []})
            with tarfile.open(some) as tar:
                (member,) = tar.getmembers()
                self.assertEqual(member.name, f"some-{commits['outer'][:12]}/docs/manual.txt")
                self.assertEqual(tar.extractfile(member).read(), b"about outer")
            root = f"lib-{commits['outer'][:12]}"
            self.assertTrue(path.name.endswith(f"-{root}.tar.gz"))
            with tarfile.open(path) as tar:
                files = {member.name for member in tar if member.isreg()}
        self.assertEqual(files, {
            f"{root}/outer.c",
            f"{root}/docs/manual.txt",
            f"{root}/third_party/inner/inner.c",
            f"{root}/third_party/inner/docs/manual.txt",
        })


if __name__ == "__main__":
    unittest.main()
