import { useEffect, useState } from "react";
import { SoftSwap } from "@/components/soft-swap";
import { ringArcs } from "@/lib/usage/ring-arcs";
import "./storage.css";

/** One calm shade per part, the same on both pages. */
export const SHADES = {
  downloads: "#7199c4",
  film: "#c9a06c",
  stream: "#c9a06c",
  pictures: "#87ab82",
  other: "#87ab82",
  lists: "#a08dbd",
  trailer: "#c08a92",
  live: "#6fa9a6",
  temp: "#8d939c",
  settings: "#666c76",
} as const;

export type RingPart = {
  id: string;
  label: string;
  bytes: number;
  shade: string;
  /** Not chosen: still there, paler. */
  pale?: boolean;
};

const SIZE = 232;
const WIDTH = 18;
const RADIUS = (SIZE - WIDTH) / 2;

/** How much everything takes together, and what makes it up. Read out as one sentence. */
export function Ring({
  parts,
  name,
  total,
  size,
  under,
}: {
  parts: readonly RingPart[];
  name: string;
  total: string;
  size: (bytes: number) => string;
  /** Already in the viewer's language. */
  under?: string;
}) {
  const [drawn, setDrawn] = useState(false);
  useEffect(() => {
    const frame = requestAnimationFrame(() => setDrawn(true));
    return () => cancelAnimationFrame(frame);
  }, []);
  const arcs = ringArcs(parts.map((part) => part.bytes));
  const sentence = [
    `${name}: ${total}`,
    ...parts.filter((part) => part.bytes > 0).map((part) => `${part.label} ${size(part.bytes)}`),
    under,
  ]
    .filter(Boolean)
    .join(", ");
  return (
    <div role="img" aria-label={sentence} className="hset-ring">
      <svg viewBox={`0 0 ${SIZE} ${SIZE}`} aria-hidden>
        <circle
          cx={SIZE / 2}
          cy={SIZE / 2}
          r={RADIUS}
          className="hset-ring-track"
          strokeWidth={WIDTH}
        />
        {parts.map((part, i) => (
          <circle
            key={part.id}
            cx={SIZE / 2}
            cy={SIZE / 2}
            r={RADIUS}
            pathLength={100}
            strokeWidth={WIDTH}
            className="hset-ring-part"
            style={{
              stroke: part.shade,
              strokeDasharray: `${drawn ? arcs[i].length : 0} 100`,
              strokeDashoffset: drawn ? -arcs[i].start : 0,
              opacity: arcs[i].length === 0 ? 0 : part.pale ? 0.28 : 1,
            }}
          />
        ))}
      </svg>
      <div aria-hidden className="hset-ring-middle">
        <span className="hset-swap">
          <SoftSwap swapKey={total} className="hset-ring-total" dir="auto">
            {total}
          </SoftSwap>
        </span>
        {under && <span className="hset-ring-under">{under}</span>}
      </div>
    </div>
  );
}

export function Swatch({ shade }: { shade: string }) {
  return <span aria-hidden className="hset-swatch" style={{ background: shade }} />;
}
