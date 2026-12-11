import { useCallback, useEffect, useState } from "react";
import { safeFetch } from "@/lib/safe-fetch";
import { HARBOR_API_BASE } from "@/lib/config/endpoints";

export type AnnouncementSection = { heading?: string; items: string[] };

export type Announcement = {
  id: string;
  active?: boolean;
  global?: boolean;
  label?: string;
  title: string;
  hero?: string;
  logo?: string;
  cta?: string;
  intro?: string;
  body?: AnnouncementSection[];
};

export type AnnouncementScope = "anime" | "global";

const URL = `${HARBOR_API_BASE}/announcements.json`;
const SEEN_KEY = "harbor.announce.seen";

function isSeen(id: string): boolean {
  try {
    return localStorage.getItem(SEEN_KEY) === id;
  } catch {
    return false;
  }
}

function markSeen(id: string): void {
  try {
    localStorage.setItem(SEEN_KEY, id);
  } catch {
    /* ignore */
  }
}

let request: Promise<Announcement | null> | null = null;

// One request per launch, shared by every scope. Only an answer with an id, a title and
// `active: true` shows anything; an empty or inactive answer shows nothing.
function fetchAnnouncement(): Promise<Announcement | null> {
  request ??= (async () => {
    try {
      const res = await safeFetch(URL);
      if (!res.ok) return null;
      const j = (await res.json()) as Partial<Announcement> | null;
      return j && typeof j.id === "string" && j.id && j.title && j.active === true
        ? (j as Announcement)
        : null;
    } catch {
      return null;
    }
  })();
  return request;
}

export function useAnnouncement(scope: AnnouncementScope = "anime") {
  const [announcement, setAnnouncement] = useState<Announcement | null>(null);
  useEffect(() => {
    let cancelled = false;
    fetchAnnouncement().then((a) => {
      if (cancelled || !a || isSeen(a.id)) return;
      const aScope: AnnouncementScope = a.global ? "global" : "anime";
      if (aScope === scope) setAnnouncement(a);
    });
    return () => {
      cancelled = true;
    };
  }, [scope]);
  const seen = useCallback(() => {
    if (announcement) markSeen(announcement.id);
  }, [announcement]);
  const dismiss = useCallback(() => {
    if (announcement) markSeen(announcement.id);
    setAnnouncement(null);
  }, [announcement]);
  return { announcement, seen, dismiss };
}
