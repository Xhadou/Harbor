import assert from "node:assert/strict";
import test from "node:test";
import { JSDOM } from "jsdom";
import { HARBOR_TITLES_BASE } from "@/lib/config/endpoints";
import { startTitleArt, titleArtAfter } from "@/lib/title-art";

const ART = `${HARBOR_TITLES_BASE}/titles/art`;
const dom = new JSDOM("<!doctype html><body></body>");
Object.assign(globalThis, {
  window: dom.window,
  document: dom.window.document,
  HTMLImageElement: dom.window.HTMLImageElement,
});
startTitleArt();

function picture(src: string) {
  const img = document.createElement("img");
  let failures = 0;
  img.addEventListener("error", () => failures++);
  img.src = src;
  document.body.append(img);
  return {
    img,
    fail: () => img.dispatchEvent(new dom.window.Event("error")),
    failures: () => failures,
  };
}

test("every kind and size of metahub's pictures has a place at Harbor's", () => {
  const at = "https://images.metahub.space";
  assert.equal(titleArtAfter(`${at}/poster/small/tt1/img`), `${ART}/poster/tt1`);
  assert.equal(titleArtAfter(`${at}/background/large/tt12/img`), `${ART}/background/tt12`);
  assert.equal(titleArtAfter(`${at}/logo/medium/tt3/img`), `${ART}/logo/tt3`);
  assert.equal(titleArtAfter("https://episodes.metahub.space/tt1/1/1/w780.jpg"), null);
  assert.equal(titleArtAfter("https://image.tmdb.org/t/p/w500/a.jpg"), null);
});

test("a picture metahub doesn't give is asked of Harbor before its place hears of it", () => {
  const p = picture("https://images.metahub.space/poster/small/tt100/img");
  p.fail();
  assert.equal(p.img.src, `${ART}/poster/tt100`);
  assert.equal(p.failures(), 0);
  p.fail();
  assert.equal(p.failures(), 1);
});

test("what Harbor doesn't have either is asked for once", () => {
  const first = picture("https://images.metahub.space/poster/small/tt200/img");
  first.fail();
  first.fail();
  const again = picture("https://images.metahub.space/poster/medium/tt200/img");
  again.fail();
  assert.equal(again.img.src, "https://images.metahub.space/poster/medium/tt200/img");
  assert.equal(again.failures(), 1);
});

test("other pictures fail as before", () => {
  const p = picture("https://image.tmdb.org/t/p/w500/a.jpg");
  p.fail();
  assert.equal(p.failures(), 1);
});
