import { simklRequest } from "./client";
import { setSession } from "./session";
import { SIMKL_SCOPE, sessionFromTokens, simklOauth } from "./oauth";
import type { SimklPin, SimklSession } from "./types";

export async function requestPin(): Promise<SimklPin> {
  const { status, data } = await simklOauth("/oauth2/device", { scope: SIMKL_SCOPE });
  if (status !== 200 || typeof data.device_code !== "string") {
    throw new Error(`Simkl did not give a code (HTTP ${status})`);
  }
  const verificationUrl = String(data.verification_uri);
  return {
    userCode: String(data.user_code),
    deviceCode: data.device_code,
    verificationUrl,
    deepLinkUrl: String(data.verification_uri_complete ?? verificationUrl),
    expiresIn: Number(data.expires_in) || 900,
    pollIntervalSec: Number(data.interval ?? 5),
  };
}

export type PollResult =
  | { kind: "authorized"; session: SimklSession }
  | { kind: "expired" }
  | { kind: "error"; message: string };

export type PollHandle = { cancel: () => void };

type PollStep = PollResult | { kind: "wait"; slower: boolean };

async function pollOnce(deviceCode: string): Promise<PollStep> {
  const reply = await simklOauth("/oauth2/token", {
    grant_type: "urn:ietf:params:oauth:grant-type:device_code",
    device_code: deviceCode,
  }).catch(() => null);
  if (!reply) return { kind: "wait", slower: false };
  const { status, data } = reply;
  if (status === 200) {
    const session = sessionFromTokens(data);
    if (session && String(data.scope ?? "").includes("media:write")) {
      return { kind: "authorized", session };
    }
    return { kind: "error", message: "Simkl did not allow Harbor to record what you watch." };
  }
  if (data.error === "expired_token") return { kind: "expired" };
  if (data.error === "invalid_client") {
    return { kind: "error", message: "Simkl does not recognise this app." };
  }
  return { kind: "wait", slower: data.error === "slow_down" };
}

export function pollForToken(pin: SimklPin, onUpdate: (result: PollResult) => void): PollHandle {
  let cancelled = false;
  const startedAt = Date.now();
  let intervalSec = pin.pollIntervalSec;
  (async () => {
    while (!cancelled) {
      if ((Date.now() - startedAt) / 1000 >= pin.expiresIn) {
        onUpdate({ kind: "expired" });
        return;
      }
      const step = await pollOnce(pin.deviceCode);
      if (cancelled) return;
      if (step.kind !== "wait") {
        onUpdate(step);
        return;
      }
      if (step.slower) intervalSec += 5;
      await new Promise((r) => setTimeout(r, intervalSec * 1000));
    }
  })();
  return {
    cancel: () => {
      cancelled = true;
    },
  };
}

export async function fetchUsername(session: SimklSession): Promise<string | null> {
  try {
    interface SettingsResponse {
      user?: {
        name?: string;
      };
    }
    const data = await simklRequest<SettingsResponse>("/users/settings", {
      method: "POST",
      token: session.accessToken,
    });
    return data.user?.name ?? null;
  } catch {
    return null;
  }
}

export async function completeAuthorization(session: SimklSession): Promise<SimklSession> {
  const username = await fetchUsername(session).catch(() => null);
  const final: SimklSession = { ...session, username };
  setSession(final);
  return final;
}
