import assert from "node:assert/strict";
import test from "node:test";
import { absentSettings } from "../src/lib/mac-chrome.ts";
import { mapsHdrToSdr, offeredShaders, offersHdrChoices } from "../src/lib/player/hdr.ts";

const offersHdrToys = (os: "windows" | "macos") =>
  offeredShaders(os).some((entry) => entry.id === "hdr-toys");

test("Windows maps HDR to SDR whatever another device chose, and offers no choice", () => {
  assert.equal(offersHdrChoices("windows"), false);
  assert.equal(mapsHdrToSdr({ playerHdrToSdr: false }, "windows"), true);
  assert.equal(offersHdrToys("windows"), false);
  assert.equal(absentSettings("windows").has("HDR-to-SDR tonemapping"), true);
});

test("a Mac follows the setting and offers every shader", () => {
  assert.equal(offersHdrChoices("macos"), true);
  assert.equal(mapsHdrToSdr({ playerHdrToSdr: false }, "macos"), false);
  assert.equal(mapsHdrToSdr({ playerHdrToSdr: true }, "macos"), true);
  assert.equal(offersHdrToys("macos"), true);
  assert.equal(absentSettings("macos").has("HDR-to-SDR tonemapping"), false);
});
