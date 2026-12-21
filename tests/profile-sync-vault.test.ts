// @ts-expect-error Node test types are outside the browser tsconfig.
import assert from "node:assert/strict";
// @ts-expect-error Node test types are outside the browser tsconfig.
import { readFileSync } from "node:fs";
// @ts-expect-error Node test types are outside the browser tsconfig.
import test from "node:test";
import ts from "typescript";

type Crypto = typeof import("../src/lib/profile-sync/vault-crypto.ts");
type Section = typeof import("../src/lib/layout-sync/vault-section.ts");
type Pins = typeof import("../src/lib/profile-sync/shared-pins.ts");

function load<T>(path: string, mocks: Record<string, unknown>, globals: Record<string, unknown>) {
  const output = ts.transpileModule(readFileSync(new URL(path, import.meta.url), "utf8"), {
    compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 },
  }).outputText;
  const module = { exports: {} };
  new Function("require", "module", "exports", ...Object.keys(globals), output)(
    (name: string) => {
      assert.ok(name in mocks, `Unexpected dependency: ${name}`);
      return mocks[name];
    },
    module,
    module.exports,
    ...Object.values(globals),
  );
  return module.exports as T;
}

function memory() {
  const data = new Map<string, string>();
  return {
    data,
    getItem: (k: string) => data.get(k) ?? null,
    setItem: (k: string, v: string) => void data.set(k, String(v)),
    removeItem: (k: string) => void data.delete(k),
  };
}

function loadCrypto() {
  const secrets = new Map<string, string>();
  const mod = load<Crypto>(
    "../src/lib/profile-sync/vault-crypto.ts",
    {
      "@/lib/secret-store": {
        getSecret: (k: string) => secrets.get(k) ?? null,
        setSecret: (k: string, v: string | null) =>
          v == null ? secrets.delete(k) : secrets.set(k, v),
      },
    },
    {},
  );
  return { mod, secrets };
}

test("a vault opens only with its key, for the profile it was sealed for", async () => {
  const { mod } = loadCrypto();
  const key = mod.newVaultKey();
  const sealed = await mod.sealVault(key, "acct|profileA", { stremio: 1 });
  assert.ok(mod.isSealedVault(sealed));
  assert.equal(JSON.stringify(sealed).includes("stremio"), false, "nothing readable on the wire");
  assert.deepEqual(await mod.openVault(key, "acct|profileA", sealed), { stremio: 1 });
  assert.equal(await mod.openVault(key, "acct|profileB", sealed), null, "no moving it to B");
  assert.equal(await mod.openVault(mod.newVaultKey(), "acct|profileA", sealed), null);
  const flipped = { ...sealed, ct: (sealed.ct[0] === "A" ? "B" : "A") + sealed.ct.slice(1) };
  assert.equal(await mod.openVault(key, "acct|profileA", flipped), null, "tampering is caught");
});

test("the recovery key unwraps the vault key and nothing else does", async () => {
  const { mod } = loadCrypto();
  const key = mod.newVaultKey();
  const code = mod.randomCode(mod.RECOVERY_CODE_LENGTH);
  const wrap = await mod.wrapWithRecovery(key, code, "acct");
  assert.deepEqual(await mod.unwrapWithRecovery(wrap, code, "acct"), key);
  assert.equal(await mod.unwrapWithRecovery(wrap, mod.randomCode(24), "acct"), null);
  assert.equal(await mod.unwrapWithRecovery(wrap, code, "other-account"), null);
  assert.equal(mod.normalizeCode(mod.formatCode(code).toLowerCase(), 24), code);
});

test("a linked device receives the key when the user typed its code", async () => {
  const { mod } = loadCrypto();
  const key = mod.newVaultKey();
  const asker = await mod.createLinkRequest("Mac");
  const answer = await mod.answerLinkRequest(asker.request, asker.code, key);
  assert.ok(answer);
  assert.equal(JSON.stringify(answer).includes(mod.toBase64(key)), false);
  assert.deepEqual(
    await mod.openLinkResponse(answer, asker.request, asker.privateKey, asker.code),
    key,
  );
});

