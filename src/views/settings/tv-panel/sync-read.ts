import type { SyncStatus } from "@/lib/profile-sync/types";

export type TvSyncRead = { tone: "on" | "off" | "warn"; line: string; fix?: string };

export function ago(at: number, now: number): string {
  if (!at) return "";
  const s = Math.max(0, Math.round((now - at) / 1000));
  if (s < 10) return "just now";
  if (s < 60) return `${s}s ago`;
  const m = Math.round(s / 60);
  if (m < 60) return `${m}m ago`;
  return `${Math.round(m / 60)}h ago`;
}

/** What the TV settings header says about the sync, most urgent first. */
export function readTvSync(
  status: SyncStatus,
  { ready, scoped, now }: { ready: boolean; scoped: boolean; now: number },
): TvSyncRead {
  if (!ready) {
    return {
      tone: "warn",
      line: "Cloud sync for TV settings is unavailable in this build. Changes stay saved on this computer.",
    };
  }
  if (status.phase === "off") {
    return {
      tone: "off",
      line: "Cloud sync is off. TV settings stay saved on this computer.",
      fix: "account",
    };
  }
  if (status.phase === "signed-out") {
    return {
      tone: "warn",
      line: "Sign in to Harbor to sync these settings through your account.",
      fix: "account",
    };
  }
  if (status.phase === "no-refresh") {
    return {
      tone: "warn",
      line: "Sign in again to resume cloud sync. Your changes are saved on this computer.",
      fix: "account",
    };
  }
  if (!scoped) return { tone: "warn", line: "Choose a profile to sync its TV settings." };
  if (status.lastError) {
    return {
      tone: "warn",
      line: "Cloud sync couldn't finish. Your changes are saved here; try syncing again.",
    };
  }
  if (status.notSyncing > 0) {
    return {
      tone: "warn",
      line: "Some history or settings are too large to sync. What fits still syncs; the rest stays saved on this computer.",
    };
  }
  if (status.queued > 0) {
    return {
      tone: "on",
      line: `${status.queued} change${status.queued === 1 ? "" : "s"} waiting to sync.`,
    };
  }
  if (status.lastPushAt > 0) {
    return { tone: "on", line: `Sent to your account ${ago(status.lastPushAt, now)}.` };
  }
  return { tone: "off", line: "Changes sync automatically through your Harbor account." };
}
