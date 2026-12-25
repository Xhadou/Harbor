import type { NativeEventKind, NativeEventPayloads } from "@/chrome/mac/native-events";
import type { Scene } from "./scenes";
import { appears, settled, wait, type Sign } from "./settle";

/**
 * The pages worth a picture. The demo build goes through them by itself and, once a page
 * stands still, says so in the window's title: `harbor-demo:<name>:ready`. It stays there for
 * `HOLD_MS`, which is how long a script outside has for its picture. A page that never settles
 * is `harbor-demo:<name>:failed`, and `harbor-demo:done:<count>` ends the run.
 */
type Page = { name: string; scene: Scene; open?: () => Promise<void> | void; shows: Sign };

const HOLD_MS = 4000;
const AT_KEY = "harbor.demo.at";
const CARD: Sign = { selector: "[data-media-card]" };
/** Words that stand alone on a page: a heading, a label or a button. */
const words = (text: RegExp): Sign => ({ selector: "h1, h2, h3, p, span, button", text });

/** What pressing something in the window's own sidebar or search field sends to the page. */
function press<K extends NativeEventKind>(kind: K, detail: NativeEventPayloads[K]): void {
  window.dispatchEvent(new CustomEvent(`mac-native://${kind}`, { detail }));
}
const goTo = (id: string) => () => press("sidebar-select", { id });

function scroll(distance: number): void {
  const scrolls = (element: Element) =>
    /auto|scroll/.test(getComputedStyle(element).overflowY) &&
    element.scrollHeight > element.clientHeight + 1;
  let element = document.elementFromPoint(window.innerWidth * 0.6, window.innerHeight * 0.6);
  while (element && !scrolls(element)) element = element.parentElement;
  element?.scrollBy({ top: distance, behavior: "instant" });
}

const app = (name: string, shows: Sign, open?: Page["open"]): Page => ({
  name,
  scene: "signed-in",
  shows,
  open,
});

const settings = (id: string, title: RegExp, open?: Page["open"]) =>
  app(`settings-${id}`, words(title), async () => {
    await open?.();
    goTo(`settings-page:${id}`)();
  });

const HOME = words(/^Continue Watching$/);

export const PAGES: Page[] = [
  app("home", HOME),
  app("home-scrolled", CARD, () => scroll(900)),
  app("discover", words(/^Can't decide\?$/), goTo("discover")),
  app("movies", words(/^Top Movies$/), goTo("movies")),
  app("shows", words(/^Pick up where you left off$/), goTo("shows")),
  app("anime", words(/^Trending on AniList$/), goTo("anime")),
  app("library", words(/^My Library$/), goTo("library")),
  app("calendar", words(/^Start week on Monday$/), goTo("calendar")),
  app("addons", words(/^Browse by category$/), goTo("addons")),
  app("title", words(/^Mark watched$/), async () => {
    goTo("movies")();
    await settled(words(/^Top Movies$/));
    (await appears(CARD, 2)).click();
  }),
  app("picker", words(/^4K WEB-DL/), async () => {
    (await appears({ selector: "button", text: /^Play$/ })).click();
  }),
  settings("general", /^General$/, async () => {
    goTo("settings")();
    await settled({ selector: "h1", text: /./ });
  }),
  settings("appearance", /^Appearance$/),
  settings("shortcuts", /^Shortcuts$/),
  settings("updates", /^Updates & backup$/),
  app("search", words(/^Top match$/i), async () => {
    goTo("home")();
    await settled(HOME);
    press("search-begin", {});
    await wait(600);
    press("search-text", { text: "harbour" });
  }),
  app("sidebar-hidden", HOME, async () => {
    press("search-key", { key: "Escape", shift: false });
    await settled(HOME);
    press("toolbar-toggle-sidebar", {});
  }),
  { name: "onboarding", scene: "first-start", shows: words(/^Pick your language$/) },
  { name: "sign-in", scene: "signed-out", shows: words(/^Welcome to Harbor$/) },
  { name: "profiles", scene: "profiles", shows: words(/^Who's watching\?$/) },
];

const HOLD = new URLSearchParams(window.location.search).get("hold");

export function sceneNow(): Scene {
  return PAGES[Number(sessionStorage.getItem(AT_KEY) ?? 0)]?.scene ?? "signed-in";
}

async function say(what: string): Promise<void> {
  const title = `harbor-demo:${what}`;
  document.title = title;
  if (!window.__TAURI_INTERNALS__) return;
  await window.__TAURI_INTERNALS__.invoke("plugin:window|set_title", {
    label: "main",
    value: title,
  });
}

export async function showPages(): Promise<void> {
  const scene = sceneNow();
  for (let at = Number(sessionStorage.getItem(AT_KEY) ?? 0); at < PAGES.length; at++) {
    const page = PAGES[at];
    sessionStorage.setItem(AT_KEY, String(at));
    if (page.scene !== scene) {
      window.location.reload();
      return;
    }
    try {
      await page.open?.();
      await settled(page.shows);
      await say(`${page.name}:ready`);
    } catch (error) {
      console.error(`[harbor-demo] ${page.name}`, error);
      await say(`${page.name}:failed`);
    }
    await wait(HOLD ? Number(HOLD) : HOLD_MS);
    await say(`${page.name}:left`);
  }
  await say(`done:${PAGES.length}`);
}
