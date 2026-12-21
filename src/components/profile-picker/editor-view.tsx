import {
  Check,
  ChevronLeft,
  Crown,
  Loader2,
  Lock,
  Link2,
  ShieldCheck,
  Trash2,
  Unlock,
  User as UserIcon,
} from "@/views/settings/icons";
import { useEffect, useRef, useState } from "react";
import { SoftDiv } from "@/components/soft-swap";
import { growInto } from "@/lib/glide-height";
import traktLogo from "@/assets/trakt.svg";
import simklLogo from "@/assets/simkl.png";
import { AddonsIcon } from "@/components/icons/addons-icon";
import { AnimeIcon } from "@/components/icons/anime-icon";
import { CalendarIcon } from "@/components/icons/calendar-icon";
import { DiscoverIcon } from "@/components/icons/discover-icon";
import { LibraryIcon } from "@/components/icons/library-icon";
import { LiveTvIcon } from "@/components/icons/live-tv-icon";
import { MoviesIcon } from "@/components/icons/movies-icon";
import { SportsIcon } from "@/components/icons/sports-icon";
import { TvIcon } from "@/components/icons/tv-icon";
import {
  anyTabLocked,
  DEFAULT_HIDDEN,
  LOCKABLE_TABS,
  type HiddenTabs,
  type LockableTab,
  type LockableTabMeta,
} from "@/lib/lockable-tabs";
import {
  nextProfileColor,
  useProfiles,
  type KidConfig,
  type Profile,
  type ProfileColor,
} from "@/lib/profiles";
import { emitListToast } from "@/components/lists/list-toast";
import {
  analyzeOverlaps,
  defaultSelectedAddonUrls,
  importDomains,
  summarizeSource,
  type DomainOverlap,
  type ImportAddonPreview,
  type ImportDomain,
  type ImportDomainChoice,
  type ImportSourceSummary,
} from "@/lib/profile-import";
import { useT } from "@/lib/i18n";
import { ownPin, parentPin } from "@/lib/pin-guard";
import { kidPinHashes, kidPinOf, sameKidPin, type KidPin } from "@/lib/kid-pin";
import { hashProfilePassword, verifyProfilePassword } from "@/lib/profile-password";
import { fetchTraktAvatar } from "@/lib/trakt/profile";
import { useTrakt } from "@/lib/trakt/provider";
import { fetchAnilistAvatar } from "@/lib/anilist/profile";
import { useAnilist } from "@/lib/anilist/provider";
import { fetchSimklAvatar } from "@/lib/simkl/profile";
import { useSimkl } from "@/lib/simkl/provider";
import { useSettings } from "@/lib/settings";
import { getSecondaryPrivileges } from "@/lib/profiles/privileges";
import { isStremioActivePrimary, isNuvioProviderActive } from "@/lib/active-profile-id";
import { primaryLoginHolder } from "@/lib/shared-login";
import {
  uploadNuvioCustomAvatar,
  createNuvioProfile,
  updateNuvioProfile,
  deleteNuvioProfile,
  transferPrimaryNuvioProfile,
  setNuvioPin,
  clearNuvioPin,
  verifyNuvioPin,
} from "@/lib/nuvio/nuvio-profiles";
import { loadNuvioState } from "@/lib/nuvio/nuvio-client";
import { AvatarRing } from "@/views/settings/account/avatar-ring";
import { DefaultAvatar } from "@/components/icons/default-avatar";
import { resizeAvatar } from "@/views/settings/account/avatar-utils";
import { pushAvatarToEcosystem } from "@/lib/account/avatar-sync";
import { AvatarFan } from "@/components/avatar-picker/avatar-fan";
import { AvatarCatalogModal } from "@/components/avatar-picker/avatar-catalog-modal";
import { ColorPicker } from "@/views/settings/color-picker";
import { KidToggle } from "./kid-toggle";
import { KidsSetupPanel } from "./kids-setup-panel";
import { PinEntry } from "./pin-entry";
import {
  PANEL_CARD,
  PANEL_CARD_HOVER,
  PANEL_CARD_ON,
  PANEL_CHIP,
  PANEL_CONFIRM,
  PANEL_CORNER_BUTTON,
  PANEL_INPUT,
  PANEL_PRIMARY,
  PANEL_QUIET,
  PANEL_SECTION_LABEL,
} from "@/components/panel-kit";
import { isBackKey, navOwnsFocus } from "@/lib/keyboard-navigation/geometry";

type SubView =
  | { kind: "main" }
  | { kind: "security" }
  | { kind: "pin-set" }
  | { kind: "pin-change" }
  | { kind: "pin-remove" }
  | { kind: "tabs" }
  | { kind: "pin-delete" }
  | { kind: "kid-pin-set" }
  | { kind: "kid-pin-change" }
  | { kind: "kid-pin-remove" };

