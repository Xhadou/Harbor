import { currentAuthor } from "@/lib/theme-auth";

const MARK_PREFIX = "harbor.avatar-synced.";

function hash(s: string): string {
  let h = 5381;
  for (let i = 0; i < s.length; i += 1) h = ((h << 5) + h + s.charCodeAt(i)) | 0;
  return (h >>> 0).toString(36);
}

// The account picture was uploaded to a Harbor social service that no longer runs. A profile's
// avatar stays on the profile (and in profile sync); nothing is uploaded.
export async function pushAvatarToEcosystem(_value: string | null): Promise<void> {}

export function markAvatarSynced(value: string | null): void {
  const author = currentAuthor();
  if (!author) return;
  try {
    localStorage.setItem(MARK_PREFIX + author.id, value ? hash(value) : "none");
  } catch {
    void 0;
  }
}
