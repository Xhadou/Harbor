// Run against `npx wrangler dev --port 8787 --var HARBOR_API:http://127.0.0.1:8799/themes/api`
// with test/fake-harbor.mjs running (see README.md).
const B = "http://127.0.0.1:8787";
for (let i = 0; i < 60; i++) {
  try {
    await fetch(B + "/x");
    break;
  } catch {
    await new Promise((r) => setTimeout(r, 500));
  }
}
const call = async (tok, path, body) => {
  const r = await fetch(B + path, {
    method: body ? "POST" : "GET",
    headers: { Authorization: `Bearer ${tok}`, "Content-Type": "application/json" },
    body: body && JSON.stringify(body),
  });
  return [r.status, await r.json().catch(() => null)];
};
const ok = (name, cond, got) =>
  console.log(cond ? "PASS" : "FAIL", name, cond ? "" : JSON.stringify(got));
let [s, d] = await call("tokA", "/sync/v1/state");
ok("empty state", s === 200 && d.docs.length === 0, d);
[s, d] = await call("tokA", "/sync/v1/push", {
  writes: [
    { key: "account:vaultkeys", baseRev: 0, value: { kid: "k1" } },
    { key: "s_1:vault", baseRev: 0, value: { v: 2 } },
  ],
});
ok("create two", s === 200 && d.results.every((r) => r.ok && r.rev === 1), d);
[s, d] = await call("tokA", "/sync/v1/push", {
  writes: [{ key: "account:vaultkeys", baseRev: 0, value: { kid: "k2" } }],
});
ok(
  "stale write conflicts with current",
  d.results[0].ok === false &&
    d.results[0].current.rev === 1 &&
    d.results[0].current.value.kid === "k1",
  d,
);
[s, d] = await call("tokA", "/sync/v1/push", {
  writes: [{ key: "account:vaultkeys", baseRev: 1, value: { kid: "k2" } }],
});
ok("update at current rev", d.results[0].ok && d.results[0].rev === 2, d);
[s, d] = await call("tokB", "/sync/v1/state");
ok("other account sees nothing", s === 200 && d.docs.length === 0, d);
[s, d] = await call("tokA", "/sync/v1/state");
ok(
  "state has both",
  d.docs.length === 2 && d.docs.find((x) => x.key === "account:vaultkeys").value.kid === "k2",
  d,
);
[s, d] = await call("tokA", "/sync/v1/push", {
  writes: [{ key: "account:profiles", baseRev: 0, value: {} }],
});
ok("upstream section refused", s === 422 && d.key === "account:profiles", d);
[s, d] = await call("tokA", "/sync/v1/push", {
  writes: [{ key: "account:vault", baseRev: 0, value: {} }],
});
ok("profile section under account refused", s === 422, d);
[s, d] = await call("tokA", "/sync/v1/push", {
  writes: [{ key: "s_1:vault", baseRev: 1, clear: true }],
});
ok("clear", d.results[0].ok && d.results[0].rev === 0, d);
[s, d] = await call("tokA", "/sync/v1/state");
ok("cleared doc gone", d.docs.length === 1, d);
[s, d] = await call("tokA", "/sync/v1/push", {
  writes: [{ key: "s_1:vault", baseRev: 0, value: { big: "x".repeat(100 * 1024) } }],
});
ok("oversized doc refused", s === 413, s);
[s, d] = await call("nope", "/sync/v1/state");
ok("bad token is 401", s === 401, d);
const pre = await fetch(B + "/sync/v1/push", {
  method: "OPTIONS",
  headers: {
    Origin: "tauri://localhost",
    "Access-Control-Request-Method": "POST",
    "Access-Control-Request-Headers": "authorization,content-type",
  },
});
ok(
  "CORS preflight",
  pre.status === 204 && pre.headers.get("access-control-allow-headers").includes("Authorization"),
  pre.status,
);