export function EditorView({
  mode,
  onCancel,
  onDone,
}: {
  mode: { kind: "create" } | { kind: "edit"; profile: Profile };
  onCancel: () => void;
  onDone: () => void;
}) {
  const {
    profiles,
    activeProfile,
    createProfile,
    updateProfile,
    deleteProfile,
    selectProfile,
    setPrimary,
  } = useProfiles();
  const { isConnected: traktConnected } = useTrakt();
  const { isConnected: anilistConnected, avatar: anilistAvatar } = useAnilist();
  const { isConnected: simklConnected } = useSimkl();
  const { settings, update } = useSettings();
  const t = useT();
  const [loadingTraktAvatar, setLoadingTraktAvatar] = useState(false);
  const [traktAvatarError, setTraktAvatarError] = useState<string | null>(null);
  const [loadingAnilistAvatar, setLoadingAnilistAvatar] = useState(false);
  const [anilistAvatarError, setAnilistAvatarError] = useState<string | null>(null);
  const [loadingSimklAvatar, setLoadingSimklAvatar] = useState(false);
  const [simklAvatarError, setSimklAvatarError] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const isNuvio = settings.accountProvider === "nuvio" || isNuvioProviderActive();
  const [nuvioState] = useState(() => loadNuvioState());
  const editing = mode.kind === "edit" ? mode.profile : null;
  const nuvioSlot = editing ? parseInt(editing.id.replace(/\D/g, ""), 10) || null : null;
  const activeNuvioSlot = nuvioState.activeProfileIndex || 1;
  const primary = profiles.find((p) => p.isPrimary);
  const sharedLogin = primaryLoginHolder(profiles);
  const transferTargets = profiles.filter((p) => !p.isPrimary && !p.kid);
  const nuvioTransferTargets = profiles.filter((p) => {
    const slot = parseInt(p.id.replace(/\D/g, ""), 10);
    return slot !== 1 && !p.kid;
  });
  const activeIsPrimary = isNuvio
    ? activeNuvioSlot === 1
    : isStremioActivePrimary(activeProfile, profiles);
  const isOwnProfile = isNuvio
    ? nuvioSlot !== null && nuvioSlot === activeNuvioSlot
    : editing?.id === activeProfile?.id;
  const canEditAdvanced = activeIsPrimary;
  const canCreate = isNuvio
    ? activeIsPrimary || getSecondaryPrivileges(settings, true).canAddProfiles
    : activeIsPrimary || getSecondaryPrivileges(settings, false).canAddProfiles;
  const [, setPrivVersion] = useState(0);
  useEffect(() => {
    const onSync = () => setPrivVersion((v) => v + 1);
    window.addEventListener("harbor:secondary-privileges-changed", onSync);
    window.addEventListener("harbor:settings-changed", onSync);
    return () => {
      window.removeEventListener("harbor:secondary-privileges-changed", onSync);
      window.removeEventListener("harbor:settings-changed", onSync);
    };
  }, []);

  const [usesPrimaryAddons, setUsesPrimaryAddons] = useState(() => {
    if (isNuvio && nuvioSlot) {
      const found = nuvioState.profiles.find((p) => p.profile_index === nuvioSlot);
      return found?.uses_primary_addons ?? true;
    }
    return true;
  });
  const [tempOldPin, setTempOldPin] = useState<string | null>(null);
  const [pendingAvatarFile, setPendingAvatarFile] = useState<File | null>(null);
  const [name, setName] = useState(editing?.name ?? "");
  const [avatar, setAvatar] = useState<string | null>(editing?.avatar ?? null);
  const [avatarSource, setAvatarSource] = useState<
    "trakt" | "anilist" | "simkl" | "upload" | "builtin" | "removed" | null
  >(null);
  const [color, setColor] = useState<ProfileColor>(editing?.color ?? nextProfileColor(profiles));
  const [shareWith, setShareWith] = useState<string | null>(
    editing ? editing.shareStremioWith : sharedLogin,
  );
  const [importSelection, setImportSelection] = useState<Record<ImportDomain, boolean>>({
    settings: false,
    addons: false,
    watchlist: false,
    favorites: false,
    watched: false,
    continueWatching: false,
  });
  const [selectedAddons, setSelectedAddons] = useState<Set<string>>(new Set());
  const [sourceSummary, setSourceSummary] = useState<ImportSourceSummary | null>(null);
  const [overlaps, setOverlaps] = useState<Partial<Record<ImportDomain, DomainOverlap>>>({});
  const [domainChoices, setDomainChoices] = useState<
    Partial<Record<ImportDomain, ImportDomainChoice>>
  >({});
  const [importExpanded, setImportExpanded] = useState(mode.kind === "create");
  const [confirmingImport, setConfirmingImport] = useState(false);
  const [confirmingShare, setConfirmingShare] = useState(false);
  const [confirmingDelete, setConfirmingDelete] = useState(false);
  const [confirmingPrimary, setConfirmingPrimary] = useState(false);
  const [transferOpen, setTransferOpen] = useState(false);
  const [transferTarget, setTransferTarget] = useState<string | null>(null);
  const [transferBusy, setTransferBusy] = useState(false);
  const [transferError, setTransferError] = useState<string | null>(null);
  const [transferSourcePin, setTransferSourcePin] = useState("");
  const [transferTargetPin, setTransferTargetPin] = useState("");
  const transferTargetSlot = transferTarget
    ? parseInt(transferTarget.replace(/\D/g, ""), 10)
    : null;
  const transferSourcePinRequired = Boolean(
    isNuvio && nuvioState.profiles.find((p) => p.profile_index === 1)?.pin_enabled,
  );
  const transferTargetPinRequired = Boolean(
    isNuvio &&
    transferTargetSlot !== null &&
    nuvioState.profiles.find((p) => p.profile_index === transferTargetSlot)?.pin_enabled,
  );
  const transferPinsReady =
    (!transferSourcePinRequired || transferSourcePin.length === 4) &&
    (!transferTargetPinRequired || transferTargetPin.length === 4);
  const [draftPin, setDraftPin] = useState<string | null>(null);
  const [draftLockedTabs, setDraftLockedTabs] = useState<HiddenTabs | null>(
    editing?.lockedTabs ?? null,
  );
  const [draftKid, setDraftKid] = useState<KidConfig | null>(editing?.kid ?? null);
  const [savedKidPin] = useState(() => kidPinOf(editing));
  const [kidPin, setKidPin] = useState(savedKidPin);
  const [subView, setSubView] = useState<SubView>({ kind: "main" });
  const [avatarPickerOpen, setAvatarPickerOpen] = useState(false);
  const fileRef = useRef<HTMLInputElement>(null);
  // What the Kids switch changes, so the panel can grow or shrink into it.
  const belowRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (document.activeElement === document.body) {
      document.querySelector<HTMLElement>("[data-profile-picker]")?.focus({ preventScroll: true });
    }
  }, [subView.kind]);

  useEffect(() => {
    if (subView.kind === "main") return;
    const onBack = (e: KeyboardEvent) => {
      if (e.defaultPrevented || !isBackKey(e)) return;
      const target = e.target as HTMLElement | null;
      if (!target?.closest("[data-profile-picker]") || target.closest("[data-search-editing]"))
        return;
      e.preventDefault();
      e.stopPropagation();
      setSubView({
        kind:
          subView.kind === "security" ||
          subView.kind === "pin-delete" ||
          subView.kind.startsWith("kid-")
            ? "main"
            : "security",
      });
    };
    document.addEventListener("keydown", onBack);
    return () => document.removeEventListener("keydown", onBack);
  }, [subView.kind]);

  const trimmed = name.trim();
  const canSave = trimmed.length > 0;
  const isPrimary = isNuvio
    ? nuvioSlot === 1 || (!editing && nuvioState.profiles.length === 0)
    : editing?.isPrimary === true;
  // The profile holding the login the primary uses has nothing to choose: it is that login.
  const canShare = !isPrimary && !!primary && !!sharedLogin && sharedLogin !== editing?.id;
  const sharesOther =
    shareWith !== null && shareWith !== sharedLogin
      ? profiles.find((p) => p.id === shareWith)
      : undefined;
  const locked = editing ? !!editing.passwordHash : draftPin != null;
  const isCreate = mode.kind === "create";
  const importPanelOpen = !isPrimary && canShare && !!primary && shareWith === null;
  const importSourceId = !isPrimary && primary ? primary.id : null;
  const importAnySelected = (Object.keys(importSelection) as ImportDomain[]).some(
    (d) => importSelection[d],
  );

  useEffect(() => {
    setSourceSummary(importSourceId ? summarizeSource(importSourceId) : null);
  }, [importSourceId]);

  const targetProfileId = editing?.id ?? null;
  useEffect(() => {
    if (!importSourceId || !targetProfileId) {
      setOverlaps({});
      return;
    }
    const selectedMergeable = (Object.keys(importSelection) as ImportDomain[]).filter(
      (d) => importSelection[d] && (d === "watchlist" || d === "favorites" || d === "addons"),
    );
    if (selectedMergeable.length === 0) {
      setOverlaps({});
      return;
    }
    setOverlaps(
      analyzeOverlaps(importSourceId, targetProfileId, selectedMergeable, [...selectedAddons]),
    );
  }, [importSourceId, targetProfileId, importSelection, selectedAddons]);

  const resetImportChoice = () => {
    setImportSelection({
      settings: false,
      addons: false,
      watchlist: false,
      favorites: false,
      watched: false,
      continueWatching: false,
    });
    setSelectedAddons(new Set());
    setOverlaps({});
    setDomainChoices({});
  };

  const toggleImportDomain = (domain: ImportDomain) => {
    const turningOn = !importSelection[domain];
    setImportSelection((prev) => ({ ...prev, [domain]: !prev[domain] }));
    if (!turningOn) {
      setDomainChoices((prev) => {
        if (!(domain in prev)) return prev;
        const next = { ...prev };
        delete next[domain];
        return next;
      });
    }
    if (domain === "addons" && turningOn) {
      setSelectedAddons(defaultSelectedAddonUrls(sourceSummary?.addons ?? []));
    }
  };

  const toggleImportAddon = (transportUrl: string) => {
    setSelectedAddons((prev) => {
      const next = new Set(prev);
      if (next.has(transportUrl)) next.delete(transportUrl);
      else next.add(transportUrl);
      return next;
    });
    setDomainChoices((prev) => {
      if (!("addons" in prev)) return prev;
      const next = { ...prev };
      delete next.addons;
      return next;
    });
  };

  const applyImportToExisting = () => {
    if (!primary || !editing) return;
    const list = (Object.keys(importSelection) as ImportDomain[]).filter((d) => importSelection[d]);
    if (list.length === 0) return;
    importDomains(primary.id, editing.id, list, {
      addonTransportUrls: list.includes("addons") ? [...selectedAddons] : null,
      choices: domainChoices,
    });
    if (list.includes("settings") && editing.settingsLinked !== false) {
      updateProfile(editing.id, { settingsLinked: false });
    }
    window.dispatchEvent(new Event("harbor:addons-changed"));
    window.dispatchEvent(new Event("harbor:active-profile-changed"));
    emitListToast(t("Data copied from {name}", { name: primary.name }));
    resetImportChoice();
    setConfirmingImport(false);
    setImportExpanded(false);
  };

  const onPickFile = async (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    e.target.value = "";
    if (!file) return;
    try {
      const dataUrl = await resizeAvatar(file, 320);
      setAvatar(dataUrl);
      setAvatarSource("upload");
      setPendingAvatarFile(file);
    } catch (err) {
      console.warn("[profile] avatar resize failed", err);
    }
  };

  const onUseTraktAvatar = async () => {
    setLoadingTraktAvatar(true);
    setTraktAvatarError(null);
    try {
      const url = await fetchTraktAvatar();
      if (!url) {
        setTraktAvatarError(t("Couldn't find a Trakt avatar on your account."));
        setTimeout(() => setTraktAvatarError(null), 4000);
        return;
      }
      setAvatar(url);
      setAvatarSource("trakt");
    } catch {
      setTraktAvatarError(t("Couldn't reach Trakt."));
      setTimeout(() => setTraktAvatarError(null), 4000);
    } finally {
      setLoadingTraktAvatar(false);
    }
  };

  const onUseAnilistAvatar = async () => {
    setLoadingAnilistAvatar(true);
    setAnilistAvatarError(null);
    try {
      const url = await fetchAnilistAvatar();
      if (!url) {
        setAnilistAvatarError(t("Couldn't find an AniList avatar on your account."));
        setTimeout(() => setAnilistAvatarError(null), 4000);
        return;
      }
      setAvatar(url);
      setAvatarSource("anilist");
    } catch {
      setAnilistAvatarError(t("Couldn't reach AniList."));
      setTimeout(() => setAnilistAvatarError(null), 4000);
    } finally {
      setLoadingAnilistAvatar(false);
    }
  };

  const onUseSimklAvatar = async () => {
    setLoadingSimklAvatar(true);
    setSimklAvatarError(null);
    try {
      const url = await fetchSimklAvatar();
      if (!url) {
        setSimklAvatarError(t("Couldn't find a Simkl avatar on your account."));
        setTimeout(() => setSimklAvatarError(null), 4000);
        return;
      }
      setAvatar(url);
      setAvatarSource("simkl");
    } catch {
      setSimklAvatarError(t("Couldn't reach Simkl."));
      setTimeout(() => setSimklAvatarError(null), 4000);
    } finally {
      setLoadingSimklAvatar(false);
    }
  };

  const submit = async () => {
    if (!canSave || saving) return;
    setSaving(true);
    try {
      let kidToSave = isPrimary ? null : draftKid;
      if (draftKid && !isPrimary) {
        kidToSave = {
          age: draftKid.age,
          curfewMinutes: draftKid.curfewMinutes ?? null,
          parentPinHash: kidPin.hash,
        };
      }
      if (isNuvio) {
        let finalAvatarUrl = avatar;
        const targetSlot =
          nuvioSlot ??
          (() => {
            const existingIndices = new Set(loadNuvioState().profiles.map((p) => p.profile_index));
            let next = 1;
            while (next <= 6 && existingIndices.has(next)) next++;
            return next;
          })();

        if (avatar === null) {
          finalAvatarUrl = null;
          try {
            localStorage.removeItem(`harbor.nuvio.local-avatar.${targetSlot}`);
          } catch {}
        } else if (pendingAvatarFile) {
          try {
            const uploaded = await uploadNuvioCustomAvatar(pendingAvatarFile, targetSlot);
            if (uploaded) finalAvatarUrl = uploaded;
          } catch (err) {
            console.warn("[nuvio] avatar upload failed", err);
          }
        } else if (
          finalAvatarUrl &&
          (finalAvatarUrl.startsWith("data:") || finalAvatarUrl.startsWith("/"))
        ) {
          try {
            const uploaded = await uploadNuvioCustomAvatar(finalAvatarUrl, targetSlot);
            if (uploaded) finalAvatarUrl = uploaded;
          } catch (err) {
            console.warn("[nuvio] avatar upload failed", err);
          }
        }

        if (mode.kind === "create") {
          await createNuvioProfile({
            name: trimmed,
            avatarColorHex: color,
            avatarUrl: finalAvatarUrl,
            usesPrimaryAddons,
            profileIndex: targetSlot,
          });
          if (targetSlot === 1 && finalAvatarUrl) {
            void pushAvatarToEcosystem(finalAvatarUrl);
          }
          if (draftPin) {
            await setNuvioPin(targetSlot, draftPin);
          }
          if (anyTabLocked(draftLockedTabs)) {
            localStorage.setItem(
              `harbor.nuvio.locked-tabs.${targetSlot}`,
              JSON.stringify(draftLockedTabs),
            );
          }
          if (kidToSave) {
            localStorage.setItem(`harbor.nuvio.kid.${targetSlot}`, JSON.stringify(kidToSave));
          }
          selectProfile(`nuvio-${targetSlot}`, { unlocked: true });
        } else {
          await updateNuvioProfile(nuvioSlot!, {
            name: trimmed,
            avatar_color_hex: color,
            avatar_url: finalAvatarUrl,
            uses_primary_addons: isPrimary ? false : usesPrimaryAddons,
          });
          if ((isPrimary || nuvioSlot === 1) && finalAvatarUrl) {
            void pushAvatarToEcosystem(finalAvatarUrl);
          }
          if (anyTabLocked(draftLockedTabs)) {
            localStorage.setItem(
              `harbor.nuvio.locked-tabs.${nuvioSlot}`,
              JSON.stringify(draftLockedTabs),
            );
          } else {
            localStorage.removeItem(`harbor.nuvio.locked-tabs.${nuvioSlot}`);
          }
          if (kidToSave && !isPrimary) {
            localStorage.setItem(`harbor.nuvio.kid.${nuvioSlot}`, JSON.stringify(kidToSave));
          } else {
            localStorage.removeItem(`harbor.nuvio.kid.${nuvioSlot}`);
          }
        }
        if (avatarSource && (isOwnProfile || mode.kind === "create")) {
          update({
            useAnilistAvatar: avatarSource === "anilist",
            useTraktAvatar: avatarSource === "trakt",
            useSimklAvatar: avatarSource === "simkl",
          });
        }
        window.dispatchEvent(new CustomEvent("harbor:nuvio-profile-changed"));
        window.dispatchEvent(new CustomEvent("harbor:nuvio-profiles-updated"));
        onDone();
        return;
      }

      // The way into a child's profile is locked with the parent PIN, or not at all.
      const kidLock =
        kidToSave && !sameKidPin(kidPin, savedKidPin)
          ? kidPinHashes(kidPin).passwordHash
          : undefined;
      if (editing) {
        updateProfile(editing.id, {
          name: trimmed,
          avatar,
          color,
          kid: kidToSave,
          ...(kidLock !== undefined ? { passwordHash: kidLock } : {}),
          ...(canShare ? { shareStremioWith: shareWith } : {}),
        });
      } else {
        const p = createProfile({ name: trimmed, avatar, color, kid: kidToSave });
        const patch: Parameters<typeof updateProfile>[1] = {};
        if (canShare && shareWith !== p.shareStremioWith) patch.shareStremioWith = shareWith;
        if (kidLock !== undefined) patch.passwordHash = kidLock;
        else if (draftPin) patch.passwordHash = await hashProfilePassword(draftPin);
        if (anyTabLocked(draftLockedTabs)) patch.lockedTabs = draftLockedTabs;
        const importList =
          shareWith === null && primary
            ? (Object.keys(importSelection) as ImportDomain[]).filter((d) => importSelection[d])
            : [];
        if (importList.length > 0 && primary) {
          importDomains(primary.id, p.id, importList, {
            addonTransportUrls: importList.includes("addons") ? [...selectedAddons] : null,
            choices: domainChoices,
          });
          if (importList.includes("settings")) patch.settingsLinked = false;
          emitListToast(t("Data copied from {name}", { name: primary.name }));
        }
        if (Object.keys(patch).length > 0) updateProfile(p.id, patch);
        // unlocked: the user set this PIN seconds ago in this very form. Without the flag
        // selectProfile refuses the profile they just created and Save appears to fail.
        selectProfile(p.id, { unlocked: true });
      }
      if (avatarSource && (isOwnProfile || mode.kind === "create")) {
        update({
          useAnilistAvatar: avatarSource === "anilist",
          useTraktAvatar: avatarSource === "trakt",
          useSimklAvatar: avatarSource === "simkl",
        });
      }
      onDone();
    } finally {
      setSaving(false);
    }
  };

  // Back on the form at the PIN, where it was left, rather than at the top.
  const backToKid = (change?: (was: KidPin) => KidPin) => {
    if (change) setKidPin(change);
    setSubView({ kind: "main" });
    requestAnimationFrame(() =>
      document.querySelector("[data-kid-pin]")?.scrollIntoView({ block: "center" }),
    );
  };

  if (subView.kind === "pin-set") {
    return (
      <PinEntry
        key={subView.kind}
        title={
          editing ? t("Set a PIN for {name}", { name: trimmed || editing.name }) : t("Set a PIN")
        }
        subtitle={t("Pick a 4-digit PIN. You'll be asked for it before this profile opens.")}
        mode="set"
        onBack={() => setSubView({ kind: "security" })}
        onComplete={async (pin) => {
          if (isNuvio && editing && nuvioSlot) {
            await setNuvioPin(nuvioSlot, pin, tempOldPin || undefined);
            setTempOldPin(null);
            const hash = await hashProfilePassword(pin);
            updateProfile(editing.id, { passwordHash: hash });
          } else if (editing) {
            const hash = await hashProfilePassword(pin);
            updateProfile(editing.id, { passwordHash: hash });
          } else {
            setDraftPin(pin);
          }
          setSubView({ kind: "security" });
        }}
      />
    );
  }

  if (subView.kind === "pin-change" && (editing?.passwordHash || (isNuvio && editing))) {
    const targetHash = editing?.passwordHash ?? "";
    return (
      <PinEntry
        key={subView.kind}
        title={t("Enter current PIN")}
        subtitle={t("Confirm your current PIN, then pick a new one.")}
        mode="verify"
        onBack={() => setSubView({ kind: "security" })}
        lock={isNuvio || !editing ? undefined : ownPin(editing.id)}
        verify={async (pin) => {
          if (isNuvio && nuvioSlot) {
            const res = await verifyNuvioPin(nuvioSlot, pin);
            return { ok: res.unlocked, message: res.message };
          }
          return verifyProfilePassword(pin, targetHash);
        }}
        onComplete={(oldPin) => {
          setTempOldPin(oldPin);
          setSubView({ kind: "pin-set" });
        }}
      />
    );
  }

  if (subView.kind === "pin-remove" && (editing?.passwordHash || (isNuvio && editing))) {
    const targetHash = editing?.passwordHash ?? "";
    return (
      <PinEntry
        key={subView.kind}
        title={t("Remove profile PIN")}
        subtitle={t("Confirm your current PIN to remove protection.")}
        mode="verify"
        onBack={() => setSubView({ kind: "security" })}
        lock={isNuvio || !editing ? undefined : ownPin(editing.id)}
        verify={async (pin) => {
          if (isNuvio && nuvioSlot) {
            const res = await verifyNuvioPin(nuvioSlot, pin);
            return { ok: res.unlocked, message: res.message };
          }
          return verifyProfilePassword(pin, targetHash);
        }}
        onComplete={async (currentPin) => {
          if (isNuvio && nuvioSlot) {
            await clearNuvioPin(nuvioSlot, currentPin);
            updateProfile(editing.id, { passwordHash: null });
          } else {
            updateProfile(editing.id, { passwordHash: null });
          }
          setSubView({ kind: "security" });
        }}
      />
    );
  }

  if (subView.kind === "kid-pin-set") {
    return (
      <PinEntry
        key={subView.kind}
        title={t("Set a parent PIN")}
        subtitle={t("Pick a 4-digit PIN only you know.")}
        mode="set"
        onBack={() => backToKid()}
        onComplete={async (pin) => {
          const hash = await hashProfilePassword(pin);
          backToKid((was) => ({ hash, opens: was.hash ? was.opens : true }));
        }}
      />
    );
  }

  if ((subView.kind === "kid-pin-change" || subView.kind === "kid-pin-remove") && kidPin.hash) {
    const changing = subView.kind === "kid-pin-change";
    const { hash } = kidPin;
    return (
      <PinEntry
        key={subView.kind}
        title={t("Enter current PIN")}
        subtitle={
          changing
            ? t("Confirm your current PIN, then pick a new one.")
            : t("Confirm your current PIN to remove protection.")
        }
        mode="verify"
        lock={!isNuvio && editing && hash === savedKidPin.hash ? parentPin(editing.id) : undefined}
        verify={(pin) => verifyProfilePassword(pin, hash)}
        onBack={() => backToKid()}
        onForgotten={() => backToKid(() => ({ hash: null, opens: false }))}
        onComplete={() => {
          if (changing) setSubView({ kind: "kid-pin-set" });
          else backToKid(() => ({ hash: null, opens: false }));
        }}
      />
    );
  }

  if (
    subView.kind === "pin-delete" &&
    editing &&
    (editing.passwordHash || editing.kid?.parentPinHash)
  ) {
    const targetHash = (editing.passwordHash || editing.kid?.parentPinHash)!;
    return (
      <PinEntry
        key={subView.kind}
        title={t("Enter PIN to delete")}
        subtitle={t(
          editing.kid?.parentPinHash && !editing.passwordHash
            ? "Enter the parent PIN to permanently delete this profile."
            : "Enter the PIN for {name} to permanently delete this profile.",
          { name: editing.name },
        )}
        mode="verify"
        onBack={() => {
          setConfirmingDelete(false);
          setSubView({ kind: "main" });
        }}
        lock={
          isNuvio ? undefined : editing.passwordHash ? ownPin(editing.id) : parentPin(editing.id)
        }
        // Only the PIN goes: deleting is asked for again, now without one.
        onForgotten={() => {
          setConfirmingDelete(false);
          setSubView({ kind: "main" });
        }}
        verify={async (pin) => {
          if (isNuvio && nuvioSlot && editing.passwordHash) {
            const res = await verifyNuvioPin(nuvioSlot, pin);
            return { ok: res.unlocked, message: res.message };
          }
          if (editing.passwordHash) return verifyProfilePassword(pin, targetHash);
          if (editing.kid?.parentPinHash)
            return verifyProfilePassword(pin, editing.kid.parentPinHash);
          return false;
        }}
        onComplete={async () => {
          if (isNuvio && nuvioSlot) {
            localStorage.removeItem(`harbor.nuvio.kid.${nuvioSlot}`);
            localStorage.removeItem(`harbor.nuvio.locked-tabs.${nuvioSlot}`);
            await deleteNuvioProfile(nuvioSlot);
            window.dispatchEvent(new CustomEvent("harbor:nuvio-profile-changed"));
            onDone();
          } else {
            deleteProfile(editing.id);
            onDone();
          }
        }}
      />
    );
  }

  if (subView.kind === "tabs") {
    return (
      <TabsView
        initial={editing?.lockedTabs ?? draftLockedTabs ?? null}
        onBack={() => setSubView({ kind: "security" })}
        onSave={(next) => {
          const locked = anyTabLocked(next) ? next : null;
          setDraftLockedTabs(locked);
          if (editing) {
            updateProfile(editing.id, { lockedTabs: locked });
          }
          setSubView({ kind: "security" });
        }}
      />
    );
  }

  if (subView.kind === "security") {
    return (
      <SecurityView
        locked={locked}
        editing={!!editing}
        lockedTabs={editing?.lockedTabs ?? draftLockedTabs}
        onBack={() => setSubView({ kind: "main" })}
        onSetPin={() => setSubView({ kind: "pin-set" })}
        onChangePin={() => setSubView({ kind: "pin-change" })}
        onRemovePin={() => {
          if (editing) {
            setSubView({ kind: "pin-remove" });
          } else {
            setDraftPin(null);
          }
        }}
        onOpenTabs={() => setSubView({ kind: "tabs" })}
        canLockTabs={canEditAdvanced}
      />
    );
  }

  if (editing && !isOwnProfile && !canEditAdvanced) {
    return <BlockedView onBack={onCancel} />;
  }

  if (mode.kind === "create" && !canCreate) {
    return <BlockedView onBack={onCancel} />;
  }

  const showAdvanced = canEditAdvanced || mode.kind === "create";

  return (
    <div data-profile-editor="" className="flex w-full flex-col gap-4 picker-rise">
      {/* Stays at the top while the form scrolls, so the picker's close button in its
          corner always sits on it rather than over the fields. */}
      <div className="sticky -top-4 z-10 -mx-5 -mt-4 flex min-h-[60px] items-center border-b border-edge-soft bg-elevated/90 px-5 pe-14 backdrop-blur-xl">
        <h1 className="text-[16px] font-semibold leading-tight text-ink">
          {editing ? t("Edit {name}", { name: editing.name }) : t("profile.new")}
        </h1>
      </div>

      <div className="flex flex-col gap-4 border-b border-edge-soft pb-4">
        <div className="hset-profile-editor-identity flex items-center gap-5">
          <AvatarRing src={avatar} size={64} onClick={() => fileRef.current?.click()} />
          <input
            ref={fileRef}
            type="file"
            accept="image/png,image/jpeg,image/webp,image/gif"
            onChange={onPickFile}
            className="hidden"
          />
          <div className="hset-profile-editor-fields flex min-w-0 flex-1 flex-col gap-2.5">
            <label className="flex flex-col gap-1.5">
              <span className={PANEL_SECTION_LABEL}>{t("Display name")}</span>
              <input
                type="text"
                value={name}
                onChange={(e) => setName(e.target.value)}
                onKeyDown={(e) => {
                  if (
                    e.key !== "Enter" ||
                    navOwnsFocus(e.currentTarget) ||
                    e.currentTarget.hasAttribute("data-search-editing")
                  )
                    return;
                  e.preventDefault();
                  e.stopPropagation();
                  void submit();
                }}
                aria-label={t("Display name")}
                placeholder={t("Display name")}
                maxLength={32}
                className={`${PANEL_INPUT} font-medium`}
              />
            </label>
            <div className="flex flex-wrap items-center gap-2">
              <button type="button" onClick={() => fileRef.current?.click()} className={PANEL_CHIP}>
                {t("Upload photo")}
              </button>
              {traktConnected && (
                <button
                  type="button"
                  onClick={() => void onUseTraktAvatar()}
                  disabled={loadingTraktAvatar}
                  className={PANEL_CHIP}
                >
                  {loadingTraktAvatar ? (
                    <Loader2 size={12} className="animate-spin" />
                  ) : (
                    <img src={traktLogo} alt="" className="h-3 w-3 object-contain" />
                  )}
                  {t("Use Trakt avatar")}
                </button>
              )}
              {anilistConnected && (
                <button
                  type="button"
                  onClick={() => void onUseAnilistAvatar()}
                  disabled={loadingAnilistAvatar}
                  className={PANEL_CHIP}
                >
                  {loadingAnilistAvatar ? (
                    <Loader2 size={12} className="animate-spin" />
                  ) : anilistAvatar ? (
                    <img
                      src={anilistAvatar}
                      alt=""
                      className="h-3.5 w-3.5 rounded-full object-cover"
                    />
                  ) : (
                    <Link2 size={12} />
                  )}
                  {t("Use AniList avatar")}
                </button>
              )}
              {simklConnected && (
                <button
                  type="button"
                  onClick={() => void onUseSimklAvatar()}
                  disabled={loadingSimklAvatar}
                  className={PANEL_CHIP}
                >
                  {loadingSimklAvatar ? (
                    <Loader2 size={12} className="animate-spin" />
                  ) : (
                    <img src={simklLogo} alt="" className="h-3 w-3 object-contain" />
                  )}
                  {t("Use Simkl avatar")}
                </button>
              )}
              {avatar && (
                <button
                  type="button"
                  onClick={() => {
                    setAvatar(null);
                    setAvatarSource("removed");
                  }}
                  className={`${PANEL_CHIP} hover:text-danger`}
                >
                  {t("common.remove")}
                </button>
              )}
            </div>
            <AvatarFan
              label={t("Choose an avatar")}
              onClick={() => setAvatarPickerOpen(true)}
              onRandomize={(value) => {
                setAvatar(value);
                setAvatarSource("builtin");
              }}
            />
            {traktAvatarError && (
              <p className="text-[12.5px] text-amber-200/85">{traktAvatarError}</p>
            )}
            {anilistAvatarError && (
              <p className="text-[12.5px] text-amber-200/85">{anilistAvatarError}</p>
            )}
            {simklAvatarError && (
              <p className="text-[12.5px] text-amber-200/85">{simklAvatarError}</p>
            )}
          </div>
        </div>
        <div className="border-t border-edge-soft/60 pt-4">
          <ColorPicker value={color} onChange={setColor} />
        </div>
      </div>

      <div ref={belowRef} className="flex flex-col gap-4">
        {showAdvanced && !isPrimary && (
          <KidToggle
            value={draftKid}
            onChange={(next) => growInto(belowRef.current, () => setDraftKid(next))}
          />
        )}

        {draftKid && (
          <SoftDiv data-arrives="rise">
            <KidsSetupPanel
              avatar={avatar}
              setAvatar={(v) => {
                setAvatar(v);
                setAvatarSource("builtin");
              }}
              kid={draftKid}
              setKid={setDraftKid}
              pin={{
                isSet: kidPin.hash !== null,
                opens: kidPin.opens,
                onSet: () => setSubView({ kind: "kid-pin-set" }),
                onChange: () => setSubView({ kind: "kid-pin-change" }),
                onRemove: () => setSubView({ kind: "kid-pin-remove" }),
                // Nuvio's server keeps the lock on opening its profiles.
                onOpens: isNuvio ? undefined : (opens) => setKidPin((was) => ({ ...was, opens })),
              }}
            />
          </SoftDiv>
        )}

        {(showAdvanced || isOwnProfile) && !draftKid && (
          <SecurityRow
            locked={locked}
            lockedTabs={editing?.lockedTabs ?? draftLockedTabs}
            onOpen={() => setSubView({ kind: "security" })}
            canLockTabs={canEditAdvanced}
          />
        )}

        {showAdvanced && !draftKid && isNuvio && !isPrimary && (
          <div className="flex flex-col gap-1.5">
            <span className={PANEL_SECTION_LABEL}>{t("Nuvio account")}</span>
            <div className="flex flex-col gap-1.5">
              <ShareOption
                active={usesPrimaryAddons}
                onClick={() => setUsesPrimaryAddons(true)}
                icon={<Link2 size={14} strokeWidth={2.2} />}
                title={t("Use primary addons")}
                sub={t("Inherit installed addons and providers configured by the primary profile.")}
              />
              <ShareOption
                active={!usesPrimaryAddons}
                onClick={() => setUsesPrimaryAddons(false)}
                icon={<UserIcon size={14} strokeWidth={2.2} />}
                title={t("Use separate addons")}
                sub={t("Install and configure independent addons and providers for this profile.")}
              />
            </div>
          </div>
        )}

        {showAdvanced && !draftKid && !isNuvio && canShare && primary && (
          <div className="flex flex-col gap-1.5">
            <span className={PANEL_SECTION_LABEL}>{t("Stremio account")}</span>
            <div className="flex flex-col gap-1.5">
              {sharesOther && (
                <ShareOption
                  active
                  onClick={() => setConfirmingShare(false)}
                  icon={<Link2 size={14} strokeWidth={2.2} />}
                  title={t("Share with {name}", { name: sharesOther.name })}
                  sub={t("Using {name}'s Stremio account.", { name: sharesOther.name })}
                />
              )}
              <ShareOption
                active={shareWith === sharedLogin}
                onClick={() => {
                  if (!editing) {
                    setShareWith(sharedLogin);
                    resetImportChoice();
                  } else {
                    setConfirmingShare(true);
                  }
                }}
                icon={<Link2 size={14} strokeWidth={2.2} />}
                title={t("Share with {name}", { name: primary.name })}
                sub={t("Use the primary profile's Stremio library, watchlist, and addons.")}
              />
              <ShareOption
                active={shareWith === null}
                onClick={() => {
                  setShareWith(null);
                  setConfirmingShare(false);
                  resetImportChoice();
                }}
                icon={<UserIcon size={14} strokeWidth={2.2} />}
                title={t("Use a separate Stremio account")}
                sub={t("Sign in from the sidebar after saving. Library and addons stay separate.")}
              />
              {confirmingShare && (
                <SoftDiv
                  data-arrives="rise"
                  className={`flex items-center gap-2 px-3 py-2 text-[13px] ${PANEL_CARD}`}
                >
                  <span className="min-w-0 flex-1 leading-snug text-ink-subtle">
                    {t(
                      "Switch to sharing? This profile will use {name}'s library, watchlist and addons. Its own data is kept but hidden until you switch back.",
                      { name: primary.name },
                    )}
                  </span>
                  <button
                    type="button"
                    onClick={() => setConfirmingShare(false)}
                    className="shrink-0 text-ink-muted transition-colors hover:text-ink"
                  >
                    {t("common.cancel")}
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      setShareWith(sharedLogin);
                      resetImportChoice();
                      setConfirmingShare(false);
                    }}
                    className={`shrink-0 ${PANEL_CONFIRM}`}
                  >
                    {t("common.confirm")}
                  </button>
                </SoftDiv>
              )}
              {importPanelOpen && !importExpanded && (
                <button
                  type="button"
                  onClick={() => setImportExpanded(true)}
                  className={`${PANEL_CHIP} h-8 self-start`}
                >
                  {t("Import data from {name}", { name: primary.name })}
                </button>
              )}
              {importPanelOpen && importExpanded && (
                <SoftDiv
                  data-arrives="rise"
                  className={`mt-1 flex flex-col gap-2 p-3 ${PANEL_CARD}`}
                >
                  <span className="text-[15px] font-semibold text-ink">
                    {t(isCreate ? "Start with data from {name}" : "Import data from {name}", {
                      name: primary?.name ?? "",
                    })}
                  </span>
                  <div className="flex flex-col gap-1">
                    <ImportRow
                      checked={importSelection.settings}
                      label={t("Settings")}
                      onClick={() => toggleImportDomain("settings")}
                    />
                    <ImportRow
                      checked={importSelection.addons}
                      label={t("Addons ({n})", { n: sourceSummary?.addons.length ?? 0 })}
                      onClick={() => toggleImportDomain("addons")}
                    />
                    {importSelection.addons && (sourceSummary?.addons.length ?? 0) > 0 && (
                      <div className="ms-6 flex flex-col gap-1">
                        {(sourceSummary?.addons ?? []).map((addon: ImportAddonPreview) => (
                          <ImportRow
                            key={addon.transportUrl}
                            compact
                            checked={selectedAddons.has(addon.transportUrl)}
                            label={addon.name}
                            onClick={() => toggleImportAddon(addon.transportUrl)}
                          />
                        ))}
                      </div>
                    )}
                    <ImportRow
                      checked={importSelection.watchlist}
                      label={t("Watchlist ({n})", { n: sourceSummary?.watchlistCount ?? 0 })}
                      onClick={() => toggleImportDomain("watchlist")}
                    />
                    <ImportRow
                      checked={importSelection.favorites}
                      label={t("Favorites ({n})", { n: sourceSummary?.favoriteCount ?? 0 })}
                      onClick={() => toggleImportDomain("favorites")}
                    />
                    <ImportRow
                      checked={importSelection.watched}
                      label={t("Watched history")}
                      onClick={() => toggleImportDomain("watched")}
                    />
                    <ImportRow
                      checked={importSelection.continueWatching}
                      label={t("Continue watching")}
                      onClick={() => toggleImportDomain("continueWatching")}
                    />
                  </div>
                  {(overlaps.watchlist?.overlapCount ?? 0) > 0 && (
                    <ConflictRow
                      label={t("Watchlist overlaps ({n})", {
                        n: overlaps.watchlist?.overlapCount ?? 0,
                      })}
                      value={domainChoices.watchlist ?? "merge"}
                      onChange={(v) => setDomainChoices((prev) => ({ ...prev, watchlist: v }))}
                    />
                  )}
                  {(overlaps.favorites?.overlapCount ?? 0) > 0 && (
                    <ConflictRow
                      label={t("Favorites overlap ({n})", {
                        n: overlaps.favorites?.overlapCount ?? 0,
                      })}
                      value={domainChoices.favorites ?? "merge"}
                      onChange={(v) => setDomainChoices((prev) => ({ ...prev, favorites: v }))}
                    />
                  )}
                  {(overlaps.addons?.overlapCount ?? 0) > 0 && (
                    <ConflictRow
                      label={t("Addons overlap ({n})", {
                        n: overlaps.addons?.overlapCount ?? 0,
                      })}
                      value={domainChoices.addons ?? "merge"}
                      onChange={(v) => setDomainChoices((prev) => ({ ...prev, addons: v }))}
                    />
                  )}
                  <p className="text-[14px] leading-snug text-ink-subtle">
                    {t(
                      isCreate
                        ? "Copied once — afterwards this profile keeps its own copy. Nothing stays linked to Primary."
                        : "Areas where data already exists let you choose how to combine it.",
                    )}
                  </p>
                  {!isCreate && (
                    <div className="flex items-center justify-end gap-2 pt-1 text-[14px]">
                      {!confirmingImport ? (
                        <>
                          <button
                            type="button"
                            onClick={() => {
                              resetImportChoice();
                              setImportExpanded(false);
                            }}
                            className="text-ink-muted transition-colors hover:text-ink"
                          >
                            {t("common.cancel")}
                          </button>
                          <button
                            type="button"
                            disabled={!importAnySelected}
                            onClick={() => setConfirmingImport(true)}
                            className={PANEL_CONFIRM}
                          >
                            {t("Import")}
                          </button>
                        </>
                      ) : (
                        <>
                          <span className="text-ink-subtle">{t("Import selected data?")}</span>
                          <button
                            type="button"
                            onClick={() => setConfirmingImport(false)}
                            className="text-ink-muted transition-colors hover:text-ink"
                          >
                            {t("common.cancel")}
                          </button>
                          <button
                            type="button"
                            onClick={applyImportToExisting}
                            className={PANEL_CONFIRM}
                          >
                            {t("common.confirm")}
                          </button>
                        </>
                      )}
                    </div>
                  )}
                </SoftDiv>
              )}
            </div>
          </div>
        )}

        {showAdvanced && !draftKid && editing && !isPrimary && (
          <div className="flex flex-col gap-1.5">
            <span className={PANEL_SECTION_LABEL}>{t("Primary profile")}</span>
            <div className={`flex items-center gap-3 p-3 ${PANEL_CARD}`}>
              <span className="grid h-9 w-9 shrink-0 place-items-center rounded-full bg-accent/12 text-accent">
                <Crown size={16} strokeWidth={2.2} />
              </span>
              <div className="flex min-w-0 flex-1 flex-col">
                <span className="text-[15px] font-semibold text-ink">
                  {t("Make this the primary profile")}
                </span>
                <span className="text-[14px] leading-snug text-ink-subtle">
                  {t(
                    "The primary manages profiles and can't be deleted. Transfer it here to delete the old one.",
                  )}
                </span>
              </div>
              {!confirmingPrimary ? (
                <button
                  type="button"
                  onClick={() => setConfirmingPrimary(true)}
                  className={`${PANEL_CHIP} h-8 shrink-0`}
                >
                  {t("Set as primary")}
                </button>
              ) : (
                <div className="flex shrink-0 items-center gap-2 text-[14px]">
                  <button
                    type="button"
                    onClick={() => setConfirmingPrimary(false)}
                    className="text-ink-muted transition-colors hover:text-ink"
                  >
                    {t("common.cancel")}
                  </button>
                  <button
                    type="button"
                    onClick={() => {
                      setPrimary(editing.id);
                      onDone();
                    }}
                    className={PANEL_CONFIRM}
                  >
                    {t("common.confirm")}
                  </button>
                </div>
              )}
            </div>
          </div>
        )}

        {showAdvanced && !draftKid && editing && isPrimary && transferTargets.length > 0 && (
          <div className="flex flex-col gap-1.5">
            <span className={PANEL_SECTION_LABEL}>{t("Primary profile")}</span>
            <div className={`flex flex-col gap-2.5 p-3 ${PANEL_CARD}`}>
              <div className="flex items-center gap-3">
                <span className="grid h-9 w-9 shrink-0 place-items-center rounded-full bg-accent/12 text-accent">
                  <Crown size={16} strokeWidth={2.2} />
                </span>
                <div className="flex min-w-0 flex-1 flex-col">
                  <span className="text-[15px] font-semibold text-ink">
                    {t("This is the primary profile")}
                  </span>
                  <span className="text-[14px] leading-snug text-ink-subtle">
                    {t(
                      "It manages profiles and can't be deleted. Hand primary to another profile to delete this one.",
                    )}
                  </span>
                </div>
              </div>
              {!transferOpen ? (
                <button
                  type="button"
                  onClick={() => {
                    setTransferOpen(true);
                    setTransferSourcePin("");
                    setTransferTargetPin("");
                  }}
                  className={`${PANEL_CHIP} h-8 self-start`}
                >
                  {t("Transfer to another profile")}
                </button>
              ) : (
                <div className="flex flex-col gap-1.5">
                  {(isNuvio ? nuvioTransferTargets : transferTargets).map((p) => {
                    const sel = transferTarget === p.id;
                    return (
                      <button
                        key={p.id}
                        type="button"
                        onClick={() => {
                          setTransferTarget(p.id);
                          setTransferTargetPin("");
                          setTransferError(null);
                        }}
                        className={`flex items-center gap-2.5 rounded-lg border p-2 text-start transition-colors ${
                          sel
                            ? "border-accent bg-accent/10"
                            : "border-edge-soft hover:border-edge hover:bg-elevated/40"
                        }`}
                      >
                        <span
                          className="flex h-8 w-8 shrink-0 items-center justify-center overflow-hidden rounded-full bg-elevated"
                          style={{ boxShadow: `0 0 0 2px ${p.color}` }}
                        >
                          {p.avatar ? (
                            <img
                              src={p.avatar}
                              alt=""
                              className="h-full w-full object-cover"
                              draggable={false}
                            />
                          ) : (
                            <DefaultAvatar className="h-full w-full" />
                          )}
                        </span>
                        <span className="min-w-0 flex-1 truncate text-[15px] font-medium text-ink">
                          {p.name}
                        </span>
                        {sel && (
                          <Check size={15} className="shrink-0 text-accent" strokeWidth={2.6} />
                        )}
                      </button>
                    );
                  })}
                  {transferError && (
                    <p className="text-xs font-medium text-red-400">{transferError}</p>
                  )}
                  {(transferSourcePinRequired || transferTargetPinRequired) && (
                    <div className="flex flex-wrap items-end gap-3 pt-1">
                      {transferSourcePinRequired && (
                        <label className="flex flex-col gap-1.5 text-[13px] text-ink-muted">
                          {t("Primary profile PIN")}
                          <input
                            type="password"
                            inputMode="numeric"
                            autoComplete="off"
                            maxLength={4}
                            value={transferSourcePin}
                            onChange={(e) =>
                              setTransferSourcePin(e.target.value.replace(/\D/g, "").slice(0, 4))
                            }
                            aria-label={t("Primary profile PIN")}
                            className={`${PANEL_INPUT} w-32 tracking-[0.3em]`}
                          />
                        </label>
                      )}
                      {transferTargetPinRequired && (
                        <label className="flex flex-col gap-1.5 text-[13px] text-ink-muted">
                          {t("Target profile PIN")}
                          <input
                            type="password"
                            inputMode="numeric"
                            autoComplete="off"
                            maxLength={4}
                            value={transferTargetPin}
                            onChange={(e) =>
                              setTransferTargetPin(e.target.value.replace(/\D/g, "").slice(0, 4))
                            }
                            aria-label={t("Target profile PIN")}
                            className={`${PANEL_INPUT} w-32 tracking-[0.3em]`}
                          />
                        </label>
                      )}
                    </div>
                  )}
                  <div className="flex items-center justify-end gap-2 pt-1 text-[14px]">
                    <button
                      type="button"
                      disabled={transferBusy}
                      onClick={() => {
                        setTransferOpen(false);
                        setTransferTarget(null);
                        setTransferError(null);
                        setTransferSourcePin("");
                        setTransferTargetPin("");
                      }}
                      className="text-ink-muted transition-colors hover:text-ink disabled:opacity-40"
                    >
                      {t("common.cancel")}
                    </button>
                    <button
                      type="button"
                      disabled={!transferTarget || transferBusy || (isNuvio && !transferPinsReady)}
                      onClick={async () => {
                        if (!transferTarget || transferBusy) return;
                        setTransferBusy(true);
                        setTransferError(null);
                        try {
                          if (isNuvio) {
                            const targetSlot = parseInt(transferTarget.replace(/\D/g, ""), 10);
                            const ok = await transferPrimaryNuvioProfile(targetSlot, {
                              sourcePin: transferSourcePinRequired ? transferSourcePin : undefined,
                              targetPin: transferTargetPinRequired ? transferTargetPin : undefined,
                            });
                            if (!ok) {
                              setTransferError(
                                t(
                                  "Failed to transfer primary profile. Please check credentials and try again.",
                                ),
                              );
                              setTransferBusy(false);
                              return;
                            }
                          } else {
                            setPrimary(transferTarget);
                          }
                          onDone();
                        } catch (err: any) {
                          setTransferError(
                            err?.message || t("Failed to transfer primary profile."),
                          );
                          setTransferBusy(false);
                        }
                      }}
                      className={PANEL_CONFIRM}
                    >
                      {transferBusy ? t("Transferring...") : t("Transfer primary")}
                    </button>
                  </div>
                </div>
              )}
            </div>
          </div>
        )}
      </div>

      {/* As the heading does at the top: what saves the form is in reach however long it is. */}
      <div className="sticky -bottom-4 z-10 -mx-5 -mb-4 flex items-center justify-between gap-3 border-t border-edge-soft bg-elevated/90 px-5 py-3 backdrop-blur-xl">
        <div className="flex items-center gap-3">
          <button type="button" onClick={onCancel} className={`${PANEL_QUIET} h-9`}>
            {t("common.cancel")}
          </button>
          {editing &&
            !isPrimary &&
            canEditAdvanced &&
            (!confirmingDelete ? (
              <button
                type="button"
                onClick={() => setConfirmingDelete(true)}
                className="flex items-center gap-1.5 text-[13px] font-medium text-ink-subtle transition-colors hover:text-red-300"
              >
                <Trash2 size={12} />
                {t("Delete profile")}
              </button>
            ) : (
              <div className="flex items-center gap-2 text-[14px]">
                <span className="text-red-200">{t("Delete this profile?")}</span>
                <button
                  type="button"
                  onClick={() => setConfirmingDelete(false)}
                  className="text-ink-muted hover:text-ink"
                >
                  {t("common.cancel")}
                </button>
                <button
                  type="button"
                  onClick={async () => {
                    if (isNuvio) {
                      if (locked || draftKid?.parentPinHash) {
                        setSubView({ kind: "pin-delete" });
                      } else {
                        await deleteNuvioProfile(nuvioSlot!);
                        onDone();
                      }
                    } else {
                      if (editing.passwordHash || editing.kid?.parentPinHash) {
                        setSubView({ kind: "pin-delete" });
                      } else {
                        deleteProfile(editing.id);
                        onDone();
                      }
                    }
                  }}
                  className="rounded-md bg-red-400/20 px-2 py-0.5 font-semibold text-red-200 hover:bg-red-400/30"
                >
                  {t("common.confirm")}
                </button>
              </div>
            ))}
        </div>
        <button
          type="button"
          onClick={() => void submit()}
          disabled={!canSave || saving}
          className={PANEL_PRIMARY}
        >
          {saving && <Loader2 size={16} className="animate-spin" />}
          <span>{editing ? t("Save changes") : t("Create profile")}</span>
        </button>
      </div>
      {avatarPickerOpen && (
        <AvatarCatalogModal
          current={avatar}
          onPick={(value) => {
            setAvatar(value);
            setAvatarSource("builtin");
            setAvatarPickerOpen(false);
          }}
          onClose={() => setAvatarPickerOpen(false)}
        />
      )}
    </div>
  );
}

