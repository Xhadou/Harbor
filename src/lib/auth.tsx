import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useRef,
  useState,
  type ReactNode,
} from "react";
import { stremioSourceProfileId, useProfiles, type Profile } from "./profiles";
import { getUser, login as apiLogin, invalidateLibraryCache, type User } from "./stremio";
import { clearWatchedFlags } from "./watched-flag";
import { clearMovieWatched } from "./movie-watched";
import { clearManualWatched } from "./manual-watched";
import { clearStremioFreshWatched } from "./stremio-watched-sync";
import { resetReconciledStremioWatched } from "./stremio-watched-pull";
import { clearAllLocalCw } from "./local-cw";
import { clearAllResumeForProfile } from "./resume";
import { clearCwCache } from "./continue-watching";
import { clearWatchlistCache } from "./watchlist";

type Session = { authKey: string; user: User };
type AuthValue = {
  user: User | null;
  authKey: string | null;
  signIn: (email: string, password: string, remember?: boolean) => Promise<void>;
  signInWithKey: (authKey: string) => Promise<void>;
  signOut: () => void;
};

const PROFILE_KEY_PREFIX = "harbor.auth.";

function profileAuthKey(id: string): string {
  return PROFILE_KEY_PREFIX + id;
}

function readProfileSession(id: string): Session | null {
  try {
    const raw = localStorage.getItem(profileAuthKey(id));
    if (!raw) return null;
    const parsed = JSON.parse(raw) as Session;
    if (!parsed?.authKey || !parsed?.user) return null;
    return parsed;
  } catch {
    return null;
  }
}

function writeProfileSession(id: string, session: Session | null): void {
  try {
    if (session) localStorage.setItem(profileAuthKey(id), JSON.stringify(session));
    else localStorage.removeItem(profileAuthKey(id));
  } catch {
    return;
  }
  // The account vault reseals this profile's sign-in for the user's other devices.
  window.dispatchEvent(new CustomEvent("harbor:stremio-session-changed"));
}

import { isNuvioProviderActive } from "./active-profile-id";

export function readActiveStremioAuthKey(): string | null {
  if (isNuvioProviderActive()) return null;
  try {
    const raw = localStorage.getItem("harbor.profiles.v1");
    if (!raw) return null;
    const state = JSON.parse(raw) as { profiles?: Profile[]; activeId?: string | null };
    const profiles = Array.isArray(state.profiles) ? state.profiles : [];
    const active = profiles.find((p) => p.id === state.activeId) ?? null;
    const sourceId = stremioSourceProfileId(active, profiles);
    if (!sourceId) return null;
    return readProfileSession(sourceId)?.authKey ?? null;
  } catch {
    return null;
  }
}

export function readPrimaryStremioSession(): Session | null {
  try {
    const raw = localStorage.getItem("harbor.profiles.v1");
    if (raw) {
      const state = JSON.parse(raw) as { profiles?: Profile[]; activeId?: string | null };
      const profiles = Array.isArray(state.profiles) ? state.profiles : [];
      const active =
        profiles.find((p) => p.id === state.activeId) ??
        profiles.find((p) => p.isPrimary) ??
        profiles[0] ??
        null;
      const sourceId = stremioSourceProfileId(active, profiles);
      if (sourceId) {
        const sess = readProfileSession(sourceId);
        if (sess) return sess;
      }
      for (const p of profiles) {
        const sess = readProfileSession(p.id);
        if (sess) return sess;
      }
    }
    return readProfileSession("default");
  } catch {
    return null;
  }
}

export function resolveEffectiveStremioAuthKey(authKey?: string | null): string | null {
  if (authKey) return authKey;
  return readPrimaryStremioSession()?.authKey ?? null;
}

