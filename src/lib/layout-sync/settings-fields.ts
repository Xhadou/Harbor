import { isWindowsDesktop } from "@/lib/platform";
import type { ProfileSectionKey } from "@/lib/profile-sync/types";
import type { Settings } from "@/lib/settings/types";
import { SECRET_SETTING_FIELDS } from "@/lib/settings/secret-fields";

/**
 * Settings that belong to one machine: its hardware, its paths, its window. A Harbor
 * sign-in on another device must not carry them, or a Mac's GPU settings land on a TV.
 */
export const DEVICE_SETTING_FIELDS = [
  "uiScale",
  "serveWebUi",
  "remoteControlEnabled",
  "controllerSupportEnabled",
  "controllerBackgroundInput",
  "controllerDeadzone",
  "controllerCursorSpeed",
  "controllerCursor",
  "controllerCursorImage",
  "controllerCursorSize",
  "controllerCursorEnabled",
  "controllerCursorHideMs",
  "controllerKeyboardSize",
  "controllerRepeatMs",
  "controllerInitialDelayMs",
  "keepFullscreenOnExit",
  "fullscreenRestorePosition",
  "fullscreenMode",
  "playerEngine",
  "playerExternalMpv",
  "playerExternalMpvPath",
  "playerExternalMpvArgs",
  "pipBehavior",
  "playerHdrToSdr",
  "playerMacEdr",
  "playerDisplayPanel",
  "playerMotionInterp",
  "playerAnime4k",
  "playerAnime4kAnimeOnly",
  "playerAnime4kIndicator",
  "playerAnime4kShaders",
  "playerAnime4kMode",
  "playerAnime4kTier",
  "playerAnime4kFolder",
  "playerAnime4kOverride",
  "playerShaders",
  "playerMpvEmbed",
  "mpvExtraOptions",
  "mpvQuality",
  "mpvHwdec",
  "mpvRenderer",
  "uiGraphicsBackend",
  "mpvForceYuv420p",
  "mpvBufferBoost",
  "mpvBufferSize",
  "mpvTweaks",
  "playerSvp",
  "svpVpyPath",
  "svpScope",
  "svpTargetFps",
  "audioDevice",
  "bandwidthMbps",
  "stremioServerTranscode",
  "directTorrentStream",
  "torrentsDisabled",
  "torrentFullDownload",
  "keepStreamDownloadsInBackground",
  "deferTorrentEngine",
  "p2pAutoConsent",
  "streamCacheRetentionHours",
  "streamCacheMaxGb",
  "deleteWatchedDownloads",
  "streamCacheDir",
  "playbackCacheDir",
  "remoteStreamServerUrl",
  "remoteStreamServerStrict",
  "castAlwaysTranscode",
  "downloadDir",
  "localSubtitleFolder",
  "downloadCreateFolders",
  "localPlaybackMode",
  "localMinFileSizeMb",
  "localAutoScan",
  "localScanMode",
  "preferredMediaServerId",
  "customFonts",
  "customAppIcon",
  "closeToTray",
  "trayAlwaysOnTop",
  "pauseMinimized",
  "pauseUnfocused",
  "dragAnywhere",
  "sidebarCollapsed",
  "tvNavigation",
  "playerTvNavigation",
  "bigPictureAutoStart",
  "bigPictureOverscan",
  "betaUpdates",
  // Local profile ids: minted per device, meaningless on another one.
  "defaultProfileId",
  "nuvioDefaultProfileId",
  "nuvioSecondaryPrivileges",
] as const;

/**
 * Settings that run code, reach out with credentials or carry addresses with passwords in
 * them. They travel sealed with the account password (profile-sync vault) so the server
 * can neither read nor change them; in clear, whoever controls it could run script on
 * every device signed in to the account.
 */
export const SEALED_SETTING_FIELDS = [
  ...SECRET_SETTING_FIELDS.filter(
    // Rotating OAuth tokens: two devices holding one copy sign each other out.
    (f) => f !== "traktAccessToken" && f !== "traktRefreshToken",
  ),
  "customJs",
  "customHtml",
  "webhooks",
  "webhookRules",
  "iptvPlaylists",
  "togetherRelayUrl",
  "togetherCfAccountId",
] as const;

/**
 * The primary's word on what the household's other profiles may do: it travels with the
 * primary's settings and with no other profile's, whose copy of it decides nothing.
 */
export const PRIMARY_SETTING_FIELDS: readonly string[] = ["secondaryPrivileges"];

/**
 * Which Settings field each synced section carries. Only fields that live INSIDE the
 * settings blob are here. The install-global stores (pinned catalogs, page collection
 * rows, detail layout, per-page row configs) have no profile scope
 * at all on disk yet, so adapting them would sync one device's layout onto every
 * profile of every other device. They stay unregistered until they are scoped, and an
 * unregistered section is never transmitted and never applied.
 */
export const SETTINGS_SECTIONS = {
  home: "homeRows",
  anime: "animeRows",
  nav: "navCustomization",
  services: "streaming",
} as const satisfies Partial<Record<ProfileSectionKey, keyof Settings>>;

/** Every section made of settings: those above, and the one with all the plain ones. */
export const SETTINGS_SECTION_KEYS: readonly ProfileSectionKey[] = [
  ...(Object.keys(SETTINGS_SECTIONS) as (keyof typeof SETTINGS_SECTIONS)[]),
  "settings",
];

const NOT_PLAIN = new Set<string>([
  ...DEVICE_SETTING_FIELDS,
  ...SECRET_SETTING_FIELDS,
  ...SEALED_SETTING_FIELDS,
  ...Object.values(SETTINGS_SECTIONS),
  // Belong to the Trakt sign-in, which stays per device.
  "traktExpiresAt",
  "traktUsername",
]);

/**
 * Folders. The Mac app sends and takes these, which does for two Macs; between a Mac and a PC
 * the folder never exists on the other side, so a PC keeps its own and sends none.
 */
const FOLDERS = new Set(["playerDiskCacheDir", "playerSmartDirs"]);

const SEALED = new Set<string>(SEALED_SETTING_FIELDS);

/** Whether a settings field travels sealed in the account vault. */
export function isSealedSetting(field: string): boolean {
  return SEALED.has(field);
}

/** Whether a settings field travels in the readable `settings` section. */
export function isPlainSyncedSetting(field: string): boolean {
  return !NOT_PLAIN.has(field) && !(FOLDERS.has(field) && isWindowsDesktop());
}

/**
 * Keeps only fields this build knows, of the type it expects. A newer device may send
 * fields this one has never heard of, and a damaged doc must not put a string where the
 * app expects an array.
 */
export function pickKnownSettings(
  value: unknown,
  defaults: Record<string, unknown>,
  allow: (field: string) => boolean,
): Record<string, unknown> {
  if (!value || typeof value !== "object" || Array.isArray(value)) return {};
  const out: Record<string, unknown> = {};
  for (const [field, v] of Object.entries(value as Record<string, unknown>)) {
    if (!Object.hasOwn(defaults, field) || !allow(field)) continue;
    const d = defaults[field];
    if (d === null || v === null) {
      out[field] = v;
      continue;
    }
    if (Array.isArray(d) !== Array.isArray(v)) continue;
    if (typeof d !== typeof v) continue;
    out[field] = v;
  }
  return out;
}
