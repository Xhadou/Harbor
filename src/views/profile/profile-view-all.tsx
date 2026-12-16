import { SoftDiv } from "@/components/soft-swap";
import { Award, X } from "lucide-react";
import { useEffect } from "react";
import { createPortal } from "react-dom";
import { Poster } from "@/components/poster";
import { useT } from "@/lib/i18n";
import { timeAgo } from "./profile-bits";
import { ACTIVITY_VERB, ActivityGlyph } from "./recent-activity";
import type { ActivityItem, Badge } from "./profile-types";
import { useProfileTitle } from "./use-profile-title";

type Section = "badges" | "activity";

const TITLES: Record<Section, string> = {
  badges: "Badges",
  activity: "Recent activity",
};

export function ProfileViewAll({
  section,
  badges,
  activity,
  onOpenMeta,
  onClose,
}: {
  section: Section;
  badges: Badge[];
  activity: ActivityItem[];
  onOpenMeta?: (metaId: string, kind?: string, hint?: { name?: string; poster?: string }) => void;
  onClose: () => void;
}) {
  const t = useT();
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.key === "Escape") onClose();
    };
    window.addEventListener("keydown", onKey);
    const prev = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    return () => {
      window.removeEventListener("keydown", onKey);
      document.body.style.overflow = prev;
    };
  }, [onClose]);

  return createPortal(
    <SoftDiv
      className="animate-fade-in fixed inset-0 z-[175] flex items-stretch justify-center bg-canvas/85 backdrop-blur-sm"
      role="dialog"
      aria-modal="true"
      aria-label={t(TITLES[section])}
      onClick={onClose}
    >
      <div
        onClick={(e) => e.stopPropagation()}
        className="animate-modal-in relative m-6 flex max-h-[calc(100vh-3rem)] w-full max-w-[1100px] flex-col overflow-hidden rounded-3xl border border-edge-soft bg-surface shadow-[0_30px_120px_-30px_rgba(0,0,0,0.85)]"
      >
        <header className="flex items-center justify-between gap-4 border-b border-edge-soft px-7 py-5">
          <h2 className="font-display text-[24px] font-medium leading-tight tracking-tight text-ink">
            {t(TITLES[section])}
          </h2>
          <button
            onClick={onClose}
            aria-label={t("Close")}
            className="flex h-10 w-10 items-center justify-center rounded-full border border-edge text-ink-muted transition-colors hover:bg-elevated hover:text-ink"
          >
            <X size={16} strokeWidth={2} />
          </button>
        </header>
        <div className="flex-1 overflow-y-auto px-7 py-6">
          {section === "badges" && <BadgesSection badges={badges} />}
          {section === "activity" && (
            <ActivitySection activity={activity} onOpenMeta={onOpenMeta} />
          )}
        </div>
      </div>
    </SoftDiv>,
    document.body,
  );
}

function Empty({ label }: { label: string }) {
  return (
    <div className="flex h-40 items-center justify-center text-[13.5px] text-ink-muted">
      {label}
    </div>
  );
}

function BadgesSection({ badges }: { badges: Badge[] }) {
  const t = useT();
  if (badges.length === 0) return <Empty label={t("No badges earned yet")} />;
  return (
    <div className="grid grid-cols-[repeat(auto-fill,minmax(240px,1fr))] gap-4">
      {badges.map((b) => (
        <div key={b.id} className="flex gap-4 rounded-2xl border border-edge-soft bg-canvas/40 p-4">
          <div className="flex h-14 w-14 shrink-0 items-center justify-center">
            {b.iconUrl ? (
              <img
                src={b.iconUrl}
                alt=""
                draggable={false}
                className="h-full w-full object-contain drop-shadow-[0_2px_6px_rgba(0,0,0,0.4)]"
              />
            ) : (
              <Award size={28} className="text-ink-muted" />
            )}
          </div>
          <div className="min-w-0 flex-1">
            <div className="flex items-baseline gap-2">
              <span className="truncate text-[14px] font-semibold text-ink">{b.name}</span>
            </div>
            <p className="mt-1 text-[12.5px] leading-snug text-ink-muted">{b.description}</p>
            {b.rarityPct !== undefined && (
              <div className="mt-2 text-[11px] uppercase tracking-[0.1em] text-accent">
                {b.rarityPct < 1 ? "<1" : b.rarityPct.toFixed(0)}% of members
              </div>
            )}
          </div>
        </div>
      ))}
    </div>
  );
}

function ActivitySection({
  activity,
  onOpenMeta,
}: {
  activity: ActivityItem[];
  onOpenMeta?: (id: string) => void;
}) {
  const t = useT();
  if (activity.length === 0) return <Empty label={t("No recent activity")} />;
  return (
    <div className="mx-auto flex max-w-2xl flex-col gap-1">
      {activity.map((a) => (
        <ActivityRow key={a.id} a={a} onOpenMeta={onOpenMeta} />
      ))}
    </div>
  );
}

function ActivityRow({ a, onOpenMeta }: { a: ActivityItem; onOpenMeta?: (id: string) => void }) {
  const media = useProfileTitle(a.kind === "imported" ? undefined : a.metaId, a.title, a.posterUrl);
  return (
    <button
      ref={media.ref}
      onClick={() => a.metaId && onOpenMeta?.(a.metaId)}
      disabled={!a.metaId}
      className="group flex items-center gap-3 rounded-[12px] p-2.5 text-start transition-colors hover:bg-elevated disabled:cursor-default"
    >
      <div className="w-12 shrink-0">
        <Poster
          src={media.poster}
          seed={a.title}
          ratio="portrait"
          className="rounded-[8px] ring-1 ring-edge-soft"
          lazy
        />
      </div>
      <div className="min-w-0 flex-1">
        <div className="flex items-center gap-1.5 text-[11px] uppercase tracking-[0.08em] text-ink-subtle">
          <ActivityGlyph kind={a.kind} size={15} />
          {ACTIVITY_VERB[a.kind]}
          {a.kind === "rated" && a.rating !== undefined && (
            <span className="text-accent">{a.rating}/10</span>
          )}
        </div>
        <div className="mt-0.5 truncate text-[14px] font-medium text-ink">{media.title}</div>
        {a.subtitle && <div className="truncate text-[12px] text-ink-muted">{a.subtitle}</div>}
      </div>
      <span className="shrink-0 text-[12px] tabular-nums text-ink-subtle">{timeAgo(a.at)}</span>
    </button>
  );
}
