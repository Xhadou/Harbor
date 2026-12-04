import { useEffect, useLayoutEffect, useRef, useState, type ReactNode } from "react";

const MORPH = "duration-500 ease-[cubic-bezier(0.32,0.72,0,1)] motion-reduce:transition-none";

/** One box that is the pill or the card, and changes shape between them. */
export function UpdateSurface({
  face,
  closing,
  pill,
  card,
}: {
  face: "pill" | "card";
  closing: boolean;
  pill: ReactNode;
  card: ReactNode;
}) {
  const pillRef = useRef<HTMLDivElement>(null);
  const cardRef = useRef<HTMLDivElement>(null);
  const [size, setSize] = useState<{ width: number; height: number } | null>(null);

  useLayoutEffect(() => {
    const el = (face === "card" ? cardRef : pillRef).current;
    if (!el) return;
    // The two pixels are the box's own border.
    const read = () => setSize({ width: el.offsetWidth + 2, height: el.offsetHeight + 2 });
    read();
    const observer = new ResizeObserver(read);
    observer.observe(el);
    return () => observer.disconnect();
  }, [face]);

  const layer = (on: boolean) =>
    `absolute end-0 transition-opacity duration-300 motion-reduce:transition-none ${
      on ? "opacity-100 delay-100" : "pointer-events-none opacity-0"
    }`;

  return (
    <div
      style={{
        bottom:
          "calc(1.25rem + var(--harbor-music-dock, 0px) + var(--harbor-viewport-bottom, 0px))",
        ...size,
        borderRadius: face === "card" ? 18 : 23,
      }}
      className={`harbor-update-in fixed end-5 z-[120] overflow-hidden border border-edge bg-elevated shadow-[0_24px_70px_rgba(0,0,0,0.5)] transition-[width,height,border-radius,opacity,translate] ${MORPH} ${
        closing ? "pointer-events-none translate-y-3 opacity-0" : ""
      }`}
    >
      <div ref={cardRef} inert={face !== "card"} className={`top-0 ${layer(face === "card")}`}>
        {card}
      </div>
      <div ref={pillRef} inert={face !== "pill"} className={`bottom-0 ${layer(face === "pill")}`}>
        {pill}
      </div>
    </div>
  );
}

/** Cross-fades what is inside when `k` changes: the old content leaves while the new arrives. */
export function Swap({ k, children }: { k: string; children: ReactNode }) {
  const last = useRef({ k, children });
  const [leaving, setLeaving] = useState<{ k: string; children: ReactNode } | null>(null);

  useLayoutEffect(() => {
    if (last.current.k !== k) setLeaving(last.current);
    last.current = { k, children };
  });
  useEffect(() => {
    if (!leaving) return;
    const timer = window.setTimeout(() => setLeaving(null), 240);
    return () => window.clearTimeout(timer);
  }, [leaving]);

  return (
    <div className="relative">
      <div key={k} className="harbor-update-swap-in">
        {children}
      </div>
      {leaving && leaving.k !== k && (
        <div
          key={leaving.k}
          aria-hidden
          inert
          className="harbor-update-swap-out pointer-events-none absolute inset-x-0 top-0"
        >
          {leaving.children}
        </div>
      )}
    </div>
  );
}
