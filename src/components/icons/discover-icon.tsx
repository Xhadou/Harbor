import { useEffect, useRef } from "react";
import { useReducedMotion } from "@/lib/use-reduced-motion";

const RING = "M21.5 12A9.5 9.5 0 1 1 12 2.5M16 3.4Q19 4.7 20.6 8";
const NEEDLE = "M17 7L14 14L7 17L10 10Z";

const SPIN_MS = 1200;
const SETTLE_MS = 460;
const SVG_CLASS = "h-[26px] w-[26px] overflow-visible p-[2px]";

function currentAngle(el: Element): number {
  const m = new DOMMatrix(getComputedStyle(el).transform);
  const deg = (Math.atan2(m.b, m.a) * 180) / Math.PI;
  return ((deg % 360) + 360) % 360;
}

export function DiscoverIcon({ active = false }: { active?: boolean }) {
  const reducedMotion = useReducedMotion();
  const needleRef = useRef<HTMLSpanElement>(null);
  const spinRef = useRef<Animation | null>(null);
  useEffect(
    () => () => {
      spinRef.current?.cancel();
      spinRef.current = null;
    },
    [],
  );

  useEffect(() => {
    const el = needleRef.current;
    if (!el) return;
    if (reducedMotion) {
      spinRef.current?.cancel();
      spinRef.current = null;
      el.style.transform = "";
      return;
    }
    if (active) {
      spinRef.current?.cancel();
      el.style.transform = "";
      spinRef.current = el.animate(
        [{ transform: "rotate(0deg)" }, { transform: "rotate(360deg)" }],
        { duration: SPIN_MS, iterations: Infinity, easing: "linear" },
      );
      return;
    }
    const spin = spinRef.current;
    if (!spin) return;
    const start = currentAngle(el);
    spin.cancel();
    spinRef.current = null;
    if (start === 0) return;
    const target = start > 180 ? 360 : 0;
    const settle = el.animate(
      [{ transform: `rotate(${start}deg)` }, { transform: `rotate(${target}deg)` }],
      { duration: SETTLE_MS, easing: "cubic-bezier(0.33, 1, 0.68, 1)", fill: "forwards" },
    );
    settle.onfinish = () => settle.cancel();
    return () => settle.cancel();
  }, [active, reducedMotion]);

  return (
    <span className="relative inline-flex leading-none">
      <svg
        viewBox="0 0 24 24"
        className={SVG_CLASS}
        fill="none"
        stroke="currentColor"
        strokeWidth={1.7}
        strokeLinecap="round"
        strokeLinejoin="round"
        aria-hidden
      >
        <path d={RING} />
      </svg>
      <span ref={needleRef} className="absolute inset-0 inline-flex leading-none">
        <svg
          viewBox="0 0 24 24"
          className={SVG_CLASS}
          fill="none"
          stroke="currentColor"
          strokeWidth={1.7}
          strokeLinecap="round"
          strokeLinejoin="round"
          aria-hidden
        >
          <path
            d={NEEDLE}
            data-nav-needle
            stroke={active ? "var(--color-accent)" : "currentColor"}
            style={{ transition: "stroke 180ms ease-out" }}
          />
        </svg>
      </span>
    </span>
  );
}
