import { useEffect, useId, useLayoutEffect, useRef, useState, type CSSProperties } from "react";
import { createPortal } from "react-dom";
import { useEscape } from "@/components/modal-shell";
import { PANEL_CORNER_BUTTON } from "@/components/panel-kit";
import { useT } from "@/lib/i18n";
import { advanceFocus, captureFocusReturn } from "@/lib/keyboard-navigation";
import { X } from "@/views/settings/icons";
import { AccountAuthForm } from "./account-auth-form";
import { FieldLook } from "./fields";
import { RecoveryCodePanel } from "./recovery-code-panel";
import { VaultKeyPanel } from "./vault-key-panel";

const FOCUSABLE =
  'button:not([disabled]), a[href], input:not([disabled]):not([type="hidden"]), select:not([disabled]), textarea:not([disabled]), [tabindex]:not([tabindex="-1"])';

const WIDTH = 344;
const EDGE = 12;
const RADIUS = 16;
const GROW_MS = 420;
const SHRINK_MS = 320;
const PLAIN_EXIT_MS = 190;

/** The account menu the panel grows out of: where it was, and a copy of what it showed. */
export type PanelSource = { rect: DOMRect; snapshot: HTMLElement | null };

type Leaving = "cancel" | "done";

const reducedMotion = () =>
  typeof window !== "undefined" &&
  !!window.matchMedia?.("(prefers-reduced-motion: reduce)").matches;

// The clip that shows only `target` of a panel drawn at `box`, with the panel's corner.
function clipTo(box: DOMRect, target: DOMRect) {
  const top = Math.max(0, target.top - box.top);
  const right = Math.max(0, box.right - target.right);
  const bottom = Math.max(0, box.bottom - target.bottom);
  const left = Math.max(0, target.left - box.left);
  return `inset(${top}px ${right}px ${bottom}px ${left}px round ${RADIUS}px)`;
}
const FULL_CLIP = `inset(0px 0px 0px 0px round ${RADIUS}px)`;

/**
 * Sign in to Harbor, drawn as one of the account menu's panels. Opened from the menu it
 * grows out of the menu itself, from the same corner, and goes back into it: the menu's
 * rows fade as the panel opens, and a cancelled panel shrinks to the menu's size before
 * the menu takes its place again (onReturn). Opened from anywhere else it rises in the
 * middle of the content area.
 */
