import { SoftDiv } from "@/components/soft-swap";
import { useCoverNativeChrome } from "@/chrome/mac/use-native-chrome-cover";
import { ChevronDown, Plus, X } from "@/views/settings/icons";
import { Lock, Pencil } from "lucide-react";
import { useEffect, useLayoutEffect, useRef, useState } from "react";
import { createPortal } from "react-dom";
import { useT } from "@/lib/i18n";
import { useProfiles, useActiveKid } from "@/lib/profiles";
import { useSettings } from "@/lib/settings";
import { ParentalPinModal } from "@/components/parental-pin-modal";
import { parentPin } from "@/lib/pin-guard";
import { verifyProfilePassword } from "@/lib/profile-password";
import { captureFocusReturn } from "@/lib/keyboard-navigation";
import { isBackKey, isVisible } from "@/lib/keyboard-navigation/geometry";
import { EditorView } from "./editor-view";
import { PANEL, PANEL_CORNER_BUTTON } from "@/components/panel-kit";
import { PasswordPrompt } from "./password-prompt";
import { ProfileTile } from "./profile-tile";
import { PinEntry } from "./pin-entry";
import { PinFace } from "./pin-face";
import { isNuvioSignedIn, loadNuvioState } from "@/lib/nuvio/nuvio-client";
import { getSecondaryPrivileges } from "@/lib/profiles/privileges";
import {
  setActiveNuvioProfile,
  verifyNuvioPin,
  resolveNuvioAvatar,
  isNuvioProfileUnlocked,
  markNuvioProfileUnlocked,
  pullNuvioProfiles,
  fetchNuvioAvatarCatalog,
} from "@/lib/nuvio/nuvio-profiles";
import type { NuvioProfile } from "@/lib/nuvio/nuvio-types";
import { isStremioActivePrimary } from "@/lib/active-profile-id";
import { playProfileEntry, type EntryProfile } from "@/lib/profile-entry";
import { primeEntrySound } from "@/lib/profile-entry-sound";

// The first picker of a run is the window's first picture: it is there from the start
// instead of fading in over the Home it hides.
let pickerShownThisRun = false;

