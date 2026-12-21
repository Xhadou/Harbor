import { useEffect, useState, type CSSProperties } from "react";
import {
  Lock,
  LogIn,
  LogOut,
  Pencil,
  Plus,
  Settings as SettingsIcon,
  UserRound,
  Users,
} from "lucide-react";
import { useT } from "@/lib/i18n";
import { useSettings } from "@/lib/settings";
import { useParental } from "@/lib/parental";
import { getSecondaryPrivileges } from "@/lib/profiles/privileges";
import { ProfileAvatar, SubtitleText } from "./account-menu-parts";
import type { AccountMenuController } from "./use-account-menu";
import { loadNuvioState } from "@/lib/nuvio/nuvio-client";
import { signOutNuvio } from "@/lib/nuvio/nuvio-auth";
import { resolveNuvioAvatar } from "@/lib/nuvio/nuvio-profiles";
import type { NuvioProfile } from "@/lib/nuvio/nuvio-types";
import {
  isStremioActivePrimary,
  activeProfileIsPrimary,
  isNuvioProviderActive,
} from "@/lib/active-profile-id";
import { isPlaceholderName } from "@/lib/profiles";
import {
  PANEL,
  PANEL_ACTION,
  PANEL_ICON,
  PANEL_LABEL,
  PANEL_ROW,
  PANEL_RULE,
} from "@/components/panel-kit";

const ITEM = PANEL_ROW;
const ACTION = `mt-0.5 ${PANEL_ACTION}`;
const ICON = PANEL_ICON;
const RULE = PANEL_RULE;
const LABEL = PANEL_LABEL;

