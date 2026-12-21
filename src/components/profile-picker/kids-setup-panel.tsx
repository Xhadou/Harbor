import type { ReactNode } from "react";
import {
  PANEL_CARD,
  PANEL_CARD_HOVER,
  PANEL_CHIP,
  PANEL_PRIMARY,
  PANEL_SECTION_LABEL,
} from "@/components/panel-kit";
import { SoftDiv } from "@/components/soft-swap";
import { useT } from "@/lib/i18n";
import type { KidConfig } from "@/lib/profiles";
import { PanelSwitch } from "./panel-switch";

const KID_AVATARS = [1, 2, 3, 4, 5].map((n) => `/kids/avatars/kid-${n}.webp`);
const AGES = [3, 5, 7, 9, 12];
const CURFEWS: { label: string; v: number | null }[] = [
  { label: "No limit", v: null },
  { label: "30 min", v: 30 },
  { label: "1 hour", v: 60 },
  { label: "1½ hr", v: 90 },
  { label: "2 hr", v: 120 },
  { label: "3 hr", v: 180 },
];

/** The parent PIN as the form has it; `onOpens` is left out where opening has its own lock. */
export type KidPinControls = {
  isSet: boolean;
  opens: boolean;
  onSet: () => void;
  onChange: () => void;
  onRemove: () => void;
  onOpens?: (opens: boolean) => void;
};

export function KidsSetupPanel({
  avatar,
  setAvatar,
  kid,
  setKid,
  pin,
}: {
  avatar: string | null;
  setAvatar: (v: string) => void;
  kid: KidConfig;
  setKid: (next: KidConfig) => void;
  pin: KidPinControls;
}) {
  const t = useT();
  return (
    <div className="flex flex-col gap-5">
      <Section label={t("Pick an avatar")}>
        <div className="flex flex-wrap gap-3">
          {KID_AVATARS.map((src, index) => {
            const on = avatar === src;
            return (
              <button
                key={src}
                type="button"
                aria-label={t("Kids avatar {number}", { number: index + 1 })}
                aria-pressed={on}
                onClick={() => setAvatar(src)}
                className={`h-14 w-14 shrink-0 overflow-hidden rounded-full ring-offset-2 ring-offset-elevated transition-[box-shadow,opacity] duration-200 ${
                  on ? "ring-2 ring-ink" : "opacity-75 ring-1 ring-edge hover:opacity-100"
                }`}
              >
                <img src={src} alt="" draggable={false} className="h-full w-full object-cover" />
              </button>
            );
          })}
        </div>
      </Section>

      <Section label={t("Age level")} note={t("Sets the age level for the kids space.")}>
        <Choices>
          {AGES.map((a) => (
            <Choice key={a} on={kid.age === a} onClick={() => setKid({ ...kid, age: a })}>
              {a}
            </Choice>
          ))}
        </Choices>
      </Section>

      <Section
        label={t("Daily watch time")}
        note={t(
          "Stops playback when the daily limit is reached. A parent PIN lets you allow more time.",
        )}
      >
        <Choices>
          {CURFEWS.map((c) => (
            <Choice
              key={c.label}
              on={kid.curfewMinutes === c.v}
              onClick={() => setKid({ ...kid, curfewMinutes: c.v })}
            >
              {t(c.label)}
            </Choice>
          ))}
        </Choices>
      </Section>

      <Section label={t("Parent PIN")}>
        <div data-kid-pin="" className={PANEL_CARD}>
          <div className="flex items-center justify-between gap-4 px-3.5 py-3">
            <span className="flex min-w-0 flex-col gap-0.5">
              <span className="text-[14px] font-semibold text-ink">
                {pin.isSet ? t("4-digit PIN is set.") : t("No PIN set.")}
              </span>
              <span className="text-[12.5px] leading-[18px] text-ink-subtle">
                {t("Asked for to leave this profile, to allow more watch time and to delete it.")}
              </span>
            </span>
            <span className="flex shrink-0 items-center gap-2">
              {pin.isSet ? (
                <>
                  <button type="button" onClick={pin.onChange} className={`${PANEL_CHIP} h-8`}>
                    {t("Change PIN")}
                  </button>
                  <button
                    type="button"
                    onClick={pin.onRemove}
                    className={`${PANEL_CHIP} h-8 hover:text-danger`}
                  >
                    {t("common.remove")}
                  </button>
                </>
              ) : (
                <button type="button" onClick={pin.onSet} className={PANEL_PRIMARY}>
                  {t("Set PIN")}
                </button>
              )}
            </span>
          </div>
          {pin.isSet && pin.onOpens && (
            <SoftDiv data-arrives="rise">
              <button
                type="button"
                role="switch"
                aria-checked={pin.opens}
                onClick={() => pin.onOpens?.(!pin.opens)}
                className={`flex w-full items-center justify-between gap-4 rounded-b-xl border-t border-edge-soft px-3.5 py-3 text-start ${PANEL_CARD_HOVER}`}
              >
                <span className="flex min-w-0 flex-col gap-0.5">
                  <span className="text-[14px] font-semibold text-ink">
                    {t("Also ask before opening")}
                  </span>
                  <span className="text-[12.5px] leading-[18px] text-ink-subtle">
                    {pin.opens
                      ? t("This profile opens only with the PIN.")
                      : t("Anyone can open this profile without a PIN.")}
                  </span>
                </span>
                <PanelSwitch on={pin.opens} />
              </button>
            </SoftDiv>
          )}
        </div>
      </Section>
    </div>
  );
}

function Section({ label, note, children }: { label: string; note?: string; children: ReactNode }) {
  return (
    <div className="flex flex-col gap-2">
      <span className={PANEL_SECTION_LABEL}>{label}</span>
      {children}
      {note && <p className="text-[12.5px] leading-[18px] text-ink-subtle">{note}</p>}
    </div>
  );
}

function Choices({ children }: { children: ReactNode }) {
  return <div className={`flex gap-1 p-1 ${PANEL_CARD}`}>{children}</div>;
}

function Choice({
  on,
  onClick,
  children,
}: {
  on: boolean;
  onClick: () => void;
  children: ReactNode;
}) {
  return (
    <button
      type="button"
      aria-pressed={on}
      onClick={onClick}
      className={`h-8 min-w-0 flex-1 whitespace-nowrap rounded-lg px-1.5 text-[13px] font-medium transition-colors duration-200 ${
        on ? "bg-ink/[0.14] text-ink" : "text-ink-muted hover:bg-ink/[0.06] hover:text-ink"
      }`}
    >
      {children}
    </button>
  );
}
