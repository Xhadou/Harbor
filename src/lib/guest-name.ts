const GUEST = /^Guest \d+$/;

/**
 * What a primary profile without a name of its own is called: a real name where one is known, else
 * the guest name it already has. A fresh number at every launch renamed it on every device.
 */
export function nameForUnnamed(current: string | null | undefined, fallback: string): string {
  const kept = (current ?? "").trim();
  return GUEST.test(kept) && GUEST.test(fallback) ? kept : fallback;
}
