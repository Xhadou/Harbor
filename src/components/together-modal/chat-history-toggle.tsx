import { History } from "lucide-react";
import { useT } from "@/lib/i18n";
import { RoomSettingToggle } from "./host-options";

export function ChatHistoryToggle() {
  const t = useT();
  return (
    <RoomSettingToggle
      setting="togetherChatHistoryOpen"
      icon={History}
      title={t("Keep chat history open")}
      description={t("Shows earlier messages over the video")}
      className="rounded-lg bg-white/[0.06] hover:bg-white/[0.10]"
    />
  );
}
