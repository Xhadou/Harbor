/**
 * One Stremio login runs every profile: a profile either uses the login of the profile it
 * is linked to (`shareStremioWith`) or holds one of its own. Everything that keeps
 * profiles apart on a shared login (library, Continue Watching, watched marks) is keyed
 * on that link, so a profile that ends up with its own copy of the same login silently
 * stops being separated. This puts such a profile back on the link.
 */
export type LoginProfile = { id: string; isPrimary?: boolean; shareStremioWith?: string | null };

export type SharedLoginRepair = {
  /** Profile id to the profile whose login it should use. */
  link: Record<string, string>;
  /** Profiles whose own stored login is a duplicate of the one they are now linked to. */
  dropSessions: string[];
};

export const SHARED_LOGIN_REPAIRED_KEY = "harbor.sharedlogin.repaired.v1";

/**
 * `accountOf` answers the Stremio account id a profile's own stored login belongs to.
 *
 * A profile signed in to the primary's account is always relinked. One with no login at
 * all is relinked only when `relinkUnsigned` is set, which the caller does once: an older
 * build unlinked sharing profiles as a side effect of signing in, and that cannot be told
 * apart from a profile the user deliberately set to its own account but has not signed in
 * yet. After the one pass, that choice is respected.
 */
export function planSharedLoginRepair(
  profiles: readonly LoginProfile[],
  accountOf: (profileId: string) => string | null,
  relinkUnsigned: boolean,
): SharedLoginRepair {
  const out: SharedLoginRepair = { link: {}, dropSessions: [] };
  const primary = profiles.find((p) => p.isPrimary);
  if (!primary) return out;
  const primaryAccount = accountOf(primary.id);
  for (const p of profiles) {
    if (p.id === primary.id) continue;
    const linked =
      !!p.shareStremioWith &&
      p.shareStremioWith !== p.id &&
      profiles.some((o) => o.id === p.shareStremioWith);
    const own = accountOf(p.id);
    if (linked) {
      // Linked, with a leftover login of the account it already reaches through the link.
      const source = accountOf(p.shareStremioWith!);
      if (own && source && own === source) out.dropSessions.push(p.id);
      continue;
    }
    if (own) {
      if (primaryAccount && own === primaryAccount) {
        out.link[p.id] = primary.id;
        out.dropSessions.push(p.id);
      }
      continue;
    }
    if (relinkUnsigned) out.link[p.id] = primary.id;
  }
  return out;
}

/** The account a stored `harbor.auth.<id>` value belongs to, without exposing its key. */
export function stremioAccountOf(raw: string | null): string | null {
  if (!raw) return null;
  try {
    const s = JSON.parse(raw) as { authKey?: unknown; user?: { _id?: unknown } | null };
    if (typeof s?.authKey !== "string" || !s.authKey) return null;
    const id = s.user?._id;
    return typeof id === "string" && id ? id : null;
  } catch {
    return null;
  }
}