test("a server in the middle can neither receive the key nor plant its own", async () => {
  const { mod } = loadCrypto();
  const key = mod.newVaultKey();
  const asker = await mod.createLinkRequest("Mac");
  const attacker = await mod.createLinkRequest("Mac");

  // Swaps in its own public key: the typed code no longer matches, nothing is sent.
  const swapped = { ...asker.request, pub: attacker.request.pub };
  assert.equal(await mod.answerLinkRequest(swapped, asker.code, key), null);

  // A wrong code on the approving device sends nothing.
  assert.equal(await mod.answerLinkRequest(asker.request, attacker.code, key), null);

  // Answers the new device itself with a key of its own, without the code: refused.
  const forged = await mod.answerLinkRequest(attacker.request, attacker.code, mod.newVaultKey());
  assert.ok(forged);
  assert.equal(
    await mod.openLinkResponse(
      { ...forged, id: asker.request.id },
      asker.request,
      asker.privateKey,
      asker.code,
    ),
    null,
  );
});

test("no key on a device until it is set up, linked or recovered", () => {
  const { mod } = loadCrypto();
  assert.equal(mod.readVaultKey("acct"), null);
  const key = mod.newVaultKey();
  mod.storeVaultKey("acct", key);
  assert.deepEqual(mod.readVaultKey("acct"), key);
  mod.forgetVaultKey("acct");
  assert.equal(mod.readVaultKey("acct"), null);
});

function loadSection(opts: {
  roster: Array<{
    id: string;
    shareStremioWith?: string | null;
    isPrimary?: boolean;
    kid?: { parentPinHash: string | null };
    passwordHash?: string | null;
  }>;
  signins?: Record<string, Record<string, { t: number; v: string | null }>>;
  sources?: Record<string, Record<string, { t: number; v: string }>>;
  primaryKeys?: Record<string, string>;
}) {
  const storage = memory();
  const settings = new Map<string, Record<string, unknown>>();
  const own = new Map<string, Record<string, string>>();
  const events: string[] = [];
  const applied: unknown[] = [];
  const primaryProfileId = () => opts.roster.find((p) => p.isPrimary)?.id ?? null;
  const rosterStore = {
    readLocalRoster: () => opts.roster,
    // As profiles.tsx puts a PIN from another device in place.
    setLocalPins: (id: string, pins: { own?: string | null; parent?: string | null }) => {
      const p = opts.roster.find((x) => x.id === id);
      if (p && pins.own !== undefined) p.passwordHash = pins.own;
      if (p?.kid && pins.parent !== undefined) p.kid.parentPinHash = pins.parent;
    },
  };
  const pins = load<Pins>(
    "../src/lib/profile-sync/shared-pins.ts",
    { "./roster-store": rosterStore },
    { localStorage: storage },
  );
  const mod = load<Section>(
    "../src/lib/layout-sync/vault-section.ts",
    {
      "@/lib/profile-sync/roster-store": rosterStore,
      "@/lib/profile-sync/shared-pins": pins,
      "@/lib/profile-sync/sealed-section": {
        makeSealedSection: () => ({ adapter: {}, schedule: () => {} }),
      },
      "@/lib/profile-sync/vault-keys": {},
      "@/lib/settings/defaults": { DEFAULT: { rdKey: "", customJs: "", theme: "dark" } },
      "@/lib/theme-auth": { currentAuthor: () => null },
      "@/lib/profile-sync/account-signins": {
        primaryProfileId,
        buildSignins: (id: string) => opts.signins?.[id],
        applySignins: (id: string, incoming: unknown) => {
          applied.push(["signins", id, incoming]);
          return false;
        },
        sourcesFor: (id: string) => opts.sources?.[id],
        applySources: (id: string, incoming: unknown) => {
          applied.push(["sources", id, incoming]);
          return false;
        },
        startSigninTriggers: () => () => {},
      },
      "@/lib/profile-sync/profile-keys": {
        isKeyField: (f: string) => f === "rdKey",
        isOwnKeysEntry: () => false,
        primaryKeys: () => opts.primaryKeys ?? {},
        readOwnKeys: (id: string) => own.get(id) ?? {},
        writeOwnKey: (id: string, f: string, v: string) => own.set(id, { ...own.get(id), [f]: v }),
      },
      "@/lib/secret-store": { subscribeSecretChanges: () => () => {} },
      "./settings-fields": {
        SEALED_SETTING_FIELDS: ["rdKey", "customJs"],
        pickKnownSettings: (
          v: Record<string, unknown> | undefined,
          d: object,
          allow: (f: string) => boolean,
        ) =>
          Object.fromEntries(
            Object.entries(v ?? {}).filter(([f]) => Object.hasOwn(d, f) && allow(f)),
          ),
      },
      "./store": {
        readSettingsFor: (id: string) => settings.get(id) ?? null,
        writeSettingsFor: (id: string, patch: Record<string, unknown>) => {
          settings.set(id, { ...settings.get(id), ...patch });
          return true;
        },
      },
    },
    {
      localStorage: storage,
      window: { dispatchEvent: (e: { type: string }) => events.push(e.type) },
      CustomEvent: class {
        type: string;
        constructor(type: string) {
          this.type = type;
        }
      },
    },
  );
  return { mod, pins, storage, settings, own, events, applied };
}

