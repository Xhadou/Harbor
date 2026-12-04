import { cleanInline } from "./github-release-format.ts";

// A release page also says how to install by hand, which someone updating inside the app
// does not need.
const INSTALL_LINE = /^(download|requirements|first launch|sha-?256)\b/i;

export function updateNotes(body: string | null | undefined): string[] {
  const lines = (body ?? "").split(/\r?\n/).map((line) => line.trim());
  const listed = lines.flatMap((line) => {
    const text = cleanInline(/^[*+-]\s+(.+)$/.exec(line)?.[1] ?? "");
    return text ? [text] : [];
  });
  if (listed.length) return listed;
  return lines
    .filter((line) => !/^(#|-{3,}$)/.test(line))
    .map(cleanInline)
    .filter((text) => text && !INSTALL_LINE.test(text));
}
