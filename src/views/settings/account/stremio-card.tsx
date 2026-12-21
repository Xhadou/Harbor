import { ROW_ACTION_PRIMARY, ROW_DESC, SettingRow } from "../kit";
import { SButton } from "../ui";
import { useEffect, useMemo, useRef, useState } from "react";
import { Fingerprint, LogIn, LogOut, UserRound } from "../icons";
import { AuthModal } from "@/components/auth-modal";
import { useAuth, readPrimaryStremioSession } from "@/lib/auth";
import { tvFocus } from "@/lib/keyboard-navigation";
import { navOwnsFocus } from "@/lib/keyboard-navigation/geometry";
import { useT } from "@/lib/i18n";
import { useProfiles } from "@/lib/profiles";
import { loginHolder } from "@/lib/shared-login";
import { isNuvioProviderActive } from "@/lib/active-profile-id";
import { ROW_DESC_BASE, Segmented } from "../shared";

type LoginSource = "primary" | "own" | "other";

/**
 * A profile other than the primary uses the primary's Stremio login or one of its own
 * (`shareStremioWith`), as with the other sign-ins. Null for the primary, kid profiles
 * (the profile editor doesn't offer it them either), Nuvio, and the profile holding the login
 * the primary uses. "other": it uses a login that isn't the primary's, held by `otherName`.
 */
function useStremioSource() {
  const { profiles, activeProfile, updateProfile } = useProfiles();
  const primary = profiles.find((p) => p.isPrimary) ?? null;
  if (!activeProfile || !primary || activeProfile.id === primary.id) return null;
  if (activeProfile.kid || isNuvioProviderActive()) return null;
  const id = activeProfile.id;
  const shared = loginHolder(profiles, primary.id);
  if (shared === id) return null;
  const holder = loginHolder(profiles, id);
  const source: LoginSource = holder === id ? "own" : holder === shared ? "primary" : "other";
  return {
    source,
    primaryName: primary.name,
    otherName: profiles.find((p) => p.id === holder)?.name ?? "",
    set: (v: LoginSource) =>
      v !== "other" && updateProfile(id, { shareStremioWith: v === "primary" ? shared : null }),
  };
}

function StremioSource({ c }: { c: NonNullable<ReturnType<typeof useStremioSource>> }) {
  const t = useT();
  const [confirming, setConfirming] = useState(false);
  const name = c.primaryName;
  return (
    <div className="mb-1 flex flex-col gap-2">
      <Segmented
        value={confirming ? "primary" : c.source}
        options={[
          ...(c.source === "other"
            ? [{ value: "other" as const, label: t("Use {name}'s", { name: c.otherName }) }]
            : []),
          { value: "primary", label: t("Use {name}'s", { name }) },
          { value: "own", label: t("Use my own") },
        ]}
        onChange={(v) => {
          if (v === c.source) return setConfirming(false);
          // Sharing hides this profile's own library and addons: asked first.
          if (v === "primary") return setConfirming(true);
          c.set(v);
        }}
      />
      {confirming ? (
        <div className="flex items-center gap-2">
          <p className={`min-w-0 flex-1 max-w-[70ch] ${ROW_DESC_BASE} text-ink-subtle`}>
            {t(
              "Switch to sharing? This profile will use {name}'s library, watchlist and addons. Its own data is kept but hidden until you switch back.",
              { name },
            )}
          </p>
          <SButton onClick={() => setConfirming(false)}>{t("common.cancel")}</SButton>
          <SButton
            onClick={() => {
              setConfirming(false);
              c.set("primary");
            }}
          >
            {t("Switch")}
          </SButton>
        </div>
      ) : (
        c.source !== "own" && (
          <p className={`max-w-[70ch] ${ROW_DESC_BASE} text-ink-subtle`}>
            {t("Using {name}'s Stremio account.", {
              name: c.source === "other" ? c.otherName : name,
            })}
          </p>
        )
      )}
    </div>
  );
}

/**
 * `showBorrowed`: whether a profile using the primary's login may see that login's
 * details (the primary, or a profile given the privilege).
 */
export function StremioCard({ showBorrowed = true }: { showBorrowed?: boolean } = {}) {
  const t = useT();
  const { user, signOut } = useAuth();
  const source = useStremioSource();
  const borrowing = !!source && source.source !== "own";
  const lender = source?.source === "other" ? source.otherName : source?.primaryName;
  const stremioUser = user ?? readPrimaryStremioSession()?.user ?? null;
  const [reveal, setReveal] = useState(false);
  const [showAuth, setShowAuth] = useState(false);
  const signInRef = useRef<HTMLButtonElement>(null);
  const returnRing = useRef(false);

  useEffect(() => {
    if (stremioUser || !returnRing.current) return;
    returnRing.current = false;
    if (signInRef.current) tvFocus(signInRef.current);
  }, [stremioUser]);

  const onSignOut = () => {
    const active = document.activeElement;
    returnRing.current = active instanceof HTMLElement && navOwnsFocus(active);
    signOut();
  };

  const maskedEmail = useMemo(() => {
    if (!stremioUser?.email) return "";
    const [local, domain] = stremioUser.email.split("@");
    if (!domain) return "*****";
    return `${local.slice(0, 1)}${"*".repeat(Math.max(local.length - 1, 4))}@${domain}`;
  }, [stremioUser]);

  const choice = source && <StremioSource c={source} />;
  // The primary's login, to a profile without the privilege to see it: the choice alone.
  if (borrowing && !showBorrowed) return choice;

  if (!stremioUser) {
    return (
      <>
        {choice}
        <SettingRow
          icon={<LogIn size={18} strokeWidth={2} />}
          label={t("Not signed in")}
          desc={
            borrowing
              ? t("{name} hasn't signed in to Stremio yet.", { name: lender ?? "" })
              : t("Sign in to sync your library, watch progress, and addons.")
          }
        >
          {!borrowing && (
            <button
              ref={signInRef}
              type="button"
              onClick={() => setShowAuth(true)}
              className={ROW_ACTION_PRIMARY}
            >
              {t("Sign in")}
            </button>
          )}
        </SettingRow>
        {showAuth && <AuthModal onClose={() => setShowAuth(false)} />}
      </>
    );
  }

  return (
    <>
      {choice}
      <SettingRow
        icon={<UserRound size={18} strokeWidth={2} />}
        label={t("Signed in")}
        desc={
          <span className="font-mono text-ink" dir="ltr">
            {reveal ? stremioUser.email : maskedEmail}
          </span>
        }
      >
        <SButton onClick={() => setReveal((v) => !v)}>{reveal ? t("Hide") : t("Reveal")}</SButton>
        {!borrowing && <SButton onClick={() => setShowAuth(true)}>{t("Re-authenticate")}</SButton>}
      </SettingRow>

      <SettingRow
        icon={<Fingerprint size={18} strokeWidth={2} />}
        label={t("Stremio ID")}
        desc={t("The account identifier Stremio uses for your library and addon collection.")}
      >
        <span className={`break-all font-mono ${ROW_DESC}`} dir="ltr">
          {stremioUser._id}
        </span>
      </SettingRow>

      {/* Signing out here would sign the other profile out: the login is theirs. */}
      {!borrowing && (
        <SettingRow
          icon={<LogOut size={18} strokeWidth={2} />}
          label={t("Sign out of Stremio")}
          desc={t("Stops syncing on this device. Your library stays safe in your Stremio account.")}
        >
          <SButton variant="danger" onClick={onSignOut}>
            {t("Sign out")}
          </SButton>
        </SettingRow>
      )}
      {showAuth && <AuthModal onClose={() => setShowAuth(false)} />}
    </>
  );
}
