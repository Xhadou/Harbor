import { useT } from "@/lib/i18n";
import { useOpensLinks } from "@/lib/windows-links";
import { SettingGroup } from "./kit";
import { ToggleRow } from "./shared";

/** Windows only: the original Harbor may be installed, and only one app can open these links. */
export function HarborLinksRow() {
  const t = useT();
  const [on, change] = useOpensLinks("harbor");
  return (
    <SettingGroup>
      <ToggleRow
        label={t("Open harbor:// links in this app")}
        sub={t(
          "Invites and shared titles and lists use these links. Turn this off and the app that had them before opens them again.",
        )}
        value={on}
        onChange={change}
      />
    </SettingGroup>
  );
}
