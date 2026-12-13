// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import { derivePasswordKeys, sendPassword } from "../src/lib/account/password-keys.ts";

const toBase64 = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes));
const refusal = (code: string) => Object.assign(new Error(code), { status: 409 });

// The reference values come from Node's own PBKDF2 and HKDF; the TV's copy is held to them too.
test("a password gives a sign-in value and a separate unlock value, the same on every device", async () => {
  const keys = await derivePasswordKeys(" Test.User ", "correct horse é");
  assert.equal(keys.authKey, "JCyMjx65pVmUOKHVIXkkczwVQOmYM-0l0ifN0YeBY0Y");
  assert.equal(toBase64(keys.wrapKey), "mK3S3FyvnMmtLrNrYht5prZMNp75JnKLSVC6KNXNRjI=");
  // Typed with a combining accent, as some keyboards do.
  const composed = await derivePasswordKeys("test.user", "correct horse é");
  assert.equal(composed.authKey, keys.authKey);
});

test("the password itself is not sent", async () => {
  const sent: Record<string, unknown>[] = [];
  const { keys } = await sendPassword(
    async (body) => (sent.push(body), { ok: true }),
    "mira",
    "a long password",
    { extra: "field" },
  );
  assert.deepEqual(sent, [{ extra: "field", username: "mira", authKey: keys.authKey }]);
});

test("an account made before this is moved over by sending the password once", async () => {
  const sent: Record<string, unknown>[] = [];
  await sendPassword(
    async (body) => {
      sent.push(body);
      if (sent.length === 1) throw refusal("password_upgrade");
      return {};
    },
    "mira",
    "a long password",
  );
  assert.equal(sent.length, 2);
  assert.equal(sent[0].password, undefined);
  assert.equal(sent[1].password, "a long password");
  assert.equal(sent[1].authKey, sent[0].authKey);
});

test("any other refusal is not answered with the password", async () => {
  const sent: Record<string, unknown>[] = [];
  await assert.rejects(
    sendPassword(
      async (body) => {
        sent.push(body);
        throw refusal("bad_credentials");
      },
      "mira",
      "a long password",
    ),
    /bad_credentials/,
  );
  assert.equal(sent.length, 1);
});
