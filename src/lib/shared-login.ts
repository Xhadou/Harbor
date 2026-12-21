/**
 * One Stremio login runs every profile: a profile either uses the login of the profile it
 * is linked to (`shareStremioWith`) or holds one of its own. Everything that keeps
 * profiles apart on a shared login (library, Continue Watching, watched marks) is keyed
 * on that link, so a profile that ends up with its own copy of the same login silently
 * stops being separated. This puts such a profile back on the link.
 */
export type LoginProfile = { id: string; isPrimary?: boolean; shareStremioWith?: string | null };

/**
 * The profile that holds the Stremio login `id` uses: itself, or the one its link leads to.
 * What the login's cloud holds with no record of its own (library, progress, watched marks)
 * is that profile's, whoever is primary, so handing on the primary role moves nobody's
 * library. Links that lead in a circle are settled on the primary.
 */
export function loginHolder(profiles: readonly LoginProfile[], id: string): string {
  const seen: string[] = [];
  let at = id;
  for (;;) {
    if (seen.includes(at)) {
      const circle = seen.slice(seen.indexOf(at));
      return (
        circle.find((x) => profiles.some((p) => p.id === x && p.isPrimary)) ?? circle.sort()[0]
      );
    }
    seen.push(at);
    const next = profiles.find((p) => p.id === at)?.shareStremioWith;
    if (!next || next === at || !profiles.some((p) => p.id === next)) return at;
    at = next;
  }
}

/** The profile holding the primary's login, which is what "use the primary's" links to. */
export function primaryLoginHolder(profiles: readonly LoginProfile[]): string | null {
  const primary = profiles.find((p) => p.isPrimary);
  return primary ? loginHolder(profiles, primary.id) : null;
}

/** Who takes over the login `id` holds when that profile goes; null when nobody else uses it. */
export function loginHeir(
  profiles: ReadonlyArray<LoginProfile & { kid?: unknown }>,
  id: string,
): string | null {
  const users = profiles.filter((p) => p.id !== id && loginHolder(profiles, p.id) === id);
  return (users.find((p) => p.isPrimary) ?? users.find((p) => !p.kid) ?? users[0])?.id ?? null;
}

export type SharedLoginRepair = {
  /** Profile id to the profile whose login it should use; null for the one that holds it. */
  link: Record<string, string | null>;
  /** Profiles whose own stored login is a duplicate of the one they are now linked to. */
  dropSessions: string[];
};

export const SHARED_LOGIN_REPAIRED_KEY = "harbor.sharedlogin.repaired.v1";

/**
 * `accountOf` answers the Stremio account id a profile's own stored login belongs to.
 *
 * Every link leads straight to the profile holding the login: one through another linked
 * profile, as another device may write after the primary changed, is shortened. A profile
 * signed in to the primary's account is always relinked. One with no login at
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
  const shared = loginHolder(profiles, primary.id);
  const primaryAccount = accountOf(shared);
  for (const p of profiles) {
    const holder = loginHolder(profiles, p.id);
    const own = accountOf(p.id);
    if (holder !== p.id) {
      if (p.shareStremioWith !== holder) out.link[p.id] = holder;
      // Linked, with a leftover login of the account it already reaches through the link.
      const source = accountOf(holder);
      if (own && source && own === source) out.dropSessions.push(p.id);
      continue;
    }
    if (p.id === shared) {
      if (profiles.some((o) => o.id !== p.id && o.id === p.shareStremioWith)) out.link[p.id] = null;
      continue;
    }
    if (own) {
      if (primaryAccount && own === primaryAccount) {
        out.link[p.id] = shared;
        out.dropSessions.push(p.id);
      }
      continue;
    }
    if (relinkUnsigned) out.link[p.id] = shared;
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
