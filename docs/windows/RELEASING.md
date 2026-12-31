# Releasing Loaf for Windows

The installer is built on GitHub's Windows machine, signed for updating on the owner's Mac, and
published by hand. The Mac's and the TV's releases are not involved.

|                    |                                                                     |
| ------------------ | ------------------------------------------------------------------- |
| Tag of a release   | `win-v<version>`, never marked "latest"                             |
| Installer          | `harbor-v<version>-windows-x64.exe`                                 |
| What the app reads | `latest.json` in the release `win-feed`, always at the same address |
| Update key         | `~/.tauri/harbor-windows-updater.key` on the owner's Mac            |

## Until there is a key

`plugins.updater.pubkey` in `src-tauri/tauri.windows.conf.json` is an empty text. That is on
purpose: without the line the build would take over the key of the shared configuration. A build
with an empty key asks for no update to install (`app_update.rs`). It can still say that a newer
version exists and opens its page.

**Don't publish such a build.** It can never update itself, so everyone who installs it would have
to install the next version by hand. `windows-update-artifacts.sh` refuses it.

## Making the key, once

On the owner's Mac, in the repository's folder (`-w` puts the key outside it):

```sh
pnpm tauri signer generate -p "" -w ~/.tauri/harbor-windows-updater.key
chmod 600 ~/.tauri/harbor-windows-updater.key
```

1. It is a key of its own. Don't copy the Mac's (`harbor-mac-updater.key`): a lost or stolen key
   must not reach the other app.
2. **Copy it to a second place at once**, for example a password manager or a drive kept
   elsewhere. Without it nobody who has the app can ever be updated again.
3. It has no password, like the Mac's. Whoever has the file can send updates to every user.
4. Never put it on GitHub: not in the repository, not as a secret, not in an issue or a log.
5. Put the content of `harbor-windows-updater.key.pub` in `plugins.updater.pubkey` of
   `src-tauri/tauri.windows.conf.json` and commit that. The public half is meant to be seen.

`node --test tests/windows-config.test.mjs` fails if it is not a key or is the Mac's.

## Before the first release, once

- Give GitHub the MyAnimeList id the Mac is built with. It asks for the value (the one after `=` in
  `.env.local`); don't put it in the command. Only a build with full optimisation gets it, and
  that build stops if it is missing:

  ```sh
  gh secret set VITE_MAL_CLIENT_ID --repo Xhadou/Harbor
  ```

- `README.md` says there is no Windows version, and `PRIVACY.md` names the Mac and the TV only.

## A release

1. Raise the version as for the Mac (`package.json`, `src-tauri/tauri.conf.json`,
   `src-tauri/Cargo.toml` and `Cargo.lock`), commit, and push the Windows branch.
2. Run the workflow `windows-build` by hand with **full optimisation**. Every job has to pass; the
   installer job also tries it beside the original Harbor and over
   the last version called Harbor, and the update job goes from one version to the next. GitHub's page has no button for it while the file is not on the default branch, so:

   ```sh
   gh workflow run windows-build.yml --repo Xhadou/Harbor --ref windows-app -f full-optimisation=true
   gh run list --repo Xhadou/Harbor --workflow windows-build.yml --event workflow_dispatch --limit 1
   ```

3. Check out the commit the workflow built, then download its result:

   ```sh
   gh run download <run id> --repo Xhadou/Harbor -n harbor-windows -D ~/Downloads/harbor-windows
   ```

4. Try that installer on a real PC: install, sign in, play something, update from the version
   before it.
5. Sign it and write the feed. Notes are a text file, one point per line:

   ```sh
   sh scripts/windows-update-artifacts.sh ~/Downloads/harbor-windows notes.md
   ```

   It stops if the installer is another app's or another version, if the program inside does not
   carry the update key or looks at another feed, or if the signature would not be accepted. The
   files are in `src-tauri/target/windows-release/`.

6. Make the archive of the matching source, which the notices in the installer promise beside it.
   From the same commit, with Python 3.14 or later; about 1 GB of downloads the first time:

   ```sh
   V=<version>
   cargo fetch --manifest-path src-tauri/Cargo.toml --locked
   python3 scripts/windows-third-party.py source --out "/tmp/harbor-v$V-windows-source.tar"
   ```

