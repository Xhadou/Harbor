import { setItemWithRecovery } from "@/lib/storage-recovery";

export const UPDATE_CHANNEL_KEY = "harbor.update.channel.v1";
export type UpdateChannel = "stable" | "beta";
export type ChannelPreference = {
  channel: UpdateChannel;
  normal: UpdateChannel;
};

export function parseChannelPreference(raw: string | null): ChannelPreference | null {
  try {
    const value: unknown = JSON.parse(raw ?? "null");
    if (!value || typeof value !== "object") return null;
    const p = value as { channel?: unknown; normal?: unknown };
    if (p.normal !== "stable" && p.normal !== "beta") return null;
    // Older builds could store "experimental" over the normal channel. That channel is
    // gone, so such a preference reads as the normal channel it kept.
    if (p.channel !== p.normal && p.channel !== "experimental") return null;
    return { channel: p.normal, normal: p.normal };
  } catch {
    return null;
  }
}

export function readChannelPreference(): ChannelPreference | null {
  try {
    return parseChannelPreference(localStorage.getItem(UPDATE_CHANNEL_KEY));
  } catch {
    return null;
  }
}

export function legacyUpdateChannel(): UpdateChannel {
  try {
    const value = JSON.parse(localStorage.getItem("harbor.settings") ?? "null");
    return value?.betaUpdates === true ? "beta" : "stable";
  } catch {
    return "stable";
  }
}

export function selectedUpdateChannel(): UpdateChannel {
  return readChannelPreference()?.channel ?? legacyUpdateChannel();
}

export function writeUpdateChannel(channel: UpdateChannel): boolean {
  const preference: ChannelPreference = { channel, normal: channel };
  try {
    return setItemWithRecovery(UPDATE_CHANNEL_KEY, JSON.stringify(preference));
  } catch {
    return false;
  }
}