const session = { authKey: "stremio-key", user: { _id: "u1", email: "me@example.invalid" } };

test("the payload carries the profile's own Stremio sign-in and the keys it holds", () => {
  const h = loadSection({ roster: [{ id: "me" }] });
  h.storage.setItem("harbor.auth.me", JSON.stringify(session));
  h.settings.set("me", { rdKey: "rd-123", customJs: "", theme: "dark" });
  assert.deepEqual(h.mod.buildVaultPayload("me"), {
    stremio: session,
    settings: { rdKey: "rd-123" },
  });
});

test("a new device adopts the sign-in and keys it does not have", () => {
  const h = loadSection({ roster: [{ id: "fresh" }] });
  h.settings.set("fresh", { rdKey: "", customJs: "", theme: "dark" });
  h.mod.applyVaultPayload("fresh", { stremio: session, settings: { rdKey: "rd-123" } });
  assert.deepEqual(JSON.parse(h.storage.getItem("harbor.auth.fresh")!), session);
  assert.equal(h.settings.get("fresh")?.rdKey, "rd-123");
  assert.ok(h.events.includes("harbor:stremio-session-adopted"));
});

test("what this device already has is never replaced", () => {
  const h = loadSection({ roster: [{ id: "me" }] });
  const mine = { authKey: "mine", user: { _id: "u2" } };
  h.storage.setItem("harbor.auth.me", JSON.stringify(mine));
  h.settings.set("me", { rdKey: "typed-here", customJs: "", theme: "dark" });
  h.mod.applyVaultPayload("me", { stremio: session, settings: { rdKey: "rd-123" } });
  assert.deepEqual(JSON.parse(h.storage.getItem("harbor.auth.me")!), mine);
  assert.equal(h.settings.get("me")?.rdKey, "typed-here");
});

test("a profile that shares another's Stremio login gets no session of its own", () => {
  const h = loadSection({ roster: [{ id: "kid", shareStremioWith: "me" }] });
  h.settings.set("kid", {});
  h.mod.applyVaultPayload("kid", { stremio: session });
  assert.equal(h.storage.getItem("harbor.auth.kid"), null);
});

