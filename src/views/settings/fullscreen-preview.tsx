import { useT } from "@/lib/i18n";
import { PlayerPreviewFrame } from "./player-preview-frame";

export function FullscreenPreview({ mode }: { mode: string }) {
  const t = useT();
  // A Mac has a menu bar and a Dock, and switches apps with Command-Tab.
  const note =
    mode === "maximized"
      ? t("Fills the screen, but the title bar, the menu bar and the Dock stay.")
      : mode === "borderless"
        ? t("Same coverage, but still a window, so switching apps stays instant.")
        : t("Covers everything. The menu bar and the Dock are hidden.");
  return (
    <PlayerPreviewFrame
      windowed={mode === "maximized"}
      note={note}
      imagePosition="center top"
      sampleIndex={16}
    />
  );
}
