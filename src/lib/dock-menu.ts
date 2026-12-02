/**
 * What the Dock icon's Continue Watching items list, and how one is played.
 *
 * Home decides the order (its Continue Watching row) and publishes it here. Each
 * Continue Watching card on screen registers its own play command and the title it
 * shows, so a Dock choice resumes exactly as pressing Play on the card does. Labels
 * are kept after a card unmounts; play commands are not.
 */

export type DockRecent = { id: string; title: string; subtitle?: string };

type CardEntry = { title: string; subtitle?: string; play?: () => Promise<void> };

/** How many titles the Dock menu lists. */
export const DOCK_RECENT_LIMIT = 5;

let order: DockRecent[] = [];
const cards = new Map<string, CardEntry>();
const listeners = new Set<() => void>();
let snapshot: DockRecent[] = [];

function rebuild(): void {
  const next = order.map((entry) => {
    const card = cards.get(entry.id);
    return card ? { id: entry.id, title: card.title, subtitle: card.subtitle } : entry;
  });
  if (JSON.stringify(next) === JSON.stringify(snapshot)) return;
  snapshot = next;
  for (const listener of listeners) listener();
}

export function setDockRecent(list: DockRecent[]): void {
  order = list.slice(0, DOCK_RECENT_LIMIT);
  rebuild();
}

export function dockRecent(): DockRecent[] {
  return snapshot;
}

export function subscribeDockRecent(listener: () => void): () => void {
  listeners.add(listener);
  return () => listeners.delete(listener);
}

/** A mounted card's label and play command; returns the unregister. */
export function registerDockCard(
  id: string,
  title: string,
  subtitle: string | undefined,
  play: () => Promise<void>,
): () => void {
  const entry: CardEntry = { title, subtitle: subtitle || undefined, play };
  cards.set(id, entry);
  rebuild();
  return () => {
    // Another card for the same title (Library's row) may have registered since.
    if (cards.get(id) === entry) cards.set(id, { title, subtitle: entry.subtitle });
  };
}

/**
 * Plays a Dock choice through its card. When no card for it is mounted, `showHome`
 * brings Home up and the card is waited for. False when it never appears.
 */
export async function playFromDock(
  id: string,
  showHome: () => void,
  timeoutMs = 5000,
): Promise<boolean> {
  let play = cards.get(id)?.play;
  if (!play) {
    showHome();
    const until = Date.now() + timeoutMs;
    while (!play && Date.now() < until) {
      await new Promise((resolve) => setTimeout(resolve, 100));
      play = cards.get(id)?.play;
    }
  }
  if (!play) return false;
  await play();
  return true;
}