test("every profile's vault carries its own sign-ins and choices", () => {
  const trakt = { "harbor.trakt.session.v1": { t: 5, v: "{}" } };
  const choice = { "harbor.trakt.session.v1": { t: 7, v: "own" } };
  const h = loadSection({
    roster: [{ id: "me", isPrimary: true }, { id: "kid" }],
    signins: { me: trakt, kid: trakt },
    sources: { kid: choice },
  });
  h.settings.set("me", {});
  h.settings.set("kid", {});
  assert.deepEqual(h.mod.buildVaultPayload("me"), { signins: trakt });
  assert.deepEqual(h.mod.buildVaultPayload("kid"), { signins: trakt, sources: choice });
  h.mod.applyVaultPayload("kid", { signins: trakt, sources: choice });
  assert.deepEqual(h.applied, [
    ["signins", "kid", trakt],
    ["sources", "kid", choice],
  ]);
});

test("another profile's keys are its own ones, never the shared settings' ones", () => {
  const h = loadSection({
    roster: [{ id: "me", isPrimary: true }, { id: "kid" }],
    primaryKeys: { rdKey: "rd-main" },
  });
  // Linked: the kid reads the primary's settings, which hold the primary's key.
  h.settings.set("me", { rdKey: "rd-main", customJs: "x", theme: "dark" });
  h.settings.set("kid", { rdKey: "rd-main", customJs: "x", theme: "dark" });
  assert.deepEqual(h.mod.buildVaultPayload("me"), {
    settings: { rdKey: "rd-main", customJs: "x" },
  });
  assert.deepEqual(h.mod.buildVaultPayload("kid"), { settings: { customJs: "x" } });
  h.own.set("kid", { rdKey: "rd-kid" });
  assert.deepEqual(h.mod.buildVaultPayload("kid"), {
    settings: { customJs: "x", rdKey: "rd-kid" },
  });
});

test("a key arriving for another profile goes to its own keys, unless it is the primary's", () => {
  const h = loadSection({
    roster: [{ id: "me", isPrimary: true }, { id: "kid" }, { id: "teen" }],
    primaryKeys: { rdKey: "rd-main" },
  });
  h.settings.set("kid", { rdKey: "rd-main", customJs: "", theme: "dark" });
  h.settings.set("teen", { rdKey: "rd-main", customJs: "", theme: "dark" });
  h.mod.applyVaultPayload("kid", { settings: { rdKey: "rd-kid" } });
  // An older build sent the shared settings' key for the profile: not its own.
  h.mod.applyVaultPayload("teen", { settings: { rdKey: "rd-main" } });
  assert.deepEqual(h.own.get("kid"), { rdKey: "rd-kid" });
  assert.equal(h.own.get("teen"), undefined);
  assert.equal(h.settings.get("kid")?.rdKey, "rd-main");
});

type Kid = { parentPinHash: string | null };
const pinOf = (payload: unknown) =>
  (payload as { parentPin?: { t: number; v: string | null } }).parentPin;

test("a kid profile's vault carries the parent PIN, and its removal", () => {
  const kid: Kid = { parentPinHash: "hash-1" };
  const h = loadSection({ roster: [{ id: "tiya", kid }] });
  const first = pinOf(h.mod.buildVaultPayload("tiya"))!;
  assert.equal(first.v, "hash-1");
  assert.deepEqual(pinOf(h.mod.buildVaultPayload("tiya")), first, "unchanged, so no reseal");
  kid.parentPinHash = null;
  const removed = pinOf(h.mod.buildVaultPayload("tiya"))!;
  assert.equal(removed.v, null);
  assert.ok(removed.t > first.t, "newer than the PIN it removes");
});

test("a profile that never had a parent PIN seals none", () => {
  const h = loadSection({ roster: [{ id: "tiya", kid: { parentPinHash: null } }] });
  assert.deepEqual(h.mod.buildVaultPayload("tiya"), {});
});

