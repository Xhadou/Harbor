import { useId } from "react";
import { LOAF_BODY, LOAF_FACE, LOAF_NOSE } from "./loaf-shape";

/** The cat in one colour. `large` draws it finer, for 48 px and more. */
export function HarborMark({ className, large = false }: { className?: string; large?: boolean }) {
  const face = LOAF_FACE[large ? "full" : "small"];
  const id = useId();
  return (
    <svg viewBox="4 6 92 84" fill="currentColor" aria-hidden className={className}>
      <mask id={id} maskUnits="userSpaceOnUse" x="0" y="0" width="100" height="100">
        <rect width="100" height="100" fill="#fff" />
        <path d={face.cuts} style={{ fill: "#000" }} />
        {large && <path d={LOAF_NOSE} style={{ fill: "#000" }} />}
        <path
          d={face.eyes}
          style={{ fill: "none" }}
          stroke="#000"
          strokeWidth={face.lid}
          strokeLinecap="round"
        />
      </mask>
      <path d={LOAF_BODY} mask={`url(#${id})`} />
    </svg>
  );
}
