import { SoftDiv } from "@/components/soft-swap";
import { AppWindow, Frame, Move, PanelTop, PanelTopDashed } from "./icons";
import { useState, type ReactNode } from "react";
import { useSettings } from "@/lib/settings";
import { isMacDesktop } from "@/lib/platform";
import { useT } from "@/lib/i18n";
import { Section, Segmented, ToggleRow } from "./shared";
import { SettingGroup, SettingRow } from "./kit";
import { useSubTabs } from "./sub-tabs";
import { AmbienceSection, DisplaySection } from "./theme-panel/display-section";
import { LogoPicker } from "./theme-panel/logo-picker";
import { StartupArtworkSettings } from "./theme-panel/startup-artwork";
import { HybridBarArt, TitleBarArt, WindowControlArt } from "./theme-panel/window-control-art";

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
  const { settings } = useSettings();
  return (
    <>
      {/* A Mac's title bar and its buttons are the system's: there is nothing here to choose. */}
      {isTauri && !isMacDesktop() && (
        <Section
          title={t("Window title bar")}
          subtitle={t(
            "Choose whether your operating system draws the title bar, or Harbor draws its own.",
          )}
        >
          <SettingGroup>
            <NativeTitleBarRow />
          </SettingGroup>
          <SettingGroup label={t("Harbor's own bar")}>
            <HybridBarRow />
            <TopbarAppearanceRow />
            {settings.topbarAppearance !== "transparent" && <TopbarScrollBlurRow />}
          </SettingGroup>
        </Section>
      )}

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

function ArtPreview({ caption, children }: { caption: string; children: ReactNode }) {
  return (
    <span className="flex flex-col gap-2.5">
      <span className="harbor-settings-label">{caption}</span>
      {children}
    </span>
  );
}

function NativeTitleBarRow() {
  const t = useT();
  const { settings, update } = useSettings();
  const on = settings.useNativeTitleBar;
  return (
    <ToggleRow
      label={t("Use the native window title bar")}
      sub={t(
        "Show your operating system's own title bar with its minimize, maximize, and close buttons. They stay reachable everywhere, including while a video is playing. Turn this off to use Harbor's built-in window buttons.",
      )}
      value={on}
      onChange={(useNativeTitleBar) => update({ useNativeTitleBar })}
      leading={<AppWindow size={18} strokeWidth={2} />}
      preview={
        <ArtPreview caption={t("Use the native window title bar")}>
          <TitleBarArt />
        </ArtPreview>
      }
    />
  );
}

function HybridBarRow() {
  const t = useT();
  const { settings, update } = useSettings();
  const nativeOn = settings.useNativeTitleBar;
  const on = settings.hybridTitleBar && !nativeOn;
  return (
    <ToggleRow
      label={t("Native-style hybrid bar")}
      sub={t(
        "Tuck clean, native-looking window buttons into the top corner, with hover labels. On macOS they become traffic-light dots. Blends into Harbor while feeling like your system's own title bar.",
      )}
      lockReason={
        nativeOn
          ? t("Turn off the native window title bar above to use Harbor's hybrid bar instead.")
          : undefined
      }
      value={on}
      onChange={(hybridTitleBar) => update({ hybridTitleBar })}
      leading={<PanelTopDashed size={18} strokeWidth={2} />}
      preview={
        <ArtPreview caption={t("Native-style hybrid bar")}>
          <HybridBarArt />
        </ArtPreview>
      }
    />
  );
}

function TopbarScrollBlurRow() {
  const t = useT();
  const { settings, update } = useSettings();
  const on = settings.topbarScrollBlur;
  return (
    <ToggleRow
      label={t("Frost the top bar on scroll")}
      sub={t(
        "As you scroll, the top bar frosts over the content beneath it. Off by default; it uses a blur, so leave it off on lower-end machines.",
      )}
      value={on}
      onChange={(topbarScrollBlur) => update({ topbarScrollBlur })}
      leading={<PanelTop size={18} strokeWidth={2} />}
    />
  );
}

function TopbarAppearanceRow() {
  const t = useT();
  const { settings, update } = useSettings();
  const nativeOn = settings.useNativeTitleBar;
  const lockedNote = nativeOn
    ? t(
        "The operating system draws native window controls, so Harbor cannot change their appearance.",
      )
    : undefined;
  return (
    <SettingRow
      wide
      icon={<Frame size={18} strokeWidth={2} />}
      label={t("Top-right controls")}
      lockReason={lockedNote}
      tip={t(
        "Choose how Watch Together and the minimize, maximize, and close buttons look. Liquid glass replaces the clean transparent controls.",
      )}
      desc={lockedNote ?? t("How Watch Together and the window buttons are drawn.")}
    >
      <div inert={nativeOn} className="flex w-full flex-col items-start gap-4">
        <Segmented
          value={settings.topbarAppearance}
          options={[
            { value: "transparent", label: t("Clean transparent") },
            { value: "glass", label: t("Liquid glass") },
            { value: "filled", label: t("Filled") },
          ]}
          onChange={(topbarAppearance) =>
            update({
              topbarAppearance,
            })
          }
        />
        <WindowControlArt style={settings.topbarAppearance} />
      </div>
    </SettingRow>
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
