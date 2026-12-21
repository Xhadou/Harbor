import { useState } from "react";
import {
  ChevronDown,
  Crown,
  ListChecks,
  Lock,
  PlayCircle,
  WifiOff,
  type LucideIcon,
} from "lucide-react";
import { useSettings } from "@/lib/settings";
import { useKnobAnim } from "@/lib/knob-anim";
import { useT } from "@/lib/i18n";

type RoomSettingKey =
  | "togetherGuestsPick"
  | "togetherAutoStart"
  | "togetherHostOnlyControls"
  | "togetherChatHistoryOpen";

export function RoomSettingToggle(props: {
  setting: RoomSettingKey;
  icon: LucideIcon;
  title: string;
  description: string;
  className?: string;
}) {
  const { settings, update } = useSettings();
  const on = settings[props.setting];
  const knob = useKnobAnim(on);
  const Icon = props.icon;
  return (
    <button
      onClick={() => update({ [props.setting]: !on })}
      className={`flex h-12 w-full items-center justify-between gap-2 px-3 text-[12.5px] text-ink-muted transition-colors hover:bg-white/[0.06] hover:text-ink ${props.className ?? ""}`}
      aria-pressed={on}
    >
      <span className="flex min-w-0 items-center gap-2">
        <Icon size={13} strokeWidth={1.9} className="shrink-0" />
        <span className="flex min-w-0 flex-col text-start">
          <span className="truncate">{props.title}</span>
          <span className="truncate text-[10.5px] text-ink-subtle">{props.description}</span>
        </span>
      </span>
      <span
        aria-hidden
        className={`relative inline-flex h-5 w-9 shrink-0 items-center rounded-full px-0.5 transition-colors ${
          on ? "bg-accent" : "bg-edge"
        }`}
      >
        <span
          className={`block h-4 w-4 rounded-full bg-white shadow-sm ${
            on ? "translate-x-4 rtl:-translate-x-4" : "translate-x-0"
          } ${knob}`}
        />
      </span>
    </button>
  );
}

function GuestPickToggle() {
  const t = useT();
  return (
    <RoomSettingToggle
      setting="togetherGuestsPick"
      icon={ListChecks}
      title={t("Guests pick their own source")}
      description={t("Prompts guests to choose instead of auto-matching")}
    />
  );
}

function AutoStartToggle() {
  const t = useT();
  return (
    <RoomSettingToggle
      setting="togetherAutoStart"
      icon={PlayCircle}
      title={t("Start when everyone is ready")}
      description={t("Counts down, then plays for the room")}
    />
  );
}

function HostOnlyToggle() {
  const t = useT();
  return (
    <RoomSettingToggle
      setting="togetherHostOnlyControls"
      icon={Lock}
      title={t("Only I control playback")}
      description={t("Guests can't play, pause or skip")}
    />
  );
}

const DROP_POLICIES = ["keep-playing", "auto", "always"] as const;

const THUMB_AT = {
  "keep-playing": "translate-x-0",
  auto: "translate-x-full rtl:-translate-x-full",
  always: "translate-x-[200%] rtl:-translate-x-[200%]",
};

/**
 * What the host's room does when someone's connection drops. Holding a
 * dropped person needs relay v12; on older relays the room always keeps playing.
 */
function DropPolicySelect(props: { supported: boolean }) {
  const { settings, update } = useSettings();
  const t = useT();
  const current = props.supported ? settings.togetherDropPolicy : "keep-playing";
  const label = {
    "keep-playing": t("Keep playing"),
    auto: t("Automatic"),
    always: t("Always wait"),
  };
  const hint = {
    "keep-playing": t("Everyone else carries on"),
    auto: t("Pauses and waits in rooms of up to 3 people"),
    always: t("Pauses and waits up to 2 minutes for them to rejoin"),
  };
  return (
    <div className="flex flex-col gap-2 px-3 py-2.5 text-[12.5px] text-ink-muted">
      <span className="flex items-center gap-2">
        <WifiOff size={13} strokeWidth={1.9} className="shrink-0" />
        <span className="flex min-w-0 flex-col">
          <span className="truncate">{t("When someone drops")}</span>
          <span className="truncate text-[10.5px] text-ink-subtle">
            {props.supported ? hint[current] : t("Update your relay to use this")}
          </span>
        </span>
      </span>
      <div
        role="radiogroup"
        aria-label={t("When someone drops")}
        className={`relative grid grid-cols-3 rounded-md bg-canvas p-0.5 transition-opacity ${
          props.supported ? "" : "opacity-50"
        }`}
      >
        <span
          aria-hidden
          className={`absolute inset-y-0.5 start-0.5 w-[calc((100%-4px)/3)] rounded-[5px] bg-ink transition-transform duration-300 ease-out motion-reduce:transition-none ${THUMB_AT[current]}`}
        />
        {DROP_POLICIES.map((policy) => (
          <button
            key={policy}
            type="button"
            role="radio"
            aria-checked={current === policy}
            disabled={!props.supported}
            onClick={() => update({ togetherDropPolicy: policy })}
            className={`relative h-7 truncate rounded-[5px] px-1 text-[11.5px] font-medium transition-colors duration-200 ${
              current === policy ? "text-canvas" : "text-ink-subtle enabled:hover:text-ink"
            }`}
          >
            {label[policy]}
          </button>
        ))}
      </div>
    </div>
  );
}

export function HostOptions(props: { dropPolicySupported: boolean }) {
  const t = useT();
  const [open, setOpen] = useState(false);
  return (
    <div className="overflow-hidden rounded-lg bg-white/[0.06]">
      <button
        type="button"
        onClick={() => setOpen(!open)}
        aria-expanded={open}
        className="flex h-10 w-full items-center justify-between gap-2 px-3 text-[12.5px] text-ink-muted transition-colors hover:bg-white/[0.06] hover:text-ink"
      >
        <span className="flex items-center gap-2">
          <Crown size={13} strokeWidth={1.9} />
          {t("Host options")}
        </span>
        <ChevronDown
          size={14}
          strokeWidth={2}
          aria-hidden
          className={`transition-transform duration-300 ease-out motion-reduce:transition-none ${
            open ? "rotate-180" : ""
          }`}
        />
      </button>
      <div
        inert={!open}
        onTransitionEnd={(event) => {
          if (open && event.target === event.currentTarget && event.propertyName === "opacity")
            event.currentTarget.scrollIntoView({ block: "nearest", behavior: "smooth" });
        }}
        className={`grid transition-[grid-template-rows,opacity] duration-300 ease-out motion-reduce:transition-none ${
          open ? "grid-rows-[1fr] opacity-100" : "grid-rows-[0fr] opacity-0"
        }`}
      >
        <div className="min-h-0 overflow-hidden">
          <GuestPickToggle />
          <AutoStartToggle />
          <HostOnlyToggle />
          <DropPolicySelect supported={props.dropPolicySupported} />
        </div>
      </div>
    </div>
  );
}
