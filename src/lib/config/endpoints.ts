function resolveBase(raw: string | undefined, fallback: string): string {
  const value = typeof raw === "string" && raw.trim() ? raw.trim() : fallback;
  return value.replace(/\/+$/, "");
}

/** Harbor's own service (service/): accounts, sync, and what the apps ask a server for. */
export const HARBOR_API_BASE = resolveBase(
  import.meta.env.VITE_HARBOR_API_BASE,
  "https://harbor-service.foreverwillin1.workers.dev",
);

export const HARBOR_MAL_BASE = resolveBase(import.meta.env.VITE_HARBOR_MAL_BASE, HARBOR_API_BASE);

export const HARBOR_TVDB_BASE = resolveBase(import.meta.env.VITE_HARBOR_TVDB_BASE, HARBOR_API_BASE);

export const HARBOR_BUGS_BASE = resolveBase(import.meta.env.VITE_HARBOR_BUGS_BASE, HARBOR_API_BASE);

export const HARBOR_SYNC_BASE = resolveBase(
  import.meta.env.VITE_HARBOR_SYNC_BASE,
  "https://sync.harborcommunity.site",
);

/** The sync documents live on the same service as the accounts. */
export const HARBOR_VAULT_SYNC_BASE = resolveBase(
  import.meta.env.VITE_HARBOR_VAULT_SYNC_BASE,
  HARBOR_API_BASE,
);

export const HARBOR_RELAY_BASE = resolveBase(
  import.meta.env.VITE_HARBOR_RELAY_BASE,
  HARBOR_API_BASE,
);

export const HARBOR_DISCORD_INVITE = resolveBase(
  import.meta.env.VITE_HARBOR_DISCORD_INVITE,
  "https://discord.gg/harbor",
);
