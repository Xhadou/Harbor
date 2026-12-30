#!/usr/bin/env python3
"""Whether an unsigned Harbor.app may be given to everyone. ipa.sh ends with this.

  check-ipa.py APP

Nothing in it may tell who built it or where, stand in for a service or a sign-in, or be a key.
"""

import plistlib
import re
import subprocess
import sys
from pathlib import Path

FOUND = {
    "its development switches": rb"HARBOR_DEVELOPMENT_BUILD|HARBOR_DEV_PASSWORD",
    "the address of a stand-in": rb"(?:127\.0\.0\.1|localhost):\d{2,5}\b",
    # The libraries were built on GitHub's machines, whose folders are nobody's.
    "a personal folder": rb"/(?:Users|home)/(?!runner/)[\w.-]+/|/private/(?:tmp|var)/[\w.-]+/",
    "a private key": rb"-----BEGIN [A-Z ]*PRIVATE KEY-----\s*[A-Za-z0-9+/]{16}|\bgh[pousr]_[A-Za-z0-9]{30,}|\bgithub_pat_\w{30,}|\bsk-[A-Za-z0-9_-]{30,}|\bAKIA[A-Z0-9]{16}\b|\bxox[abp]-[\w-]{20,}",
    "a signing team": rb"com\.apple\.developer\.team-identifier|<key>TeamIdentifier|Apple (?:Development|Distribution): |iPhone (?:Developer|Distribution): ",
}


def main() -> None:
    app = Path(sys.argv[1]).resolve()
    wrong = []
    for name in ("_CodeSignature", "embedded.mobileprovision", "Frameworks", "PlugIns"):
        if (app / name).exists():
            wrong.append(f"{name} is in it")
    if "not signed" not in subprocess.run(["codesign", "-dv", str(app / "Harbor")], capture_output=True, text=True).stderr:
        wrong.append("it is signed")
    files = [p for p in app.rglob("*") if p.is_file()]
    for p in files:
        data = p.read_bytes()
        for what, pattern in FOUND.items():
            wrong += [f"{p.relative_to(app)} holds {what}: {m[:90].decode(errors='replace')}" for m in sorted(set(re.findall(pattern, data)))]
    info = plistlib.loads((app / "Info.plist").read_bytes())
    wrong += [f"{k} is empty" for k, v in info.items() if k.endswith("UsageDescription") and not v.strip()]
    if not (app / "Notices.txt").is_file():
        wrong.append("the licence notices are missing")
    if wrong:
        sys.exit("[check] not for release:\n  " + "\n  ".join(wrong))
    print(f"[check] Harbor {info['CFBundleShortVersionString']} ({info['CFBundleVersion']}): {len(files)} files, {sum(p.stat().st_size for p in files) / 1e6:.0f} MB, unsigned, {'with' if info.get('HarborMalClientId') else 'WITHOUT'} MyAnimeList")


if __name__ == "__main__":
    main()
