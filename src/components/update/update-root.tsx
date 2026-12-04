import { createPortal } from "react-dom";
import { useEffect, useRef, useState } from "react";
import { ArrowUp, Check, RotateCw, X } from "lucide-react";
import {
  dismissJustUpdated,
  dismissUpdate,
  openUpdatePanel,
  startUpdateWatcher,
  updateAvailable,
  useUpdate,
  type UpdateState,
} from "@/lib/updater/use-update";
import { isLinuxDesktop } from "@/lib/platform";
import { useExitPresence } from "@/lib/use-exit-presence";
import { useT } from "@/lib/i18n";
import { UpdateCard } from "./update-card";
import { UpdateSurface } from "./update-surface";

const CONFIRMATION_MS = 12_000;

function useChromeHidden(): boolean {
  const [hidden, setHidden] = useState(
    () =>
      typeof document !== "undefined" && document.documentElement.dataset.chromeHidden === "true",
  );
  useEffect(() => {
    const root = document.documentElement;
    const read = () => setHidden(root.dataset.chromeHidden === "true");
    read();
    const obs = new MutationObserver(read);
    obs.observe(root, { attributes: true, attributeFilter: ["data-chrome-hidden"] });
    return () => obs.disconnect();
  }, []);
  return hidden;
}

type View = { u: UpdateState; done: UpdateState["justUpdated"]; face: "pill" | "card" | null };

function viewOf(u: UpdateState, chromeHidden: boolean): View {
  // A check that failed unasked must not take the place of the "updated" confirmation.
  const failed = u.status === "error" && !(u.errorStep === "check" && u.justUpdated);
  const offer = updateAvailable(u) || u.status === "installing" || failed;
  const done = offer ? null : u.justUpdated;
  // Explicit returns stay in their settings confirmation, never in an
  // "update available" toast with the ordinary retry/manual-download actions.
  if (u.intent === "return-beta" && !failed) return { u, done, face: null };
  if (u.panelOpen && (offer || done)) return { u, done, face: "card" };
  const waiting =
    (updateAvailable(u) && u.version !== u.dismissed) ||
    (failed && u.errorStep === "download") ||
    !!done;
  return { u, done, face: waiting && !chromeHidden ? "pill" : null };
}

export function UpdateRoot() {
  const u = useUpdate();
  const chromeHidden = useChromeHidden();

  useEffect(() => {
    if (isLinuxDesktop()) return;
    startUpdateWatcher();
  }, []);

  // While a check runs the store has nothing to say; what was on screen stays there.
  const checking =
    u.status === "checking" || (u.retrying && (u.status === "idle" || u.status === "available"));
  const live = viewOf(u, chromeHidden);
  const held = useRef(live);
  const view = checking
    ? { ...held.current, u: { ...held.current.u, retrying: u.retrying } }
    : live;
  if (!checking) held.current = live;

  // And what leaves fades out as it was, though the store has already moved on.
  const last = useRef(view);
  if (view.face) last.current = view;
  const { mounted, closing } = useExitPresence(!!view.face, 500);

  const confirming = view.face === "pill" && !!view.done;
  useEffect(() => {
    if (!confirming) return;
    const id = window.setTimeout(dismissJustUpdated, CONFIRMATION_MS);
    return () => window.clearTimeout(id);
  }, [confirming]);

  const shown = last.current;
  if (isLinuxDesktop() || !mounted || !shown.face) return null;
  return createPortal(
    <UpdateSurface
      face={shown.face}
      closing={closing}
      pill={<Pill u={shown.u} done={shown.done} />}
      card={<UpdateCard u={shown.u} done={shown.done} />}
    />,
    document.body,
  );
}

function Pill({ u, done }: { u: UpdateState; done: UpdateState["justUpdated"] }) {
  const t = useT();
  const percent = Math.round(u.progress * 100);
  const label = done
    ? t("Up to date")
    : u.status === "downloading"
      ? t("Downloading {pct}%", { pct: percent })
      : u.status === "downloaded"
        ? t("Restart to update")
        : u.status === "installing"
          ? t("update.installing")
          : u.status === "error"
            ? t("update.failed")
            : t("Update ready");
  const Glyph = done ? Check : u.status === "downloaded" ? RotateCw : ArrowUp;

  return (
    <div className="flex h-11 w-max items-center whitespace-nowrap">
      <button
        type="button"
        onClick={openUpdatePanel}
        className="flex h-full items-center gap-2.5 ps-2 pe-3"
      >
        <span
          className="flex h-7 w-7 items-center justify-center rounded-full"
          style={{
            background: `conic-gradient(var(--color-accent) ${
              u.status === "downloading" ? percent : 0
            }%, var(--color-accent-soft) 0)`,
          }}
        >
          <span className="flex h-[22px] w-[22px] items-center justify-center rounded-full bg-elevated text-accent">
            <Glyph size={13} strokeWidth={2.6} />
          </span>
        </span>
        <span className="text-[13.5px] font-semibold text-ink">{label}</span>
        <span className="text-[12px] text-ink-subtle">{done ? done.version : u.version}</span>
      </button>
      {u.status !== "downloading" && u.status !== "installing" && (
        <button
          type="button"
          onClick={done ? dismissJustUpdated : dismissUpdate}
          aria-label={t("Dismiss")}
          className="me-2 flex h-7 w-7 items-center justify-center rounded-full text-ink-subtle transition-colors hover:bg-raised hover:text-ink"
        >
          <X size={13} strokeWidth={2.4} />
        </button>
      )}
    </div>
  );
}
