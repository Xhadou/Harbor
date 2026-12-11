// Run against `npx wrangler dev --port 8788 --var TOKEN_KEY:local-test-key` after
// `npx wrangler d1 execute harbor-service --local --file schema.sql` (see README.md).
const B = process.env.BASE ?? "http://127.0.0.1:8788";
let failed = 0;
const ok = (name, cond, got) => {
  if (!cond) failed += 1;
  console.log(cond ? "PASS" : "FAIL", name, cond ? "" : JSON.stringify(got));
};
const call = async (path, body, token, method) => {
  const r = await fetch(B + path, {
    method: method ?? (body ? "POST" : "GET"),
    headers: { "Content-Type": "application/json", ...(token ? { Authorization: `Bearer ${token}` } : {}) },
    body: body && JSON.stringify(body),
  });
  return [r.status, await r.json().catch(() => null)];
};
const name = `tester${Date.now() % 1e6}`;
let [s, d] = await call("/themes/api/identity/api/register", { username: "ab", password: "longenough1" });
ok("short name refused", s === 422 && d.message === "too-short", d);
[s, d] = await call("/themes/api/identity/api/register", { username: name, password: "short" });
ok("short password refused", s === 422 && d.message === "password_too_short", d);
[s, d] = await call("/themes/api/identity/api/register", { username: name, password: "longenough1" });
ok("register", s === 201 && d.token && d.refresh && d.user.username === name && d.recoveryCode, d);
const first = d;
[s, d] = await call("/themes/api/identity/api/register", { username: name.toUpperCase(), password: "longenough1" });
ok("name taken, any case", s === 409 && d.error === "username_taken", d);
[s, d] = await call("/themes/api/identity/api/me", null, first.token);
ok("me", s === 200 && d.user.id === first.user.id, d);
[s, d] = await call("/themes/api/identity/api/me", null, first.token + "x");
ok("forged token refused", s === 401, d);
[s, d] = await call("/themes/api/identity/api/login", { username: name, password: "wrong-password" });
ok("wrong password", s === 401 && d.error === "bad_credentials", d);
[s, d] = await call("/themes/api/identity/api/login", { username: name.toLowerCase(), password: "longenough1" });
ok("login", s === 200 && d.user.id === first.user.id, d);
const second = d;
[s, d] = await call("/themes/api/identity/api/token/refresh", { refresh: second.refresh });
ok("refresh rotates", s === 200 && d.refresh !== second.refresh && d.token, d);
const rotated = d;
[s, d] = await call("/themes/api/identity/api/token/refresh", { refresh: second.refresh });
ok("the replaced credential works once more, briefly", s === 200, d);
[s, d] = await call("/themes/api/identity/api/token/refresh", { refresh: "nope.nope" });
ok("unknown refresh", s === 401 && d.error === "refresh_invalid", d);
[s, d] = await call("/sync/v1/state", null, rotated.token);
ok("empty state", s === 200 && d.docs.length === 0, d);
[s, d] = await call("/themes/api/sync/v1/push", {
  writes: [
    { key: "account:profiles", baseRev: 0, value: { list: [] } },
    { key: "p1:settings", baseRev: 0, value: { a: 1 } },
  ],
}, rotated.token);
ok("create two", s === 200 && d.results.every((r) => r.ok && r.rev === 1), d);
[s, d] = await call("/sync/v1/push", { writes: [{ key: "p1:settings", baseRev: 0, value: { a: 2 } }] }, rotated.token);
ok("stale write conflicts", d.results[0].ok === false && d.results[0].current.value.a === 1, d);
[s, d] = await call("/sync/v1/push", { writes: [{ key: "p1:nonsense", baseRev: 0, value: {} }] }, rotated.token);
ok("unknown section refused", s === 422, d);
[s, d] = await call("/sync/v1/push", { writes: [{ key: "account:settings", baseRev: 0, value: {} }] }, rotated.token);
ok("profile section under account refused", s === 422, d);
[s, d] = await call("/sync/v1/state", null);
ok("state needs sign-in", s === 401, d);
[s, d] = await call("/themes/api/identity/api/recover", { username: name, recoveryCode: "AAAAA-AAAAA-AAAAA-AAAAA", password: "another-pass1" });
ok("wrong recovery code", s === 401 && d.error === "recovery_invalid", d);
[s, d] = await call("/themes/api/identity/api/recover", { username: name, recoveryCode: first.recoveryCode.toLowerCase(), password: "another-pass1" });
ok("recover sets a new password and code", s === 200 && d.recoveryCode && d.recoveryCode !== first.recoveryCode, d);
const recovered = d;
[s, d] = await call("/themes/api/identity/api/token/refresh", { refresh: rotated.refresh });
ok("recovery signs the other devices out", s === 401 && d.error === "refresh_invalid", d);
[s, d] = await call("/themes/api/identity/api/login", { username: name, password: "another-pass1" });
ok("login with the new password", s === 200, d);
[s, d] = await call("/auth/change-password", { oldPassword: "another-pass1", newPassword: "third-pass-12" }, recovered.token);
ok("change password", s === 200, d);
[s, d] = await call("/themes/api/identity/api/login", { username: name, password: "third-pass-12" });
ok("login after change", s === 200, d);
for (let i = 0; i < 12; i += 1) await call("/themes/api/identity/api/login", { username: "ghost" + name, password: "x" });
[s, d] = await call("/themes/api/identity/api/login", { username: "ghost" + name, password: "x" });
ok("repeated failures are limited", s === 429 && d.error === "rate_limited", d);
console.log(failed ? `${failed} FAILED` : "all passed");
process.exit(failed ? 1 : 0);
