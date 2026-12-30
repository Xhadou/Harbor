// How long the deployed service takes to answer, per route: count, p50, p95, p99 and error rates,
// read from the request lines src/log.ts writes to Workers Logs. It only reads.
//
//     CLOUDFLARE_ACCOUNT_ID=<id> CLOUDFLARE_API_TOKEN=<token> node scripts/latency.mjs [hours]
//
// The token needs one permission, Workers Observability Read. `hours` is 24 unless given, and at
// most 168: logs are kept seven days.
const account = process.env.CLOUDFLARE_ACCOUNT_ID;
const token = process.env.CLOUDFLARE_API_TOKEN;
const hours = Number(process.argv[2] ?? 24);
if (!account || !token) {
  console.error("Set CLOUDFLARE_ACCOUNT_ID and CLOUDFLARE_API_TOKEN (Workers Observability Read).");
  process.exit(1);
}
if (!(hours > 0 && hours <= 168)) {
  console.error("Hours must be more than 0 and at most 168.");
  process.exit(1);
}

const to = Date.now();
const timeframe = { from: Math.round(to - hours * 3600 * 1000), to };

/** One aggregate per group: `[{ route, method, ..., <alias>: value }]`. */
async function query(calculations, groups) {
  const res = await fetch(
    `https://api.cloudflare.com/client/v4/accounts/${encodeURIComponent(account)}/workers/observability/telemetry/query`,
    {
      method: "POST",
      headers: { Authorization: `Bearer ${token}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        queryId: "harbor-latency",
        view: "calculations",
        dry: true,
        ignoreSeries: true,
        timeframe,
        parameters: {
          filterCombination: "and",
          filters: [
            { key: "$metadata.service", operation: "eq", type: "string", value: "harbor-service" },
            { key: "event", operation: "eq", type: "string", value: "request" },
          ],
          calculations,
          groupBys: groups.map(([value, type]) => ({ value, type })),
          limit: 2000,
        },
      }),
    },
  );
  const body = await res.json().catch(() => null);
  if (!res.ok || !body?.success) {
    const why = body?.errors?.map((e) => e.message).join("; ") || "no reason given";
    throw new Error(`Cloudflare answered ${res.status}: ${why}`);
  }
  const rows = new Map();
  for (const calculation of body.result?.calculations ?? [])
    for (const { groups: of = [], value } of calculation.aggregates ?? []) {
      const names = Object.fromEntries(of.map((g) => [g.key, g.value]));
      const id = groups.map(([name]) => names[name]).join(" ");
      rows.set(id, { ...rows.get(id), ...names, [calculation.alias]: value });
    }
  return [...rows.values()];
}

const ms = (operator, alias) => ({ operator, key: "ms", keyType: "number", alias });
const route = [
  ["route", "string"],
  ["method", "string"],
];
try {
  const times = await query(
    [{ operator: "count", alias: "n" }, ms("median", "p50"), ms("p95", "p95"), ms("p99", "p99")],
    route,
  );
  const statuses = await query(
    [{ operator: "count", alias: "n" }],
    [...route, ["status", "number"]],
  );
  const share = (r, from, below) => {
    const hit = statuses.filter(
      (s) =>
        s.route === r.route &&
        s.method === r.method &&
        Number(s.status) >= from &&
        Number(s.status) < below,
    );
    return `${((100 * hit.reduce((sum, s) => sum + s.n, 0)) / r.n).toFixed(1)}%`;
  };
  if (times.length === 0) console.log(`No request lines in the last ${hours} h.`);
  else
    console.table(
      times
        .sort((a, b) => b.p95 - a.p95)
        .map((r) => ({
          route: `${r.method} ${r.route}`,
          count: r.n,
          "p50 ms": Math.round(r.p50),
          "p95 ms": Math.round(r.p95),
          "p99 ms": Math.round(r.p99),
          "5xx": share(r, 500, 600),
          "4xx": share(r, 400, 500),
        })),
    );
} catch (e) {
  console.error(e.message);
  process.exit(1);
}
