import { Check } from "lucide-react";
import type { ReactNode } from "react";
import { useT } from "@/lib/i18n";

/**
 * A watched title says so in the words under its picture, in their own quiet colour; the picture
 * stays clear. `children` replaces the word where the line can say more ("Watched 3 days ago").
 */
export function WatchedNote({ children }: { children?: ReactNode }) {
  const t = useT();
  return (
    <span className="whitespace-nowrap">
      <Check
        aria-hidden
        size="1em"
        strokeWidth={2.6}
        className="me-[0.3em] inline-block align-[-0.12em]"
      />
      {children ?? t("Watched")}
    </span>
  );
}

/**
 * For a picture with no words under it: a bare tick, with only enough shade behind it to be
 * read on a bright poster. `className` places it.
 */
export function WatchedMark({ className = "" }: { className?: string }) {
  const t = useT();
  return (
    <span
      role="img"
      title={t("Watched")}
      aria-label={t("Watched")}
      className={`pointer-events-none absolute grid h-6 w-6 place-items-center text-white ${className}`}
    >
      <span
        aria-hidden
        className="absolute -inset-2 bg-[radial-gradient(closest-side,rgba(0,0,0,0.62),rgba(0,0,0,0.34)_52%,transparent)]"
      />
      <Check size={15} strokeWidth={2.6} className="relative" />
    </span>
  );
}
