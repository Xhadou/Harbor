import { SoftDiv } from "@/components/soft-swap";
import { Check, Loader2, Send, UserRound } from "lucide-react";
import { useEffect, useState } from "react";
import { createPortal } from "react-dom";
import { useT } from "@/lib/i18n";
import { useCollection } from "@/lib/collections";
import { fetchFriends, type Friend } from "@/lib/social/friends";
import { sendCollection, shareFailure, type ShareFailure } from "@/lib/social/collection-share";
import { currentAuthor, subscribeAuthor } from "@/lib/theme-auth";

function useCurrentHandle(): string | null {
  const [handle, setHandle] = useState<string | null>(() => currentAuthor()?.handle ?? null);
  useEffect(() => subscribeAuthor(() => setHandle(currentAuthor()?.handle ?? null)), []);
  return handle;
}

type Sent = "sending" | "sent" | ShareFailure;

/** A collection goes to a friend as a copy; what the sender changes later does not reach them. */
export function SendCollectionModal({
  collectionId,
  onClose,
}: {
  collectionId: string;
  onClose: () => void;
}) {
  const t = useT();
  const me = useCurrentHandle();
  const collection = useCollection(collectionId);
  const [friends, setFriends] = useState<Friend[] | null>(null);
  const [loadFailed, setLoadFailed] = useState(false);
  const [state, setState] = useState<Record<string, Sent>>({});

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => e.key === "Escape" && onClose();
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [onClose]);

  useEffect(() => {
    if (!me) return;
    const ac = new AbortController();
    fetchFriends(ac.signal)
      .then(setFriends)
      .catch(() => !ac.signal.aborted && setLoadFailed(true));
    return () => ac.abort();
  }, [me]);

  const empty = !collection || collection.items.length === 0;

  const send = async (friend: Friend) => {
    if (!collection || empty || state[friend.handle] === "sending") return;
    setState((s) => ({ ...s, [friend.handle]: "sending" }));
    try {
      await sendCollection(friend.handle, collection);
      setState((s) => ({ ...s, [friend.handle]: "sent" }));
    } catch (error) {
      setState((s) => ({ ...s, [friend.handle]: shareFailure(error) }));
    }
  };

  const failure = (s: Sent | undefined): string | null => {
    if (s === "not-friends") return t("You are not friends with them anymore.");
    if (s === "too-many") return t("You have sent a lot of collections today. Try again tomorrow.");
    if (s === "blocked") return t("This collection's name or description is not allowed.");
    if (s === "unavailable") return t("Could not send. Try again.");
    return null;
  };

  let body: React.ReactNode;
  if (!me) {
    body = (
      <p className="text-[13.5px] text-ink-muted">
        {t("Sign in to Harbor to send collections to friends.")}
      </p>
    );
  } else if (empty) {
    body = (
      <p className="text-[13.5px] text-ink-muted">
        {t("Add a movie or show to this collection first.")}
      </p>
    );
  } else if (loadFailed) {
    body = <p className="text-[13.5px] text-danger">{t("Could not load your friends.")}</p>;
  } else if (!friends) {
    body = <Loader2 size={18} className="animate-spin text-ink-subtle" />;
  } else if (!friends.length) {
    body = (
      <p className="text-[13.5px] text-ink-muted">
        {t("You have no friends yet. Add someone from their profile first.")}
      </p>
    );
  } else {
    body = (
      <ul className="flex max-h-[44vh] flex-col gap-2 overflow-y-auto">
        {friends.map((f) => {
          const s = state[f.handle];
          const problem = failure(s);
          return (
            <li key={f.handle} className="flex flex-col gap-1">
              <div className="flex items-center gap-3 rounded-xl border border-edge-soft bg-canvas/40 p-2.5">
                <span className="grid h-10 w-10 shrink-0 place-items-center overflow-hidden rounded-full bg-elevated">
                  {f.avatarUrl ? (
                    <img
                      src={f.avatarUrl}
                      alt=""
                      className="h-full w-full object-cover"
                      draggable={false}
                    />
                  ) : (
                    <UserRound size={16} className="text-ink-subtle" />
                  )}
                </span>
                <span className="flex min-w-0 flex-1 flex-col">
                  <span className="truncate text-[13px] font-semibold text-ink">
                    {f.alias || `@${f.handle}`}
                  </span>
                  <span className="truncate text-[11.5px] text-ink-subtle">@{f.handle}</span>
                </span>
                <button
                  type="button"
                  onClick={() => void send(f)}
                  disabled={s === "sending" || s === "sent"}
                  className="harbor-press-pop flex h-8 shrink-0 items-center gap-1.5 rounded-full bg-ink px-3.5 text-[12px] font-semibold text-canvas transition-opacity hover:opacity-90 disabled:opacity-60"
                >
                  {s === "sending" ? (
                    <Loader2 size={13} className="animate-spin" />
                  ) : s === "sent" ? (
                    <Check size={13} strokeWidth={2.6} />
                  ) : (
                    <Send size={13} strokeWidth={2.2} />
                  )}
                  {s === "sent" ? t("Sent") : t("Send")}
                </button>
              </div>
              {problem && (
                <p role="alert" className="px-1 text-[12px] text-danger">
                  {problem}
                </p>
              )}
            </li>
          );
        })}
      </ul>
    );
  }

  return createPortal(
    <SoftDiv
      className="animate-fade-in fixed inset-0 z-[230] flex items-center justify-center bg-canvas/80"
      onClick={onClose}
    >
      <div
        role="dialog"
        aria-modal="true"
        onClick={(e) => e.stopPropagation()}
        className="animate-modal-in flex w-[min(92vw,440px)] flex-col gap-5 rounded-2xl border border-edge-soft bg-elevated p-7 shadow-[0_30px_80px_-20px_rgba(0,0,0,0.6)]"
      >
        <div className="flex items-center gap-3">
          <span className="flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-accent/12 text-accent">
            <Send size={18} strokeWidth={2} />
          </span>
          <div className="flex min-w-0 flex-col gap-0.5">
            <h2 className="font-display text-[20px] font-medium leading-tight tracking-tight text-ink">
              {t("Send to a friend")}
            </h2>
            {collection?.name && (
              <p className="truncate text-[13px] text-ink-muted">{collection.name}</p>
            )}
          </div>
        </div>
        {body}
        <p className="border-t border-edge-soft pt-4 text-[12px] leading-snug text-ink-subtle">
          {t("They get a copy. Changes you make later do not reach them.")}
        </p>
        <button
          type="button"
          onClick={onClose}
          className="h-11 rounded-xl border border-edge bg-raised text-[14px] font-semibold text-ink transition-colors hover:bg-elevated"
        >
          {t("Close")}
        </button>
      </div>
    </SoftDiv>,
    document.body,
  );
}