7. Publish the release and, straight after it, the feed. Installed apps offer a version as soon as
   its release is public, but can only install what the feed names; until then they open the
   download in the browser. `--latest=false` matters: the Mac app reads its updates from the
   latest one.

   ```sh
   F=src-tauri/target/windows-release
   # The first time only, before the release:
   gh release create win-feed --repo Xhadou/Harbor --latest=false \
     --title "Windows update feed" --notes "Read by Loaf for Windows. Nothing to download here."
   # Every time:
   gh release create "win-v$V" "$F/harbor-v$V-windows-x64.exe" "$F/harbor-v$V-windows-x64.exe.sig" \
     "/tmp/harbor-v$V-windows-source.tar" \
     --repo Xhadou/Harbor --target <commit> --latest=false \
     --title "Loaf for Windows $V" --notes-file <notes.md>
   gh release upload win-feed "$F/latest.json" --clobber --repo Xhadou/Harbor
   cp "$F/latest.json" ~/Downloads/harbor-windows-feed-$V.json   # to take the next one back
   ```

8. Look at both addresses: the Windows feed must name the new version, the Mac's must not have
   changed.

   ```sh
   curl -sL https://github.com/Xhadou/Harbor/releases/download/win-feed/latest.json | head -3
   curl -sL https://github.com/Xhadou/Harbor/releases/latest/download/latest.json | head -3
   ```

To take an update back, both are needed, since apps learn of a version from the list of releases and
install it from the feed. Those who have the new one keep it.

```sh
gh release edit "win-v$V" --draft --repo Xhadou/Harbor
cp ~/Downloads/harbor-windows-feed-<version before>.json /tmp/latest.json
gh release upload win-feed /tmp/latest.json --clobber --repo Xhadou/Harbor
```

The installer has no certificate from Microsoft's list, so Windows says "unrecognised app" the first
time. The download page has to say so.

## mpv, FFmpeg and yt-dlp

`scripts/windows-binaries.json` names each file by address and SHA-256, and
`scripts/windows-sources.json` its source. To take newer versions:

```sh
node scripts/update-windows-pins.mjs          # mpv, FFmpeg and their libraries, from MSYS2
python3 scripts/windows-third-party.py licenses
node scripts/fetch-libmpv.mjs --force         # unpacks them on a Mac and checks nothing is missing
```

The installer of a new version takes away none of the old one's files. If a library is no longer in
the list, or has another name, add a line for the old one to `NSIS_HOOK_POSTINSTALL` in
`src-tauri/installer/hooks.nsh`: `Delete "$INSTDIR\<old name>.dll"`.

`update-windows-pins.mjs` leaves yt-dlp alone: its version, checksum and sources are changed by
hand in both files.

## Beside the original Harbor

The app was called "Harbor for Windows" up to 1.3.2, and the original Harbor may be installed too.
Tauri's installer names things after `productName` and `mainBinaryName`. Ours is a copy of its
template (`src-tauri/installer/installer.nsi`) that keeps the old name in the registry, because
an update looks there for the installation it belongs to. After a newer `@tauri-apps/cli`, take
that version's template and make the same change; `tests/windows-config.test.mjs` asks for it.

|                            | The original      | Ours                                              |
| -------------------------- | ----------------- | ------------------------------------------------- |
| Folder in `%LOCALAPPDATA%` | `Harbor`          | `Loaf`, or `Harbor for Windows` since before Loaf |
| Program                    | `harbor.exe`      | `harbor-windows.exe`                              |
| Uninstall entry            | `Harbor`          | `Loaf`, under the key `Harbor for Windows`        |
| Data                       | `app.harbor`      | `app.harbor.windows`                              |
| Start menu, desktop        | `Harbor`          | `Loaf`                                            |
| Temporary files            | `%TEMP%\harbor-…` | `%TEMP%\Harbor for Windows\`                      |

Links: `harbor-mac://` is always ours. `harbor://` is taken at a start only while no other app has it,
or when switched on in Settings, and `stremio://` only when switched on. Switching off or
uninstalling gives them back.
Videos list Loaf under "Open with" and it never becomes the default by itself.

One thing can't be helped from here: installing, updating or removing the original Harbor ends every
running `mpv.exe`, `ffmpeg.exe`, `ffprobe.exe` and `yt-dlp.exe`, also those ours started.
