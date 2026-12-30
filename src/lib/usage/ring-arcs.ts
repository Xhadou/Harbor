/** A ring's parts in hundredths of the way round, with a gap after each. */
export type Arc = { start: number; length: number };

const GAP = 1;
/** Too small to see otherwise. */
const LEAST = 0.8;

export function ringArcs(amounts: readonly number[]): Arc[] {
  const shown = amounts.map((amount) => Math.max(0, amount));
  const total = shown.reduce((sum, amount) => sum + amount, 0);
  const parts = shown.filter((amount) => amount > 0).length;
  if (parts === 0) return shown.map(() => ({ start: 0, length: 0 }));
  if (parts === 1) return shown.map((amount) => ({ start: 0, length: amount > 0 ? 100 : 0 }));
  const room = 100 - parts * GAP;
  const small = shown.map((amount) => amount > 0 && (amount / total) * room < LEAST);
  const taken = small.filter(Boolean).length * LEAST;
  const rest = shown.reduce((sum, amount, i) => sum + (small[i] ? 0 : amount), 0);
  let at = 0;
  return shown.map((amount, i) => {
    const length = amount === 0 ? 0 : small[i] ? LEAST : (amount / rest) * (room - taken);
    const arc = { start: at, length };
    if (amount > 0) at += length + GAP;
    return arc;
  });
}
