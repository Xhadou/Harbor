const ARM = "https://relations.yuna.moe/api/ids";

export type ArmSource = "anidb" | "anilist" | "myanimelist" | "kitsu";
export type ArmIds = Partial<Record<ArmSource, number | null>>;

/**
 * An anime entry's numbers on the other listings; null where ARM knows none. Posted because
 * its cache has served one show's answer to every GET, and an answer about another show is
 * refused: it would put progress on the wrong entry. Rejects where ARM gave no usable answer.
 */
export async function armIds(
  source: ArmSource,
  id: number,
  signal: AbortSignal,
): Promise<ArmIds | null> {
  const r = await fetch(ARM, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ [source]: id }),
    signal,
  });
  if (!r.ok) throw new Error(`ARM answered ${r.status}`);
  const ids = (await r.json()) as ArmIds | null;
  if (ids && ids[source] !== id) throw new Error("ARM answered for another entry");
  return ids;
}
