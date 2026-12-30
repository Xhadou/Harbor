import type { SectionId } from "./shared";

/** What a child's profile has no page for, and no way to: not in the lists, not by search, not by
 * a link from elsewhere. */
const NOT_FOR_KIDS: readonly string[] = ["storage", "usage"] satisfies SectionId[];

export function openToKid(section: string): boolean {
  return !NOT_FOR_KIDS.includes(section);
}
