import { Bookmark, X } from "lucide-react";
import { useEffect, useState } from "react";
import { Poster } from "@/components/poster";
import { useT } from "@/lib/i18n";
import { emitListToast } from "@/components/lists/list-toast";
import { clearShowcase, seedShowcaseMetaId } from "@/lib/social/showcase";
import type { ProfileSummary, ShowcaseItem } from "./profile-types";
import { useProfileTitle } from "./use-profile-title";

const KIND_LABEL: Record<Exclude<ShowcaseItem["kind"], "theme">, string> = {
  favorite: "All-time favorite",
  "top-genre": "Most watched genre",
  pinned: "Pinned",
};

export function Showcase({
  item: shown,
  onOpen,
  isOwner,
  onCleared,
}: {
  item?: ShowcaseItem;
  onOpen?: (metaId: string, kind?: string, hint?: { name?: string; poster?: string }) => void;
  isOwner?: boolean;
  onCleared?: (summary: ProfileSummary) => void;
}) {
  const t = useT();
  const [busy, setBusy] = useState(false);
  // A showcase that features a theme was saved while themes existed; there is nothing to show for it.
  const item = shown?.kind === "theme" ? undefined : shown;
  const media = useProfileTitle(item?.metaId, item?.title, item?.posterUrl);

  useEffect(() => {
    if (isOwner) seedShowcaseMetaId(item?.metaId);
  }, [isOwner, item?.metaId]);

  const remove = async () => {
    if (busy) return;
    setBusy(true);
    try {
      const summary = await clearShowcase();
      onCleared?.(summary);
    } catch {
      emitListToast(t("Could not update showcase"));
    } finally {
      setBusy(false);
    }
  };

  return (
    <section aria-label={t("Showcase")} className="rounded-lg bg-surface p-5 ring-1 ring-edge-soft">
      <div className="mb-4 flex items-center justify-between gap-2">
        <div className="flex items-center gap-2 text-[12px] font-semibold uppercase tracking-[0.12em] text-ink-subtle">
          <Bookmark size={20} /> {t("Showcase")}
        </div>
      </div>
      {item ? (
        <div className="space-y-3">
          <button
            ref={media.ref}
            onClick={() =>
              item.metaId &&
              onOpen?.(item.metaId, undefined, { name: media.title, poster: media.poster })
            }
            disabled={!item.metaId}
            className="group flex w-full items-center gap-4 rounded-md p-2 text-start transition-colors hover:bg-elevated disabled:cursor-default"
          >
            <div className="w-24 shrink-0">
              <Poster
                src={media.poster}
                seed={item.title}
                ratio="portrait"
                className="rounded-md"
              />
            </div>
            <div className="min-w-0">
              <div className="text-[11px] uppercase tracking-[0.1em] text-accent">
                {t(KIND_LABEL[item.kind as keyof typeof KIND_LABEL])}
              </div>
              <div className="mt-1 truncate font-display text-[19px] text-ink">{media.title}</div>
              {item.caption && (
                <div className="mt-1 line-clamp-2 text-[13px] text-ink-muted">{item.caption}</div>
              )}
            </div>
          </button>
          {isOwner && (
            <button
              onClick={remove}
              disabled={busy}
              className="flex min-h-[44px] w-full items-center justify-center gap-2 rounded-md border border-edge-soft text-[13px] font-medium text-ink-muted transition-colors hover:border-danger/40 hover:text-danger disabled:opacity-60"
            >
              <X size={20} /> {busy ? t("Removing") : t("Remove from showcase")}
            </button>
          )}
        </div>
      ) : isOwner ? (
        <div className="flex flex-col items-center justify-center rounded-md border border-dashed border-edge py-10 text-center">
          <p className="text-[14px] text-ink-muted">{t("Nothing on display yet")}</p>
          <p className="mt-1 text-[12px] text-ink-subtle">{t("Nothing here yet")}</p>
        </div>
      ) : (
        <p className="py-6 text-center text-[13px] text-ink-subtle">
          {t("This user hasn't set a showcase")}
        </p>
      )}
    </section>
  );
}
