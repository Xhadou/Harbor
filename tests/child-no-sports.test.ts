import assert from "node:assert/strict";
import test from "node:test";
import { hookHarness } from "./helpers/hook-harness.ts";

function enabled(kid: unknown, consent = "accepted") {
  return hookHarness("src/lib/sports/enabled.ts", "useSportsEnabled", {
    "@/lib/iptv/playlists-store": { usePlaylists: () => [] },
    "@/lib/profiles": { useActiveKid: () => kid },
    "@/lib/settings": { useSettings: () => ({ settings: { sportsWithoutProvider: true } }) },
    "./consent": {
      getSportsConsentSnapshot: () => ({ status: consent }),
      getSportsConsentServerSnapshot: () => ({ status: consent }),
      subscribeSportsConsent: () => () => {},
    },
  }).render();
}

test("a child has no Sports, whatever a grown-up chose", () => {
  assert.equal(enabled(null), true);
  assert.equal(enabled(null, "declined"), false);
  assert.equal(enabled({ age: 7 }), false);
});