export function ProfilePickerModal() {
  const {
    profiles,
    activeProfile,
    pickerOpen,
    pickerView,
    setPickerView,
    selectProfile,
    closePicker,
  } = useProfiles();
  // Kept on screen after the switch is made, until the entry's colour covers the window.
  const [lingering, setLingering] = useState(false);
  const shown = pickerOpen || lingering;
  useCoverNativeChrome("profile-picker", shown);
  const [arrivesAtOnce] = useState(() => {
    const first = pickerOpen && !pickerShownThisRun;
    if (pickerOpen) pickerShownThisRun = true;
    return first;
  });

  const { settings } = useSettings();
  const isNuvio = settings.accountProvider === "nuvio";
  const [nuvioState, setNuvioState] = useState(() => loadNuvioState());

  useEffect(() => {
    if (!isNuvio) return;
    void fetchNuvioAvatarCatalog();
    const onNuvioSync = () => setNuvioState(loadNuvioState());
    window.addEventListener("harbor:nuvio-state-changed", onNuvioSync);
    window.addEventListener("harbor:nuvio-profile-changed", onNuvioSync);
    window.addEventListener("harbor:nuvio-profiles-updated", onNuvioSync);
    window.addEventListener("harbor:secondary-privileges-changed", onNuvioSync);
    window.addEventListener("harbor:settings-changed", onNuvioSync);
    window.addEventListener("harbor:profiles-updated", onNuvioSync);
    return () => {
      window.removeEventListener("harbor:secondary-privileges-changed", onNuvioSync);
      window.removeEventListener("harbor:settings-changed", onNuvioSync);
      window.removeEventListener("harbor:profiles-updated", onNuvioSync);
      window.removeEventListener("harbor:nuvio-state-changed", onNuvioSync);
      window.removeEventListener("harbor:nuvio-profile-changed", onNuvioSync);
      window.removeEventListener("harbor:nuvio-profiles-updated", onNuvioSync);
    };
  }, [isNuvio]);

  const t = useT();
  const scrollRef = useRef<HTMLDivElement>(null);
  const dialogRef = useRef<HTMLDivElement>(null);
  // New profile grows out of the "+" it was opened from and goes back into it.
  const growFrom = useRef<DOMRect | null>(null);
  const editorExit = useRef<Animation[]>([]);
  const [editorLeaving, setEditorLeaving] = useState(false);
  useLayoutEffect(() => {
    const dialog = dialogRef.current;
    const from = growFrom.current;
    if (pickerView.kind !== "create") {
      // Back on the list: drop the way-out's held frames before the list paints.
      for (const a of editorExit.current) a.cancel();
      editorExit.current = [];
      setEditorLeaving(false);
      // Spent: New profile opened later from elsewhere has no "+" to grow out of.
      growFrom.current = null;
      return;
    }
    if (!dialog || !from || !canMorph()) return;
    const box = dialog.getBoundingClientRect();
    const grow = { duration: 460, easing: "cubic-bezier(0.2, 0.9, 0.25, 1)" };
    dialog.animate([{ clipPath: clipToTile(box, from) }, { clipPath: OPEN_CLIP }], grow);
    scrollRef.current?.animate(
      [
        { opacity: 0, transform: "translateY(8px)" },
        { opacity: 1, transform: "none" },
      ],
      {
        duration: 300,
        delay: 170,
        easing: "ease-out",
        fill: "backwards",
      },
    );
  }, [pickerView.kind]);
  // The picture on the tile that was pressed is the one the PIN is asked under: it goes there
  // from the list, and back to its tile when nobody types the PIN.
  const faceFrom = useRef<DOMRect | null>(null);
  const faceBack = useRef<{ key: string; from: DOMRect } | null>(null);
  useLayoutEffect(() => {
    const dialog = dialogRef.current;
    if (!dialog || !canMorph()) return;
    if (pickerView.kind === "unlock" || pickerView.kind === "unlock-for-edit") {
      const face = dialog.querySelector<HTMLElement>("[data-pin-face]");
      const from = faceFrom.current;
      faceFrom.current = null;
      if (face && from) flyFrom(face, from);
      else
        face?.animate(
          [
            { opacity: 0, transform: "scale(0.94)" },
            { opacity: 1, transform: "none" },
          ],
          { duration: 420, easing: FLY_EASE },
        );
      return;
    }
    const back = faceBack.current;
    faceBack.current = null;
    if (pickerView.kind !== "list" || !back) return;
    const tile = dialog.querySelector<HTMLElement>(`[data-picker-key="${CSS.escape(back.key)}"]`);
    const face = tile?.querySelector<HTMLElement>("[data-profile-avatar]");
    if (!tile || !face) return;
    // Its tile does not fade in with the others: the picture is already on screen.
    for (const a of tile.getAnimations()) a.finish();
    flyFrom(face, back.from);
    for (const part of tile.querySelectorAll<HTMLElement>("[data-tile-part]"))
      part.animate([{ opacity: 0 }, { opacity: 1 }], {
        duration: 280,
        delay: 260,
        fill: "backwards",
      });
  }, [pickerView.kind]);
  const scrimRef = useRef<HTMLDivElement>(null);
  const [moreBelow, setMoreBelow] = useState(false);
  const [selectingId, setSelectingId] = useState<string | null>(null);
  const [cameFromList, setCameFromList] = useState(false);
  const activeKid = useActiveKid();
  const [parentalPromptNuvio, setParentalPromptNuvio] = useState<NuvioProfile | null>(null);
  const [parentalPromptStremio, setParentalPromptStremio] = useState<string | null>(null);

  useEffect(() => {
    if (pickerOpen) pickerShownThisRun = true;
    if (!pickerOpen && !lingering) {
      setSelectingId(null);
      setCameFromList(false);
    }
  }, [pickerOpen, lingering]);
  useEffect(() => {
    if (pickerOpen && isNuvio) {
      setNuvioState(loadNuvioState());
      if (isNuvioSignedIn()) {
        void pullNuvioProfiles().then(() => setNuvioState(loadNuvioState()));
      }
    }
  }, [pickerOpen, isNuvio]);
  useEffect(() => {
    if (!pickerOpen) return;
    const restore = captureFocusReturn();
    dialogRef.current?.focus({ preventScroll: true });
    return restore;
  }, [pickerOpen]);

  useEffect(() => {
    const el = scrollRef.current;
    if (!el) return;
    const update = () => setMoreBelow(el.scrollHeight - el.scrollTop - el.clientHeight > 24);
    update();
    el.addEventListener("scroll", update, { passive: true });
    const ro = new ResizeObserver(update);
    ro.observe(el);
    if (el.firstElementChild) ro.observe(el.firstElementChild);
    return () => {
      el.removeEventListener("scroll", update);
      ro.disconnect();
    };
  }, [pickerView.kind, pickerOpen]);

  if (!shown) return null;

  const goList = () => setPickerView({ kind: "list" });
  // A still copy of the list fades where it stood; what moves on from it is left out of the copy.
  const fadeListOut = (without: (copy: HTMLElement) => Element | null | undefined) => {
    const list = scrollRef.current?.firstElementChild as HTMLElement | null | undefined;
    if (!list || !canMorph()) return;
    const at = list.getBoundingClientRect();
    const ghost = list.cloneNode(true) as HTMLElement;
    ghost.setAttribute("aria-hidden", "true");
    ghost.inert = true;
    const moving = without(ghost) as HTMLElement | null | undefined;
    if (moving) moving.style.visibility = "hidden";
    Object.assign(ghost.style, {
      position: "fixed",
      left: `${at.left}px`,
      top: `${at.top}px`,
      width: `${at.width}px`,
      margin: "0",
      pointerEvents: "none",
      zIndex: "2147483000",
    });
    ghost.querySelectorAll<HTMLElement>("*").forEach((el) => (el.style.animation = "none"));
    document.body.appendChild(ghost);
    const fade = ghost.animate([{ opacity: 1 }, { opacity: 0 }], {
      duration: 220,
      easing: "ease-out",
      fill: "forwards",
    });
    fade.onfinish = () => ghost.remove();
    window.setTimeout(() => ghost.remove(), 440);
  };
  const askPin = (key: string) => {
    const own = `[data-picker-key="${CSS.escape(key)}"] [data-profile-avatar]`;
    faceFrom.current = dialogRef.current?.querySelector(own)?.getBoundingClientRect() ?? null;
    if (faceFrom.current) fadeListOut((copy) => copy.querySelector(own));
    setPickerView({ kind: "unlock", profileId: key });
  };
  const leavePin = () => {
    const face = dialogRef.current?.querySelector<HTMLElement>("[data-pin-face]");
    if (face && "profileId" in pickerView && canMorph()) {
      faceBack.current = { key: pickerView.profileId, from: face.getBoundingClientRect() };
      // The copy this page fades out with (SoftDiv) must not show the picture a second time.
      face.style.visibility = "hidden";
    }
    goList();
  };
  const startCreate = () => {
    growFrom.current =
      dialogRef.current?.querySelector("[data-add-profile]")?.getBoundingClientRect() ?? null;
    // The list leaves as the panel grows.
    if (growFrom.current) fadeListOut((copy) => copy.querySelector("[data-add-profile]"));
    setCameFromList(true);
    setPickerView({ kind: "create" });
  };
  // New profile, opened from its "+", shrinks back into it before the list returns.
  const backToList = () => {
    const dialog = dialogRef.current;
    const tile = growFrom.current;
    if (pickerView.kind !== "create" || !dialog || !tile || !canMorph()) {
      goList();
      return;
    }
    if (editorLeaving) return;
    setEditorLeaving(true);
    const box = dialog.getBoundingClientRect();
    const shrink = {
      duration: 340,
      easing: "cubic-bezier(0.4, 0, 0.2, 1)",
      fill: "forwards" as const,
    };
    const outline = dialog.animate(
      [{ clipPath: OPEN_CLIP }, { clipPath: clipToTile(box, tile) }],
      shrink,
    );
    const fade = dialog.animate([{ opacity: 1 }, { opacity: 0 }], {
      duration: 140,
      delay: 200,
      easing: "ease-in",
      fill: "forwards",
    });
    const content = scrollRef.current?.animate([{ opacity: 1 }, { opacity: 0 }], {
      duration: 130,
      easing: "ease-in",
      fill: "forwards",
    });
    editorExit.current = [outline, fade, ...(content ? [content] : [])];
    outline.onfinish = goList;
  };
  const finishEditor = () => (cameFromList ? backToList() : closePicker());
  const showClose = pickerView.kind === "create" || pickerView.kind === "edit";
  const isUnlock = pickerView.kind === "unlock" || pickerView.kind === "unlock-for-edit";

  // Entering the app (lib/profile-entry): the chosen avatar, wherever the picker shows it
  // under `key`, rushes the camera; the switch is made while the picker still covers the
  // window, and the picker goes once the avatar's colour has covered it in turn.
  const enterApp = (key: string, who: EntryProfile, commit: () => void) => {
    const avatar = dialogRef.current?.querySelector(
      `[data-picker-key="${CSS.escape(key)}"] [data-profile-avatar]`,
    );
    const playing = playProfileEntry({
      variant: "launch",
      profile: who,
      origin: avatar?.getBoundingClientRect() ?? null,
      picture: avatar?.querySelector("img") ?? null,
      under: scrimRef.current,
      commit: () => {
        setLingering(true);
        commit();
      },
      onCovered: () => {
        setLingering(false);
        setSelectingId(null);
      },
    });
    if (playing) setSelectingId(key);
    else commit();
  };

  const nuvioEntryProfile = (p: NuvioProfile): EntryProfile => ({
    id: `nuvio-${p.profile_index}`,
    name: p.name,
    avatar: resolveNuvioAvatar(p),
    color: p.avatar_color_hex || "#1E88E5",
    initials: p.name.slice(0, 2).toUpperCase() || "P",
  });

  const proceedSelect = (id: string, parentAllowed = false) => {
    const target = profiles.find((p) => p.id === id);
    if (target?.passwordHash) {
      askPin(id);
      return;
    }
    if (target) enterApp(id, target, () => selectProfile(id, { parentAllowed }));
    else selectProfile(id, { parentAllowed });
  };

  const handleSelect = (id: string) => {
    if (activeKid?.parentPinHash && id !== activeProfile?.id) {
      setParentalPromptStremio(id);
      return;
    }
    proceedSelect(id);
  };

  const proceedSelectNuvio = (p: NuvioProfile) => {
    if (p.pin_enabled && !isNuvioProfileUnlocked(p.profile_index)) {
      askPin(String(p.profile_index));
      return;
    }
    enterApp(String(p.profile_index), nuvioEntryProfile(p), () => {
      setActiveNuvioProfile(p.profile_index, { unlocked: true });
      closePicker();
    });
  };

  const handleSelectNuvio = (p: NuvioProfile) => {
    if (activeKid?.parentPinHash && p.profile_index !== nuvioState.activeProfileIndex) {
      setParentalPromptNuvio(p);
      return;
    }
    proceedSelectNuvio(p);
  };

  return createPortal(
    <SoftDiv
      ref={scrimRef}
      data-arrives=""
      data-tauri-drag-region
      onPointerDownCapture={settings.profileEntrySound ? primeEntrySound : undefined}
      onKeyDownCapture={settings.profileEntrySound ? primeEntrySound : undefined}
      className={`fixed inset-0 z-[180] flex items-center justify-center bg-canvas ${
        arrivesAtOnce ? "" : "animate-picker-scrim"
      }`}
    >
      <div
        ref={dialogRef}
        role="dialog"
        aria-modal="true"
        aria-label={t(
          pickerView.kind === "create"
            ? "New profile"
            : pickerView.kind === "edit"
              ? "Edit profile"
              : "Choose a profile",
        )}
        data-profile-picker=""
        tabIndex={-1}
        onKeyDown={(e) => {
          if (e.defaultPrevented) return;
          const target = e.target as HTMLElement;
          if (target.closest('[role="dialog"]') !== e.currentTarget) return;
          if (e.key === "Tab") {
            const controls = Array.from(
              e.currentTarget.querySelectorAll<HTMLElement>(
                'button:not([disabled]), a[href], input:not([disabled]):not([type="hidden"]), select:not([disabled]), textarea:not([disabled]), [tabindex="0"]',
              ),
            ).filter(isVisible);
            const first = controls[0];
            const last = controls[controls.length - 1];
            if (!first) {
              e.preventDefault();
              return;
            }
            if (e.shiftKey && (target === first || target === e.currentTarget)) {
              e.preventDefault();
              last.focus();
            } else if (!e.shiftKey && target === last) {
              e.preventDefault();
              first.focus();
            }
          }
          if (isBackKey(e.nativeEvent) && !target.closest("[data-search-editing]")) {
            if (showClose && e.currentTarget.querySelector("[data-profile-editor]")) {
              e.preventDefault();
              e.stopPropagation();
              finishEditor();
            } else if (pickerView.kind === "unlock" || pickerView.kind === "unlock-for-edit") {
              e.preventDefault();
              e.stopPropagation();
              leavePin();
            }
          }
        }}
        className={`relative flex max-h-[calc(100vh-3rem)] w-full ${isUnlock ? "max-w-[440px]" : showClose ? "max-w-[560px]" : "max-w-[860px]"} flex-col outline-none animate-picker-in ${showClose ? PANEL : ""}`}
      >
        {showClose && (
          <button
            type="button"
            onClick={finishEditor}
            aria-label={t("common.close")}
            className={`absolute end-4 top-4 z-20 mt-0.5 ${PANEL_CORNER_BUTTON}`}
          >
            <X size={15} strokeWidth={2.2} />
          </button>
        )}
        <div
          ref={scrollRef}
          data-picker-key={pickerView.kind === "unlock" ? pickerView.profileId : undefined}
          data-picker-chosen={pickerView.kind === "unlock" && selectingId != null ? "" : undefined}
          className={`flex min-h-0 w-full flex-1 flex-col items-center overflow-y-auto overscroll-contain ${showClose ? "px-5 py-4" : "px-4 py-8 sm:px-10"} [scrollbar-width:none] [&::-webkit-scrollbar]:hidden ${
            pickerView.kind === "unlock"
              ? `[&>*]:transition-opacity [&>*]:duration-[360ms] ${selectingId != null ? "[&>*]:opacity-0" : ""}`
              : ""
          }`}
        >
          {pickerView.kind === "list" &&
            (isNuvio ? (
              <NuvioListView
                selectingId={selectingId}
                nuvioProfiles={nuvioState.profiles}
                activeKid={activeKid}
                onCreate={startCreate}
                onSelect={handleSelectNuvio}
              />
            ) : (
              <ListView
                selectingId={selectingId}
                activeKid={activeKid}
                onCreate={startCreate}
                onSelect={handleSelect}
              />
            ))}
          {pickerView.kind === "create" && (
            <EditorView mode={{ kind: "create" }} onCancel={finishEditor} onDone={finishEditor} />
          )}
          {(pickerView.kind === "edit" || isUnlock) && (
            <SoftDiv key={pickerView.kind} className="flex w-full flex-col items-center">
              {pickerView.kind === "edit" &&
                (() => {
                  const target = profiles.find(
                    (p) =>
                      p.id === pickerView.profileId || p.id === `nuvio-${pickerView.profileId}`,
                  );
                  if (!target) {
                    return <NotFoundFallback onBack={finishEditor} />;
                  }
                  return (
                    <EditorView
                      mode={{ kind: "edit", profile: target }}
                      onCancel={finishEditor}
                      onDone={finishEditor}
                    />
                  );
                })()}
              {pickerView.kind === "unlock" &&
                (isNuvio
                  ? (() => {
                      const target = nuvioState.profiles.find(
                        (p) =>
                          String(p.profile_index) === pickerView.profileId ||
                          `nuvio-${p.profile_index}` === pickerView.profileId,
                      );
                      if (!target || !target.pin_enabled) {
                        return <NotFoundFallback onBack={goList} />;
                      }
                      return (
                        <NuvioPasswordPrompt
                          profile={target}
                          onSuccess={() =>
                            enterApp(pickerView.profileId, nuvioEntryProfile(target), () => {
                              setActiveNuvioProfile(target.profile_index, { unlocked: true });
                              closePicker();
                            })
                          }
                          onCancel={leavePin}
                        />
                      );
                    })()
                  : (() => {
                      const target = profiles.find((p) => p.id === pickerView.profileId);
                      // Being entered, it may just have had a forgotten PIN taken off.
                      if (!target || (!target.passwordHash && selectingId == null)) {
                        return <NotFoundFallback onBack={goList} />;
                      }
                      return (
                        <PasswordPrompt
                          profile={target}
                          onSuccess={() =>
                            enterApp(pickerView.profileId, target, () =>
                              selectProfile(target.id, { unlocked: true }),
                            )
                          }
                          onCancel={leavePin}
                        />
                      );
                    })())}
              {pickerView.kind === "unlock-for-edit" &&
                (isNuvio
                  ? (() => {
                      const target = nuvioState.profiles.find(
                        (p) =>
                          String(p.profile_index) === pickerView.profileId ||
                          `nuvio-${p.profile_index}` === pickerView.profileId,
                      );
                      if (!target || !target.pin_enabled) {
                        return <NotFoundFallback onBack={goList} />;
                      }
                      return (
                        <NuvioPasswordPrompt
                          profile={target}
                          subtitle={t("Enter the 4-digit PIN to edit this profile.")}
                          onSuccess={() => {
                            markNuvioProfileUnlocked(target.profile_index);
                            setPickerView({
                              kind: "edit",
                              profileId: String(target.profile_index),
                            });
                          }}
                          onCancel={leavePin}
                        />
                      );
                    })()
                  : (() => {
                      const target = profiles.find((p) => p.id === pickerView.profileId);
                      if (!target || !target.passwordHash) {
                        return <NotFoundFallback onBack={goList} />;
                      }
                      return (
                        <PasswordPrompt
                          profile={target}
                          onSuccess={() => {
                            selectProfile(target.id, { unlocked: true });
                            setPickerView({ kind: "edit", profileId: target.id });
                          }}
                          onCancel={leavePin}
                        />
                      );
                    })())}
            </SoftDiv>
          )}
        </div>
        {/* A form keeps its buttons at the bottom edge, which says as much. */}
        {moreBelow && !showClose && (
          <>
            <div className="pointer-events-none absolute inset-x-0 bottom-0 z-10 h-20 bg-gradient-to-t from-canvas via-canvas/60 to-transparent" />
            <button
              type="button"
              onClick={() =>
                scrollRef.current?.scrollBy({
                  top: scrollRef.current.clientHeight * 0.8,
                  behavior: "smooth",
                })
              }
              aria-label={t("Scroll down")}
              className="absolute bottom-3 left-1/2 z-20 flex h-8 w-8 -translate-x-1/2 animate-bounce items-center justify-center rounded-full bg-canvas/80 text-ink-muted ring-1 ring-edge-soft backdrop-blur transition-colors hover:text-ink"
            >
              <ChevronDown size={16} strokeWidth={2.4} />
            </button>
          </>
        )}
        {parentalPromptNuvio && activeKid?.parentPinHash && (
          <ParentalPinModal
            mode={{
              kind: "unlock",
              onUnlock: () => {
                const target = parentalPromptNuvio;
                setParentalPromptNuvio(null);
                proceedSelectNuvio(target);
              },
              onCancel: () => setParentalPromptNuvio(null),
            }}
            verify={(pin) => verifyProfilePassword(pin, activeKid.parentPinHash!)}
            lock={activeProfile ? parentPin(activeProfile.id) : undefined}
            parent
          />
        )}
        {parentalPromptStremio && activeKid?.parentPinHash && (
          <ParentalPinModal
            mode={{
              kind: "unlock",
              onUnlock: () => {
                const targetId = parentalPromptStremio;
                setParentalPromptStremio(null);
                proceedSelect(targetId, true);
              },
              onCancel: () => setParentalPromptStremio(null),
            }}
            verify={(pin) => verifyProfilePassword(pin, activeKid.parentPinHash!)}
            lock={activeProfile ? parentPin(activeProfile.id) : undefined}
            parent
          />
        )}
      </div>
    </SoftDiv>,
    document.body,
  );
}