export function purgeStremioAccountData(profileId?: string): void {
  const pid = profileId || "default";
  clearWatchedFlags(pid);
  clearWatchedFlags();
  clearMovieWatched(pid);
  clearMovieWatched();
  clearManualWatched(pid);
  clearManualWatched();
  clearStremioFreshWatched(pid);
  resetReconciledStremioWatched();
  clearAllLocalCw(pid);
  clearAllLocalCw();
  clearAllResumeForProfile(pid);
  clearCwCache();
  invalidateLibraryCache();
  clearWatchlistCache(pid);

  try {
    const keys = [
      `harbor.watchedFlag.v1.${pid}`,
      "harbor.watchedFlag.v1",
      `harbor.moviewatched.v1.${pid}`,
      "harbor.moviewatched.v1",
      `harbor.moviewatched.at.v1.${pid}`,
      "harbor.moviewatched.at.v1",
      `harbor.manualwatched.v1.${pid}`,
      "harbor.manualwatched.v1",
      `harbor.manualunwatched.v1.${pid}`,
      "harbor.manualunwatched.v1",
      `harbor.manualwatched.meta.v1.${pid}`,
      "harbor.manualwatched.meta.v1",
      `harbor.manualwatched.dismissed.v1.${pid}`,
      "harbor.manualwatched.dismissed.v1",
      `harbor.manualunwatched.at.v1.${pid}`,
      "harbor.manualunwatched.at.v1",
      `harbor.manualwatched.fromremote.v1.${pid}`,
      "harbor.manualwatched.fromremote.v1",
      `harbor.stremio.freshwatched.v1.${pid}`,
      "harbor.stremio.freshwatched.v1",
      `harbor.localcw.v1.${pid}`,
      "harbor.localcw.v1",
      `harbor.localcw.private.v1.${pid}`,
      `harbor.resume.private.v1.${pid}`,
      "harbor.resume",
      `harbor.cw.dismissed.${pid}`,
      `harbor.cw.dismissed.private.v1.${pid}`,
      `harbor.watchevents.v1.${pid}`,
      `harbor.playback-history.v1.${pid}`,
      `harbor.watchlist.v1.${pid}`,
      "harbor.watchlist.v1",
      `harbor.watchlist.aggregate.v1.${pid}`,
      "harbor.watchlist.aggregate.v1",
      `harbor.newEpisodes.dismissed.${pid}`,
    ];
    for (const k of keys) localStorage.removeItem(k);
  } catch {}

  if (typeof window !== "undefined") {
    window.dispatchEvent(new CustomEvent("harbor:watched-changed"));
    window.dispatchEvent(new CustomEvent("harbor:continue-watching-updated"));
    window.dispatchEvent(new CustomEvent("harbor:library-changed"));
    window.dispatchEvent(new CustomEvent("harbor:watchlist-changed"));
  }
}

/**
 * Stores a fresh login for the profile that owns it. The login goes in first: the purge of a
 * different account's data announces itself with events, and whatever wakes up for them
 * must read the new login, not the old one it would then refill the stores from.
 */
export function commitStremioLogin(targetId: string, activeId: string, fresh: Session): void {
  const previous = readProfileSession(targetId);
  writeProfileSession(targetId, fresh);
  if (previous?.user?._id && previous.user._id !== fresh.user._id) {
    purgeStremioAccountData(targetId);
    if (targetId !== activeId) purgeStremioAccountData(activeId);
  }
}

export function clearPrimaryStremioSession(): void {
  try {
    const raw = localStorage.getItem("harbor.profiles.v1");
    if (raw) {
      const state = JSON.parse(raw) as { profiles?: Profile[]; activeId?: string | null };
      const profiles = Array.isArray(state.profiles) ? state.profiles : [];
      for (const p of profiles) {
        writeProfileSession(p.id, null);
        purgeStremioAccountData(p.id);
      }
    }
    writeProfileSession("default", null);
    purgeStremioAccountData("default");
  } catch {}
}

const Ctx = createContext<AuthValue | null>(null);

