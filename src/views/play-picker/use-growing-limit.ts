import { useEffect, useState, type FocusEvent } from "react";
import { observeWithin } from "@/lib/visibility";

const STEP = 30;
const AHEAD = 10;

/**
 * Draws a long list as it is reached. Rows drawn once stay, so focus is never lost, and more are
 * drawn both when the end nears on screen and when focus nears it (keyboard, remote, gamepad).
 */
export function useGrowingLimit(total: number) {
  const [limit, setLimit] = useState(STEP);
  const [end, setEnd] = useState<HTMLElement | null>(null);
  const more = limit < total;
  useEffect(() => {
    if (!end) return;
    // Watched anew after each step: an end still in reach asks for the next one.
    return observeWithin(end, "1200px 0px", (entry) => {
      if (entry.isIntersecting) setLimit(limit + STEP);
    });
  }, [end, limit]);
  const onFocus = (event: FocusEvent<HTMLElement>) => {
    if (!more) return;
    const rows = Array.from(event.currentTarget.children);
    const focused = rows.findIndex((row) => row.contains(event.target));
    if (focused >= limit - AHEAD) setLimit(limit + STEP);
  };
  return { limit, endRef: more ? setEnd : null, onFocus };
}
