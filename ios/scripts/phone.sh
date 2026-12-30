#!/bin/sh
# Builds Harbor, signs it with the Apple ID Xcode is signed in with, and puts it on the iPhone that is
# plugged in (or on the same Wi-Fi, once paired):
#   ios/scripts/phone.sh          builds, installs and opens it
#   ios/scripts/phone.sh --logs   the same, then prints what the app says until Control-C
# With a free Apple ID the app opens for 7 days; running this again starts them anew and keeps its data.
set -e
cd "$(dirname "$0")/.."
list=$(mktemp); trap 'rm -f "$list" "$list.log"' EXIT
xcrun devicectl list devices --json-output "$list" > /dev/null
phone=$(python3 -I - "$list" <<'P'
import json, sys
for d in json.load(open(sys.argv[1]))["result"]["devices"]:
    h, c = d.get("hardwareProperties", {}), d.get("connectionProperties", {})
    if h.get("reality") == "physical" and h.get("platform") == "iOS" and c.get("pairingState") == "paired" and c.get("tunnelState") != "unavailable":
        print(d["identifier"], h["udid"]); break
P
)
[ -n "$phone" ] || { echo "No iPhone found. Plug it in, unlock it, press Trust, and switch on Settings > Privacy & Security > Developer Mode." >&2; exit 1; }
device=${phone% *}; udid=${phone#* }
team=${HARBOR_TEAM:-$(security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject -nameopt multiline | sed -n 's/.*organizationalUnitName *= //p')}
[ -n "$team" ] || { echo "Xcode has no Apple ID to sign with: Xcode > Settings > Accounts." >&2; exit 1; }
mal=${HARBOR_MAL_CLIENT_ID:-$(sed -n 's/^VITE_MAL_CLIENT_ID=//p' ../.env.local 2>/dev/null | tr -d "\"'" | tail -1)}
[ -n "$mal" ] || echo "no MyAnimeList client id: the app will not offer that sign-in" >&2
xcodebuild -project HarborPhone.xcodeproj -scheme Harbor -configuration Release -destination "id=$udid" -derivedDataPath DerivedData \
  -allowProvisioningUpdates -allowProvisioningDeviceRegistration DEVELOPMENT_TEAM="$team" HARBOR_MAL_CLIENT_ID="$mal" build > "$list.log" 2>&1 \
  || { grep -E 'error:' "$list.log" | sort -u | head -20; exit 1; }
xcrun devicectl device install app --device "$device" DerivedData/Build/Products/Release-iphoneos/Harbor.app > /dev/null
echo "installed"
if [ "$1" = --logs ]; then console=--console; fi
xcrun devicectl device process launch --terminate-existing $console --device "$device" app.harbor.phone 2> "$list.log" || {
  if grep -q "explicitly trusted" "$list.log"; then echo "The phone doesn't trust this Apple ID yet: Settings > General > VPN & Device Management, tap it, Trust. Then open Harbor." >&2; else cat "$list.log" >&2; fi
  exit 1
}