function BlockedView({ onBack }: { onBack: () => void }) {
  const t = useT();
  return (
    <div className="flex flex-col items-center gap-4">
      <p className="text-[14px] text-ink-muted">
        {t("Only the primary profile can edit other profiles.")}
      </p>
      <button type="button" onClick={onBack} className={PANEL_PRIMARY}>
        {t("common.back")}
      </button>
    </div>
  );
}

function SecurityRow({
  locked,
  lockedTabs,
  onOpen,
  canLockTabs = true,
}: {
  locked: boolean;
  lockedTabs: HiddenTabs | null;
  onOpen: () => void;
  canLockTabs?: boolean;
}) {
  const t = useT();
  const lockedCount = lockedTabs ? Object.values(lockedTabs).filter(Boolean).length : 0;
  const pinLabel = locked ? t("PIN on") : t("PIN off");
  const tabsLabel = canLockTabs
    ? lockedCount === 0
      ? t("no tab locks")
      : locked
        ? t("{n} tabs locked", { n: lockedCount })
        : t("Locks only activate once a PIN is set.")
    : "";
  return (
    <button
      type="button"
      onClick={onOpen}
      className={`flex items-center justify-between gap-3 px-3.5 py-3 text-start ${PANEL_CARD} ${PANEL_CARD_HOVER}`}
    >
      <div className="flex items-center gap-3">
        <span
          className={`flex h-9 w-9 items-center justify-center rounded-full ring-1 ${
            locked
              ? "bg-emerald-400/15 text-emerald-200 ring-emerald-400/30"
              : "bg-canvas/60 text-ink-muted ring-edge-soft"
          }`}
        >
          {locked ? <Lock size={14} strokeWidth={2.4} /> : <Unlock size={14} strokeWidth={2.2} />}
        </span>
        <div className="flex flex-col gap-0.5">
          <span className="text-[14px] font-semibold text-ink">{t("Security")}</span>
          <span className="text-[12.5px] text-ink-subtle">
            {canLockTabs
              ? `${pinLabel} · ${tabsLabel}`
              : locked
                ? t("4-digit PIN is set.")
                : t("No PIN set.")}
          </span>
        </div>
      </div>
      <ChevronLeft
        size={14}
        strokeWidth={2.2}
        className="rotate-180 rtl:rotate-0 text-ink-subtle"
      />
    </button>
  );
}

