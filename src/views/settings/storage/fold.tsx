import { useEffect, useState, type ReactNode } from "react";
import "./storage.css";

const LEAVE_MS = 360;

/** Opens and shuts with its height. What is inside goes once it is shut. */
export function Fold({ open, children }: { open: boolean; children: ReactNode }) {
  const [there, setThere] = useState(open);
  const [wide, setWide] = useState(open);
  useEffect(() => {
    if (open) {
      setThere(true);
      const frame = requestAnimationFrame(() => requestAnimationFrame(() => setWide(true)));
      return () => cancelAnimationFrame(frame);
    }
    setWide(false);
    const gone = window.setTimeout(() => setThere(false), LEAVE_MS);
    return () => window.clearTimeout(gone);
  }, [open]);
  return (
    <div className="hset-fold" data-shut={wide ? undefined : ""} inert={!open}>
      <div>{there || open ? children : null}</div>
    </div>
  );
}

/** The rows, and for a moment those that were just taken away, in their old places. `rows` may be made
 * anew on every draw: what is held only changes with what is in it, or it would draw without end. */
export function useLeaving<T>(rows: readonly T[], idOf: (row: T) => string) {
  const [held, setHeld] = useState(() => rows.map((row) => ({ id: idOf(row), row, gone: false })));
  useEffect(() => {
    setHeld((before) => {
      const next = rows.map((row) => ({ id: idOf(row), row, gone: false }));
      const kept = new Set(next.map((entry) => entry.id));
      before.forEach((entry, at) => {
        if (!kept.has(entry.id)) next.splice(at, 0, { ...entry, gone: true });
      });
      const same =
        next.length === before.length &&
        next.every((entry, at) => entry.row === before[at].row && entry.gone === before[at].gone);
      return same ? before : next;
    });
    const settled = window.setTimeout(
      () =>
        setHeld((now) =>
          now.some((entry) => entry.gone) ? now.filter((entry) => !entry.gone) : now,
        ),
      LEAVE_MS,
    );
    return () => window.clearTimeout(settled);
    // eslint-disable-next-line react-hooks/exhaustive-deps -- `idOf` says the same each time
  }, [rows]);
  return held;
}
