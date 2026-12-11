export type SimklSession = {
  /** The Simkl app that issued these tokens; another app's don't work with ours. */
  app: string;
  accessToken: string;
  refreshToken: string;
  /** When the access token stops working, in ms. */
  expiresAt: number;
  username: string | null;
};

export type SimklPin = {
  userCode: string;
  /** What this device asks with while the code is being typed in. Never shown. */
  deviceCode: string;
  verificationUrl: string;
  deepLinkUrl: string;
  expiresIn: number;
  pollIntervalSec: number;
};

export type SimklIds = {
  simkl?: number;
  imdb?: string;
  tmdb?: number | string;
  tvdb?: number;
  mal?: number;
  anidb?: number;
  kitsu?: number;
};

export type SimklTarget =
  | { kind: "movie"; ids: SimklIds }
  | { kind: "episode"; show: { ids: SimklIds }; season: number; number: number }
  | { kind: "show"; ids: SimklIds }
  | { kind: "anime"; ids: SimklIds }
  | { kind: "anime-episode"; anime: { ids: SimklIds }; season: number; number: number };

export type SimklItem = {
  type: "movie" | "show";
  title: string;
  year: number | null;
  ids: SimklIds;
  watchedAt?: string;
};

export type SimklUser = {
  name: string;
  avatar?: string | null;
  type?: string;
};
