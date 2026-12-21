import { ArrowLeft } from "lucide-react";
import { useT } from "@/lib/i18n";
import { useView } from "@/lib/view";

export function BackChrome() {
  const { canGoBack, goBack, topKind, chromeHidden } = useView();
  const t = useT();
  if (!canGoBack || chromeHidden) return null;
  if (topKind === "picker") return null;
  return (
    <button
      onClick={goBack}
      className="flex h-8 shrink-0 items-center gap-1.5 rounded-lg ps-2 pe-3 text-[13px] font-medium text-ink-muted transition-colors hover:bg-ink/[0.07] hover:text-ink"
    >
      <ArrowLeft size={16} strokeWidth={2.2} className="dir-icon" />
      {t("common.back")}
    </button>
  );
}
