import { Loader2, X } from "lucide-react";
import { Play } from "@/components/icons/play-filled";
import { PANEL, PANEL_CORNER_BUTTON } from "@/components/panel-kit";
import { SoftDiv } from "@/components/soft-swap";
import { useT } from "@/lib/i18n";
import type { ScoredStream } from "@/lib/streams/types";
import { QUALITY_LABEL, qualityKey } from "./quality";
import { isCurrentStream, streamKey } from "./switcher-row";

export function KidsStreamSwitcher({
  list,
  onPick,
  onClose,
  resolvingKey,
  currentUrl,
  currentInfoHash,
  currentFileIdx,
}: {
  list: ScoredStream[];
  onPick: (stream: ScoredStream) => void;
  onClose: () => void;
  resolvingKey: string | null;
  currentUrl: string;
  currentInfoHash?: string | null;
  currentFileIdx?: number | null;
}) {
  const t = useT();
  const options = list.slice(0, 6);

  return (
    <SoftDiv
      data-arrives=""
      data-harbor-stream-switcher
      className="pointer-events-auto absolute inset-0 z-[60] flex items-center justify-center bg-black/72 px-8 backdrop-blur-md"
      onClick={(e) => {
        if (e.target === e.currentTarget) onClose();
      }}
    >
      <div className={`picker-rise relative w-full max-w-[480px] p-5 ${PANEL}`}>
        <button
          type="button"
          onClick={onClose}
          aria-label={t("Close")}
          className={`absolute end-4 top-4 ${PANEL_CORNER_BUTTON}`}
        >
          <X size={15} strokeWidth={2.2} />
        </button>
        <h2 className="pe-10 text-[20px] font-semibold text-ink">{t("Pick a video")}</h2>
        <p className="mt-1 pe-10 text-[14px] leading-snug text-ink-muted">
          {options.length === 0
            ? t("No videos right now. Ask a grown-up!")
            : t("Tap one until your show plays nice and clear!")}
        </p>
        <div className="mt-4 flex flex-col gap-2">
          {options.map((s, i) => {
            const resolving = resolvingKey === streamKey(s);
            const isCurrent = isCurrentStream(s, currentUrl, currentInfoHash, currentFileIdx);
            const quality = QUALITY_LABEL[qualityKey(s)];
            return (
              <button
                key={`${s.addonId}-${s.infoHash ?? s.url ?? i}`}
                type="button"
                onClick={() => onPick(s)}
                disabled={resolving}
                className={`flex h-16 w-full items-center gap-4 rounded-xl px-4 text-start transition-colors duration-200 disabled:cursor-default ${
                  isCurrent
                    ? "bg-ink/[0.14] ring-1 ring-ink/30"
                    : "bg-ink/[0.05] hover:bg-ink/[0.1]"
                }`}
              >
                <span className="flex min-w-0 flex-1 flex-col">
                  <span className="text-[16px] font-semibold text-ink">
                    {isCurrent ? t("Playing now") : t("Video {n}", { n: i + 1 })}
                  </span>
                  {quality && <span className="text-[13px] text-ink-subtle">{quality}</span>}
                </span>
                <span className="grid h-9 w-9 shrink-0 place-items-center rounded-full bg-ink/[0.1] text-ink">
                  {resolving ? (
                    <Loader2 size={17} strokeWidth={2.4} className="animate-spin" />
                  ) : (
                    <Play size={14} fill="currentColor" className="ms-0.5" />
                  )}
                </span>
              </button>
            );
          })}
        </div>
      </div>
    </SoftDiv>
  );
}
