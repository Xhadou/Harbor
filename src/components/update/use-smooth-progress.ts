import { useEffect, useRef, useState } from "react";

// Progress arrives in uneven bursts (whatever the network delivered that second). Easing the
// shown value toward it with a time constant longer than the gap between bursts keeps the
// speed steady instead of racing and stalling.
const TIME_CONSTANT_MS = 1100;

/** `target` (0–1) eased frame by frame; never moves backward, snaps when `active` ends. */
export function useSmoothProgress(target: number, active: boolean): number {
  const [shown, setShown] = useState(target);
  const shownRef = useRef(target);
  const targetRef = useRef(target);
  targetRef.current = target;

  useEffect(() => {
    const snap = (value: number) => {
      shownRef.current = value;
      setShown(value);
    };
    if (!active || window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
      snap(target);
      return;
    }
    let frame = 0;
    let last = performance.now();
    const step = (now: number) => {
      const dt = Math.min(now - last, 100);
      last = now;
      const goal = targetRef.current;
      const next = Math.max(
        shownRef.current,
        shownRef.current + (goal - shownRef.current) * (1 - Math.exp(-dt / TIME_CONSTANT_MS)),
      );
      // Stop writing once the gap is below a sub-pixel amount.
      if (Math.abs(next - shownRef.current) > 1e-5) {
        shownRef.current = next;
        setShown(next);
      }
      frame = requestAnimationFrame(step);
    };
    frame = requestAnimationFrame(step);
    return () => cancelAnimationFrame(frame);
    // `target` is read through a ref inside the loop; only the active flag restarts it.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [active]);

  return active ? shown : target;
}