export function AccountMenuPanel({
  ctrl,
  positionClass,
  showHeader = false,
  showSettings = false,
  onOpenSettings,
  settingsActive = false,
  state = "open",
  origin = "top-end",
}: {
  ctrl: AccountMenuController;
  positionClass: string;
  showHeader?: boolean;
  showSettings?: boolean;
  onOpenSettings?: () => void;
  settingsActive?: boolean;
  /** "closing" while it is on its way out: it stays in the page until it has gone. */
  state?: "open" | "closing";
  /** The corner it grows out of and goes back into: the one nearest what opened it. */
  origin?: "top-end" | "top-start" | "bottom-start" | "bottom-end";
}) {
  const t = useT();
  const { settings } = useSettings();
  const isNuvio =
    settings.accountProvider === "nuvio" ||
    (typeof isNuvioProviderActive === "function" ? isNuvioProviderActive() : false);

  const {
    user,
    profiles,
    activeProfile,
    author,
    openPicker,
    requestSwitch,
    viewMyProfile,
    openHarborAuth,
    signOutHarbor,
    setMenuOpen,
    setAuthOpen,
    activeKid,
  } = ctrl;

  const kid = activeKid != null;
  // While its locks are on, a profile can be left but not edited: the locks are set there.
  const { locked } = useParental();

  const [nuvioState, setNuvioState] = useState(() => loadNuvioState());

  useEffect(() => {
    const onNuvioChange = () => setNuvioState(loadNuvioState());
    window.addEventListener("harbor:nuvio-state-changed", onNuvioChange);
    window.addEventListener("harbor:nuvio-profile-changed", onNuvioChange);
    window.addEventListener("harbor:nuvio-profiles-updated", onNuvioChange);
    window.addEventListener("harbor:secondary-privileges-changed", onNuvioChange);
    window.addEventListener("harbor:settings-changed", onNuvioChange);
    window.addEventListener("harbor:profiles-updated", onNuvioChange);
    window.addEventListener("harbor:active-profile-changed", onNuvioChange);
    return () => {
      window.removeEventListener("harbor:secondary-privileges-changed", onNuvioChange);
      window.removeEventListener("harbor:settings-changed", onNuvioChange);
      window.removeEventListener("harbor:profiles-updated", onNuvioChange);
      window.removeEventListener("harbor:active-profile-changed", onNuvioChange);
      window.removeEventListener("harbor:nuvio-state-changed", onNuvioChange);
      window.removeEventListener("harbor:nuvio-profile-changed", onNuvioChange);
      window.removeEventListener("harbor:nuvio-profiles-updated", onNuvioChange);
    };
  }, []);

  const nuvioEmail = nuvioState.session?.user?.email;
  const activeNuvioProfile = isNuvio
    ? nuvioState.profiles.find((p) => p.profile_index === nuvioState.activeProfileIndex) ||
      nuvioState.profiles[0] ||
      null
    : null;

  const otherNuvioProfiles = isNuvio
    ? nuvioState.profiles.filter((p) => p.profile_index !== nuvioState.activeProfileIndex)
    : [];
  const otherStremioProfiles = !isNuvio ? profiles.filter((p) => p.id !== activeProfile?.id) : [];

  const isPlaceholder =
    typeof isPlaceholderName === "function" ? isPlaceholderName(activeProfile?.name) : false;
  const name = isNuvio
    ? (activeNuvioProfile?.name ?? nuvioEmail?.split("@")[0] ?? t("profile.fallback"))
    : isPlaceholder
      ? (user?.fullname ??
        user?.email?.split("@")[0] ??
        activeProfile?.name ??
        t("profile.fallback"))
      : (activeProfile?.name ??
        user?.fullname ??
        user?.email?.split("@")[0] ??
        t("profile.fallback"));

  const isPrimary =
    (typeof activeProfileIsPrimary === "function" ? activeProfileIsPrimary() : false) ||
    (isNuvio
      ? activeNuvioProfile?.profile_index === 1
      : isStremioActivePrimary(activeProfile, profiles));

  const privs = getSecondaryPrivileges(settings, isNuvio);
  const canAddProfiles = isPrimary || privs.canAddProfiles;
  const canSignOutRoot = isPrimary || privs.canSignOutRoot;

  const handleNuvioSwitch = (p: NuvioProfile) => {
    ctrl.requestNuvioSwitch(p);
  };

  // Each row comes in a moment after the one above it.
  let rows = 0;
  const row = () => ({
    "data-menu-row": "",
    style: { "--row": rows++ } as CSSProperties,
  });

  return (
    <div
      data-account-menu={state}
      data-menu-origin={origin}
      data-menu-arrival={ctrl.menuArrival}
      className={`harbor-profile-dropdown absolute z-40 p-1.5 ${PANEL} ${positionClass}`}
    >
      {showHeader && (
        <div className="flex items-center gap-3 px-2.5 pb-2.5 pt-2">
          {!isNuvio && (
            <ProfileAvatar profile={activeProfile} user={user} fallbackAvatar={null} size="md" />
          )}
          <div className="min-w-0 flex-1">
            <div className="truncate text-[14px] font-semibold leading-tight text-ink">{name}</div>
            <div className="mt-0.5 flex items-center gap-1.5 truncate text-[11.5px] text-ink-subtle">
              {isNuvio && nuvioEmail ? (
                <span className="truncate">{nuvioEmail} (Nuvio)</span>
              ) : (
                <>
                  <span
                    aria-hidden
                    className={`h-1.5 w-1.5 shrink-0 rounded-full ${author ? "bg-emerald-400" : "bg-ink-subtle/60"}`}
                  />
                  <span className="truncate">
                    <SubtitleText author={author} />
                  </span>
                </>
              )}
            </div>
          </div>
        </div>
      )}

      {/* NUVIO PROFILES SWITCH LIST */}
      {isNuvio && otherNuvioProfiles.length > 0 && (
        <>
          {showHeader && <div className={RULE} />}
          <div className="flex flex-col">
            <span className={LABEL}>{t("profile.switch")}</span>
            {otherNuvioProfiles.map((p) => {
              const avatarUrl = resolveNuvioAvatar(p);
              const color = p.avatar_color_hex || "#1E88E5";
              return (
                <button
                  key={p.profile_index}
                  onClick={() => handleNuvioSwitch(p)}
                  className={ITEM}
                  {...row()}
                >
                  <span className="relative inline-flex shrink-0">
                    <span
                      className="flex h-7 w-7 items-center justify-center overflow-hidden rounded-full text-xs font-semibold text-white shadow-sm ring-1 ring-edge"
                      style={{ backgroundColor: color }}
                    >
                      {avatarUrl ? (
                        <img src={avatarUrl} alt="" className="h-full w-full object-cover" />
                      ) : (
                        (p.name?.[0] || "P").toUpperCase()
                      )}
                    </span>
                    {p.pin_enabled && (
                      <span className="absolute -bottom-0.5 -end-0.5 flex h-4 w-4 items-center justify-center rounded-full bg-canvas text-ink ring-1 ring-edge">
                        <Lock size={8} strokeWidth={2.6} />
                      </span>
                    )}
                  </span>
                  <div className="flex min-w-0 flex-1 items-center gap-2">
                    <span className="truncate font-medium text-ink">{p.name}</span>
                  </div>
                </button>
              );
            })}
          </div>
        </>
      )}

      {/* STREMIO PROFILES SWITCH LIST */}
      {!isNuvio && otherStremioProfiles.length > 0 && (
        <>
          {showHeader && <div className={RULE} />}
          <div className="flex flex-col">
            <span className={LABEL}>{t("profile.switch")}</span>
            {otherStremioProfiles.map((p) => (
              <button key={p.id} onClick={() => requestSwitch(p)} className={ITEM} {...row()}>
                <span className="relative inline-flex shrink-0">
                  <ProfileAvatar profile={p} user={null} fallbackAvatar={null} size="sm" />
                  {p.passwordHash && (
                    <span className="absolute -bottom-0.5 -end-0.5 flex h-4 w-4 items-center justify-center rounded-full bg-canvas text-ink ring-1 ring-edge">
                      <Lock size={8} strokeWidth={2.6} />
                    </span>
                  )}
                </span>
                <div className="flex min-w-0 flex-1 items-center gap-2">
                  <span className="truncate font-medium text-ink">{p.name}</span>
                </div>
              </button>
            ))}
          </div>
        </>
      )}

      {!kid && (
        <div className="flex flex-col">
          {(showHeader || otherStremioProfiles.length > 0 || otherNuvioProfiles.length > 0) && (
            <div className={RULE} />
          )}
          {!locked && isPrimary && author && (
            <button onClick={viewMyProfile} className={ITEM} {...row()}>
              <UserRound size={16} strokeWidth={2} className={ICON} />
              {t("View my profile")}
            </button>
          )}
          <button
            onClick={() => {
              openPicker({ kind: "list" });
              setMenuOpen(false);
            }}
            className={ITEM}
            {...row()}
          >
            <Users size={16} strokeWidth={2} className={ICON} />
            {t("profile.whoWatching")}
          </button>
          {!locked && (
            <button
              onClick={() => {
                if (isNuvio) {
                  openPicker({
                    kind: "edit",
                    profileId: String(activeNuvioProfile?.profile_index ?? 1),
                  });
                } else if (activeProfile) {
                  openPicker({ kind: "edit", profileId: activeProfile.id });
                }
                setMenuOpen(false);
              }}
              className={ITEM}
              {...row()}
            >
              <Pencil size={16} strokeWidth={2} className={ICON} />
              {t("profile.editThis")}
            </button>
          )}
          {!locked && canAddProfiles && (
            <button
              onClick={() => {
                openPicker({ kind: "create" });
                setMenuOpen(false);
              }}
              className={ITEM}
              {...row()}
            >
              <Plus size={16} strokeWidth={2} className={ICON} />
              {t("profile.new")}
            </button>
          )}

          {showSettings && onOpenSettings && (
            <button
              onClick={() => {
                onOpenSettings();
                setMenuOpen(false);
              }}
              className={`${ITEM} ${settingsActive ? "text-ink" : ""}`}
              {...row()}
            >
              <SettingsIcon size={16} strokeWidth={2} className={ICON} />
              {t("nav.settings")}
            </button>
          )}

          {/* NUVIO SIGN OUT / SIGN IN */}
          {!locked && canSignOutRoot && isNuvio && nuvioState.session && (
            <>
              <div className={RULE} />
              <button
                onClick={() => {
                  signOutNuvio();
                  setMenuOpen(false);
                }}
                className={ITEM}
                {...row()}
              >
                <LogOut size={16} strokeWidth={2} className={ICON} />
                {t("Sign out of Nuvio")}
              </button>
            </>
          )}

          {!locked && canSignOutRoot && isNuvio && !nuvioState.session && (
            <>
              <div className={RULE} />
              <button
                onClick={() => {
                  setAuthOpen(true);
                  setMenuOpen(false);
                }}
                className={ACTION}
                {...row()}
              >
                <LogIn size={16} strokeWidth={2} />
                {t("Sign in to Nuvio")}
              </button>
            </>
          )}

          {/* HARBOR SIGN OUT / SIGN IN */}
          {locked ? null : author ? (
            <>
              <div className={RULE} />
              <button onClick={signOutHarbor} className={ITEM} {...row()}>
                <LogOut size={16} strokeWidth={2} className={ICON} />
                {t("Sign out of Harbor")}
              </button>
            </>
          ) : !isNuvio ? (
            <>
              <div className={RULE} />
              <button onClick={openHarborAuth} className={ACTION} {...row()}>
                <LogIn size={16} strokeWidth={2} />
                {t("Sign in to Harbor")}
              </button>
            </>
          ) : null}
        </div>
      )}
    </div>
  );
}