test("a device without the parent PIN passes on the one it received", () => {
  const h = loadSection({ roster: [{ id: "tiya", kid: { parentPinHash: null } }] });
  h.mod.applyVaultPayload("tiya", { parentPin: { t: 5, v: "hash-1" } });
  assert.deepEqual(h.mod.buildVaultPayload("tiya"), { parentPin: { t: 5, v: "hash-1" } });
});

test("a parent PIN changed here outlasts an older one that arrives", () => {
  const kid: Kid = { parentPinHash: "hash-new" };
  const h = loadSection({ roster: [{ id: "tiya", kid }] });
  h.mod.applyVaultPayload("tiya", { parentPin: { t: 5, v: "hash-old" } });
  assert.equal(pinOf(h.mod.buildVaultPayload("tiya"))!.v, "hash-new");
});

type Sealed = Record<"pin" | "parentPin", { t: number; v: string | null } | undefined>;

test("a profile's PIN set on one device is asked for on the others, and so is its removal", () => {
  const macs = [null, null].map((passwordHash) => {
    const roster = [{ id: "mum", isPrimary: true, passwordHash: passwordHash as string | null }];
    const h = loadSection({ roster });
    h.mod.buildVaultPayload("mum");
    return { me: roster[0], seal: () => h.mod.buildVaultPayload("mum") as Sealed, h };
  });
  const [a, b] = macs;
  a.me.passwordHash = "hash-1";
  b.h.mod.applyVaultPayload("mum", a.seal());
  assert.equal(b.me.passwordHash, "hash-1");
  assert.deepEqual(b.seal().pin, a.seal().pin, "the one it received, not a change of its own");
  b.me.passwordHash = null;
  a.h.mod.applyVaultPayload("mum", b.seal());
  assert.equal(a.me.passwordHash, null);
});

test("a PIN from before PINs travelled gives way to the account's, and is sent when it has none", () => {
  const roster = [{ id: "mum", isPrimary: true, passwordHash: "old-here" as string | null }];
  const h = loadSection({ roster });
  assert.equal((h.mod.buildVaultPayload("mum") as Sealed).pin?.v, "old-here");
  h.mod.applyVaultPayload("mum", { pin: { t: 100, v: "accounts" } });
  assert.equal(roster[0].passwordHash, "accounts");
});

test("two devices with different PINs from before settle on the same one", () => {
  const sides = ["aaa", "bbb"].map((passwordHash) => {
    const roster = [{ id: "mum", isPrimary: true, passwordHash }];
    return { me: roster[0], h: loadSection({ roster }) };
  });
  const [a, b] = sides.map((s) => s.h.mod.buildVaultPayload("mum"));
  sides[0].h.mod.applyVaultPayload("mum", b);
  sides[1].h.mod.applyVaultPayload("mum", a);
  assert.equal(sides[0].me.passwordHash, sides[1].me.passwordHash);
});

test("a parent PIN from another device holds the child here too", () => {
  const roster: Parameters<typeof loadSection>[0]["roster"] = [{ id: "tiya" }];
  const h = loadSection({ roster });
  h.mod.applyVaultPayload("tiya", { parentPin: { t: 5, v: "hash-1" } });
  assert.equal(roster[0].kid, undefined, "waits for the profile to be a child's");
  roster[0].kid = { parentPinHash: null };
  h.pins.enforcePins();
  assert.equal(roster[0].kid.parentPinHash, "hash-1");
  assert.deepEqual((h.mod.buildVaultPayload("tiya") as Sealed).parentPin, { t: 5, v: "hash-1" });
});

test("a Harbor sign-out, which takes the profile off this device, removes no PIN", () => {
  const roster = [{ id: "mum", isPrimary: true, passwordHash: "hash-1" }];
  const h = loadSection({ roster });
  const sent = (h.mod.buildVaultPayload("mum") as Sealed).pin;
  const [mum] = roster.splice(0);
  assert.deepEqual((h.mod.buildVaultPayload("mum") as Sealed).pin, sent);
  roster.push(mum);
  assert.deepEqual((h.mod.buildVaultPayload("mum") as Sealed).pin, sent);
});