function SecurityView({
  locked,
  editing,
  lockedTabs,
  onBack,
  onSetPin,
  onChangePin,
  onRemovePin,
  onOpenTabs,
  canLockTabs = true,
}: {
  locked: boolean;
  editing: boolean;
  lockedTabs: HiddenTabs | null;
  onBack: () => void;
  onSetPin: () => void;
  onChangePin: () => void;
  onRemovePin: () => void;
  onOpenTabs: () => void;
  canLockTabs?: boolean;
}) {
  const t = useT();
  const lockedCount = lockedTabs ? Object.values(lockedTabs).filter(Boolean).length : 0;
  return (
    <div className="flex w-full flex-col gap-4 picker-rise">
      <div className="flex items-start gap-2 border-b border-edge-soft pb-3 pe-10">
        <button
          type="button"
          onClick={onBack}
          aria-label={t("common.back")}
          className={`${PANEL_CORNER_BUTTON} mt-0.5`}
        >
          <ChevronLeft size={15} strokeWidth={2.2} className="dir-icon" />
        </button>
        <div className="min-w-0 flex-1 pt-0.5">
          <h1 className="text-[16px] font-semibold leading-tight text-ink">
            {canLockTabs ? t("PIN & sidebar locks") : t("Profile PIN")}
          </h1>
          <p className="mt-1 text-[12.5px] text-ink-subtle">
            {canLockTabs
              ? t("Pick a PIN and which sidebar tabs require it.")
              : t("Pick a 4-digit PIN to lock this profile.")}
          </p>
        </div>
      </div>

      <div className="flex flex-col gap-3">
        <div className={`p-3.5 ${PANEL_CARD}`}>
          <div className="flex items-center justify-between gap-3">
            <div className="flex items-center gap-3">
              <span
                className={`flex h-9 w-9 items-center justify-center rounded-full ring-1 ${
                  locked
                    ? "bg-emerald-400/15 text-emerald-200 ring-emerald-400/30"
                    : "bg-canvas/60 text-ink-muted ring-edge-soft"
                }`}
              >
                {locked ? (
                  <Lock size={14} strokeWidth={2.4} />
                ) : (
                  <Unlock size={14} strokeWidth={2.2} />
                )}
              </span>
              <div className="flex flex-col gap-0.5">
                <span className="text-[14px] font-semibold text-ink">{t("PIN")}</span>
                <span className="text-[12.5px] text-ink-subtle">
                  {locked ? t("4-digit PIN is set.") : t("No PIN set.")}
                </span>
              </div>
            </div>
            <div className="flex items-center gap-2">
              {!locked ? (
                <button type="button" onClick={onSetPin} className={PANEL_PRIMARY}>
                  {t("Set PIN")}
                </button>
              ) : (
                <>
                  <button type="button" onClick={onChangePin} className={`${PANEL_CHIP} h-8`}>
                    {t("Change")}
                  </button>
                  <button
                    type="button"
                    onClick={onRemovePin}
                    className={`${PANEL_CHIP} h-8 hover:text-danger`}
                  >
                    {editing ? t("common.remove") : t("Clear")}
                  </button>
                </>
              )}
            </div>
          </div>
        </div>

        {canLockTabs && (
          <button
            type="button"
            onClick={onOpenTabs}
            className={`flex items-center justify-between gap-3 p-3.5 text-start ${PANEL_CARD} ${PANEL_CARD_HOVER}`}
          >
            <div className="flex items-center gap-3">
              <span
                className={`flex h-9 w-9 items-center justify-center rounded-full ring-1 ${
                  locked && lockedCount > 0
                    ? "bg-amber-300/15 text-amber-200 ring-amber-300/30"
                    : "bg-canvas/60 text-ink-muted ring-edge-soft"
                }`}
              >
                <ShieldCheck size={14} strokeWidth={2.2} />
              </span>
              <div className="flex flex-col gap-0.5">
                <span className="text-[14px] font-semibold text-ink">{t("Sidebar access")}</span>
                <span className="text-[12.5px] text-ink-subtle">
                  {lockedCount === 0
                    ? t("No locks. All sidebar tabs open without a PIN.")
                    : locked
                      ? t("{n} tabs require this profile's PIN.", { n: lockedCount })
                      : t("Locks only activate once a PIN is set.")}
                </span>
              </div>
            </div>
            <ChevronLeft
              size={14}
              strokeWidth={2.2}
              className="rotate-180 rtl:rotate-0 text-ink-subtle"
            />
          </button>
        )}
      </div>
    </div>
  );
}

