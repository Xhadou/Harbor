// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import { planSharedLoginRepair, stremioAccountOf } from "../src/lib/shared-login.ts";

const accounts = (map: Record<string, string>) => (id: string) => map[id] ?? null;

test("a profile signed in to the primary's account goes back on the primary's login", () => {
  const plan = planSharedLoginRepair(
    [
      { id: "mum", isPrimary: true },
      { id: "kid", shareStremioWith: null },
    ],
    accounts({ mum: "acc-1", kid: "acc-1" }),
    false,
  );
  assert.deepEqual(plan.link, { kid: "mum" });
  assert.deepEqual(plan.dropSessions, ["kid"]);
});

test("a profile on a different account keeps its own login", () => {
  const plan = planSharedLoginRepair(
    [
      { id: "mum", isPrimary: true },
      { id: "dad", shareStremioWith: null },
    ],
    accounts({ mum: "acc-1", dad: "acc-2" }),
    true,
  );
  assert.deepEqual(plan, { link: {}, dropSessions: [] });
});

test("a profile with no login is relinked on the one-time pass only", () => {
  const profiles = [
    { id: "mum", isPrimary: true },
    { id: "kid", shareStremioWith: null },
  ];
  assert.deepEqual(planSharedLoginRepair(profiles, accounts({ mum: "acc-1" }), true).link, {
    kid: "mum",
  });
  assert.deepEqual(planSharedLoginRepair(profiles, accounts({ mum: "acc-1" }), false).link, {});
});

test("a linked profile is left alone, and loses a leftover copy of the shared login", () => {
  const profiles = [
    { id: "mum", isPrimary: true },
    { id: "kid", shareStremioWith: "mum" },
  ];
  assert.deepEqual(planSharedLoginRepair(profiles, accounts({ mum: "acc-1" }), true), {
    link: {},
    dropSessions: [],
  });
  assert.deepEqual(
    planSharedLoginRepair(profiles, accounts({ mum: "acc-1", kid: "acc-1" }), false),
    { link: {}, dropSessions: ["kid"] },
  );
});

test("a link to a profile that no longer exists counts as no link", () => {
  const plan = planSharedLoginRepair(
    [
      { id: "mum", isPrimary: true },
      { id: "kid", shareStremioWith: "gone" },
    ],
    accounts({ mum: "acc-1" }),
    true,
  );
  assert.deepEqual(plan.link, { kid: "mum" });
});

test("the account of a stored login is read without a key present counting as signed in", () => {
  assert.equal(stremioAccountOf(JSON.stringify({ authKey: "k", user: { _id: "acc-1" } })), "acc-1");
  assert.equal(stremioAccountOf(JSON.stringify({ authKey: "", user: { _id: "acc-1" } })), null);
  assert.equal(stremioAccountOf("not json"), null);
  assert.equal(stremioAccountOf(null), null);
});