/** What toBase64 was before it went in slices: one character per byte, then btoa. */
function oldToBase64(bytes: Uint8Array): string {
  let s = "";
  for (const b of bytes) s += String.fromCharCode(b);
  return btoa(s);
}

test("base64 of any size matches the byte-by-byte encoding and round-trips", () => {
  const { mod } = loadCrypto();
  for (const size of [0, 1, 2, 3, 32767, 32768, 32769, 65536, 100000]) {
    const bytes = new Uint8Array(size);
    for (let offset = 0; offset < size; offset += 65536) {
      globalThis.crypto.getRandomValues(bytes.subarray(offset, offset + 65536));
    }
    const text = mod.toBase64(bytes);
    assert.equal(text, oldToBase64(bytes), `size ${size}`);
    assert.deepEqual(mod.fromBase64(text), bytes, `size ${size}`);
  }
});

/** This device's settings for "me", opened against what the server last had. */
function changedElsewhere(local: string, seen: unknown, incoming: unknown) {
  const h = loadSection({ roster: [{ id: "me", isPrimary: true }] });
  h.settings.set("me", { rdKey: local, customJs: "", theme: "dark" });
  h.mod.applyVaultPayload("me", incoming, seen);
  return h.settings.get("me")?.rdKey;
}

const keys = (rdKey?: string) => ({ settings: rdKey ? { rdKey } : {} });

test("a key changed on another device replaces the one left unchanged here", () => {
  assert.equal(changedElsewhere("old", keys("old"), keys("new")), "new");
});

test("a key changed here since the server last had it stays", () => {
  assert.equal(changedElsewhere("mine", keys("old"), keys("old")), "mine");
  assert.equal(changedElsewhere("mine", keys("old"), keys("theirs")), "mine");
});

test("a key removed on another device is removed here too", () => {
  assert.equal(changedElsewhere("old", keys("old"), {}), "");
});

test("with nothing to compare with, a key held here is never touched", () => {
  assert.equal(changedElsewhere("mine", undefined, keys("theirs")), "mine");
  assert.equal(changedElsewhere("mine", undefined, {}), "mine");
});

test("only keys are removed; other sealed settings stay", () => {
  const h = loadSection({ roster: [{ id: "me", isPrimary: true }] });
  h.settings.set("me", { rdKey: "", customJs: "js", theme: "dark" });
  h.mod.applyVaultPayload("me", {}, { settings: { customJs: "js" } });
  assert.equal(h.settings.get("me")?.customJs, "js");
});

test("a profile's own key changed on another device replaces its copy", () => {
  const h = loadSection({
    roster: [{ id: "me", isPrimary: true }, { id: "kid" }],
    primaryKeys: { rdKey: "primary" },
  });
  h.settings.set("kid", { rdKey: "", customJs: "", theme: "dark" });
  h.own.set("kid", { rdKey: "old" });
  h.mod.applyVaultPayload("kid", keys("new"), keys("old"));
  assert.equal(h.own.get("kid")?.rdKey, "new");
  h.mod.applyVaultPayload("kid", {}, keys("new"));
  assert.equal(h.own.get("kid")?.rdKey, "");
});

test("a Stremio sign-in changed on another device is taken up", () => {
  const h = loadSection({ roster: [{ id: "me" }] });
  h.storage.setItem("harbor.auth.me", JSON.stringify(session));
  h.settings.set("me", { rdKey: "", customJs: "", theme: "dark" });
  const next = { ...session, authKey: "newer-key" };
  h.mod.applyVaultPayload("me", { stremio: next }, { stremio: session });
  assert.deepEqual(JSON.parse(h.storage.getItem("harbor.auth.me")!), next);
});

test("settings that are not loaded yet are reported, so nothing is counted as taken", () => {
  const h = loadSection({ roster: [{ id: "me" }] });
  assert.equal(h.mod.applyVaultPayload("me", keys("new")), false);
});
