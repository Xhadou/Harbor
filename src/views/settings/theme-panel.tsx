import { SoftDiv } from "@/components/soft-swap";
import { Move } from "./icons";
import { useState } from "react";
import { useSettings } from "@/lib/settings";
import { useT } from "@/lib/i18n";
import { Section, ToggleRow } from "./shared";
import { SettingGroup } from "./kit";
import { useSubTabs } from "./sub-tabs";
import { AmbienceSection, DisplaySection } from "./theme-panel/display-section";
import { LogoPicker } from "./theme-panel/logo-picker";
import { StartupArtworkSettings } from "./theme-panel/startup-artwork";

const isTauri = typeof window !== "undefined" && "__TAURI_INTERNALS__" in window;

type Tab = "logo" | "interface" | "ambience" | "window";

export function ThemePanel() {
  const t = useT();
  const [tab, setTab] = useState<Tab>("logo");

  const tabs = [
    { id: "logo" as const, label: t("Logo & icon") },
    { id: "interface" as const, label: t("Interface") },
    { id: "ambience" as const, label: t("Ambience") },
    ...(isTauri ? [{ id: "window" as const, label: t("Window") }] : []),
  ];

  useSubTabs(tabs, tab, (id) => setTab(id as Tab));

  return (
    <>
      <SoftDiv key={tab} className="harbor-cascade flex flex-col gap-10">
        {tab === "logo" && <LogoTab />}
        {tab === "interface" && <DisplaySection />}
        {tab === "ambience" && <AmbienceSection />}
        {tab === "window" && <WindowTab />}
      </SoftDiv>
    </>
  );
}

function LogoTab() {
  const t = useT();
  return (
    <>
      <Section title={t("Logo & app icon")} bare>
        <LogoPicker />
      </Section>
      <StartupArtworkSettings />
    </>
  );
}

function WindowTab() {
  const t = useT();
  return (
    <>
      {isTauri && (
        <Section
          title={t("Moving the window")}
          subtitle={t("Choose where you can grab Harbor to drag it around your screen.")}
        >
          <SettingGroup>
            <DragAnywhereRow />
          </SettingGroup>
        </Section>
      )}
    </>
  );
}

function DragAnywhereRow() {
  const t = useT();
  const { settings, update } = useSettings();
  const on = settings.dragAnywhere;
  return (
    <ToggleRow
      label={t("Drag the window from anywhere")}
      newId="theme:drag-anywhere"
      sub={t(
        "Move Harbor by dragging any empty space on a page, not just the top bar. Leave this off to keep clicks inside pages from nudging the window.",
      )}
      value={on}
      onChange={(dragAnywhere) => update({ dragAnywhere })}
      leading={<Move size={18} strokeWidth={2} />}
    />
  );
}