function ImportRow({
  checked,
  label,
  compact,
  onClick,
}: {
  checked: boolean;
  label: string;
  compact?: boolean;
  onClick: () => void;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-pressed={checked}
      className={`flex items-center gap-2.5 rounded-lg px-3 text-start transition-colors ${
        checked ? "bg-ink/[0.08] ring-1 ring-ink/30" : "ring-1 ring-edge-soft hover:bg-ink/[0.05]"
      } ${compact ? "py-1.5" : "py-2"}`}
    >
      <span
        className={`flex h-4 w-4 shrink-0 items-center justify-center rounded-md border-2 transition-colors ${
          checked ? "border-ink bg-ink text-canvas" : "border-edge"
        }`}
      >
        {checked && <Check size={10} strokeWidth={3} />}
      </span>
      <span className="min-w-0 flex-1 truncate text-[13.5px] font-medium text-ink">{label}</span>
    </button>
  );
}

function ConflictRow({
  label,
  value,
  onChange,
}: {
  label: string;
  value: ImportDomainChoice;
  onChange: (v: ImportDomainChoice) => void;
}) {
  const t = useT();
  const options: { value: ImportDomainChoice; labelKey: string }[] = [
    { value: "merge", labelKey: "Merge" },
    { value: "replace", labelKey: "Replace" },
  ];
  return (
    <div className={`flex items-center justify-between gap-3 p-2.5 ${PANEL_CARD}`}>
      <span className="min-w-0 flex-1 truncate text-[15px] font-semibold text-ink">{label}</span>
      <div className="flex shrink-0 items-center gap-1 rounded-lg bg-canvas/50 p-1">
        {options.map((o) => (
          <button
            key={o.value}
            type="button"
            onClick={() => onChange(o.value)}
            aria-pressed={value === o.value}
            className={`rounded-md px-2 py-1 text-[14px] font-semibold transition-colors ${
              value === o.value ? "bg-ink/[0.12] text-ink" : "text-ink-muted hover:text-ink"
            }`}
          >
            {t(o.labelKey)}
          </button>
        ))}
      </div>
    </div>
  );
}

