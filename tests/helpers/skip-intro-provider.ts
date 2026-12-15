import { readFileSync } from "node:fs";
import ts from "typescript";
import * as cooldown from "../../src/lib/skip-intro/cooldown.ts";

type Reply = { status: number; body?: unknown; headers?: Record<string, string> };

/** A safe-fetch stand-in that records every URL and answers from `route`. */
export function fakeFetch(route: (url: URL) => Reply) {
  const requests: URL[] = [];
  return {
    requests,
    safeFetch: async (url: string) => {
      const parsed = new URL(url);
      requests.push(parsed);
      const reply = route(parsed);
      return {
        ok: reply.status >= 200 && reply.status < 300,
        status: reply.status,
        headers: new Headers(reply.headers ?? {}),
        json: async () => reply.body,
      };
    },
  };
}

/** Loads a skip-intro provider fresh, so its caches and cooldowns start empty. */
export function loadProvider(
  file: string,
  safeFetch: unknown,
  extra: Record<string, unknown> = {},
): Record<string, any> {
  const mocks: Record<string, unknown> = {
    "@/lib/safe-fetch": { safeFetch },
    "./provider-log": { warnProviderFailure() {} },
    "./cooldown": cooldown,
    ...extra,
  };
  const compiled = ts.transpileModule(readFileSync(file, "utf8"), {
    compilerOptions: { target: ts.ScriptTarget.ES2022, module: ts.ModuleKind.CommonJS },
  }).outputText;
  const exports: Record<string, any> = {};
  new Function("require", "exports", compiled)((id: string) => {
    if (!Object.hasOwn(mocks, id)) throw new Error(`Unexpected dependency: ${id}`);
    return mocks[id];
  }, exports);
  return exports;
}

/** Runs `body` with Date.now pinned to a clock the test moves. */
export async function withClock(body: (advance: (ms: number) => void) => Promise<void>) {
  const realNow = Date.now;
  let now = 1_000_000;
  Date.now = () => now;
  try {
    await body((ms) => {
      now += ms;
    });
  } finally {
    Date.now = realNow;
  }
}
