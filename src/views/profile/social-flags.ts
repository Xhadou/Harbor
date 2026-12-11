import {
  CARD_ORDER_DEFAULT,
  STAT_ORDER,
  type CardKey,
  type StatKey,
} from "@/lib/profile-card-layout";

/**
 * The account service stores the profile hero, Watch now, About, recent activity, friends, the
 * privacy switches and the card layout. Everything else on a profile page (comments, groups,
 * badges, ratings, lists, favourites, showcase, socials, audio, Minecraft, Simkl, Letterboxd,
 * canvas and page customization, banner upload, custom url, share links) has no storage there,
 * so it stays hidden. The components are kept; turn this on when the service stores them.
 */
export const PROFILE_UNSUPPORTED_PARTS: boolean = false;

const SERVED_CARDS: CardKey[] = ["about", "activity"];
const SERVED_STATS: StatKey[] = ["watchTime", "episodes", "movies", "read", "friends"];

/** The cards in the profile's card list that the account service stores. */
export function profileCards(): CardKey[] {
  return PROFILE_UNSUPPORTED_PARTS ? CARD_ORDER_DEFAULT : SERVED_CARDS;
}

/** The hero stats the account service counts. */
export function profileStats(): StatKey[] {
  return PROFILE_UNSUPPORTED_PARTS ? STAT_ORDER : SERVED_STATS;
}
