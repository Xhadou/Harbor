import { useEffect, useState } from "react";
import { createPortal } from "react-dom";
import { useT } from "@/lib/i18n";
import { isAccountOwnerProfile, sessionEnded, subscribeAuthor } from "@/lib/theme-auth";
import { useView } from "@/lib/view";

const due = () => sessionEnded() && isAccountOwnerProfile();

/**
 * Harbor's service can end a sign-in, and nothing else on screen changes when it does: the app
 * carries on from its own copy while nothing syncs. So it says so, on each launch until someone
 * signs in again.
 */
export function SignedOutNotice() {
  const t = useT();
  const { openSettings, player, view } = useView();
  const [ended, setEnded] = useState(due);
  const [dismissed, setDismissed] = useState(false);
  const [mounted, setMounted] = useState(false);
  const [shown, setShown] = useState(false);
  const wanted = ended && !dismissed && !player && view !== "settings";

  useEffect(() => {
    const read = () => setEnded(due());
    read();
    window.addEventListener("harbor:active-profile-changed", read);
    const stop = subscribeAuthor(read);
    return () => {
      stop();
      window.removeEventListener("harbor:active-profile-changed", read);
    };
  }, []);

  useEffect(() => {
    if (!wanted) {
      setShown(false);
      return;
    }
    setMounted(true);
    const frame = requestAnimationFrame(() => requestAnimationFrame(() => setShown(true)));
    return () => cancelAnimationFrame(frame);
  }, [wanted]);

  if (!mounted) return null;

  return createPortal(
    <div
      className="pointer-events-none fixed inset-x-0 bottom-8 z-[9997] flex justify-center px-6"
      onTransitionEnd={() => {
        if (!shown) setMounted(false);
      }}
    >
      <div
        role="alert"
        className={`flex max-w-[640px] items-center gap-4 rounded-xl bg-elevated py-3.5 ps-5 pe-3.5 ring-1 ring-edge shadow-[0_10px_30px_-12px_rgba(0,0,0,0.6)] transition-[opacity,transform] duration-300 ease-[cubic-bezier(0.16,1,0.3,1)] motion-reduce:transition-none ${
          shown ? "pointer-events-auto translate-y-0 opacity-100" : "translate-y-6 opacity-0"
        }`}
      >
        <span className="flex min-w-0 flex-col">
          <span className="text-[13.5px] font-semibold text-ink">
            {t("You've been signed out of Harbor")}
          </span>
          <span className="text-[12.5px] text-ink-muted">
            {t("Nothing on this Mac is syncing until you sign in again.")}
          </span>
        </span>
        <button
          type="button"
          onClick={() => openSettings("account")}
          className="h-9 shrink-0 rounded-full bg-ink px-4 text-[13px] font-semibold text-canvas"
        >
          {t("Sign in")}
        </button>
        <button
          type="button"
          onClick={() => setDismissed(true)}
          className="h-9 shrink-0 rounded-full px-3 text-[13px] font-medium text-ink-muted hover:bg-raised hover:text-ink"
        >
          {t("Not now")}
        </button>
      </div>
    </div>,
    document.body,
  );
}
