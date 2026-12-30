import { useEffect, useRef, useState, type ReactNode } from "react";
import { saveQuitMenu } from "@/chrome/mac/native-dock-state";
import { pushNativeState } from "@/chrome/mac/native-events";
import { useCoverNativeChrome } from "@/chrome/mac/use-native-chrome-cover";
import { ownerChange } from "@/lib/account/device-owner";
import { takeArrived } from "@/lib/account/parked-data";
import { reloadAppWindow } from "@/lib/app-reload";
import { firstScreenPainted } from "@/lib/first-screen";
import { useProfiles } from "@/lib/profiles";
import { flushSecrets } from "@/lib/secret-store";
import { currentAuthor, sessionEnded, subscribeAuthor } from "@/lib/theme-auth";
import { useView } from "@/lib/view";
import { SignInPage } from "./sign-in-page";

/** How long the page takes to come up over the app and to lift off it (`.account-gate`). */
const FADE_MS = 420;
/** The app is drawn under the page before it lifts, and no slower than this. */
const APP_READY_CAP_MS = 1500;

const NO_TITLES = { recentTitle: "", recent: [] };

type Phase =
  /** Signed in: the app, and nothing of this. */
  | "open"
  /** The page comes up over the app, which goes once it is covered. */
  | "closing"
  | "closed"
  /** The app is back under the page, which lifts. */
  | "opening";

/**
 * Harbor is used with a Harbor account. Without one the app is not merely covered but not
 * there: no page, player or profile picker is mounted, and nothing that acts for a profile
 * runs. What the account keeps on this device is left alone (lib/account/parked-data.ts).
 */
export function AccountGate({ onReady, children }: { onReady?: () => void; children: ReactNode }) {
  const { player, setView } = useView();
  const { profiles, openPicker } = useProfiles();
  const [arrived] = useState(takeArrived);
  const [signedIn, setSignedIn] = useState(() => currentAuthor() !== null);
  const [phase, setPhase] = useState<Phase>(signedIn && !arrived ? "open" : "closed");
  const [atLaunch] = useState(phase === "closed");
  const [lifting, setLifting] = useState(false);
  const [restarting, setRestarting] = useState(false);
  const latest = useRef({ profiles, openPicker, setView });
  latest.current = { profiles, openPicker, setView };

  useEffect(() => {
    const read = () => setSignedIn(currentAuthor() !== null);
    read();
    return subscribeAuthor(read);
  }, []);

  // The splash waits for the first page, which is this one if the app went before it had any.
  useEffect(() => {
    if (phase === "closed") onReady?.();
  }, [phase, onReady]);

  // Harbor ending a sign-in by itself does not cut off what is playing: that waits for the
  // player to close. A sign-out asked for closes the app at once.
  const waits = player !== null && sessionEnded();
  useEffect(() => {
    if (signedIn || phase !== "open" || waits) return;
    latest.current.setView("home");
    setPhase("closing");
  }, [signedIn, phase, waits]);

  useEffect(() => {
    if (phase === "closing") {
      const timer = window.setTimeout(() => setPhase("closed"), FADE_MS);
      return () => window.clearTimeout(timer);
    }
    if (phase === "closed") {
      // After the app's own bridges are gone, so none of them fills the Dock's menu again.
      pushNativeState("mac_native_dock_set", NO_TITLES);
      if (!signedIn) saveQuitMenu(NO_TITLES);
      return;
    }
    if (phase !== "opening") return;
    let timer = 0;
    let gone = false;
    void firstScreenPainted(APP_READY_CAP_MS).then(() => {
      if (gone) return;
      setLifting(true);
      timer = window.setTimeout(() => {
        setLifting(false);
        setPhase("open");
      }, FADE_MS);
    });
    return () => {
      gone = true;
      window.clearTimeout(timer);
    };
  }, [phase, signedIn]);

  // Whose things these are is settled by the launch this asks for.
  const restart = async () => {
    setRestarting(true);
    await Promise.all([flushSecrets(), new Promise((r) => setTimeout(r, FADE_MS))]);
    reloadAppWindow();
  };
  // The account was deleted here, so there is nothing to wait for.
  useEffect(() => {
    if (phase === "closed" && !signedIn && ownerChange()?.to === null) void restart();
  }, [phase, signedIn]);

  const enter = () => {
    if (ownerChange()) {
      void restart();
      return;
    }
    const { profiles: list, openPicker: pick } = latest.current;
    if (list.length > 1 || list.some((p) => p.passwordHash)) pick();
    setPhase("opening");
  };

  const covering = phase !== "open" && !lifting;
  useCoverNativeChrome("account-gate", covering);

  return (
    <>
      {phase !== "closed" && children}
      {phase !== "open" && (
        <SignInPage
          state={lifting ? "leaving" : atLaunch ? "shown" : "arriving"}
          settling={arrived && signedIn}
          resting={restarting || ownerChange()?.to === null}
          onEnter={enter}
        />
      )}
    </>
  );
}
