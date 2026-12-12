import type { FeaturedList } from "@/lib/social/featured-lists";
import type { PresenceStatus } from "@/lib/social/presence";

export type BadgeTier = "bronze" | "silver" | "gold" | "prismatic";

export type ProfileCounts = {
  watched: number;
  moviesWatched?: number;
  episodesWatched?: number;
  friends: number;
  badges: number;
  hoursWatched: number;
  minutesWatched?: number;
};

export type ProfileWatching = {
  kind: "watching" | "party";
  title?: string;
  metaId?: string;
  metaType?: string;
  sub?: string;
  posterUrl?: string;
  partySize?: number;
  paused?: boolean;
  startedAt?: number;
  positionSec?: number;
  positionAt?: number;
  durationSec?: number;
};

export type FriendsVisibility = "everyone" | "friends" | "only_me";

export type ProfileSummary = {
  handle: string;
  alias: string;
  avatarUrl?: string;
  bannerUrl?: string;
  verified: boolean;
  featured: boolean;
  level: number;
  xp: number;
  xpToNext: number;
  slogan?: string;
  description?: string;
  location?: string;
  pronouns?: string;
  customUrl?: string;
  online: boolean;
  presence?: PresenceStatus;
  watching?: ProfileWatching;
  memberSince: string;
  counts: ProfileCounts;
  cardLayout?: { order?: string[]; hidden?: string[] };
  statLayout?: { hidden?: string[] };
  featuredLists?: FeaturedList[];
  audioUrl?: string;
  minecraftName?: string;
  minecraftBg?: string;
  shownBadges?: string[];
  hideVerified?: boolean;
  isOwner: boolean;
  friendStatus?: "none" | "friends" | "outgoing" | "incoming" | "blocked";
  friendEdgeId?: string;
  activityPublic?: boolean;
  shareActivity?: boolean;
  friendsPublic?: boolean;
  friendsVisibility?: FriendsVisibility;
  private?: boolean;
};

export type Friend = {
  handle: string;
  alias: string;
  avatarUrl?: string;
  slogan?: string;
  online: boolean;
  presence?: PresenceStatus;
  status?: string;
  mutual?: boolean;
};

export type Badge = {
  id: string;
  name: string;
  description: string;
  iconUrl?: string;
  tier: BadgeTier;
  rarityPct?: number;
  unlockedAt?: string;
};

export type ActivityKind = "watched" | "finished" | "rated" | "favorited" | "imported";

export type ActivityItem = {
  id: string;
  kind: ActivityKind;
  title: string;
  posterUrl?: string;
  subtitle?: string;
  rating?: number;
  at: string;
  metaId?: string;
};

export type ProfileSettingsInput = {
  alias: string;
  audioUrl: string;
  minecraftName: string;
  minecraftBg: string;
  description: string;
  location: string;
  pronouns: string;
  customUrl: string;
  slogan: string;
  shareActivity: boolean;
  friendsVisibility: FriendsVisibility;
  private: boolean;
};

export type LoadState = "loading" | "ready" | "error" | "empty";
