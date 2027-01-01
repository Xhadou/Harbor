import type { CSSProperties } from "react";
import { NavGlyph } from "./nav-glyph";

// Accept the same props as Lucide Search. Stroke weight comes from the navigation set.
export function Search({
  size = 20,
  className,
  style,
}: {
  size?: number | string;
  className?: string;
  strokeWidth?: number;
  style?: CSSProperties;
}) {
  return (
    <NavGlyph name="search" className={className} style={{ ...style, width: size, height: size }} />
  );
}
