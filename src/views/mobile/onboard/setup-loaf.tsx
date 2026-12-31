import { useId } from "react";
import { LOAF_BODY, LOAF_CRUST, LOAF_FACE, LOAF_NOSE } from "@/components/icons/loaf-shape";

/** In the order they are earned, which is also the order they are painted in. */
const PARTS = ["body", "crust", "face"] as const;
type Part = (typeof PARTS)[number];

export const LOAF_PARTS = PARTS.length;

const RISE_OF: Record<Part, string> = {
  body: "setup-loaf-body",
  crust: "setup-loaf-crust",
  face: "setup-loaf-face",
};
const LAG = ["", "setup-lag-1", "setup-lag-2"];

/** How much of the cat a run of steps is worth, so a one-step queue still
    finishes with a whole cat and a skipped step never fakes one. */
export function loafBuilt(confirmed: number, total: number): number {
  if (total <= 0 || confirmed <= 0) return 0;
  return Math.min(LOAF_PARTS, Math.ceil((LOAF_PARTS * confirmed) / total));
}

/** Loaf's cat, built one confirmed step at a time. */
export function SetupLoaf({
  built,
  animate = "none",
  ghost,
  className,
}: {
  built: number;
  animate?: "none" | "latest" | "all";
  /** Draws the parts not yet earned at a whisper, so the shape the viewer is
      filling in is visible from the first screen. Off at the finish, where a
      missing part would only nag. */
  ghost?: boolean;
  className?: string;
}) {
  const clip = useId();
  return (
    <svg viewBox="5 11 90 73" className={`block ${className ?? ""}`} aria-hidden>
      <clipPath id={clip}>
        <path d={LOAF_BODY} />
      </clipPath>
      {PARTS.map((part, step) => {
        const earned = step < built;
        if (!earned && !ghost) return null;
        const rise = !earned
          ? "opacity-[0.11]"
          : animate === "all"
            ? `${RISE_OF[part]} ${LAG[step]}`
            : animate === "latest" && step === built - 1
              ? RISE_OF[part]
              : "";
        return (
          <g key={part} className={rise}>
            {part === "body" && <path d={LOAF_BODY} fill="#919295" />}
            {part === "crust" && <path d={LOAF_CRUST} fill="#5F6063" clipPath={`url(#${clip})`} />}
            {part === "face" && (
              <>
                <path d={LOAF_FACE.full.cuts} fill="#EAEBEC" />
                <path
                  d={LOAF_FACE.full.eyes}
                  fill="none"
                  stroke="#0D0D0E"
                  strokeWidth={LOAF_FACE.full.lid}
                  strokeLinecap="round"
                />
                <path d={LOAF_NOSE} fill="#0D0D0E" />
              </>
            )}
          </g>
        );
      })}
    </svg>
  );
}
