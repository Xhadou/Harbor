import { activeProfileId } from "@/lib/active-profile-id";
import { writeSettingsFor } from "@/lib/layout-sync/store";
import { loadEffective, sourceKeyFor, storeBlobFor } from "@/lib/settings/profile-store";
import type { Settings } from "@/lib/settings/types";
import {
  credentialItems,
  handOverSignin,
  primaryProfileId,
  recordSource,
  SIGNIN_KEYS,
  sourceOf,
} from "./account-signins";
import { isKeyField, primaryKeys, readOwnKeys, writeOwnKey } from "./profile-keys";
import { readLocalRoster } from "./roster-store";

/**
 * What `next` needs before it becomes the primary, so the connections each profile uses stay
 * the ones it had. The sign-ins and keys `next` took from the primary become its own, and the
 * old primary takes them from `next` in turn: a connection is moved, never copied, because a
 * Trakt token renewed by one copy ends the other. What `next` had of its own it keeps, and so
 * does the old primary. A key `next` has not filled in stays the household's.
 *
 * Call before the roster changes: "the primary's" still means the old one here.
 */
export function handOverPrimary(next: string): void {
  const old = primaryProfileId();
  if (!old || old === next) return;
  const keys = primaryKeys() as Record<string, string | undefined>;
  const own = readOwnKeys(next) as Record<string, string | undefined>;
  const patch: Record<string, unknown> = {};
  for (const item of credentialItems()) {
    const borrowed = sourceOf(next, item) === "primary";
    if (isKeyField(item)) {
      const theirs = keys[item] ?? "";
      const mine = borrowed ? "" : (own[item] ?? "");
      const keeps = mine !== "" && mine !== theirs;
      patch[item] = mine || theirs;
      if (keeps) writeOwnKey(old, item, theirs);
      recordSource(old, item, keeps ? "own" : "primary");
    } else if (SIGNIN_KEYS.includes(item)) {
      if (borrowed) handOverSignin(item, old, next);
      recordSource(old, item, borrowed ? "primary" : "own");
    }
  }
  // Its keys live in its settings from now on (profile-keys.ts).
  for (const field of Object.keys(own)) if (isKeyField(field)) writeOwnKey(next, field, "");
  const active = activeProfileId();
  if (storeOf(next) !== storeOf(old)) {
    patch.secondaryPrivileges = settingsOf(old).secondaryPrivileges;
  } else {
    for (const field of Object.keys(patch)) {
      if (patch[field] === (keys[field] ?? "")) delete patch[field];
    }
  }
  if (Object.keys(patch).length === 0) return;
  // The active profile holds its settings live: a store it shares is changed there.
  if (storeOf(next) === storeOf(active) && writeSettingsFor(active, patch as Partial<Settings>))
    return;
  storeBlobFor({ ...settingsOf(next), ...patch } as Settings, next, linked(next));
}

function linked(profileId: string): boolean {
  return readLocalRoster().find((p) => p.id === profileId)?.settingsLinked !== false;
}

function storeOf(profileId: string): string {
  return sourceKeyFor(profileId, linked(profileId));
}

function settingsOf(profileId: string): Settings {
  return loadEffective(profileId, linked(profileId));
}
