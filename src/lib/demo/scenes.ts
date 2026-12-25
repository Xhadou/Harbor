import { DEMO_USER, SOURCES_ADDON, sourcesManifest } from "./answers";
import { DEMO_NOW } from "./titles";

/** What Harbor finds in its storage when it starts. */
export type Scene = "signed-in" | "first-start" | "signed-out" | "profiles";

const PEOPLE = [
  ["p1", "Mara Holt", "#0a84ff"],
  ["p2", "Theo", "#ff9f0a"],
  ["p3", "June", "#30d158"],
];

const profile = ([id, name, color]: string[], index: number) => ({
  id,
  name,
  avatar: null,
  color,
  isPrimary: index === 0,
  shareStremioWith: index === 0 ? null : "p1",
  passwordHash: null,
  hideContent: null,
  lockedTabs: null,
  kid: null,
  settingsLinked: true,
  createdAt: DEMO_NOW - 1e9,
});

export function seedsOf(scene: Scene): Record<string, unknown> {
  // Manual, or Play would open the player instead of the source picker.
  const settings = { uiLanguage: "en", language: "en", instantPlay: false };
  const people = scene === "profiles" ? PEOPLE : PEOPLE.slice(0, 1);
  return {
    "harbor.onboarding": {
      onboarded: scene !== "first-start",
      nudges: { "content-advisory": true, "tmdb-nudge": true },
    },
    "harbor.profiles.v1": { profiles: people.map(profile), activeId: "p1" },
    "harbor.ui-language": "en",
    "harbor.profile.lastSelectAt": scene === "profiles" ? 0 : DEMO_NOW,
    "harbor.settings": settings,
    "harbor.settings.shared": settings,
    ...(scene === "signed-out"
      ? {}
      : {
          "harbor.theme-session": {
            token: "demo",
            refresh: null,
            refreshedAt: DEMO_NOW,
            user: { id: "demo", username: "mara" },
          },
          "harbor.account.owner": "demo",
          "harbor.auth.p1": { authKey: "demo", user: DEMO_USER },
          "harbor.installed-addons.p1": [
            {
              id: sourcesManifest.id,
              transportUrl: SOURCES_ADDON,
              installedAt: DEMO_NOW,
              manifest: sourcesManifest,
            },
          ],
        }),
  };
}

export function seed(storage: Storage, scene: Scene): void {
  for (const [key, value] of Object.entries(seedsOf(scene))) {
    storage.setItem(key, typeof value === "string" ? value : JSON.stringify(value));
  }
}