function ShareOption({
  active,
  onClick,
  icon,
  title,
  sub,
}: {
  active: boolean;
  onClick: () => void;
  icon: React.ReactNode;
  title: string;
  sub: string;
}) {
  return (
    <button
      type="button"
      onClick={onClick}
      aria-pressed={active}
      className={`flex items-start gap-3 px-3.5 py-3 text-start ${
        active ? PANEL_CARD_ON : `${PANEL_CARD} ${PANEL_CARD_HOVER}`
      }`}
    >
      <span
        className={`mt-0.5 flex h-5 w-5 shrink-0 items-center justify-center rounded-full border-2 transition-colors ${
          active ? "border-ink" : "border-edge"
        }`}
      >
        {active && <span className="h-2.5 w-2.5 rounded-full bg-ink" />}
      </span>
      <span className={`mt-0.5 ${active ? "text-ink" : "text-ink-muted"}`}>{icon}</span>
      <span className="flex min-w-0 flex-1 flex-col gap-0.5">
        <span className="text-[14px] font-semibold text-ink">{title}</span>
        <span className="text-[12.5px] leading-snug text-ink-subtle">{sub}</span>
      </span>
    </button>
  );
}

function TabIcon({ iconKey }: { iconKey: LockableTabMeta["iconKey"] }) {
  switch (iconKey) {
    case "discover":
      return <DiscoverIcon active={false} />;
    case "movies":
      return <MoviesIcon active={false} />;
    case "shows":
      return <TvIcon active={false} />;
    case "sports":
      return <SportsIcon active={false} />;
    case "anime":
      return <AnimeIcon active={false} />;
    case "liveTv":
      return <LiveTvIcon active={false} />;
    case "calendar":
      return <CalendarIcon active={false} />;
    case "library":
      return <LibraryIcon active={false} />;
    case "addons":
      return <AddonsIcon active={false} />;
  }
}

