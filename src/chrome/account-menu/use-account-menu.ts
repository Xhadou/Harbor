import { useEffect, useRef, useState, type RefObject } from "react";
import type { PanelSource } from "@/views/account/harbor-account-dialog";
import { useAuth } from "@/lib/auth";
import { useProfiles, useActiveKid, type Profile } from "@/lib/profiles";
import type { NuvioProfile } from "@/lib/nuvio/nuvio-types";
import { setActiveNuvioProfile } from "@/lib/nuvio/nuvio-profiles";
import { currentAuthor, logoutAuthor, subscribeAuthor, type Author } from "@/lib/theme-auth";
import {
  currentStatus,
  setStatus,
  subscribeStatus,
  type PresenceStatus,
} from "@/lib/social/presence";
import { openMyProfile } from "@/lib/social/open-my-profile";
import { openNotificationCenter } from "@/lib/social/notification-open";
import { switchProfileUnderVeil } from "@/lib/profile-switch-veil";

export function useAccountMenu() {
  const { user } = useAuth();
  const { profiles, activeProfile, openPicker, selectProfile } = useProfiles();
  const activeKid = useActiveKid();
  const [author, setAuthor] = useState<Author | null>(currentAuthor);
  useEffect(() => subscribeAuthor(() => setAuthor(currentAuthor())), []);
  const [status, setStatusState] = useState<PresenceStatus>(currentStatus);
  useEffect(() => subscribeStatus(() => setStatusState(currentStatus())), []);
  const [menuOpen, setMenuOpen] = useState(false);
  const [statusOpen, setStatusOpen] = useState(false);
  const [manageOpen, setManageOpen] = useState(false);
  const [authOpen, setAuthOpen] = useState(false);
  const [harborAuthOpen, setHarborAuthOpen] = useState(false);
  const [pendingSwitch, setPendingSwitch] = useState<Profile | null>(null);
  const [pendingNuvioSwitch, setPendingNuvioSwitch] = useState<NuvioProfile | null>(null);
  const [nuvioPinTarget, setNuvioPinTarget] = useState<NuvioProfile | null>(null);
  const ref = useRef<HTMLDivElement>(null);
  const authReturnFocus = useRef<HTMLElement | null>(null);
  // The menu as it was when "Sign in to Harbor" was pressed: the sign-in panel grows out of it.
  const [authFrom, setAuthFrom] = useState<PanelSource | null>(null);
  // Set while the menu hands its place to the sign-in panel: it goes at once, not by its way out.
  const menuHandoff = useRef(false);
  // "return" when the menu comes back in place of the sign-in panel, which has already
  // shrunk to its outline: only the rows arrive.
  const [menuArrival, setMenuArrival] = useState<"grow" | "return">("grow");

  useEffect(() => setAuthOpen(false), [activeProfile?.id]);

  useEffect(() => {
    if (!menuOpen) {
      setManageOpen(false);
      setMenuArrival("grow");
    }
  }, [menuOpen]);

  useEffect(() => {
    if (!menuOpen && !statusOpen) return;
    const onDown = (e: MouseEvent) => {
      const target = e.target as HTMLElement | null;
      if (
        target?.closest('[role="dialog"]') ||
        target?.closest("[data-portal]") ||
        target?.closest(".harbor-portal")
      ) {
        return;
      }
      if (!ref.current?.contains(e.target as Node)) {
        setMenuOpen(false);
        setStatusOpen(false);
      }
    };
    document.addEventListener("mousedown", onDown);
    return () => document.removeEventListener("mousedown", onDown);
  }, [menuOpen, statusOpen]);

  const doSwitch = (p: Profile) => {
    if (p.passwordHash) openPicker({ kind: "unlock", profileId: p.id });
    else switchProfileUnderVeil(p, () => selectProfile(p.id));
  };

  const requestSwitch = (p: Profile) => {
    setMenuOpen(false);
    if (activeKid?.parentPinHash) {
      setPendingSwitch(p);
      return;
    }
    doSwitch(p);
  };

  const requestNuvioSwitch = (p: NuvioProfile) => {
    setMenuOpen(false);
    if (activeKid?.parentPinHash) {
      setPendingNuvioSwitch(p);
      return;
    }
    if (p.pin_enabled) {
      openPicker({ kind: "unlock", profileId: String(p.profile_index) });
    } else {
      setActiveNuvioProfile(p.profile_index);
    }
  };

  const viewMyProfile = async () => {
    setMenuOpen(false);
    if (!(await openMyProfile(author?.handle))) openHarborAuth();
  };

  const toggleStatus = () => {
    setMenuOpen(false);
    setStatusOpen((o) => !o);
  };

  const pickStatus = (s: PresenceStatus) => {
    setStatus(s);
    setStatusOpen(false);
  };

  const openNotifications = () => {
    setMenuOpen(false);
    openNotificationCenter();
  };

  const openHarborAuth = () => {
    if (activeProfile?.kid) return;
    const focused = document.activeElement;
    const trigger = ref.current?.querySelector<HTMLButtonElement>("button[aria-haspopup='menu']");
    if (trigger) {
      authReturnFocus.current = trigger;
    } else if (
      focused instanceof HTMLElement &&
      focused !== document.body &&
      !focused.closest(".harbor-profile-dropdown")
    ) {
      authReturnFocus.current = focused;
    }
    const menu = ref.current?.querySelector<HTMLElement>(
      '.harbor-profile-dropdown[data-account-menu="open"]',
    );
    if (menu) {
      menuHandoff.current = true;
      setAuthFrom({ rect: menu.getBoundingClientRect(), snapshot: menuSnapshot(menu) });
    } else {
      setAuthFrom(null);
    }
    setMenuOpen(false);
    setStatusOpen(false);
    setAuthOpen(true);
  };

  // The sign-in panel shrank back to the menu's outline: the menu takes its place again.
  const returnToMenu = () => {
    setMenuArrival("return");
    setMenuOpen(true);
  };

  const signOutHarbor = () => {
    setMenuOpen(false);
    setStatusOpen(false);
    void logoutAuthor();
  };

  return {
    ref,
    authReturnFocus,
    user,
    profiles,
    activeProfile,
    openPicker,
    author,
    status,
    menuOpen,
    setMenuOpen,
    statusOpen,
    setStatusOpen,
    manageOpen,
    setManageOpen,
    authOpen,
    setAuthOpen,
    harborAuthOpen,
    setHarborAuthOpen,
    pendingSwitch,
    setPendingSwitch,
    pendingNuvioSwitch,
    setPendingNuvioSwitch,
    nuvioPinTarget,
    setNuvioPinTarget,
    activeKid,
    selectProfile,
    requestSwitch,
    requestNuvioSwitch,
    viewMyProfile,
    toggleStatus,
    pickStatus,
    openNotifications,
    openHarborAuth,
    signOutHarbor,
    authFrom,
    menuHandoff,
    menuArrival,
    returnToMenu,
  };
}

