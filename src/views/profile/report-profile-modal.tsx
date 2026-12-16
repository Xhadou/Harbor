import { SoftDiv } from "@/components/soft-swap";
import { Check, Flag, Loader2, X } from "lucide-react";
import { useEffect, useState } from "react";
import { createPortal } from "react-dom";
import { useT } from "@/lib/i18n";
import { REPORT_REASONS, reportProfile, type ReportReason } from "@/lib/social/report";

const LABELS: Record<ReportReason, string> = {
  "offensive-name": "Offensive name or picture",
  "offensive-content": "Offensive text",
  impersonation: "Pretending to be someone else",
  harassment: "Harassment",
  spam: "Spam",
  other: "Something else",
};

export function ReportProfileButton({ handle }: { handle: string }) {
  const t = useT();
  const [open, setOpen] = useState(false);
  return (
    <>
      <button
        onClick={() => setOpen(true)}
        aria-label={t("Report this profile")}
        title={t("Report this profile")}
        className="grid h-11 w-11 place-items-center rounded-md bg-surface text-ink-muted ring-1 ring-edge transition-colors hover:bg-raised hover:text-ink"
      >
        <Flag size={18} />
      </button>
      {open && <ReportModal handle={handle} onClose={() => setOpen(false)} />}
    </>
  );
}

function ReportModal({ handle, onClose }: { handle: string; onClose: () => void }) {
  const t = useT();
  const [reason, setReason] = useState<ReportReason>("offensive-name");
  const [details, setDetails] = useState("");
  const [phase, setPhase] = useState<"idle" | "sending" | "sent" | "failed">("idle");

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => e.key === "Escape" && onClose();
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [onClose]);

  const send = async () => {
    setPhase("sending");
    try {
      await reportProfile(handle, reason, details);
      setPhase("sent");
    } catch {
      setPhase("failed");
    }
  };

  return createPortal(
    <SoftDiv
      className="animate-fade-in fixed inset-0 z-[230] flex items-start justify-center bg-canvas/80 p-4 pt-[12vh]"
      onClick={onClose}
    >
      <div
        onClick={(e) => e.stopPropagation()}
        role="dialog"
        aria-label={t("Report this profile")}
        className="animate-modal-in flex w-[min(94vw,460px)] flex-col rounded-2xl border border-edge-soft bg-elevated shadow-[0_30px_80px_-20px_rgba(0,0,0,0.6)]"
      >
        <div className="flex items-center justify-between px-5 pt-5">
          <h2 className="font-display text-[19px] font-medium text-ink">
            {t("Report this profile")}
          </h2>
          <button
            onClick={onClose}
            aria-label={t("Close")}
            className="grid h-9 w-9 place-items-center rounded-full text-ink-subtle transition-colors hover:bg-raised hover:text-ink"
          >
            <X size={18} />
          </button>
        </div>
        {phase === "sent" ? (
          <div className="flex flex-col items-center gap-3 px-5 py-8 text-center">
            <Check size={28} className="text-ink" />
            <p className="text-[14px] text-ink">{t("Thanks. The report was sent.")}</p>
            <p className="text-[12.5px] text-ink-muted">
              {t("It is reviewed by hand. You will not get a reply.")}
            </p>
          </div>
        ) : (
          <>
            <p className="px-5 pt-1 text-[12.5px] text-ink-muted">
              {t("Why are you reporting @{handle}?", { handle })}
            </p>
            <div className="flex flex-col gap-1 px-5 pt-3" role="radiogroup">
              {REPORT_REASONS.map((r) => (
                <label
                  key={r}
                  className="flex min-h-10 cursor-pointer items-center gap-3 rounded-lg px-3 text-[14px] text-ink hover:bg-raised"
                >
                  <input
                    type="radio"
                    name="report-reason"
                    checked={reason === r}
                    onChange={() => setReason(r)}
                  />
                  {t(LABELS[r])}
                </label>
              ))}
            </div>
            <div className="px-5 pt-3">
              <textarea
                value={details}
                onChange={(e) => setDetails(e.target.value.slice(0, 500))}
                placeholder={t("Anything we should know (optional)")}
                rows={3}
                className="w-full resize-none rounded-xl border border-edge bg-canvas p-3 text-[14px] text-ink outline-none transition-colors placeholder:text-ink-subtle focus:border-ink"
              />
            </div>
            {phase === "failed" && (
              <p className="px-5 pt-2 text-[12.5px] text-danger">
                {t(
                  "The report could not be sent. Check your connection and sign-in, then try again.",
                )}
              </p>
            )}
            <div className="flex justify-end gap-2 px-5 py-5">
              <button
                onClick={onClose}
                className="min-h-11 rounded-md px-4 text-[14px] text-ink-muted hover:text-ink"
              >
                {t("Cancel")}
              </button>
              <button
                onClick={send}
                disabled={phase === "sending"}
                className="inline-flex min-h-11 items-center gap-2 rounded-md bg-ink px-4 text-[14px] font-medium text-canvas hover:opacity-90 disabled:opacity-60"
              >
                {phase === "sending" && <Loader2 size={16} className="animate-spin" />}
                {t("Send report")}
              </button>
            </div>
          </>
        )}
      </div>
    </SoftDiv>,
    document.body,
  );
}
