import { createContext, useContext, useEffect, useMemo, useState, type ReactNode } from "react";
import { subscribeInstalled } from "@/lib/addon-store";
import { gatherCatalogAddons, type Addon } from "@/lib/addons";
import { useAuth } from "@/lib/auth";
import { subscribeSecretsReady } from "@/lib/secret-store";
import { useSettings } from "@/lib/settings";
import { stremboxdAddons } from "./addon";
import { retireLetterboxdSignIn } from "./old-sign-in";

type Value = {
  /** The profile has the Stremboxd addon installed. */
  isConnected: boolean;
  /** False until the addons have been looked through once. */
  ready: boolean;
  addons: Addon[];
  /** Known from before; for friends' reviews. */
  username: string;
};

const Ctx = createContext<Value | null>(null);

const ADDON_EVENTS = [
  "harbor:addons-changed",
  "harbor:active-profile-changed",
  "harbor:nuvio-addons-changed",
  "harbor:nuvio-profile-changed",
  "harbor:nuvio-state-changed",
  "harbor:account-provider-changed",
];

export function LetterboxdProvider({ children }: { children: ReactNode }) {
  const { settings, update } = useSettings();
  const { authKey } = useAuth();
  const lb = settings.letterboxd;
  const [found, setFound] = useState<Addon[] | null>(null);
  const [secretsRead, setSecretsRead] = useState(0);

  useEffect(() => {
    let gone = false;
    let generation = 0;
    let timer: ReturnType<typeof setTimeout> | undefined;
    const read = () => {
      clearTimeout(timer);
      timer = setTimeout(async () => {
        const mine = ++generation;
        const addons = await gatherCatalogAddons(authKey).catch(() => [] as Addon[]);
        if (!gone && mine === generation) setFound(stremboxdAddons(addons));
      });
    };
    read();
    for (const e of ADDON_EVENTS) window.addEventListener(e, read);
    const stop = subscribeInstalled(read);
    return () => {
      gone = true;
      clearTimeout(timer);
      for (const e of ADDON_EVENTS) window.removeEventListener(e, read);
      stop();
    };
  }, [authKey]);

  useEffect(() => subscribeSecretsReady(() => setSecretsRead((n) => n + 1)), []);

  // Deferred: on a profile switch the settings follow one render later, and the username must go
  // into the new profile's.
  useEffect(() => {
    const timer = setTimeout(() =>
      retireLetterboxdSignIn((username) => {
        if (!lb.username) update({ letterboxd: { ...lb, username } });
      }),
    );
    return () => clearTimeout(timer);
  }, [secretsRead, lb, update]);

  const value = useMemo<Value>(
    () => ({
      isConnected: !!found?.length,
      ready: found !== null,
      addons: found ?? [],
      username: lb.username,
    }),
    [found, lb.username],
  );

  return <Ctx.Provider value={value}>{children}</Ctx.Provider>;
}

export function useLetterboxd(): Value {
  const v = useContext(Ctx);
  if (!v) throw new Error("useLetterboxd outside LetterboxdProvider");
  return v;
}