/**
 * A still copy of the open menu, for the sign-in panel to fade off as it grows: no animation
 * hooks (it would replay the menu's arrival), no place in the page's layout, nothing to press.
 */
function menuSnapshot(menu: HTMLElement): HTMLElement {
  const copy = menu.cloneNode(true) as HTMLElement;
  copy.removeAttribute("data-account-menu");
  copy.classList.remove("harbor-profile-dropdown");
  copy.querySelectorAll("[data-menu-row]").forEach((row) => row.removeAttribute("data-menu-row"));
  copy.querySelectorAll("[id]").forEach((el) => el.removeAttribute("id"));
  Object.assign(copy.style, {
    position: "absolute",
    inset: "0",
    margin: "0",
    width: "100%",
    height: "100%",
    boxShadow: "none",
    animation: "none",
  });
  return copy;
}

export type AccountMenuController = ReturnType<typeof useAccountMenu>;

/** How long the menu takes to go (index.css, `account-menu-out`). */
const MENU_LEAVES_MS = 190;

/**
 * Keeps the menu in the page while it closes: "open" while it is wanted, "closing" for
 * as long as its way out takes, then null. A menu taken out the moment it is closed has
 * no way out at all.
 */
export function useMenuPresence(
  open: boolean,
  handoff?: RefObject<boolean>,
): "open" | "closing" | null {
  const [closing, setClosing] = useState(false);
  const wasOpen = useRef(open);
  useEffect(() => {
    if (open) {
      wasOpen.current = true;
      setClosing(false);
      return;
    }
    // Never opened, or already gone: there is nothing to see out.
    if (!wasOpen.current) return;
    wasOpen.current = false;
    // Handed to the sign-in panel, which covers its place and fades its rows itself.
    if (handoff?.current) {
      handoff.current = false;
      return;
    }
    setClosing(true);
    const id = window.setTimeout(() => setClosing(false), MENU_LEAVES_MS);
    return () => window.clearTimeout(id);
  }, [open, handoff]);
  return open ? "open" : closing ? "closing" : null;
}
