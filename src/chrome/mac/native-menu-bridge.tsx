import { useEffect, useRef, useState } from "react";
import { invoke } from "@tauri-apps/api/core";
import { reloadAppWindow } from "@/lib/app-reload";
import { useSearchActions } from "@/lib/search-context";
import { useTogether } from "@/lib/together/provider";
import { useView } from "@/lib/view";
import { CYCLE_SECTION_EVENT } from "@/chrome/tab-hotkeys";
import { planDockLaunch, playFromDock, type DockChoice } from "@/lib/dock-menu";
import { useProfiles } from "@/lib/profiles";
import { menuCommand } from "./menu-command";
import { useDockMenuState } from "./native-dock-state";
import { hasNativeShell, onNativeEvent, pushNativeState } from "./native-events";
import { settingsSearchTarget } from "./settings-sidebar";
import { useGatedNavigation, useSidebarToggle } from "./native-navigation";
import { searchAllowed } from "./native-search-state";
import { hasJumpList, startJumpList, takeJumpListChoice } from "@/chrome/windows/jump-list";
import { shellBus } from "@/chrome/windows/shell-bus";
import { useMenuKeys } from "@/chrome/windows/use-menu-keys";

/** A cold start has Home's library still to load before the chosen card exists. */
const LAUNCH_PLAY_WAIT_MS = 20_000;
/** Search only needs the first view up, not a loaded library. */
const LAUNCH_SEARCH_WAIT_MS = 8_000;

/** Windows has no menu bar; its keys ask for the same commands. */
const runMenuKey = (action: string) => shellBus.report("menu", { action });

/**
 * Carries out the macOS menu bar's Harbor commands, and the Dock icon's menu. They are ignored while
 * the player is up: it has its own navigation, and routing underneath it
 * would change the page it returns to.
 */
export function NativeMenuBridge({ playerActive }: { playerActive: boolean }) {
  const { canGoBack, goBack } = useView();
  const { navigate, pinModal } = useGatedNavigation();
  const toggleSidebar = useSidebarToggle();
  const { setOpen } = useSearchActions();
  const { openModal } = useTogether();
  const { profiles, activeProfile, pickerOpen, selectProfile } = useProfiles();

  const latest = useRef({
    playerActive,
    canGoBack,
    goBack,
    navigate,
    toggleSidebar,
    setOpen,
    openModal,
    profileId: activeProfile?.id,
    pickerOpen,
  });
  useEffect(() => {
    latest.current = {
      playerActive,
      canGoBack,
      goBack,
      navigate,
      toggleSidebar,
      setOpen,
      openModal,
      profileId: activeProfile?.id,
      pickerOpen,
    };
  });

  useDockMenuState(playerActive);

  const [launch, setLaunch] = useState<{ action: string; id?: string } | null>(null);
  const runDock = useRef<(choice: { action: string; id?: string }, waitMs?: number) => void>(
    () => {},
  );
  useMenuKeys(runMenuKey);
  const profile = useRef({ profiles, selectProfile });
  useEffect(() => {
    profile.current = { profiles, selectProfile };
  });
  /** Opens the profile a choice was made for, unless a PIN is in the way, then runs it. */
  const launchWith = useRef((choice: DockChoice) => {
    const plan = planDockLaunch(choice, profile.current.profiles);
    if (!plan) return;
    // Refused while a parent PIN holds a child's profile: then its title is not played either.
    if (plan.selectProfileId && !profile.current.selectProfile(plan.selectProfileId)) return;
    setLaunch(plan.action);
  });

  useEffect(() => startJumpList(), []);

  // What was chosen from the Dock menu, or the taskbar's, while Harbor was quit.
  useEffect(() => {
    if (!hasNativeShell() && !hasJumpList()) return;
    const taken = hasNativeShell()
      ? invoke<DockChoice | null>("mac_native_dock_take")
      : takeJumpListChoice();
    void taken
      .then((choice) => {
        if (choice) launchWith.current(choice);
      })
      .catch((e) => console.warn("[harbor] no launch choice", e));
  }, []);

  useEffect(() => {
    if (!launch || pickerOpen) return;
    setLaunch(null);
    runDock.current(
      launch,
      launch.action === "search" ? LAUNCH_SEARCH_WAIT_MS : LAUNCH_PLAY_WAIT_MS,
    );
  }, [launch, pickerOpen]);

  useEffect(() => {
    const run = (action: string) => {
      const now = latest.current;
      const command = menuCommand(action);
      if (!command || now.playerActive) return;
      if (command.kind === "view") {
        now.setOpen(false);
        now.navigate(command.view);
      } else if (command.kind === "back") {
        if (!now.canGoBack) return;
        now.setOpen(false);
        now.goBack();
      } else if (command.kind === "cycle-section") {
        now.setOpen(false);
        window.dispatchEvent(new CustomEvent(CYCLE_SECTION_EVENT, { detail: command.step }));
      } else if (command.kind === "toggle-sidebar") now.toggleSidebar();
      else if (command.kind === "reload") reloadAppWindow();
      // "auto" is taken up by the Watch together button on screen, which then shows its panel.
      else if (command.kind === "watch-together") now.openModal("auto");
      // In Settings the sidebar's field searches Settings.
      else if (settingsSearchTarget()) pushNativeState("mac_native_search_set", { focused: true });
      // With the sidebar shown this focuses its field (see
      // NativeToolbarBridge); hidden, Harbor's own search input opens.
      else if (searchAllowed()) now.setOpen(true);
    };
    const offMenu = onNativeEvent("menu", ({ action }) => run(action));
    const chosen = ({ action, id }: { action: string; id?: string }, waitMs?: number) => {
      if (action === "search") {
        // Right after a launch the view that offers search is not up yet; Settings needs no wait.
        const until = Date.now() + (waitMs ?? 0);
        const open = () => {
          if (searchAllowed() || settingsSearchTarget() || Date.now() >= until) run("find");
          else window.setTimeout(open, 100);
        };
        open();
      } else if (action === "settings") run("settings");
      else if (id && !latest.current.playerActive) {
        latest.current.setOpen(false);
        void playFromDock(id, () => latest.current.navigate("home"), waitMs).catch(() => {});
      }
    };
    runDock.current = chosen;
    const offDock = onNativeEvent("dock", (choice) => {
      const { profileId, pickerOpen } = latest.current;
      if (choice.profileId && pickerOpen) launchWith.current(choice);
      // The taskbar's menu can still list the titles of the profile before this one.
      else if (!choice.profileId || choice.profileId === profileId) chosen(choice);
    });
    return () => {
      offMenu();
      offDock();
    };
  }, []);

  return pinModal;
}
