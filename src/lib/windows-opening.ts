// The same vector poses and springs that generate the iPhone and Android artwork.
import "../../docs/identity/v2/phone-launch/opening.js";

declare global {
  var LoafLaunch: {
    frame: (seconds: number) => { body: string; cuts: string };
    T: { stands: number };
  };
}

/** Run alongside startup. A click or key can skip the word, never the readiness check. */
export function startWindowsOpening(mark: SVGSVGElement): Promise<void> {
  const [body, cuts] = mark.querySelectorAll("path");
  const { frame, T } = globalThis.LoafLaunch;
  function draw(seconds: number) {
    const pose = frame(seconds);
    body.setAttribute("d", pose.body);
    cuts.setAttribute("d", pose.cuts);
  }

  if (matchMedia("(prefers-reduced-motion: reduce)").matches) {
    draw(T.stands);
    return Promise.resolve();
  }

  return new Promise((resolve) => {
    const start = performance.now();
    let request = requestAnimationFrame(paint);
    // Animation frames can stop entirely when a window is minimized.
    const timeout = window.setTimeout(finish, T.stands * 1000);
    window.addEventListener("pointerdown", finish);
    window.addEventListener("keydown", finish);

    function finish() {
      cancelAnimationFrame(request);
      window.clearTimeout(timeout);
      window.removeEventListener("pointerdown", finish);
      window.removeEventListener("keydown", finish);
      draw(T.stands);
      resolve();
    }

    function paint(now: number) {
      const seconds = Math.max(0, now - start) / 1000;
      if (seconds >= T.stands || !mark.isConnected) return finish();
      draw(seconds);
      request = requestAnimationFrame(paint);
    }
  });
}
