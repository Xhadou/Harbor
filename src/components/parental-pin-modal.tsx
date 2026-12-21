import { useRef, useState } from "react";
import { createPortal } from "react-dom";
import { PANEL } from "@/components/panel-kit";
import { PinEntry } from "@/components/profile-picker/pin-entry";
import { PinFace } from "@/components/profile-picker/pin-face";
import { useT } from "@/lib/i18n";
import { isVisible } from "@/lib/keyboard-navigation/geometry";
import type { PinLock } from "@/lib/pin-guard";
import { useProfiles } from "@/lib/profiles";

const LEAVE_MS = 180;

/** The PIN of the profile that is on, over whatever it holds back; `parent` for a child's. */
export function ParentalPinModal({
  mode,
  verify,
  lock,
  parent = false,
  above = false,
}: {
  mode: { kind: "unlock"; onUnlock: () => void; onCancel: () => void };
  verify: (pin: string) => Promise<boolean>;
  /** Whose tries wrong PINs count against. */
  lock?: PinLock;
  parent?: boolean;
  /** Over the end-of-day screen, which covers everything else. */
  above?: boolean;
}) {
  const t = useT();
  const { activeProfile } = useProfiles();
  // It goes the way it came (data-account-panel), then tells its owner.
  const [leaving, setLeaving] = useState(false);
  const leavingRef = useRef(false);
  const leave = (then: () => void) => {
    if (leavingRef.current) return;
    leavingRef.current = true;
    setLeaving(true);
    const reduce = !!window.matchMedia?.("(prefers-reduced-motion: reduce)").matches;
    window.setTimeout(then, reduce ? 0 : LEAVE_MS);
  };

  const title = parent ? t("Grown-ups only") : t("Enter your PIN");
  return createPortal(
    <div
      className={`pointer-events-auto fixed inset-0 ${above ? "z-[1010]" : "z-[280]"} flex items-center justify-center bg-black/50 backdrop-blur-sm ${
        leaving ? "animate-scrim-out" : "animate-scrim-in"
      }`}
      onClick={(e) => {
        if (e.target === e.currentTarget) leave(mode.onCancel);
      }}
    >
      <div
        role="dialog"
        aria-modal="true"
        aria-label={title}
        onKeyDown={(e) => {
          if (e.defaultPrevented || e.key !== "Tab") return;
          const controls = Array.from(
            e.currentTarget.querySelectorAll<HTMLElement>(
              'button:not([disabled]), input:not([disabled]), [tabindex="0"]',
            ),
          ).filter(isVisible);
          const first = controls[0];
          const last = controls[controls.length - 1];
          if (!first) {
            e.preventDefault();
            return;
          }
          if (e.shiftKey && e.target === first) {
            e.preventDefault();
            last.focus();
          } else if (!e.shiftKey && e.target === last) {
            e.preventDefault();
            first.focus();
          }
        }}
        data-account-panel={leaving ? "closing" : "open"}
        className={`relative w-full max-w-[360px] px-6 pb-5 pt-7 ${PANEL}`}
      >
        <PinEntry
          escapes
          face={
            activeProfile && (
              <PinFace small color={activeProfile.color} avatar={activeProfile.avatar} />
            )
          }
          title={title}
          subtitle={
            parent
              ? t("Ask a grown-up to enter the parent PIN.")
              : t("Parental controls are on. Enter your PIN to access settings.")
          }
          mode="verify"
          verify={verify}
          lock={lock}
          onComplete={() => leave(mode.onUnlock)}
          onBack={() => leave(mode.onCancel)}
        />
      </div>
    </div>,
    document.body,
  );
}
