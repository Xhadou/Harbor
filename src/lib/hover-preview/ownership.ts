import type { CardHoverStyle } from "@/components/pick-card/card-hover";

/**
 * Whether the hover peek card is drawn, decided in one place.
 *
 * The setting is the user's request and it is off by default, so off means no card at all. The style
 * then says which card: the gallery's built-in entries are drawn by the panel, and every other entry
 * is drawn per card by pick-card, where no panel is involved.
 */

/** The hover styles the built-in panel implements. */
const BUILT_IN_PEEK_STYLES: ReadonlySet<CardHoverStyle> = new Set<CardHoverStyle>([
  "default",
  "marquee",
]);

export type HoverPeekOwner = "none" | "harbor";

export type HoverPeekClaim = {
  hoverPreviewEnabled: boolean;
  cardHoverStyle: CardHoverStyle;
};

export function hoverPeekOwner(claim: HoverPeekClaim): HoverPeekOwner {
  if (!claim.hoverPreviewEnabled) return "none";
  if (!BUILT_IN_PEEK_STYLES.has(claim.cardHoverStyle)) return "none";
  return "harbor";
}
