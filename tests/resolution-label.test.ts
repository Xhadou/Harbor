import assert from "node:assert/strict";
import test from "node:test";
import { realQualityLabel } from "../src/lib/player/resolution-label.ts";

test("a picture is named after the nearest size, whatever was trimmed off it", () => {
  const cases: [number, number, string | null][] = [
    [0, 0, null],
    [3840, 1600, "4K"],
    [3832, 1596, "4K"],
    [2880, 2160, "4K"],
    [2560, 1440, "1440p"],
    [2048, 858, "1080p"],
    [1920, 1080, "1080p"],
    [1920, 800, "1080p"],
    [1916, 796, "1080p"],
    [1800, 1080, "1080p"],
    [1440, 1080, "1080p"],
    [1280, 720, "720p"],
    [1276, 532, "720p"],
    [960, 720, "720p"],
    [854, 480, "480p"],
    [720, 576, "480p"],
    [640, 360, "SD"],
  ];
  for (const [width, height, name] of cases)
    assert.equal(realQualityLabel(width, height), name, `${width} by ${height}`);
});