function ListView({
  selectingId,
  activeKid,
  onCreate,
  onSelect,
}: {
  selectingId: string | null;
  activeKid?: ReturnType<typeof useActiveKid>;
  onCreate: () => void;
  onSelect: (id: string) => void;
}) {
  const { profiles, activeProfile } = useProfiles();
  const t = useT();
  const { settings } = useSettings();
  const isPrimary = isStremioActivePrimary(activeProfile, profiles);
  const canAdd =
    !activeKid && (isPrimary || getSecondaryPrivileges(settings, false).canAddProfiles);
  const selecting = selectingId != null;
  return (
    <div className="flex flex-col items-center gap-10">
      <div
        className={`flex flex-col items-center gap-2.5 transition-all duration-[360ms] ease-[cubic-bezier(0.16,1,0.3,1)] ${
          selecting ? "-translate-y-1 opacity-0" : "picker-rise"
        }`}
      >
        <h1 className="font-display text-[40px] font-medium tracking-tight text-ink">
          {t("Who's watching?")}
        </h1>
        <p className="text-[14px] text-ink-muted">{t("Pick a profile to continue.")}</p>
      </div>
      <div className="flex flex-wrap items-start justify-center gap-x-10 gap-y-8">
        {profiles.map((p, i) => {
          const chosen = selectingId === p.id;
          const dimmed = selecting && !chosen;
          return (
            <div
              key={p.id}
              data-picker-key={p.id}
              data-picker-chosen={chosen ? "" : undefined}
              className={`transition-all duration-[440ms] ease-[cubic-bezier(0.16,1,0.3,1)] ${
                chosen ? "opacity-0" : dimmed ? "scale-90 opacity-0 blur-[2px]" : "picker-rise"
              }`}
              style={selecting ? undefined : { animationDelay: `${90 + Math.min(i, 8) * 55}ms` }}
            >
              <ProfileTile profile={p} onSelect={() => onSelect(p.id)} />
            </div>
          );
        })}
        {canAdd && (
          <div
            className={`transition-all duration-[360ms] ease-[cubic-bezier(0.16,1,0.3,1)] ${
              selecting ? "scale-90 opacity-0" : "picker-rise"
            }`}
            style={
              selecting
                ? undefined
                : { animationDelay: `${90 + Math.min(profiles.length, 8) * 55}ms` }
            }
          >
            <AddProfileButton onClick={onCreate} />
          </div>
        )}
      </div>
    </div>
  );
}

