import { Laptop, Monitor, Smartphone, Tv } from "lucide-react";
import { useEffect, useState } from "react";
import { subscribeSyncStatus } from "@/lib/profile-sync/status";
import {
  AUTO_END_CHOICES,
  endNewerSessions,
  endSession,
  listSessions,
  renameOwnSession,
  setAutoEndDays,
  subscribeSessions,
  type SessionView,
} from "@/lib/profile-sync/sessions";
import { useT } from "@/lib/i18n";
import { OptionScale, SettingGroup, SettingRow } from "@/views/settings/kit";
import { SButton } from "@/views/settings/ui";
import { TextField } from "./fields";

function iconFor(s: SessionView) {
  const cls = "h-[18px] w-[18px]";
  if (s.os.startsWith("Android")) {
    return s.name === "Android TV" ? <Tv className={cls} /> : <Smartphone className={cls} />;
  }
  if (s.os.startsWith("macOS")) return <Laptop className={cls} />;
  return <Monitor className={cls} />;
}

/** "14:02" today, "Mon" this week, a date after that: how Telegram labels last activity. */
function lastActive(ts: number): string {
  const d = new Date(ts);
  const age = Date.now() - ts;
  if (age < 24 * 3600_000) return d.toLocaleTimeString([], { hour: "2-digit", minute: "2-digit" });
  if (age < 7 * 24 * 3600_000) return d.toLocaleDateString([], { weekday: "short" });
  return d.toLocaleDateString([], { day: "2-digit", month: "2-digit", year: "2-digit" });
}

/**
 * Every device signed in to this Harbor account. A device may sign out only the ones that
 * arrived after it (lib/profile-sync/sessions.ts).
 */
export function ActiveSessions() {
  const t = useT();
  const [view, setView] = useState(listSessions);
  const [confirming, setConfirming] = useState<string | null>(null);
  const [renaming, setRenaming] = useState(false);
  const [name, setName] = useState("");

  useEffect(() => {
    const read = () => setView(listSessions());
    const offSessions = subscribeSessions(read);
    const offStatus = subscribeSyncStatus(read);
    return () => {
      offSessions();
      offStatus();
    };
  }, []);

  const current = view.sessions.find((s) => s.current);
  const others = view.sessions.filter((s) => !s.current);
  if (!current) return null;
  const anyEndable = others.some((s) => s.endable);

  const durations: Record<number, string> = {
    7: t("1 week"),
    30: t("1 month"),
    90: t("3 months"),
    180: t("6 months"),
    365: t("1 year"),
  };

  return (
    <SettingGroup label={t("Active sessions")}>
      <SettingRow
        label={current.name}
        desc={`${current.app}, ${current.os} · ${t("online")}`}
        icon={iconFor(current)}
      >
        {!renaming && (
          <SButton
            onClick={() => {
              setName(current.name);
              setRenaming(true);
            }}
          >
            {t("Rename")}
          </SButton>
        )}
      </SettingRow>
      {renaming && (
        <div className="flex flex-col gap-3 px-1 pb-2">
          <TextField
            label={t("Device name")}
            value={name}
            onChange={setName}
            maxLength={60}
            onEnter={() => {
              renameOwnSession(name);
              setRenaming(false);
            }}
          />
          <div className="flex gap-2">
            <SButton
              variant="primary"
              onClick={() => {
                renameOwnSession(name);
                setRenaming(false);
              }}
            >
              {t("Save")}
            </SButton>
            <SButton onClick={() => setRenaming(false)}>{t("Cancel")}</SButton>
          </div>
        </div>
      )}

      {anyEndable && (
        <SettingRow
          label={t("Sign out all newer sessions")}
          desc={t(
            "Signs out every device that signed in after this one. Only a device that was here first can sign another out.",
          )}
        >
          {confirming === "*" ? (
            <>
              <SButton
                variant="danger"
                onClick={() => {
                  endNewerSessions();
                  setConfirming(null);
                }}
              >
                {t("Sign out")}
              </SButton>
              <SButton onClick={() => setConfirming(null)}>{t("Cancel")}</SButton>
            </>
          ) : (
            <SButton variant="danger" onClick={() => setConfirming("*")}>
              {t("Sign out")}
            </SButton>
          )}
        </SettingRow>
      )}

      {others.length === 0 ? (
        <SettingRow label={t("No other devices are signed in.")} />
      ) : (
        others.map((s) => (
          <SettingRow
            key={s.id}
            label={s.name}
            desc={`${s.app}, ${s.os} · ${lastActive(s.lastSeen)}${
              s.endable ? "" : ` · ${t("Signed in before this device")}`
            }`}
            icon={iconFor(s)}
          >
            {s.endable &&
              (confirming === s.id ? (
                <>
                  <SButton
                    variant="danger"
                    onClick={() => {
                      endSession(s.id);
                      setConfirming(null);
                    }}
                  >
                    {t("Sign out")}
                  </SButton>
                  <SButton onClick={() => setConfirming(null)}>{t("Cancel")}</SButton>
                </>
              ) : (
                <SButton onClick={() => setConfirming(s.id)}>{t("Sign out")}</SButton>
              ))}
          </SettingRow>
        ))
      )}

      <SettingRow
        label={t("Automatically sign out old sessions")}
        desc={t("If inactive for")}
        wide
      >
        <OptionScale
          value={view.autoEndDays}
          options={AUTO_END_CHOICES}
          onChange={(d) => setAutoEndDays(d)}
          format={(d) => durations[d] ?? String(d)}
        />
      </SettingRow>
    </SettingGroup>
  );
}
