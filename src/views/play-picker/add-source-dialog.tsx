import { useEffect, useId, useRef } from "react";
import { useLeaveSoftly } from "@/lib/soft-leave";
import { ModalShell, useModalExit } from "@/components/modal-shell";
import { StreamSourceSetup } from "@/components/stream-source-setup";
import type { Addon } from "@/lib/addons";
import type { Meta } from "@/lib/cinemeta";
import { useT } from "@/lib/i18n";
import { useActiveKid } from "@/lib/profiles";
import { useView } from "@/lib/view";
import { BackdropLayer } from "./backdrop-layer";

const NO_SOURCES: Addon[] = [];

/**
 * Play was pressed with nothing to play from. The setup's "add a streaming
 * source" step opens over the title's artwork; once a source is added the
 * picker reads its addons again and carries on with this title. A child is only
 * told to ask someone.
 */
export function AddSourceDialog({
  meta,
  backdropSrc,
  onCancel,
}: {
  meta: Meta;
  backdropSrc?: string;
  onCancel: () => void;
}) {
  const t = useT();
  const kid = useActiveKid();
  const { setView } = useView();
  const { closing, close } = useModalExit(onCancel);
  const titleId = useId();

  // The dialog starts the keyboard at its heading, not in the link field:
  // focusing a field must not begin editing it.
  useEffect(() => {
    document.getElementById(titleId)?.focus({ preventScroll: true });
  }, [titleId]);

  const screenRef = useRef<HTMLElement>(null);
  useLeaveSoftly(screenRef);
  const cancel = (
    <button type="button" onClick={close} className="mac-btn mac-btn-secondary flex">
      {t("Cancel")}
    </button>
  );
  return (
    <main
      ref={screenRef}
      data-arrives=""
      className="absolute inset-0 z-60 overflow-hidden bg-canvas"
    >
      <BackdropLayer src={backdropSrc} />
      <ModalShell closing={closing} onDismiss={close} width={440} labelledBy={titleId}>
        <div className="min-h-0 overflow-y-auto p-6">
          {kid ? (
            <div className="flex flex-col gap-4">
              <h1 id={titleId} tabIndex={-1} className="mac-type-heading text-ink outline-none">
                {t("No videos right now. Ask a grown-up!")}
              </h1>
              <div className="flex justify-end">{cancel}</div>
            </div>
          ) : (
            <StreamSourceSetup
              titleId={titleId}
              sources={NO_SOURCES}
              playing={meta.name}
              onBrowse={() => setView("addons")}
              dialog
              footer={cancel}
            />
          )}
        </div>
      </ModalShell>
    </main>
  );
}
