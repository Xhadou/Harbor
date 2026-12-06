import { authenticatedFetch } from "@/lib/account/authenticated-fetch";
import { HARBOR_VAULT_SYNC_BASE } from "@/lib/config/endpoints";
import { captureSessionScope } from "@/lib/theme-auth";
import { parseDocKey } from "./sections";
import type { SectionKey } from "./types";

/**
 * Sections upstream's sync server does not know. It answers a write to one of them with
 * "nothing here at revision 0" and stores nothing, so they live on this fork's own small
 * service instead (vault-sync/, a Cloudflare Worker with the same protocol). It takes the
 * same Harbor sign-in, which it checks against Harbor, and holds only what the vault
 * sealed plus the link and device lists.
 */
export const OWN_BACKEND_SECTIONS: ReadonlySet<SectionKey> = new Set<SectionKey>([
  "library",
  "vault",
  "sealed.library",
  "sealed.watching",
  "sealed.watched",
  "vaultkeys",
  "vaultlink",
  "devices",
  "sealed.watchedby",
]);

export function isOwnBackendKey(key: string): boolean {
  const parsed = parseDocKey(key);
  return !!parsed && OWN_BACKEND_SECTIONS.has(parsed.section);
}

async function unwrap<T>(r: Response, isCurrent: () => boolean): Promise<T> {
  const d = (await r.json().catch(() => ({}))) as Record<string, unknown>;
  if (!isCurrent()) throw new Error("Account changed");
  if (!r.ok) {
    const err = new Error(
      typeof d.error === "string" ? d.error : `Request failed (${r.status}).`,
    ) as Error & { status?: number; body?: unknown };
    err.status = r.status;
    err.body = d;
    throw err;
  }
  return d as T;
}

export async function ownGet<T>(path: string, signal?: AbortSignal): Promise<T> {
  const isCurrent = captureSessionScope();
  const r = await authenticatedFetch(`${HARBOR_VAULT_SYNC_BASE}${path}`, { signal }, fetch);
  return unwrap<T>(r, isCurrent);
}

export async function ownPost<T>(path: string, body?: Record<string, unknown>): Promise<T> {
  const isCurrent = captureSessionScope();
  const r = await authenticatedFetch(
    `${HARBOR_VAULT_SYNC_BASE}${path}`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(body ?? {}),
    },
    fetch,
  );
  return unwrap<T>(r, isCurrent);
}
