// Draws lib/profile-entry-light away from the page, on a canvas the page has handed over,
// so the light keeps its pace while the page is busy drawing the new profile's Home.

import { createLight, lightNow, type LightMessage } from "@/lib/profile-entry-light";

let held: number | null = null;
let draw: ((ms: number) => void) | null = null;
let run = 0;

self.onmessage = (event: MessageEvent<LightMessage>) => {
  const message = event.data;
  if (message.type === "probe") {
    // Can this worker draw at all? Asked once, long before the first entry.
    let ok = false;
    try {
      ok = !!new OffscreenCanvas(2, 2).getContext("webgl2");
    } catch {}
    self.postMessage({ type: "probe", ok });
    return;
  }
  if (message.type === "hold") {
    held = message.ms;
    draw?.(held);
    return;
  }
  const { canvas, scene, pressedAt } = message;
  held = null;
  run += 1;
  const mine = run;
  const gl = canvas.getContext("webgl2", {
    alpha: true,
    premultipliedAlpha: true,
    antialias: false,
  });
  draw = gl ? createLight(gl, scene) : null;
  if (!draw) {
    self.postMessage({ type: "failed" });
    return;
  }
  self.postMessage({ type: "ready" });
  const frame = () => {
    if (mine !== run) return;
    const ms = held ?? lightNow() - pressedAt;
    draw?.(ms);
    if (held == null && ms > scene.timeline.endAt + 200) return;
    requestAnimationFrame(frame);
  };
  frame();
};