function TabsView({
  initial,
  onBack,
  onSave,
}: {
  initial: HiddenTabs | null;
  onBack: () => void;
  onSave: (next: HiddenTabs) => void;
}) {
  const t = useT();
  const [tabs, setTabs] = useState<HiddenTabs>({ ...DEFAULT_HIDDEN, ...initial });
  const toggle = (key: LockableTab) => setTabs((prev) => ({ ...prev, [key]: !prev[key] }));
  const count = Object.values(tabs).filter(Boolean).length;
  return (
    <div className="flex h-full max-h-[calc(100vh-7rem)] w-full flex-col gap-3 picker-rise">
      <div className="flex items-start gap-2 border-b border-edge-soft pb-3 pe-10">
        <button
          type="button"
          onClick={onBack}
          aria-label={t("common.back")}
          className={`${PANEL_CORNER_BUTTON} mt-0.5`}
        >
          <ChevronLeft size={15} strokeWidth={2.2} className="dir-icon" />
        </button>
        <div className="min-w-0 flex-1 pt-0.5">
          <span className={PANEL_SECTION_LABEL}>{t("Sidebar access")}</span>
          <h1 className="mt-1 text-[16px] font-semibold leading-tight text-ink">
            {t("Lock sidebar tabs")}
          </h1>
          <p className="mt-1 text-[12.5px] text-ink-subtle">
            {t("Locks only activate once a PIN is set.")}
          </p>
        </div>
      </div>
      <div className="flex min-h-0 flex-1 flex-col gap-1.5 overflow-y-auto pe-1">
        {LOCKABLE_TABS.map((tab) => (
          <button
            key={tab.key}
            type="button"
            onClick={() => toggle(tab.key)}
            aria-pressed={tabs[tab.key]}
            className={`flex shrink-0 items-center justify-between gap-3 px-3.5 py-2 text-start ${
              tabs[tab.key] ? PANEL_CARD_ON : `${PANEL_CARD} ${PANEL_CARD_HOVER}`
            }`}
          >
            <div className="flex items-center gap-3">
              <span
                className={`flex h-5 w-5 items-center justify-center rounded-md border-2 transition-colors ${
                  tabs[tab.key] ? "border-ink bg-ink text-canvas" : "border-edge"
                }`}
              >
                {tabs[tab.key] && <Check size={12} strokeWidth={3} />}
              </span>
              <span
                className={`flex h-6 w-6 items-center justify-center ${
                  tabs[tab.key] ? "text-ink" : "text-ink-muted"
                }`}
              >
                <TabIcon iconKey={tab.iconKey} />
              </span>
              <span className="text-[13.5px] font-medium text-ink">{t(tab.label)}</span>
            </div>
            {tabs[tab.key] && <Lock size={13} strokeWidth={2.2} className="text-ink-muted" />}
          </button>
        ))}
      </div>
      <div className="flex items-center justify-between gap-3 border-t border-edge-soft pt-3">
        <span className="text-[12.5px] text-ink-subtle">
          {count === 0 ? t("No tabs selected") : t("{n} selected", { n: count })}
        </span>
        <button type="button" onClick={() => onSave(tabs)} className={PANEL_PRIMARY}>
          {t("common.save")}
        </button>
      </div>
    </div>
  );
}