const OPEN_CLIP = "inset(-64px -64px -64px -64px round 80px)";

const canMorph = () =>
  typeof HTMLElement !== "undefined" &&
  typeof HTMLElement.prototype.animate === "function" &&
  !window.matchMedia?.("(prefers-reduced-motion: reduce)").matches;

const FLY_EASE = "cubic-bezier(0.32, 0.72, 0, 1)";

/** Moves an element to where it is from where its picture last stood. */
function flyFrom(el: HTMLElement, from: DOMRect) {
  const at = el.getBoundingClientRect();
  if (!at.width) return;
  const x = from.left + from.width / 2 - (at.left + at.width / 2);
  const y = from.top + from.height / 2 - (at.top + at.height / 2);
  el.animate(
    [
      { transform: `translate(${x}px, ${y}px) scale(${from.width / at.width})` },
      { transform: "none" },
    ],
    { duration: 560, easing: FLY_EASE },
  );
}

// The clip that shows only the "+" circle of a panel drawn at `box`.
function clipToTile(box: DOMRect, tile: DOMRect) {
  const top = tile.top - box.top;
  const right = box.right - tile.right;
  const bottom = box.bottom - tile.bottom;
  const left = tile.left - box.left;
  return `inset(${top}px ${right}px ${bottom}px ${left}px round ${tile.width / 2}px)`;
}

