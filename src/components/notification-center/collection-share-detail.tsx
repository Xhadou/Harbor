import { Check, Layers, Loader2 } from "lucide-react";
import { useEffect, useState } from "react";
import { useT } from "@/lib/i18n";
import type { CenterNotif } from "@/lib/social/notifications";
import {
  discardShare,
  fetchShare,
  saveShare,
  type SharedCollection,
} from "@/lib/social/collection-share";

type Phase = "loading" | "ready" | "gone" | "saved" | "already" | "failed";

/** What a friend sent. Saving puts a copy in the receiver's collections; either way the copy held by the service is removed. */
export function CollectionShareDetail({
  notif,
  onBack,
  onOpenProfile,
}: {
  notif: CenterNotif;
  onBack: () => void;
  onOpenProfile: (handle: string) => void;
}) {
  const t = useT();
  const [share, setShare] = useState<SharedCollection | null>(null);
  const [phase, setPhase] = useState<Phase>("loading");

  useEffect(() => {
    if (!notif.targetId) {
      setPhase("gone");
      return;
    }
    const ac = new AbortController();
    fetchShare(notif.targetId, ac.signal)
      .then((s) => {
        setShare(s);
        setPhase("ready");
      })
      .catch(() => !ac.signal.aborted && setPhase("gone"));
    return () => ac.abort();
  }, [notif.targetId]);

  const finish = async (id: string) => {
    await discardShare(id).catch(() => {});
  };

  const save = async () => {
    if (!share) return;
    const outcome = saveShare(share);
    setPhase(outcome);
    if (outcome !== "failed") await finish(share.id);
  };

  const decline = async () => {
    if (share) await finish(share.id);
    onBack();
  };

  const names = share?.collection.items.slice(0, 4).map((i) => i.name) ?? [];
  const count = share?.collection.items.length ?? 0;
  const done = phase === "saved" || phase === "already";

  return (
    <div className="flex min-h-0 flex-1 flex-col gap-5 p-5">
      <div className="flex flex-col items-center gap-3.5 pt-3 text-center">
        <span className="grid h-16 w-16 shrink-0 place-items-center overflow-hidden rounded-2xl bg-elevated">
          {phase === "loading" ? (
            <Loader2 size={22} className="animate-spin text-ink-subtle" />
          ) : (
            <Layers size={26} className="text-ink-muted" strokeWidth={1.8} />
          )}
        </span>
        {phase === "gone" && (
          <span className="text-[13px] leading-relaxed text-ink-muted">
            {t("This collection is no longer available.")}
          </span>
        )}
        {share && phase !== "gone" && (
          <div className="flex flex-col gap-1.5">
            <span className="font-display text-[18px] font-medium leading-snug text-ink">
              {share.collection.name}
            </span>
            <button
              type="button"
              onClick={() => onOpenProfile(share.from.handle)}
              className="text-[13px] text-ink-muted hover:underline"
            >
              {t("From @{handle}", { handle: share.from.handle })}
            </button>
            <span className="text-[12px] tabular-nums text-ink-subtle">
              {count === 1 ? t("{n} title", { n: count }) : t("{n} titles", { n: count })}
            </span>
            {share.collection.description && (
              <span className="text-[13px] leading-relaxed text-ink-muted">
                {share.collection.description}
              </span>
            )}
            {names.length > 0 && (
              <span className="text-[12px] leading-relaxed text-ink-subtle">
                {names.join(" · ")}
                {count > names.length ? " …" : ""}
              </span>
            )}
          </div>
        )}
        {done && (
          <span className="flex items-center gap-1.5 text-[13px] font-medium text-success">
            <Check size={15} strokeWidth={2.6} />
            {phase === "saved"
              ? t("Saved to your collections.")
              : t("You already have this collection.")}
          </span>
        )}
        {phase === "failed" && (
          <span role="alert" className="text-[13px] text-danger">
            {t("Could not save the collection.")}
          </span>
        )}
      </div>
      <div className="mt-auto flex flex-col gap-2">
        {(phase === "ready" || phase === "failed") && (
          <>
            <button
              type="button"
              onClick={() => void save()}
              className="harbor-press-pop flex h-11 items-center justify-center rounded-xl bg-ink text-[14px] font-semibold text-canvas transition-opacity hover:opacity-90"
            >
              {t("Save to my collections")}
            </button>
            <button
              type="button"
              onClick={() => void decline()}
              className="flex h-11 items-center justify-center rounded-xl border border-edge text-[14px] font-semibold text-ink transition-colors hover:bg-elevated"
            >
              {t("Decline")}
            </button>
          </>
        )}
        {(done || phase === "gone") && (
          <button
            type="button"
            onClick={onBack}
            className="flex h-11 items-center justify-center rounded-xl border border-edge text-[14px] font-semibold text-ink transition-colors hover:bg-elevated"
          >
            {t("Back")}
          </button>
        )}
      </div>
    </div>
  );
}