export function HarborAccountDialog({
  onClose,
  returnFocus,
  from = null,
  onReturn,
}: {
  onClose: () => void;
  returnFocus?: HTMLElement | null;
  from?: PanelSource | null;
  onReturn?: () => void;
}) {
  const t = useT();
  const headingId = useId();
  const dialogRef = useRef<HTMLDivElement>(null);
  const surfaceRef = useRef<HTMLDivElement>(null);
  const shadowRef = useRef<HTMLDivElement>(null);
  const contentRef = useRef<HTMLDivElement>(null);
  const restoreFocusRef = useRef<(() => void) | null>(null);
  const returnFocusRef = useRef(returnFocus);
  const fromRef = useRef(from);
  const callbacks = useRef({ onClose, onReturn });
  callbacks.current = { onClose, onReturn };
  const [recoveryCode, setRecoveryCode] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  // After a sign-in: the step that brings the account's key to this device, when it needs it.
  const [keyStep, setKeyStep] = useState(false);
  const [leaving, setLeaving] = useState<Leaving | null>(null);
  // Decided once: a panel that grew out of the menu also goes back into it.
  const [morph] = useState(
    () =>
      !!from &&
      !reducedMotion() &&
      typeof HTMLElement !== "undefined" &&
      typeof HTMLElement.prototype.animate === "function",
  );

  const leave = (kind: Leaving) => setLeaving((now) => now ?? kind);
  // Nothing dismisses the panel while a request is out, or while the one-time code shows.
  const dismiss = () => {
    if (!busy && !recoveryCode) leave(keyStep ? "done" : "cancel");
  };
  useEscape(dismiss, !leaving, dialogRef);

  useLayoutEffect(() => {
    restoreFocusRef.current = captureFocusReturn();
  }, []);

  useEffect(() => {
    return () => {
      const target = returnFocusRef.current;
      if (target?.isConnected) advanceFocus(target);
      else restoreFocusRef.current?.();
    };
  }, []);

  // The way in: the panel's outline grows from the menu's to its own while the menu's rows
  // fade off it and the form fades on, one surface throughout.
  useLayoutEffect(() => {
    const source = fromRef.current;
    const surface = surfaceRef.current;
    const content = contentRef.current;
    if (!morph || !source || !surface || !content) return;
    const box = surface.getBoundingClientRect();
    const grow = { duration: GROW_MS, easing: "cubic-bezier(0.2, 0.9, 0.25, 1)" };
    surface.animate([{ clipPath: clipTo(box, source.rect) }, { clipPath: FULL_CLIP }], grow);
    // Delays, not held keyframes: the easing bends the whole timeline, so a keyframe at a
    // third of the way would come after a few frames on this fast-starting curve.
    const after = {
      duration: GROW_MS - 140,
      delay: 140,
      easing: "ease-out",
      fill: "backwards" as const,
    };
    shadowRef.current?.animate([{ opacity: 0 }, { opacity: 1 }], after);
    content.animate(
      [
        { opacity: 0, transform: "translateY(6px)" },
        { opacity: 1, transform: "none" },
      ],
      after,
    );
    if (!source.snapshot) return;
    const ghost = document.createElement("div");
    ghost.setAttribute("aria-hidden", "true");
    ghost.inert = true;
    Object.assign(ghost.style, {
      position: "absolute",
      left: `${source.rect.left - box.left}px`,
      top: `${source.rect.top - box.top}px`,
      width: `${source.rect.width}px`,
      height: `${source.rect.height}px`,
      pointerEvents: "none",
    });
    ghost.appendChild(source.snapshot);
    surface.appendChild(ghost);
    const fade = ghost.animate([{ opacity: 1 }, { opacity: 0 }], {
      duration: 120,
      easing: "ease-out",
      fill: "forwards",
    });
    fade.onfinish = () => ghost.remove();
    return () => ghost.remove();
  }, [morph]);

  // The way out. Cancelled: back into the menu's outline, and the menu returns in its place.
  // Done (signed in): back toward the menu's corner, fading as it goes, since the menu that
  // would return there now reads differently.
  useEffect(() => {
    if (!leaving) return;
    let gone = false;
    const finish = () => {
      if (gone) return;
      gone = true;
      if (leaving === "cancel" && morph) callbacks.current.onReturn?.();
      callbacks.current.onClose();
    };
    const source = fromRef.current;
    const surface = surfaceRef.current;
    if (!morph || !source || !surface) {
      const id = window.setTimeout(finish, reducedMotion() ? 0 : PLAIN_EXIT_MS);
      return () => window.clearTimeout(id);
    }
    const box = surface.getBoundingClientRect();
    const shrink = {
      duration: SHRINK_MS,
      easing: "cubic-bezier(0.4, 0, 0.2, 1)",
      fill: "forwards" as const,
    };
    const outline = surface.animate(
      [{ clipPath: FULL_CLIP }, { clipPath: clipTo(box, source.rect) }],
      shrink,
    );
    const early = { duration: 130, easing: "ease-in", fill: "forwards" as const };
    shadowRef.current?.animate([{ opacity: 1 }, { opacity: 0 }], early);
    contentRef.current?.animate([{ opacity: 1 }, { opacity: 0 }], early);
    if (leaving === "done") {
      surface.animate([{ opacity: 1 }, { opacity: 0 }], {
        duration: SHRINK_MS - 150,
        delay: 150,
        easing: "ease-in",
        fill: "forwards",
      });
    }
    outline.onfinish = finish;
    // A backstop: an animation the page cancels never finishes.
    const id = window.setTimeout(finish, SHRINK_MS + 120);
    return () => window.clearTimeout(id);
  }, [leaving, morph]);

  useLayoutEffect(() => {
    const dialog = dialogRef.current;
    if (!dialog) return;
    const controls = () =>
      Array.from(dialog.querySelectorAll<HTMLElement>(FOCUSABLE)).filter((el) => {
        if (el.closest('[hidden], [inert], [aria-hidden="true"]')) return false;
        const style = window.getComputedStyle(el);
        return style.display !== "none" && style.visibility !== "hidden";
      });
    const firstButton = controls().find((el) => el.tagName === "BUTTON");
    if (firstButton) advanceFocus(firstButton);
    const isTopDialog = () => {
      const active = document.querySelectorAll('[role="dialog"][aria-modal="true"]');
      return active[active.length - 1] === dialog;
    };
    const onFocus = (event: FocusEvent) => {
      if (isTopDialog() && !dialog.contains(event.target as Node)) {
        const first = controls()[0];
        if (first) advanceFocus(first);
      }
    };
    const onKey = (event: KeyboardEvent) => {
      if (event.key !== "Tab" || !isTopDialog()) return;
      const available = controls();
      const first = available[0],
        last = available[available.length - 1];
      if (!first || !last) return;
      if (event.shiftKey ? document.activeElement === first : document.activeElement === last) {
        event.preventDefault();
        advanceFocus(event.shiftKey ? last : first);
      }
    };
    document.addEventListener("focusin", onFocus);
    document.addEventListener("keydown", onKey, true);
    return () => {
      document.removeEventListener("focusin", onFocus);
      document.removeEventListener("keydown", onKey, true);
    };
  }, [recoveryCode, keyStep]);

  const closeButton = (
    <button
      type="button"
      onClick={dismiss}
      disabled={busy}
      aria-label={t("Close")}
      className={PANEL_CORNER_BUTTON}
    >
      <X size={15} />
    </button>
  );

  // Beside the menu: the same left edge and the same bottom, so it grows from the corner the
  // menu grew from. Kept inside the window.
  const anchored: CSSProperties | undefined = from
    ? {
        position: "absolute",
        left: Math.max(EDGE, Math.min(from.rect.left, window.innerWidth - WIDTH - EDGE)),
        bottom: Math.max(EDGE, window.innerHeight - from.rect.bottom),
        maxHeight: Math.max(240, from.rect.bottom - EDGE),
      }
    : undefined;

  return createPortal(
    <div
      data-harbor-modal
      className={`fixed inset-0 z-[240] ${from ? "" : "grid place-items-center p-8"}`}
      style={
        from ? undefined : { paddingInlineStart: "calc(var(--mac-sidebar-inset, 0px) + 2rem)" }
      }
      onMouseDown={(e) => {
        if (e.target === e.currentTarget) dismiss();
      }}
    >
      <div
        aria-hidden
        className={`pointer-events-none absolute inset-0 bg-black/30 ${
          leaving ? "animate-scrim-out" : "animate-scrim-in"
        }`}
      />
      <div
        ref={dialogRef}
        role="dialog"
        aria-modal="true"
        aria-labelledby={headingId}
        data-account-panel={leaving ? "closing" : "open"}
        data-morph={morph ? "" : undefined}
        onMouseDown={(e) => e.stopPropagation()}
        className="relative flex max-h-[86vh] flex-col font-sans"
        style={{ width: `min(${WIDTH}px, calc(100vw - ${EDGE * 2}px))`, ...anchored }}
      >
        <div
          ref={shadowRef}
          aria-hidden
          className="pointer-events-none absolute inset-0 rounded-2xl shadow-[0_24px_60px_-18px_rgba(0,0,0,0.78),0_2px_10px_rgba(0,0,0,0.28)]"
        />
        <div
          ref={surfaceRef}
          className="relative flex min-h-0 flex-col overflow-hidden rounded-2xl border border-edge bg-elevated/90 backdrop-blur-xl"
        >
          <div className="flex min-h-0 flex-col overflow-y-auto p-1.5">
            {/* Faded as one piece. Not the scroller itself: WebKit draws a scroller's
                contents in a layer of their own, which its opacity does not reach. */}
            <div ref={contentRef} className="flex flex-col">
              <FieldLook.Provider value="panel">
                {recoveryCode ? (
                  <RecoveryCodePanel
                    code={recoveryCode}
                    headingId={headingId}
                    onDone={() => leave("done")}
                  />
                ) : keyStep ? (
                  <VaultKeyPanel headingId={headingId} onDone={() => leave("done")} />
                ) : (
                  <AccountAuthForm
                    embedded
                    initialMode="signin"
                    headingId={headingId}
                    trailing={closeButton}
                    onSignIn={() => setKeyStep(true)}
                    onRecovery={setRecoveryCode}
                    onBusyChange={setBusy}
                  />
                )}
              </FieldLook.Provider>
            </div>
          </div>
        </div>
      </div>
    </div>,
    document.body,
  );
}
