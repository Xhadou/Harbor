const LOOK_EVERY_MS = 100;
const STILL_FOR_MS = 1200;
const LIMIT_MS = 60_000;
/** What runs longer is part of the page, like the time a slide has left, and not its arrival. */
const LONGEST_MOVE_MS = 4000;

export const wait = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

/** What a page is known by: a selector, or for pages that look alike the words on it as well. */
export type Sign = { selector: string; text?: RegExp };

/** The elements that match and can be seen in the window. */
function visible({ selector, text }: Sign): HTMLElement[] {
  return [...document.querySelectorAll<HTMLElement>(selector)].filter((element) => {
    if (text && !text.test(element.textContent?.trim() ?? "")) return false;
    const { top, left, bottom, right, width, height } = element.getBoundingClientRect();
    if (!width || !height || bottom <= 0 || right <= 0) return false;
    if (top >= window.innerHeight || left >= window.innerWidth) return false;
    return element.checkVisibility({ opacityProperty: true, visibilityProperty: true });
  });
}

const missing = ({ selector, text }: Sign) => `not there: ${selector} ${text ?? ""}`;

/** What stands where, read at points spread over the window. */
function outline(): string {
  const parts: string[] = [];
  for (let y = 1; y < 12; y++) {
    for (let x = 1; x < 16; x++) {
      const element = document.elementFromPoint(
        (window.innerWidth * x) / 16,
        (window.innerHeight * y) / 12,
      );
      const box = element?.getBoundingClientRect();
      parts.push(`${element?.tagName}${Math.round(box?.x ?? 0)},${Math.round(box?.y ?? 0)}`);
    }
  }
  return parts.join(" ");
}

/** What the page is still waiting for or moving, or null. */
function busyWith(): string | null {
  if (document.getElementById("harbor-boot")) return "the start screen is still up";
  if (document.fonts.status !== "loaded") return "a font is loading";
  const [waiting] = visible({ selector: '[class*="animate-pulse"], [class*="animate-spin"]' });
  if (waiting) return `still loading: ${waiting.className}`;
  const picture = [...document.images].find((image) => !image.complete && image.loading !== "lazy");
  if (picture) return `a picture is loading: ${picture.src.slice(0, 80)}`;
  const moving = document.getAnimations().find((animation) => {
    const end = Number(animation.effect?.getComputedTiming().endTime);
    return animation.playState === "running" && end <= LONGEST_MOVE_MS;
  });
  if (!moving) return null;
  const target = (moving.effect as KeyframeEffect | null)?.target;
  return `still moving: ${target?.tagName} ${target?.getAttribute("class")}`;
}

/** Resolves once `sign` is there and the page has stood still for a while; else rejects. */
export async function settled(sign: Sign): Promise<void> {
  const end = performance.now() + LIMIT_MS;
  let last = "";
  let still = performance.now();
  let reason = "";
  while (performance.now() < end) {
    const trouble = visible(sign).length ? busyWith() : missing(sign);
    const now = trouble ? "" : outline();
    if (trouble || now !== last) {
      still = performance.now();
      reason = trouble ?? "something keeps changing place";
    } else if (performance.now() - still >= STILL_FOR_MS) return;
    last = now;
    await wait(LOOK_EVERY_MS);
  }
  throw new Error(reason);
}

/** Waits for something to press. */
export async function appears(sign: Sign, nth = 0): Promise<HTMLElement> {
  const end = performance.now() + LIMIT_MS;
  while (performance.now() < end) {
    const element = visible(sign)[nth];
    if (element) return element;
    await wait(LOOK_EVERY_MS);
  }
  throw new Error(missing(sign));
}
