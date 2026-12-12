import assert from "node:assert/strict";
import test from "node:test";
import "./_localstorage-stub.ts";
import { commitStremioLogin } from "../src/lib/auth.tsx";

const session = (id: string) => ({
  authKey: `key-${id}`,
  user: { _id: id, email: `${id}@example.test` },
});
const read = (profile: string) =>
  JSON.parse(localStorage.getItem(`harbor.auth.${profile}`) ?? "null");

/** What every `harbor:*` event sees of the login as it is dispatched. */
function watchEvents() {
  const seen: Array<{ type: string; authKey: string | null }> = [];
  const real = globalThis.dispatchEvent;
  const login = () => (localStorage.getItem("harbor.auth.p1") ? read("p1").authKey : null);
  globalThis.dispatchEvent = ((event: { type: string }) => {
    seen.push({ type: event.type, authKey: login() });
    return true;
  }) as typeof globalThis.dispatchEvent;
  return { seen, stop: () => (globalThis.dispatchEvent = real) };
}

test("a different account's login is stored before the old account's data is purged", () => {
  localStorage.clear();
  localStorage.setItem("harbor.auth.p1", JSON.stringify(session("old")));
  localStorage.setItem("harbor.moviewatched.v1.p1", JSON.stringify(["tt1"]));
  const events = watchEvents();
  try {
    commitStremioLogin("p1", "p1", session("new"));
  } finally {
    events.stop();
  }
  assert.equal(read("p1").user._id, "new");
  assert.equal(localStorage.getItem("harbor.moviewatched.v1.p1"), null, "the old data is purged");
  const purged = events.seen.filter((e) => e.type === "harbor:library-changed");
  assert.equal(purged.length, 1);
  assert.equal(
    purged[0].authKey,
    "key-new",
    "what the purge wakes up reads the new login, never the old one",
  );
});

test("signing in again as the same account purges nothing", () => {
  localStorage.clear();
  localStorage.setItem("harbor.auth.p1", JSON.stringify(session("same")));
  localStorage.setItem("harbor.moviewatched.v1.p1", JSON.stringify(["tt1"]));
  commitStremioLogin("p1", "p1", { ...session("same"), authKey: "renewed" });
  assert.equal(read("p1").authKey, "renewed");
  assert.deepEqual(JSON.parse(localStorage.getItem("harbor.moviewatched.v1.p1")!), ["tt1"]);
});

test("a profile on a shared login stores the login for its owner and purges both profiles' data", () => {
  localStorage.clear();
  localStorage.setItem("harbor.auth.p1", JSON.stringify(session("old")));
  localStorage.setItem("harbor.moviewatched.v1.p1", JSON.stringify(["tt1"]));
  localStorage.setItem("harbor.moviewatched.v1.p2", JSON.stringify(["tt2"]));
  commitStremioLogin("p1", "p2", session("new"));
  assert.equal(read("p1").user._id, "new");
  assert.equal(localStorage.getItem("harbor.auth.p2"), null, "the sharing profile gets no copy");
  assert.equal(localStorage.getItem("harbor.moviewatched.v1.p1"), null);
  assert.equal(localStorage.getItem("harbor.moviewatched.v1.p2"), null);
});

test("a first sign-in has nothing to purge", () => {
  localStorage.clear();
  localStorage.setItem("harbor.moviewatched.v1.p1", JSON.stringify(["tt1"]));
  commitStremioLogin("p1", "p1", session("first"));
  assert.equal(read("p1").user._id, "first");
  assert.deepEqual(JSON.parse(localStorage.getItem("harbor.moviewatched.v1.p1")!), ["tt1"]);
});

test("a sign-in finished after a switch purges the profile it started under and leaves the global caches alone", () => {
  localStorage.clear();
  localStorage.setItem("harbor.auth.p1", JSON.stringify(session("old")));
  localStorage.setItem("harbor.moviewatched.v1.p1", JSON.stringify(["tt1"]));
  // What belongs to the profile on screen now, which reads another login.
  localStorage.setItem("harbor.moviewatched.v1", JSON.stringify(["tt9"]));
  localStorage.setItem("harbor.moviewatched.v1.p2", JSON.stringify(["tt2"]));
  commitStremioLogin("p1", "p1", session("new"), false);
  assert.equal(read("p1").user._id, "new");
  assert.equal(
    localStorage.getItem("harbor.moviewatched.v1.p1"),
    null,
    "the started-under data goes",
  );
  assert.deepEqual(JSON.parse(localStorage.getItem("harbor.moviewatched.v1")!), ["tt9"]);
  assert.deepEqual(JSON.parse(localStorage.getItem("harbor.moviewatched.v1.p2")!), ["tt2"]);
});

test("a shared-login sign-in finished after a switch purges both profiles' own data only", () => {
  localStorage.clear();
  localStorage.setItem("harbor.auth.p1", JSON.stringify(session("old")));
  localStorage.setItem("harbor.moviewatched.v1.p1", JSON.stringify(["tt1"]));
  localStorage.setItem("harbor.moviewatched.v1.p2", JSON.stringify(["tt2"]));
  localStorage.setItem("harbor.moviewatched.v1.p3", JSON.stringify(["tt3"]));
  localStorage.setItem("harbor.moviewatched.v1", JSON.stringify(["tt9"]));
  commitStremioLogin("p1", "p2", session("new"), false);
  assert.equal(localStorage.getItem("harbor.moviewatched.v1.p1"), null);
  assert.equal(localStorage.getItem("harbor.moviewatched.v1.p2"), null);
  assert.deepEqual(JSON.parse(localStorage.getItem("harbor.moviewatched.v1.p3")!), ["tt3"]);
  assert.deepEqual(JSON.parse(localStorage.getItem("harbor.moviewatched.v1")!), ["tt9"]);
});