function AddProfileButton({ onClick }: { onClick: () => void }) {
  const t = useT();
  return (
    <button
      type="button"
      onClick={onClick}
      className="group flex flex-col items-center gap-2 outline-none"
      aria-label={t("Add profile")}
    >
      <span
        data-add-profile=""
        className="flex h-24 w-24 items-center justify-center rounded-full border-2 border-dashed border-edge text-ink-subtle transition-all duration-200 group-hover:scale-[1.04] group-hover:border-ink group-hover:text-ink"
      >
        <Plus size={28} strokeWidth={2.2} />
      </span>
      <span className="text-[14px] font-medium text-ink-muted transition-colors group-hover:text-ink">
        {t("Add profile")}
      </span>
    </button>
  );
}

function NotFoundFallback({ onBack }: { onBack: () => void }) {
  const t = useT();
  return (
    <div className="flex flex-col items-center gap-4">
      <p className="text-[14px] text-ink-muted">{t("Profile not found.")}</p>
      <button
        type="button"
        onClick={onBack}
        className="h-10 rounded-xl bg-ink px-5 text-[13px] font-semibold text-canvas"
      >
        {t("common.back")}
      </button>
    </div>
  );
}

function NuvioListView({
  selectingId,
  nuvioProfiles,
  activeKid,
  onCreate,
  onSelect,
}: {
  selectingId: string | null;
  nuvioProfiles: NuvioProfile[];
  activeKid?: ReturnType<typeof useActiveKid>;
  onCreate: () => void;
  onSelect: (p: NuvioProfile) => void;
}) {
  const t = useT();
  const { settings } = useSettings();
  const selecting = selectingId != null;
  const nuvioActiveIndex = loadNuvioState().activeProfileIndex;
  const isPrimary = nuvioActiveIndex === 1;
  const canAdd =
    !activeKid &&
    (isPrimary || getSecondaryPrivileges(settings, true).canAddProfiles) &&
    nuvioProfiles.length < 6;
  return (
    <div className="flex flex-col items-center gap-10">
      <div
        className={`flex flex-col items-center gap-2.5 transition-all duration-[360ms] ease-[cubic-bezier(0.16,1,0.3,1)] ${
          selecting ? "-translate-y-1 opacity-0" : "picker-rise"
        }`}
      >
        <h1 className="font-display text-[40px] font-medium tracking-tight text-ink">
          {t("Who's watching?")}
        </h1>
        <p className="text-[14px] text-ink-muted">{t("Pick a profile to continue.")}</p>
      </div>
      <div className="flex flex-wrap items-start justify-center gap-x-10 gap-y-8">
        {nuvioProfiles.map((p, i) => {
          const chosen = selectingId === String(p.profile_index);
          const dimmed = selecting && !chosen;
          return (
            <div
              key={p.profile_index}
              data-picker-key={String(p.profile_index)}
              data-picker-chosen={chosen ? "" : undefined}
              className={`transition-all duration-[440ms] ease-[cubic-bezier(0.16,1,0.3,1)] ${
                chosen ? "opacity-0" : dimmed ? "scale-90 opacity-0 blur-[2px]" : "picker-rise"
              }`}
              style={selecting ? undefined : { animationDelay: `${90 + Math.min(i, 8) * 55}ms` }}
            >
              <NuvioProfileTile profile={p} onSelect={() => onSelect(p)} />
            </div>
          );
        })}
        {canAdd && (
          <div
            className={`transition-all duration-[360ms] ease-[cubic-bezier(0.16,1,0.3,1)] ${
              selecting ? "scale-90 opacity-0" : "picker-rise"
            }`}
            style={
              selecting
                ? undefined
                : { animationDelay: `${90 + Math.min(nuvioProfiles.length, 8) * 55}ms` }
            }
          >
            <AddProfileButton onClick={onCreate} />
          </div>
        )}
      </div>
    </div>
  );
}

