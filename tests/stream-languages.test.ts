import assert from "node:assert/strict";
import test from "node:test";

import { parseLanguages } from "../src/lib/streams/parser/parser-language.ts";

test("the word man in a title is no language", () => {
  for (const name of [
    "Spider-Man.Brand.New.Day.2026.2160p.WEB-DL.DDP5.1.Atmos-FLUX.mkv",
    "Iron Man 3 2013 1080p BluRay x264",
    "SPIDER-MAN.NO.WAY.HOME.2021.1080p.WEB-DL",
    "Show.S01E03.The.Man.Who.Was.1080p.WEB.H264",
  ])
    assert.deepEqual(parseLanguages(name), [], name);
  assert.deepEqual(parseLanguages("Spider-Man.2002.ITA.1080p.BluRay"), ["Italian"]);
});

test("Mandarin is still read as Chinese", () => {
  for (const tag of ["MANDARIN", "Mandarin", "CHINESE", "CHI", "ZHO"])
    assert.deepEqual(parseLanguages(`Hero.2002.${tag}.1080p.BluRay`), ["Chinese"], tag);
});
