import { useId } from "react";
import { CustomArtwork } from "./custom-artwork";
import { LOAF_BODY, LOAF_CRUST, LOAF_FACE, LOAF_NOSE } from "./icons/loaf-shape";
import "./harbor-loader.css";

type Size = "xs" | "sm" | "md" | "lg" | "xl";

const SIZE_CLASS: Record<Size, string> = {
  xs: "h-7 w-7",
  sm: "h-20 w-20",
  md: "h-32 w-32",
  lg: "h-44 w-44",
  xl: "h-60 w-60",
};

export function HarborLoader({
  size = "md",
  caption,
  className = "",
  original = false,
}: {
  size?: Size;
  caption?: string;
  className?: string;
  original?: boolean;
}) {
  return (
    <div className={`flex flex-col items-center justify-center gap-2 ${className}`}>
      {original ? (
        <Cat size={size} />
      ) : (
        <CustomArtwork
          role="loading"
          className={`harbor-loader-art ${SIZE_CLASS[size]}`}
          fallback={<Cat size={size} />}
        />
      )}
      {caption && (
        <p className="harbor-loader-cap mt-1 text-[12.5px] font-medium uppercase tracking-[0.18em] text-white/70">
          {caption}
        </p>
      )}
    </div>
  );
}

/** Silver, which stands out on a black page and on a light one. */
function Cat({ size }: { size: Size }) {
  const face = LOAF_FACE[size === "xs" ? "small" : "full"];
  const id = useId();
  return (
    <div className={`harbor-loader-art loaf-loader ${SIZE_CLASS[size]}`} aria-hidden>
      <svg viewBox="6 11 88 73">
        <clipPath id={id}>
          <path d={LOAF_BODY} />
        </clipPath>
        <path d={LOAF_BODY} fill="#919295" />
        <path d={LOAF_CRUST} fill="#5F6063" clipPath={`url(#${id})`} />
        <path d={face.cuts} fill="#EAEBEC" />
        <path
          d={face.eyes}
          fill="none"
          stroke="#0D0D0E"
          strokeWidth={face.lid}
          strokeLinecap="round"
        />
        {size !== "xs" && <path d={LOAF_NOSE} fill="#0D0D0E" />}
      </svg>
      <span className="loaf-loader-line" />
    </div>
  );
}
