import type { ShellRow, ShellSection } from "./shell-types";

export type ShellGroup = { section: ShellSection; rows: ShellRow[] };

/** The rows under their headings, in the sections' order. A section with no rows is left out. */
export function shellGroups(
  items: readonly ShellRow[],
  sections: readonly ShellSection[],
): ShellGroup[] {
  const known = new Set(sections.map((section) => section.id));
  const strays = [...new Set(items.map((row) => row.section as string))].filter(
    (id) => !known.has(id),
  );
  return [...sections, ...strays.map((id) => ({ id, title: null }))]
    .map((section) => ({ section, rows: items.filter((row) => row.section === section.id) }))
    .filter((group) => group.rows.length > 0);
}

/** Whether two lists have no row in common: the app's pages and the pages of Settings. */
export function isAnotherList(
  before: readonly ShellGroup[],
  after: readonly ShellGroup[],
): boolean {
  const ids = new Set(before.flatMap((group) => group.rows.map((row) => row.id)));
  const next = after.flatMap((group) => group.rows);
  return ids.size > 0 && next.length > 0 && !next.some((row) => ids.has(row.id));
}