function NuvioAvatarDisplay({
  url,
  color,
  name,
  fontSizeClass = "text-[22px]",
}: {
  url: string | null;
  color: string;
  name: string;
  fontSizeClass?: string;
}) {
  const [error, setError] = useState(false);
  useEffect(() => {
    setError(false);
  }, [url]);

  if (!url || error) {
    return (
      <span
        className={`flex h-full w-full items-center justify-center font-bold text-white ${fontSizeClass}`}
        style={{ backgroundColor: color }}
      >
        {name.slice(0, 2).toUpperCase() || "P"}
      </span>
    );
  }

  return (
    <img src={url} alt="" className="h-full w-full object-cover" onError={() => setError(true)} />
  );
}

function NuvioPasswordPrompt({
  profile,
  subtitle,
  onSuccess,
  onCancel,
}: {
  profile: NuvioProfile;
  subtitle?: string;
  onSuccess: () => void;
  onCancel: () => void;
}) {
  const t = useT();
  const avatarUrl = resolveNuvioAvatar(profile);
  const color = profile.avatar_color_hex || "#1E88E5";

  return (
    <PinEntry
      size="page"
      escapes
      face={
        <PinFace
          color={color}
          picture={
            <NuvioAvatarDisplay
              url={avatarUrl}
              color={color}
              name={profile.name}
              fontSizeClass="text-[26px]"
            />
          }
        />
      }
      title={t("Enter {name}'s PIN", { name: profile.name })}
      subtitle={subtitle || t("Profile is locked. Enter the 4-digit PIN to continue.")}
      mode="verify"
      verify={async (pin) => {
        const res = await verifyNuvioPin(profile.profile_index, pin);
        return { ok: res.unlocked, message: res.message };
      }}
      onComplete={onSuccess}
      onBack={onCancel}
    />
  );
}