export function AuthProvider({ children }: { children: ReactNode }) {
  const { profiles, activeProfile } = useProfiles();
  const sourceId = stremioSourceProfileId(activeProfile, profiles);

  const [session, setSession] = useState<Session | null>(() =>
    sourceId ? readProfileSession(sourceId) : null,
  );
  const [provider, setProvider] = useState<string>(() =>
    typeof localStorage !== "undefined"
      ? localStorage.getItem("harbor.account-provider") || "stremio"
      : "stremio",
  );

  useEffect(() => {
    const handler = () => {
      setProvider(
        typeof localStorage !== "undefined"
          ? localStorage.getItem("harbor.account-provider") || "stremio"
          : "stremio",
      );
    };
    window.addEventListener("harbor:account-provider-changed", handler);
    window.addEventListener("storage", handler);
    return () => {
      window.removeEventListener("harbor:account-provider-changed", handler);
      window.removeEventListener("storage", handler);
    };
  }, []);

  const isNuvio = isNuvioProviderActive() || provider === "nuvio";

  useEffect(() => {
    setSession(sourceId ? readProfileSession(sourceId) : null);
    // A sign-in brought from another device by the account vault.
    const onAdopted = (e: Event) => {
      const id = (e as CustomEvent<{ profileId?: string }>).detail?.profileId;
      if (sourceId && id === sourceId) setSession(readProfileSession(sourceId));
    };
    window.addEventListener("harbor:stremio-session-adopted", onAdopted);
    return () => window.removeEventListener("harbor:stremio-session-adopted", onAdopted);
  }, [sourceId]);

  // The login of whichever profile is on screen now, for a sign-in that outlives a switch.
  const sourceRef = useRef(sourceId);
  sourceRef.current = sourceId;

  // A profile on a shared login signs in for the login's owner and stays linked to it:
  // unlinking here would end the per-profile separation on every device.
  const commitSession = useCallback(
    (fresh: Session) => {
      if (!activeProfile) {
        setSession(fresh);
        return;
      }
      const targetId = sourceId ?? activeProfile.id;
      commitStremioLogin(targetId, activeProfile.id, fresh);
      // The sign-in belongs to the profile it started under. If another profile is on screen
      // by now, that one reads its own login and this one must not replace it.
      if (sourceRef.current === targetId) setSession(fresh);
    },
    [activeProfile, sourceId],
  );

  const signIn = useCallback(
    async (email: string, password: string) => {
      commitSession(await apiLogin(email, password));
    },
    [commitSession],
  );

  const signInWithKey = useCallback(
    async (authKey: string) => {
      const key = authKey.trim();
      if (!key) throw new Error("No sign-in key received. Try again.");
      const fetched = await getUser(key).catch(() => null);
      const user: User = fetched?._id ? fetched : { _id: `stremio:${key.slice(0, 10)}`, email: "" };
      commitSession({ authKey: key, user });
    },
    [commitSession],
  );

  const signOut = useCallback(() => {
    if (isNuvioProviderActive()) {
      clearPrimaryStremioSession();
      setSession(null);
      return;
    }
    const pid = activeProfile?.id ?? "default";
    if (!activeProfile) {
      purgeStremioAccountData("default");
      setSession(null);
      return;
    }
    // The login is one for every profile that shares it; using a different account for
    // one profile is a choice made in the profile editor, not a side effect of this.
    writeProfileSession(sourceId ?? activeProfile.id, null);
    purgeStremioAccountData(pid);
    setSession(null);
  }, [activeProfile, sourceId]);

  const value = useMemo<AuthValue>(
    () => ({
      user: isNuvio ? null : (session?.user ?? null),
      authKey: isNuvio ? null : (session?.authKey ?? null),
      signIn,
      signInWithKey,
      signOut,
    }),
    [isNuvio, session, signIn, signInWithKey, signOut],
  );

  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}

export function useAuth() {
  const v = useContext(Ctx);
  if (!v) throw new Error("useAuth outside AuthProvider");
  return v;
}
