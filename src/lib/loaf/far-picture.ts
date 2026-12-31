import { useEffect, useState } from "react";
import { filmLight, LIGHT_SAMPLE, loafCoat, SILVER_COAT, type LoafCoat } from "./light";

/**
 * What the page takes from a title's picture: the picture far out of focus and already darkened, and the cat's
 * colours. It is one small canvas, because a live blur would be worked out again for every frame in which the page
 * opens.
 */
export type FarPicture = { picture: HTMLCanvasElement; coat: LoafCoat };

const WIDTH = 384;
const HEIGHT = 216;
const BLUR = 8;
const KEPT = 6;
const made = new Map<string, FarPicture>();

function sized(src: string): string {
  return src.replace(/(image\.tmdb\.org\/t\/p\/)(w\d+|original)\//, "$1w780/");
}

async function load(src: string, readable: boolean): Promise<HTMLImageElement> {
  const img = new Image();
  if (readable) img.crossOrigin = "anonymous";
  img.decoding = "async";
  // Its own address, as in logo-tone.ts: the copy a plain <img> left in the cache may not be read.
  const url = sized(src);
  img.src =
    readable && /^https?:/.test(url) ? `${url}${url.includes("?") ? "&" : "?"}light=1` : url;
  await img.decode();
  return img;
}

function canvasOf(width: number, height: number) {
  const canvas = document.createElement("canvas");
  canvas.width = width;
  canvas.height = height;
  const ctx = canvas.getContext("2d");
  if (!ctx) throw new Error("no canvas");
  return { canvas, ctx };
}

/** The part of it a wide screen shows, `over` pixels larger on every side. */
function cover(ctx: CanvasRenderingContext2D, img: HTMLImageElement, over: number) {
  const { width, height } = ctx.canvas;
  const ratio = width / height;
  const high = Math.min(img.naturalHeight, img.naturalWidth / ratio);
  const wide = high * ratio;
  ctx.imageSmoothingQuality = "high";
  ctx.drawImage(
    img,
    (img.naturalWidth - wide) / 2,
    (img.naturalHeight - high) / 2,
    wide,
    high,
    -over,
    -over,
    width + 2 * over,
    height + 2 * over,
  );
}

function coatOf(img: HTMLImageElement): LoafCoat {
  try {
    const { width, height } = LIGHT_SAMPLE;
    const { ctx } = canvasOf(width, height);
    // The whole picture, squeezed: only its colours count.
    ctx.imageSmoothingQuality = "high";
    ctx.drawImage(img, 0, 0, width, height);
    return loafCoat(filmLight(ctx.getImageData(0, 0, width, height).data));
  } catch {
    // Its server doesn't let the page read it.
    return SILVER_COAT;
  }
}

function darkened(img: HTMLImageElement): HTMLCanvasElement {
  const { canvas, ctx } = canvasOf(WIDTH, HEIGHT);
  ctx.fillStyle = "#000";
  ctx.fillRect(0, 0, WIDTH, HEIGHT);
  ctx.globalAlpha = 0.4;
  ctx.filter = `blur(${BLUR}px) saturate(1.4)`;
  // Larger than the canvas, so that the blur has no edge to bleed in from.
  cover(ctx, img, BLUR * 2);
  ctx.filter = "none";
  ctx.globalAlpha = 1;
  const shade = ctx.createLinearGradient(0, 0, 0, HEIGHT);
  shade.addColorStop(0, "rgb(0 0 0 / 0.65)");
  shade.addColorStop(0.5, "rgb(0 0 0 / 0.55)");
  shade.addColorStop(1, "rgb(0 0 0 / 0.85)");
  ctx.fillStyle = shade;
  ctx.fillRect(0, 0, WIDTH, HEIGHT);
  return canvas;
}

async function make(src: string): Promise<FarPicture> {
  const img = await load(src, true).catch(() => load(src, false));
  const far = { picture: darkened(img), coat: coatOf(img) };
  made.set(src, far);
  if (made.size > KEPT) made.delete(made.keys().next().value!);
  return far;
}

/** The first of `art` that can be had. `there` from the start is a picture that needs no fade. */
export function useFarPicture(art: readonly (string | null | undefined)[]): FarPicture | null {
  const wanted = art.filter((a): a is string => !!a);
  const key = wanted.join("\n");
  const ready = () => {
    const known = wanted.find((a) => made.has(a));
    return known ? { key, far: made.get(known)! } : null;
  };
  const [found, setFound] = useState(ready);
  useEffect(() => {
    let off = false;
    const known = ready();
    if (known) {
      setFound(known);
      return;
    }
    void (async () => {
      for (const src of wanted) {
        const far = await make(src).catch(() => null);
        if (off) return;
        if (far) return setFound({ key, far });
      }
    })();
    return () => {
      off = true;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps -- the addresses are what counts, not their list
  }, [key]);
  return found?.key === key ? found.far : null;
}