function NuvioProfileTile({
  profile,
  onSelect,
  onEdit,
  size = "lg",
}: {
  profile: NuvioProfile;
  onSelect: () => void;
  onEdit?: () => void;
  size?: "sm" | "md" | "lg";
}) {
  const t = useT();
  const dim = size === "lg" ? "h-24 w-24" : size === "md" ? "h-16 w-16" : "h-12 w-12";
  const ring = size === "lg" ? "ring-[3px]" : "ring-2";
  const fontName = size === "lg" ? "text-[14px]" : size === "md" ? "text-[12.5px]" : "text-[11px]";
  const avatarUrl = resolveNuvioAvatar(profile);
  const color = profile.avatar_color_hex || "#1E88E5";

  return (
    <div className="group flex flex-col items-center gap-2">
      <div className="relative">
        <button
          type="button"
          onClick={onSelect}
          className="block cursor-pointer rounded-full outline-none"
          aria-label={t("Switch to {name}", { name: profile.name })}
        >
          <span
            data-profile-avatar=""
            className={`relative flex ${dim} items-center justify-center overflow-hidden rounded-full bg-elevated ${ring} transition-all duration-200 group-hover:scale-[1.04]`}
            style={{ boxShadow: `0 0 0 3px ${color}` }}
          >
            <NuvioAvatarDisplay
              url={avatarUrl}
              color={color}
              name={profile.name}
              fontSizeClass={
                size === "lg" ? "text-[26px]" : size === "md" ? "text-[18px]" : "text-[14px]"
              }
            />
          </span>
        </button>
        {profile.pin_enabled && (
          <span
            data-tile-part=""
            aria-label={t("chrome.locked")}
            className="pointer-events-none absolute -bottom-1 -end-1 flex h-7 w-7 items-center justify-center rounded-full bg-canvas text-ink shadow-md ring-1 ring-edge"
          >
            <Lock size={12} strokeWidth={2.4} />
          </span>
        )}
        {onEdit && (
          <button
            type="button"
            onClick={onEdit}
            aria-label={t("Edit {name}", { name: profile.name })}
            className="absolute -end-1 -top-1 flex h-7 w-7 items-center justify-center rounded-full bg-canvas/95 text-ink opacity-0 ring-1 ring-edge transition-opacity duration-150 group-hover:opacity-100 hover:bg-elevated"
          >
            <Pencil size={12} strokeWidth={2.4} />
          </button>
        )}
      </div>
      <div data-tile-part="" className="flex flex-col items-center gap-0.5">
        <span className={`font-medium text-ink ${fontName}`}>{profile.name}</span>
      </div>
    </div>
  );
}
