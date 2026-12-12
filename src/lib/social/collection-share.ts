import {
  MAX_COLLECTION_ITEMS,
  saveCommunityCollectionWithResult,
  type Collection,
  type CollectionItem,
} from "@/lib/collections";
import { captureMembershipProfile, type MembershipResult } from "@/lib/membership-operations";
import { socialGet, socialPost } from "./client";

/** What a friend sent: a copy of their collection, held by the account service for 30 days. */
export type SharedCollection = {
  id: string;
  from: { handle: string; alias: string };
  collection: {
    id: string;
    name: string;
    description?: string;
    numbered?: boolean;
    items: CollectionItem[];
  };
  sentAt: string;
};

export type ShareFailure = "not-friends" | "too-many" | "blocked" | "unavailable";

export function shareFailure(error: unknown): ShareFailure {
  const e = error as { status?: number; body?: { error?: string } } | null;
  if (e?.body?.error === "not_friends") return "not-friends";
  if (e?.status === 429) return "too-many";
  if (e?.body?.error === "blocked_text") return "blocked";
  return "unavailable";
}

export function sendCollection(handle: string, collection: Collection): Promise<{ id: string }> {
  return socialPost("/social/collections/send", {
    handle: handle.trim().toLowerCase(),
    collection: {
      id: collection.id,
      name: collection.name,
      description: collection.description,
      numbered: collection.numbered === true,
      items: collection.items.slice(0, MAX_COLLECTION_ITEMS).map((it) => ({
        id: it.id,
        type: it.type,
        name: it.name,
        altTitle: it.altTitle,
        poster: it.poster,
      })),
    },
  });
}

export function fetchShare(id: string, signal?: AbortSignal): Promise<SharedCollection> {
  return socialGet(`/social/collections/share/${encodeURIComponent(id)}`, signal);
}

export function discardShare(id: string): Promise<{ ok: boolean }> {
  return socialPost(`/social/collections/share/${encodeURIComponent(id)}/discard`, {});
}

/** Puts a copy in the receiver's own collections. Saving the same one twice finds the first. */
export function saveShare(share: SharedCollection): "saved" | "already" | "failed" {
  const profile = captureMembershipProfile();
  if (!profile) return "failed";
  const { result } = saveCommunityCollectionWithResult(
    {
      handle: share.from.handle,
      id: share.collection.id,
      name: share.collection.name,
      description: share.collection.description,
      numbered: share.collection.numbered,
      items: share.collection.items,
    },
    profile,
  );
  return saveOutcome(result);
}

function saveOutcome(result: MembershipResult): "saved" | "already" | "failed" {
  if (result.status === "added") return "saved";
  if (result.status === "already-present") return "already";
  return "failed";
}
