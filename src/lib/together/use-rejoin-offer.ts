import { useCallback, useEffect, useRef, useState } from "react";
import type { RoomSnapshot } from "./client-types";
import { clearSavedRoom, loadRecentRoom, saveRoom, type SavedRoom } from "./rejoin";

/** The saved room's timestamp is refreshed this often while in it (not on every heartbeat). */
export const SAVED_ROOM_REFRESH_MS = 60_000;

/**
 * Remembers the watch party on disk while in it, and after a crash or restart
 * offers to rejoin it once. Leaving on purpose or dismissing the offer forgets it.
 */
export function useRejoinOffer(params: {
  /** The profile in use, or null while none is chosen yet or it has no watch parties. */
  profileId: string | null;
  relayUrl: string;
  snapshot: RoomSnapshot;
  pendingInvite: unknown;
  join: (room: string) => void;
}): {
  rejoinOffer: SavedRoom | null;
  acceptRejoin: () => void;
  dismissRejoin: () => void;
} {
  const { profileId, relayUrl, snapshot, pendingInvite, join } = params;
  const syncRef = useRef(snapshot.syncState);
  syncRef.current = snapshot.syncState;
  const sync = snapshot.syncState;
  // Only the room and the title matter on disk; position changes every second.
  const mediaKey = sync?.mediaId
    ? `${sync.mediaId}|${sync.episode?.season ?? ""}|${sync.episode?.episode ?? ""}`
    : "";
  const inRoom = snapshot.state === "joined" && !!snapshot.room;
  useEffect(() => {
    if (!inRoom || !snapshot.room || !profileId) return;
    const room = snapshot.room;
    const save = () => saveRoom(profileId, relayUrl, room, syncRef.current);
    save();
    const id = window.setInterval(save, SAVED_ROOM_REFRESH_MS);
    return () => window.clearInterval(id);
  }, [profileId, relayUrl, inRoom, snapshot.room, mediaKey]);

  const [rejoinOffer, setRejoinOffer] = useState<SavedRoom | null>(null);
  const checkedRef = useRef(new Set<string>());
  useEffect(() => {
    setRejoinOffer((cur) => (cur && cur.profileId !== profileId ? null : cur));
    // A profile's relay can arrive a moment after the profile, so both count.
    const key = `${profileId}|${relayUrl}`;
    if (!profileId || !relayUrl || checkedRef.current.has(key)) return;
    checkedRef.current.add(key);
    if (pendingInvite || snapshot.state !== "disconnected") return;
    const saved = loadRecentRoom(profileId, relayUrl);
    if (saved) setRejoinOffer(saved);
  }, [profileId, relayUrl, pendingInvite, snapshot.state]);
  useEffect(() => {
    if (pendingInvite || snapshot.state === "joined") setRejoinOffer(null);
  }, [pendingInvite, snapshot.state]);

  const offerRef = useRef(rejoinOffer);
  offerRef.current = rejoinOffer;
  const acceptRejoin = useCallback(() => {
    const offer = offerRef.current;
    setRejoinOffer(null);
    if (offer) join(offer.room);
  }, [join]);
  const dismissRejoin = useCallback(() => {
    clearSavedRoom();
    setRejoinOffer(null);
  }, []);
  return { rejoinOffer, acceptRejoin, dismissRejoin };
}
