// What the People page shows, worked out from TMDB's own lists. No network here, so it can be tested.
export const DEPARTMENTS = ["Acting", "Directing", "Production", "Writing"];
export const TOP = 100;
export const SOURCES = ["trending", "tmdb", "consensus"];

export function knownFor(list) {
  if (!Array.isArray(list)) return [];
  return list
    .filter((k) => k && (k.media_type === "movie" || k.media_type === "tv"))
    .map((k) => ({
      id: k.id,
      title: k.title || k.name || "",
      mediaType: k.media_type,
      posterPath: k.poster_path ?? null,
      releaseInfo: (k.release_date || k.first_air_date || "").slice(0, 4) || null,
    }))
    .filter((k) => k.title)
    .slice(0, 6);
}

/** Someone with no well-known work, or any adult entry, is left out. */
export function acceptable(p) {
  if (!p || p.adult || !DEPARTMENTS.includes(p.known_for_department)) return false;
  const works = Array.isArray(p.known_for) ? p.known_for : [];
  if (works.some((k) => k.adult)) return false;
  return works.some((k) => (k.vote_count ?? 0) >= 200);
}

/** The first TOP acceptable people of each department, in the order TMDB gave them. */
export function byDepartment(people) {
  const out = Object.fromEntries(DEPARTMENTS.map((d) => [d, []]));
  const seen = new Set();
  for (const p of people) {
    if (!acceptable(p) || seen.has(p.id)) continue;
    const bucket = out[p.known_for_department];
    if (bucket.length >= TOP) continue;
    seen.add(p.id);
    bucket.push({
      id: p.id,
      rank: bucket.length + 1,
      name: String(p.name ?? "").slice(0, 120),
      profilePath: typeof p.profile_path === "string" ? p.profile_path : null,
      department: p.known_for_department,
      knownFor: knownFor(p.known_for),
    });
  }
  return out;
}

/** Each person's place in the lists is averaged as a share of the list: first is 1, last near 0. */
export function consensus(lists, department) {
  const scores = new Map();
  for (const [source, list] of lists) {
    list.forEach((p, i) => {
      const share = 1 - i / Math.max(list.length, 1);
      const row = scores.get(p.id) ?? { person: p, total: 0, sources: [] };
      row.total += share;
      row.sources.push(source);
      scores.set(p.id, row);
    });
  }
  return [...scores.values()]
    .sort((a, b) => b.total - a.total || a.person.name.localeCompare(b.person.name))
    .slice(0, TOP)
    .map((row, i) => ({
      id: row.person.id,
      rank: i + 1,
      name: row.person.name,
      profilePath: row.person.profilePath,
      department,
      knownFor: row.person.knownFor,
      blendSources: row.sources,
    }));
}

/** Movement against last week's list: up is positive, null is new, and none without a last list. */
export function withMovement(list, previous) {
  if (!Array.isArray(previous) || previous.length === 0) return list;
  const before = new Map(previous.map((p) => [p.id, p.rank]));
  return list.map((p) => {
    const was = before.get(p.id);
    return was === undefined
      ? { ...p, previousRank: null, delta: null }
      : { ...p, previousRank: was, delta: was - p.rank };
  });
}

/** Everything to publish: `<source>-<department>-all` lists and the manifest. */
export function build({ popular, trending, previous = {}, now = Date.now() }) {
  const tmdb = byDepartment(popular);
  const hot = byDepartment(trending);
  const lists = {};
  for (const dept of DEPARTMENTS) {
    const key = dept.toLowerCase();
    const parts = [
      ["trending", hot[dept]],
      ["tmdb", tmdb[dept]],
    ];
    const blended = consensus(
      parts.filter(([, l]) => l.length > 0),
      dept,
    );
    const made = { trending: hot[dept], tmdb: tmdb[dept], consensus: blended };
    for (const source of SOURCES) {
      if (made[source].length === 0) continue;
      lists[`${source}-${key}-all`] = withMovement(made[source], previous[`${source}-${key}-all`]);
    }
  }
  const manifest = {
    computedAt: now,
    sources: SOURCES.filter((s) => DEPARTMENTS.some((d) => lists[`${s}-${d.toLowerCase()}-all`])),
    departments: DEPARTMENTS,
    countries: [],
  };
  return { lists, manifest };
}
